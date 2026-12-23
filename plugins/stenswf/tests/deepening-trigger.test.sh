#!/usr/bin/env bash
# Behavior tests for the deepening and security triggers in
# skills/review/slice.md.
#
# The trigger is a bash block inside the skill, so this test extracts the
# block and executes it against fixture changes in throwaway repos — staged,
# or committed and named by DIFF_RANGE as review-loop does — instead of
# restating the predicate (see tests/README.md). It runs Step 1's patch
# command the same way, so the subagents' input follows DIFF_RANGE too. DEEPEN_HIT is on
# when any changed file lies outside documentation and data files (*.md,
# *.markdown, *.json, *.yaml, *.yml, *.toml, *.lock, *.txt) and test paths.
# It deliberately does not look for declarations: uncertainty means the
# subagent inspects, and the subagent decides what is a finding. SECURE_HIT
# reads the whole PR (PR_RANGE) and skips only docs and test paths: config,
# manifests, lockfiles and requirements*.txt count (#152).
#
# Run: bash plugins/stenswf/tests/deepening-trigger.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
SLICE="$ROOT/skills/review/slice.md"

PASS=0
FAIL=0
fail() { printf 'not ok - %s\n' "$1"; FAIL=$((FAIL + 1)); }
ok()   { printf 'ok - %s\n'     "$1"; PASS=$((PASS + 1)); }
assert_eq() { [ "$2" = "$3" ] && ok "$1" || { fail "$1"; printf '    expected: %s\n    actual:   %s\n' "$3" "$2"; }; }

