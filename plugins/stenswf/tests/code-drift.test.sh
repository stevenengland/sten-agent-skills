#!/usr/bin/env bash
# Tests for the heavy path's tolerance of code drift (#51).
#
# A plan is written against one commit and executed against a later one:
# lines move, a sibling slice touches a shared file, the base may already
# hold a task's effect. Before this, the executor could only stop (house
# rule "pause and report" → BLOCKED → hand-back). Now one rule, the DRIFT
# RULE in drift-check.md's `## Code drift`, tells it to adapt and report,
# and to stop only on a real contradiction.
#
# What fails silently here, and so is tested:
#   1. The rule never reaching the executor: the prefix template or the
#      legacy fallback dropping it, or the old house rule still overriding it.
#   2. ship accepting a "the base already did it" report for a SHA that is
#      not on the base, or after the executor moved HEAD. The acceptance
#      block is run from dispatch.md on a real git repo.
#   3. The manifest losing the `adapted` note, so the PR cannot list it.
#
# Run: bash plugins/stenswf/tests/code-drift.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
# shellcheck source=../scripts/extractors.sh
source "$ROOT/scripts/extractors.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

DC="$ROOT/references/drift-check.md"
DISPATCH="$ROOT/skills/ship/dispatch.md"
SCHEMAS="$ROOT/references/plan-artifact-schemas.md"

# item_bash <prefix> <file>: the indented bash block of the list item starting with <prefix>.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
first_bash() { awk '$0 == "```bash" { on = 1; next } $0 == "```" && on { exit } on'; }
# flat <file>: its text on one line, runs of whitespace squeezed, so a
# phrase matches across a line wrap.
flat() { tr -s '[:space:]' ' ' < "$1"; }

# ---------------------------------------------------------------------------
# 1. The rule — one copy, and it says what the executor must do
# ---------------------------------------------------------------------------
RULE=$(extract_section 'Code drift' "$DC")
[ -n "${RULE//[[:space:]]/}" ] && ok "drift-check.md has a non-empty ## Code drift section" \
  || fail "drift-check.md has a non-empty ## Code drift section"
for clause in 'adapted:' 'delivering' 'Missed-RED' 'DECISION_NEEDED' \
              'Goal' 'Done-when' 'HEAD' '<sha>^'; do
  assert_match "the DRIFT RULE names \"$clause\"" "$RULE" "$clause"
done
# It is pasted into every dispatch: it must not pull a heading or fence with it.
assert_nomatch "the DRIFT RULE carries no code fence" "$RULE" '```'
assert_eq "## Code drift is the file's last section" \
  "$(grep '^## ' "$DC" | tail -1)" "## Code drift"
# One copy: its opening sentence appears nowhere else in the plugin.
FIRST=$(printf '%s\n' "$RULE" | grep -m1 .)
assert_eq "the DRIFT RULE text exists once" \
  "$(grep -rlF --include='*.md' -- "$FIRST" "$ROOT" | grep -vc '/tests/')" "1"

# ---------------------------------------------------------------------------
# 2. Wiring — the rule reaches every executor
# ---------------------------------------------------------------------------
PREFIX=$(between '^## stable-prefix[.]md' "$SCHEMAS" '^## conventions')
assert_match "the stable-prefix template has a DRIFT RULE block" "$PREFIX" "DRIFT RULE (the code moved since the plan):"
assert_match "…filled from drift-check.md's Code drift section" "$PREFIX" "\`## Code drift\` section of drift-check.md"

HOUSE=$(between '^## house-rules[.]md' "$SCHEMAS" '^## design-summary')
assert_nomatch "the house rules drop the blanket pause on any codebase conflict" \
  "$HOUSE" "If a task conflicts with the codebase, pause and report"
assert_match "the house rules adapt other drift per the DRIFT RULE" "$HOUSE" "adapt other drift per DRIFT RULE"
assert_match "…and still stop on a contradiction" "$HOUSE" "contradicts a task's Goal, an AC, a Convention or a decision"

DSP=$(flat "$DISPATCH")
assert_match "dispatch falls back for a prefix without the rule" "$DSP" "grep -q '^DRIFT RULE'"
assert_match "…extracting the one copy" "$DSP" "extract_section 'Code drift' \"{plugin}/references/drift-check.md\""
assert_match "…into the tail" "$DSP" "--- DRIFT RULE ---"
assert_match "the executor adapts per the DRIFT RULE" "$DSP" "adapted per the LIVE TAG RULE and the DRIFT RULE"
assert_match "the success report allows an adapted: line" "$DSP" "BEHAVIOR_CHANGE_OVERRIDE: <ac> <old>→<new> <one-sentence reason> adapted: <one line>"

# The legacy fallback block runs and yields the rule, verbatim. {plugin}
# becomes $1, and the plugin root, reached through a path with a space, is
# passed as that argument: the quoted snippet keeps it one word.
FALLBACK=$(awk '/^grep -q .\^DRIFT RULE/ { on = 1 } on && $0 == "```" { exit } on' "$DISPATCH")
FALLBACK=${FALLBACK//\{plugin\}/\$1}
ln -s "$ROOT" "$WORK/plug in"
mkdir -p "$WORK/d"; echo "SKILLS TO LOAD: tdd" > "$WORK/d/stable-prefix.md"
GOT=$(cd "$WORK" && D="$WORK/d" bash -c "$FALLBACK"'
printf "%s" "$DR"' _ "$WORK/plug in" 2>&1)
assert_eq "the fallback yields the rule for a legacy prefix" "$GOT" "$RULE"
echo "DRIFT RULE (the code moved since the plan):" >> "$WORK/d/stable-prefix.md"
GOT=$(cd "$WORK" && D="$WORK/d" bash -c "$FALLBACK"'
printf "%s" "${DR:-}"' _ "$WORK/plug in" 2>&1)
assert_eq "…and nothing for a prefix that carries it" "$GOT" ""

assert_match "ship reads the plan as intent whose anchors may have moved" \
  "$(read_file "$ROOT/skills/ship/SKILL.md")" "its anchors may have moved"
assert_match "the task template forbids line-number anchors" \
  "$(between '^## Prescriptiveness rules' "$ROOT/references/plan-task-template.md" '^## ' | tr -s '[:space:]' ' ')" \
  "never by line number"
assert_match "the schema documents tasks[].adapted" "$(read_file "$SCHEMAS")" "tasks[].adapted"
assert_match "the PR evidence lists tasks already on the base" \
  "$(read_file "$ROOT/skills/ship/post-dispatch.md")" "## Already on the base"

# ---------------------------------------------------------------------------
# 3. Already on the base — ship's acceptance block, on real git
# ---------------------------------------------------------------------------
ACCEPT=$(item_bash "- [ ] **On \`DONE\` already on the base**" "$DISPATCH")
ACCEPT=$(given "${ACCEPT//D=.stenswf\/\$ARGUMENTS /}" BASE_SHA REPORTED REPORT)
[ -n "$ACCEPT" ] && ok "dispatch 1b has the already-on-the-base block" \
  || fail "dispatch 1b has the already-on-the-base block"

R="$WORK/repo"
git init -q -b master "$R"
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "feat: the effect"
DELIVERED=$(git -C "$R" rev-parse HEAD)
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "later"
BASE=$(git -C "$R" rev-parse HEAD)
git -C "$R" checkout -q -b elsewhere "$DELIVERED"
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "not on the base"
OFF=$(git -C "$R" rev-parse HEAD)
git -C "$R" checkout -q master

# The manifest the block reads: T10 has one (behavior) AC and one structural.
mkdir -p "$WORK/d"
jq -n '{tasks: [{id: "T10", acs: [{id: "AC1", behavior_change: true}, {id: "AC2", behavior_change: false}]}]}' \
  > "$WORK/d/manifest.json"
EVIDENCE="recovered: AC1 parser.test.ts fails at $DELIVERED^, passes at HEAD"
# accept <reported-sha> <base-sha> [<report>]: run the block with a stale
# TASK_SHA from an earlier task; print TASK_SHA or the failure.
accept() { (cd "$R" && TASK_SHA=stale REPORTED="$1" BASE_SHA="$2" REPORT="${3-$EVIDENCE}" D="$WORK/d" \
  bash -c "${ACCEPT//T<id>/T10}"'
printf "TASK_SHA=%s\n" "${TASK_SHA:-}"' 2>&1); }
OUT=$(accept "$DELIVERED" "$BASE")
assert_eq "an ancestor SHA is accepted while HEAD has not moved" "$OUT" "TASK_SHA=$DELIVERED"
OUT=$(accept "$OFF" "$BASE")
assert_match "a SHA not on the base is rejected" "$OUT" "FAIL"
assert_eq "…and clears a task SHA left from an earlier task" "${OUT##*$'\n'}" "TASK_SHA="
OUT=$(accept "deadbeef" "$BASE")
assert_match "an unknown SHA is rejected" "$OUT" "FAIL"
OUT=$(accept "$DELIVERED" "$BASE" "")
assert_match "a report without per-AC recovery evidence is rejected" "$OUT" "FAIL — no recovery evidence for AC1"
assert_eq "…and sets no task SHA" "${OUT##*$'\n'}" "TASK_SHA="
# The worker commits a Missed-RED recovery test on top of the base.
echo "test" > "$R/parser.test.ts"
git -C "$R" add parser.test.ts
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m "test: recovery test"
OWN=$(git -C "$R" rev-parse HEAD)
OUT=$(accept "$DELIVERED" "$BASE")
assert_eq "an ancestor SHA is accepted after the worker's own recovery-test commit" "$OUT" "TASK_SHA=$DELIVERED"
OUT=$(accept "$DELIVERED" "$BASE" "recovered: AC1 parser.test.ts::parses fails at $DELIVERED^, passes at HEAD")
assert_eq "…also when the recovered line names the test inside the file" "$OUT" "TASK_SHA=$DELIVERED"
OUT=$(accept "$OWN" "$BASE")
assert_match "the worker's own commit is not a delivery on the base" "$OUT" "FAIL"
# Any other change since dispatch rejects the report: only recovery tests may move HEAD.
echo "code" > "$R/parser.ts"
git -C "$R" add parser.ts
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m "feat: redo part of it"
OUT=$(accept "$DELIVERED" "$BASE")
assert_match "a change that is no recovery test rejects the report" "$OUT" "FAIL — parser.ts changed since dispatch but is no recovery test"
assert_eq "…and sets no task SHA" "${OUT##*$'\n'}" "TASK_SHA="
git -C "$R" reset -q --hard "$OWN"
# A non-test change that a later commit reverts still counts: every commit is checked.
echo "code" > "$R/parser.ts"
git -C "$R" add parser.ts
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m "feat: redo part of it"
git -C "$R" rm -q parser.ts
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m "revert it"
OUT=$(accept "$DELIVERED" "$BASE")
assert_match "a non-test change reverted later still rejects the report" "$OUT" "FAIL — parser.ts changed since dispatch but is no recovery test"
git -C "$R" reset -q --hard "$OWN"
# A merge commit that adds a non-test file on its own still counts.
git -C "$R" checkout -q -b side "$OWN"
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "side"
git -C "$R" checkout -q master
git -C "$R" -c user.name=t -c user.email=t@t merge -q --no-ff --no-commit side >/dev/null 2>&1
echo "code" > "$R/parser.ts"
git -C "$R" add parser.ts
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m "merge side"
OUT=$(accept "$DELIVERED" "$BASE")
assert_match "a non-test change inside a merge commit rejects the report" "$OUT" "FAIL — parser.ts changed since dispatch but is no recovery test"
git -C "$R" reset -q --hard "$OWN"
git -C "$R" checkout -q elsewhere
OUT=$(accept "$DELIVERED" "$BASE")
assert_match "an ancestor SHA is rejected once HEAD left the base" "$OUT" "FAIL"
assert_eq "…and sets no task SHA" "${OUT##*$'\n'}" "TASK_SHA="
git -C "$R" checkout -q master
assert_match "the success report carries per-AC recovery evidence" "$DSP" \
  "adapted: <one line> recovered: <ac> <test> fails at <sha>^, passes at HEAD"
assert_match "the DRIFT RULE names the evidence line" "$RULE" "recovered: <ac> <test> fails at <sha>^, passes at HEAD"
assert_match "the DRIFT RULE says which report follows a recovery test" "$(tr -s '[:space:]' ' ' <<<"$RULE")" \
  "still send the already-on-base report"

# Nothing to propose: every task on the base, no commit and no shared PR.
PD=$(flat "$ROOT/skills/ship/post-dispatch.md")
assert_match "ship opens no PR when there is nothing to propose" "$PD" "open no PR"
assert_match "…and hands back through BLOCKED" "$PD" "BLOCKED: nothing to propose"
# The PR evidence finds the note anywhere among the joined adaptations.
LIST=$(item_bash "- \`## Already on the base\`" "$ROOT/skills/ship/post-dispatch.md")
mkdir -p "$WORK/a"
jq -n '{tasks: [{id: "T10", sha: "abc", adapted: "renamed parse to read; already on the base in abc — parser exists"},
  {id: "T20", sha: "def", adapted: "renamed parse to read"}, {id: "T30", sha: "fed"}]}' > "$WORK/a/manifest.json"
assert_eq "the PR evidence lists a task whose note is not first" \
  "$(cd "$WORK/a" && bash -c "${LIST//.stenswf\/\$ARGUMENTS\//}" 2>&1)" "T10 — abc"

# ---------------------------------------------------------------------------
# 4. 1c records the delivering SHA and the adaptation
# ---------------------------------------------------------------------------
UPDATE=$(between '^## 1c[.]' "$DISPATCH" '^## ' | first_bash)
UPDATE=$(given "${UPDATE//D=.stenswf\/\$ARGUMENTS /}" TASK_SHA ADAPTED)
mkdir -p "$WORK/m"
jq -n '{tasks: [{id: "T10", status: "pending", sha: null}, {id: "T20", status: "pending", sha: null}]}' > "$WORK/m/manifest.json"
(cd "$WORK" && D=m TASK_SHA=abc ADAPTED="already on the base in abc — the parser exists" \
  bash -c "${UPDATE//T<id>/T10}")
(cd "$WORK" && D=m TASK_SHA=def bash -c "${UPDATE//T<id>/T20}")
assert_eq "1c records the delivering SHA" "$(jq -r '.tasks[0] | .status + " " + .sha' "$WORK/m/manifest.json")" "done abc"
assert_eq "1c records the adaptation" "$(jq -r '.tasks[0].adapted' "$WORK/m/manifest.json")" \
  "already on the base in abc — the parser exists"
assert_eq "1c adds no adapted key when nothing was adapted" \
  "$(jq -r '.tasks[1] | has("adapted")' "$WORK/m/manifest.json")" "false"

printf '\n1..%s\n# pass %s fail %s\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