# Step 1's patch command — the diff the thermo and deepening subagents read.
PATCH_CMD=$(grep -oE '`git diff [^`]*> /tmp/review-\$ARGUMENTS-staged\.patch`' "$SLICE" | head -1 | tr -d '`')
# The fenced bash block under "### Deepening trigger (rule-based)". The agent
# writes the range for its DIFF_RANGE placeholder; here it comes from the env.
TRIGGER=$(awk '
  $0 == "### Deepening trigger (rule-based)" { s = 1; next }
  s && $0 == "```bash" { on = 1; next }
  on && $0 == "```" { exit }
  on { sub(/^DIFF_RANGE=<[^>]*>$/, "DIFF_RANGE=${DIFF_RANGE-}"); print }' "$SLICE")
assert_eq "the trigger block is extractable" "$([ -n "$TRIGGER" ] && echo yes || echo no)" "yes"
assert_eq "the trigger block computes DEEPEN_HIT" \
  "$(printf '%s\n' "$TRIGGER" | grep -c '^DEEPEN_HIT=')" "1"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# A fresh repo with one committed baseline; the caller then edits and stages.
new_repo() {
  R="$WORK/$1"
  mkdir -p "$R/src" "$R/lib" "$R/scripts" "$R/docs" "$R/tests"
  git -C "$R" init -q
  git -C "$R" config user.email t@t
  git -C "$R" config user.name t
  printf 'export function existing() {\n  return 1\n}\n\nexport function helper() {\n  return 2\n}\n' > "$R/src/core.ts"
  printf 'class Model:\n    def run(self):\n        return 1\n' > "$R/lib/model.py"
  printf '# Guide\n' > "$R/docs/guide.md"
  printf 'def test_existing():\n    assert True\n' > "$R/tests/test_core.py"
  printf '{}\n' > "$R/package.json"
  printf '# lock\n' > "$R/yarn.lock"
  git -C "$R" add -A
  git -C "$R" commit -qm base
}

# Run the extracted trigger in $R and print on|off.
trigger() { (cd "$R" && bash -c "$TRIGGER") 2>/dev/null | sed -n 's/^Deepening trigger: //p'; }
stage() { git -C "$R" add -A; }
# review-loop reads fetched commits without checking them out: commit the
# change, return the checkout to the base, and name the range in DIFF_RANGE.
# The index is empty and the working tree is at the base, as in review-loop.
commit_range() {
  git -C "$R" add -A; git -C "$R" commit -qm change
  RANGE="$(git -C "$R" rev-parse HEAD~1)..$(git -C "$R" rev-parse HEAD)"
  git -C "$R" checkout -q HEAD~1
}
trigger_range() { commit_range
  (cd "$R" && DIFF_RANGE="$RANGE" bash -c "$TRIGGER") 2>/dev/null | sed -n 's/^Deepening trigger: //p'; }

# --- 1. Production code turns the trigger on --------------------------------
new_repo indented-method
printf 'class Model:\n    def run(self, scale):\n        return scale\n' > "$R/lib/model.py"; stage
assert_eq "a change inside an indented method turns the trigger on" "$(trigger)" "on"

new_repo removed-function
printf 'export function existing() {\n  return 1\n}\n' > "$R/src/core.ts"; stage
assert_eq "a removed function turns the trigger on" "$(trigger)" "on"

new_repo new-script
printf '#!/usr/bin/env bash\necho hi\n' > "$R/scripts/run.sh"; stage
assert_eq "a new shell script turns the trigger on" "$(trigger)" "on"

# --- 2. Docs, data and tests keep it off -----------------------------------
new_repo markdown-only
printf '## Usage\nexport function inDocs() {}\n' >> "$R/docs/guide.md"; stage
assert_eq "a markdown-only change keeps the trigger off" "$(trigger)" "off"

new_repo tests-only
printf 'def test_more():\n    assert True\n' >> "$R/tests/test_core.py"
printf 'test("x", () => {})\n' > "$R/src/core.test.ts"; stage
assert_eq "changes only under test paths keep the trigger off" "$(trigger)" "off"

new_repo data-only
printf '{"name": "x"}\n' > "$R/package.json"
printf '# lock 2\n' > "$R/yarn.lock"; stage
assert_eq "a lockfile and JSON-only change keeps the trigger off" "$(trigger)" "off"

# --- 3. review-loop: a committed range with an empty index -----------------
new_repo committed-source
printf 'export function existing() {\n  return 3\n}\n' > "$R/src/core.ts"
assert_eq "a committed source change in DIFF_RANGE turns the trigger on" "$(trigger_range)" "on"

new_repo committed-docs
printf '## More\n' >> "$R/docs/guide.md"
assert_eq "a committed docs-only change in DIFF_RANGE keeps the trigger off" "$(trigger_range)" "off"

# The subagents' patch must come from the same range, or the trigger says on
# while the one dispatch review-loop allows reads an empty diff.
assert_eq "Step 1's patch command is extractable" "$([ -n "$PATCH_CMD" ] && echo yes || echo no)" "yes"
new_repo committed-patch
printf 'export function existing() {\n  return 4\n}\n' > "$R/src/core.ts"
commit_range
ARGUMENTS="dt-$$"
(cd "$R" && ARGUMENTS="$ARGUMENTS" DIFF_RANGE="$RANGE" bash -c "$PATCH_CMD") 2>/dev/null
PATCH="/tmp/review-$ARGUMENTS-staged.patch"
assert_eq "the patch for a committed range carries the change" \
  "$(grep -c '^+  return 4$' "$PATCH" 2>/dev/null)" "1"
rm -f "$PATCH"

# --- 4. The security trigger: code and config over the whole PR (#152) -------
SECURE=$(awk '
  $0 == "### Security trigger (rule-based)" { s = 1; next }
  s && $0 == "```bash" { on = 1; next }
  on && $0 == "```" { exit }
  on { sub(/^PR_RANGE=<[^>]*>$/, "PR_RANGE=${PR_RANGE-}"); print }' "$SLICE")
assert_eq "the security trigger computes SECURE_HIT" "$(printf '%s\n' "$SECURE" | grep -c '^SECURE_HIT=')" "1"
secure() { (cd "$R" && ARGUMENTS="st-$$" PR_RANGE="${1:-}" bash -c "$SECURE") 2>/dev/null \
  | sed -n 's/^Security trigger: \([a-z]*\).*/\1/p'; }
sec_case() { # <label> <expected> <path> <content>
  new_repo "sec-$RANDOM"; mkdir -p "$(dirname "$R/$3")"; printf '%s\n' "$4" >> "$R/$3"; stage
  assert_eq "security: $1" "$(secure)" "$2"
}
sec_case "a code change turns it on" on src/core.ts 'export const x = 1'
sec_case "a docs-only change keeps it off" off docs/guide.md '## More'
sec_case "a lockfile change turns it on" on yarn.lock '# lock 2'
sec_case "a workflow YAML change turns it on" on .github/workflows/ci.yml 'permissions: write-all'
sec_case "a requirements file turns it on" on requirements-dev.txt 'requests==2.0'
sec_case "other text keeps it off" off docs/notes.txt 'x'
sec_case "a test-only change keeps it off" off tests/test_core.py 'def test_more(): pass'
sec_case "an extension-less script turns it on" on bin/deploy '#!/bin/sh'
new_repo sec-range
printf 'export function existing() {\n  return 5\n}\n' > "$R/src/core.ts"
commit_range
assert_eq "security: a code change in PR_RANGE turns it on, with nothing staged" "$(secure "$RANGE")" "on"
assert_eq "and the patch it writes for the subagent carries the change" \
  "$(grep -c '^+  return 5$' "/tmp/review-st-$$-security.patch" 2>/dev/null)" "1"
rm -f "/tmp/review-st-$$-security.patch"

# --- 5. The Architect gate reads the same range (#86 K7) ---------------------
# Under review-loop the index is empty, so a gate on the staged diff is always
# off, however wide the reviewed range is.
GATE=$(awk '
  $0 == "### Architect gate (rule-based)" { s = 1; next }
  s && $0 == "```bash" { on = 1; next }
  on && $0 == "```" { exit }
  on { sub(/^DIFF_RANGE=<[^>]*>$/, "DIFF_RANGE=${DIFF_RANGE-}"); print }' "$SLICE")
assert_eq "the Architect gate block is extractable" "$([ -n "$GATE" ] && echo yes || echo no)" "yes"
new_repo gate-range
printf 'x\n' > "$R/src/new.ts"
printf 'y\n' >> "$R/lib/model.py"
printf 'z\n' >> "$R/scripts/run.sh"
commit_range
assert_eq "a committed new source file in DIFF_RANGE turns the Architect gate on" \
  "$( (cd "$R" && DIFF_RANGE="$RANGE" bash -c "$GATE") 2>/dev/null | sed -n 's/^Architect gate: //p')" "on"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
