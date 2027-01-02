#!/usr/bin/env bash
# Behavior tests for plan's self-review validator
# (`skills/plan/scripts/plan-self-review.sh`): it accepts a plan tree that
# follows the task template and the artifact schema, and names each rule a
# tree breaks — every AC on exactly one task, one `Done when: (ACn)` line per AC a
# task covers (IDs compared, duplicates included), and a final documentation task with no AC.
# Plus plan-time lint conflicts (#140): `design-summary.md` carries a
# `Prototype:` line, and each `evidence/lint-<conflict>.txt` record a decision
# names holds one conflict with three failed checks or a structural reason.
# And the stub prototype (#164): no patch in `evidence/`, and a `Prototype:`
# line of fixed form, without test results. Evidence and task files are short.
# `plan-light` gets the checks that fit its files.
#
# Run: bash plugins/stenswf/tests/plan-self-review.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SELF_REVIEW="$HERE/../skills/plan/scripts/plan-self-review.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
REPO="$WORK/repo"; D="$REPO/.stenswf/1"
git init -q "$REPO"
export GIT_CEILING_DIRECTORIES="$WORK"

# A valid two-AC plan: T10 covers both ACs, T20 is the documentation task.
seed() {
  rm -rf "$D"; mkdir -p "$D/tasks"
  for f in concept stable-prefix conventions decisions house-rules design-summary file-structure review-step; do
    printf 'x\n' > "$D/$f.md"
  done
  printf 'x\nPrototype: not needed (no seam crosses a module boundary)\n' > "$D/design-summary.md"
  printf -- '- (behavior) AC one\n- (structural) AC two\n' > "$D/acceptance-criteria.md"
  printf '<task id="T10" name="Slice" commit="feat(x): slice">\n**Done when:** (AC1) one\n**Done when:** (AC2) two\n' > "$D/tasks/T10.md"
  printf '<task id="T20" name="Update documentation" commit="docs(x): update docs for issue 1">\n**Done when:** docs reviewed\n' > "$D/tasks/T20.md"
  manifest '[{"id":"AC1","behavior_change":true,"text":"one"},{"id":"AC2","behavior_change":false,"text":"two"}]' '[]'
}
# manifest <T10 acs> <T20 acs>
manifest() {
  jq -n --argjson a "$1" --argjson b "$2" '{tasks: [
    {id: "T10", file: "tasks/T10.md", behavior_change: ([$a[].behavior_change] | any), acs: $a},
    {id: "T20", file: "tasks/T20.md", behavior_change: ([$b[].behavior_change] | any), acs: $b}]}' > "$D/manifest.json"
}
review() { ( cd "$REPO" && bash "$SELF_REVIEW" 1 2>&1 ); }

AC1='{"id":"AC1","behavior_change":true,"text":"one"}'
AC2='{"id":"AC2","behavior_change":false,"text":"two"}'

seed
assert_eq "a plan that follows the template passes" "$(review)" "plan self-review: OK"

seed; manifest "[$AC1]" '[]'
assert_match "an AC on no task fails" "$(review)" "AC on no task: AC2"

seed; manifest "[$AC1,$AC2]" "[$AC2]"
assert_match "an AC on two tasks fails" "$(review)" "AC on more than one task: AC2"

seed; manifest "[$AC1]" "[$AC2]"
printf '<task id="T20" name="Update documentation" commit="docs(x): d">\n**Done when:** (AC2) two\n' > "$D/tasks/T20.md"
assert_match "a last task that carries an AC fails" "$(review)" "last task is not the documentation task"

seed
printf '<task id="T10" name="Slice" commit="feat(x): slice">\n**Done when:** (AC1) one\n' > "$D/tasks/T10.md"
printf '<task id="T20" name="Update documentation" commit="docs(x): d">\n**Done when:** a\n**Done when:** b\n' > "$D/tasks/T20.md"
assert_match "a task with fewer Done-when lines than its ACs fails, whatever the total" \
  "$(review)" "Done-when ACs do not match the manifest: T10"

seed
printf '<task id="T10" name="Slice" commit="feat(x): slice">\n**Done when:** (AC1) one\n**Done when:** (AC1) one again\n' > "$D/tasks/T10.md"
assert_match "a duplicate Done-when line in place of a missing AC fails" \
  "$(review)" "Done-when ACs do not match the manifest: T10"

seed
printf '<task id="T20" name="Update documentation" commit="docs(x): d">\n' > "$D/tasks/T20.md"
assert_match "a documentation task without its unnumbered Done-when line fails" \
  "$(review)" "documentation task has no unnumbered Done-when line: T20"

seed
printf 'x\n' > "$D/design-summary.md"
assert_match "a design summary without its Prototype: line fails" \
  "$(review)" "Prototype: line must be"

seed
printf '\n' > "$D/design-summary.md"
assert_match "a blank design summary fails" "$(review)" "Prototype: line must be"

seed
printf 'x\nPrototype: maybe\n' > "$D/design-summary.md"
assert_match "a Prototype: line with no outcome and reason fails" \
  "$(review)" "Prototype: line must be"

seed
printf 'x\nPrototype: run (parse_order -> OrderRepo.save; pass mypy)\nPrototype: maybe\n' > "$D/design-summary.md"
assert_match "an earlier valid Prototype: line does not mask an invalid last line" \
  "$(review)" "Prototype: line must be"

for line in 'Prototype: run (parse_order -> OrderRepo.save; pass mypy)' 'Prototype: not run (mypy needs a private index)'; do
  seed
  printf 'x\n%s\n' "$line" > "$D/design-summary.md"
  assert_eq "a design summary with '${line%% (*}' passes" "$(review)" "plan self-review: OK"
done

# Plan-time lint conflicts. Assertions name the record, not the wording, so
# the messages can change.
CONFLICT='LINT_CONFLICT | orders.py | ANN401 | Dynamically typed expressions (Any) are disallowed'
FAILED3='LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: fail
LINT_ATTEMPT 2/3 | design change: split parse from validate | check: fail
LINT_ATTEMPT 3/3 | design change: moved the dict behind a Protocol | check: fail'
# escalate <record>: a decision whose Refs: name the record; source as plan writes it.
escalate() {
  printf '### D1 — Suppress ANN401 in orders\n\n- **Category:** decision\n- **Source:** plan\n- **Rationale:** r\n- **Refs:** T10, evidence/%s\n\n' \
    "$1" > "$D/decisions.md"
}
record() { mkdir -p "$D/evidence"; printf '%s\n' "$2" > "$D/evidence/lint-$1.txt"; }
fails_naming() { local out; out=$(review)
  assert_nomatch "$1 (fails)" "$out" "plan self-review: OK"; assert_match "$1 (names it)" "$out" "$2"; }

seed; record ANN401-parse "$CONFLICT
$FAILED3"; escalate lint-ANN401-parse.txt
assert_eq "a suppression after three failed checked attempts passes" "$(review)" "plan self-review: OK"

seed; record ANN401-parse "$CONFLICT
structural: pydantic validators take Any | tool constraint: pydantic v2 field_validator(mode=\"before\") passes the raw value as Any"
escalate lint-ANN401-parse.txt
assert_eq "a structural reason with a tool constraint passes" "$(review)" "plan self-review: OK"

seed; escalate lint-ANN401-parse.txt
fails_naming "a decision naming a missing record" "evidence/lint-ANN401-parse.txt"

seed; record ANN401-parse "$CONFLICT
LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: fail"
escalate lint-ANN401-parse.txt
fails_naming "a suppression after one failed attempt" "evidence/lint-ANN401-parse.txt"

seed; record ANN401-parse "$CONFLICT
${FAILED3//check: fail/check: not run (no lockfile)}"
escalate lint-ANN401-parse.txt
fails_naming "a suppression after unchecked attempts" "evidence/lint-ANN401-parse.txt"

seed; record ANN401-parse "$CONFLICT
LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: fail
LINT_ATTEMPT 2/3 | design change: typed the payload as Order | check: fail
LINT_ATTEMPT 3/3 | design change: typed the payload as Order | check: fail"
escalate lint-ANN401-parse.txt
fails_naming "three attempts repeating one design change" "evidence/lint-ANN401-parse.txt"

seed; record ANN401-parse "$CONFLICT
structural: pydantic validators take Any"
escalate lint-ANN401-parse.txt
fails_naming "a structural reason without a tool constraint" "evidence/lint-ANN401-parse.txt"

seed; record ANN401 "$CONFLICT
LINT_CONFLICT | invoices.py | ANN401 | Dynamically typed expressions (Any) are disallowed
$FAILED3"
escalate lint-ANN401.txt
fails_naming "two conflicts under one rule sharing a record" "evidence/lint-ANN401.txt"

# Cheaper planning (#164): a prototype is a stub, so no saved patch and no test
# results; probes, conflict records and checker results stay allowed.
PATCH='diff --git a/orders.py b/orders.py
index 1111111..2222222 100644
--- a/orders.py
+++ b/orders.py
@@ -1,2 +1,3 @@
 def parse(raw):
-    return raw
+    order = Order(raw)
+    return order'
evidence() { mkdir -p "$D/evidence/$(dirname "$1")"; printf '%s\n' "$2" > "$D/evidence/$1"; }

for name in seam-prototype.patch.txt seam.patch seam.diff SEAM.DIFF.txt sub/seam.patch.txt; do
  seed; evidence "$name" 'anything'
  fails_naming "a patch by name, $name" "evidence/$name"
done

seed; evidence seam.txt "$PATCH"
fails_naming "a renamed git patch" "evidence/seam.txt"
assert_match "the message says what to keep instead" "$(review)" "probe script"

seed; evidence seam.py.txt "${PATCH#*100644$'\n'}"
fails_naming "a renamed plain unified diff" "evidence/seam.py.txt"

seed; evidence seam.txt "The final state, proven.

$PATCH"
fails_naming "a renamed patch under a note" "evidence/seam.txt"

seed
evidence probe-auth.sh.txt '#!/usr/bin/env bash
# --- does the server check the token? ---
curl -s -o /dev/null -w "%{http_code}\n" "$URL/orders"'
evidence probe-auth.out.txt '$ bash probe-auth.sh.txt
200
12 passed'
assert_eq "a probe script and its output pass" "$(review)" "plan self-review: OK"

seed; evidence probe-apply.sh.txt "#!/usr/bin/env bash
# Claim: git apply refuses a patch whose context moved.
set -eu
T=\$(mktemp -d)
trap 'rm -rf \"\$T\"' EXIT
git init -q \"\$T\"
cd \"\$T\"
echo moved > orders.py
git add orders.py
cat > in.patch <<'P'
$PATCH
P
if git apply in.patch; then
  echo applied
else
  echo refused
fi"
assert_eq "a probe script that embeds a small patch passes" "$(review)" "plan self-review: OK"

SHORT='--- a/f
+++ b/f
@@ -1 +1 @@
-a
+b'
seed; evidence probe-apply.sh.txt "#!/bin/sh
git apply --check <<'PATCH'
$SHORT
PATCH"
assert_eq "a probe script shorter than the patch it embeds passes" "$(review)" "plan self-review: OK"

seed; evidence seam.txt "From 1111111111111111111111111111111111111111 Mon Sep 17 00:00:00 2001
Subject: [PATCH] seam

$PATCH
-- 
2.43.0"
fails_naming "a renamed git format-patch file" "evidence/seam.txt"

seed; evidence seam.txt "$SHORT

The final state, proven."
fails_naming "a renamed patch above a note" "evidence/seam.txt"

seed; evidence seam.md.txt "The final state:

\`\`\`diff
$PATCH
\`\`\`"
fails_naming "a patch in a Markdown fence" "evidence/seam.md.txt"

CODE=$(yes 'x = 1' | head -n 201)
seed; evidence orders.py.txt "$CODE"
fails_naming "an implementation saved as evidence" "evidence/orders.py.txt"
seed; printf '%s\n' "$CODE" >> "$D/tasks/T10.md"
fails_naming "an implementation pasted into a task file" "tasks/T10.md"
jq '.tasks[0].status = "done"' "$D/manifest.json" > "$D/m" && mv "$D/m" "$D/manifest.json"
assert_eq "a done task's long file passes: a resume leaves it in place" "$(review)" "plan self-review: OK"
seed; evidence probe.txt x; printf '%s' "$CODE" > "$D/evidence/probe.txt"
fails_naming "a 201st line without a newline" "evidence/probe.txt"

while IFS= read -r line; do
  seed; printf 'x\nPrototype: %s\n' "$line" > "$D/design-summary.md"
  assert_match "'$line' is not the fixed form and fails" "$(review)" "Prototype: line must be"
done <<'EOL'
run (parse_order)
run (parse_order; pytest -q: 1196 passed in 3.1s)
run (parse_order; 1196 tests, 0 failures)
run (whole slice built and verified)
run (whole slice built and verified; pass mypy)
run (parse_order; pass mypy; all tests pass)
run (parse_order; pass pytest)
run (parse_order; 12 tests pass jest)
run (parse_order; pass jest@latest)
run (parse_order; pass pytest@8)
run (parse_order; pass ./node_modules/.bin/mocha)
EOL

while IFS= read -r line; do
  seed; printf 'x\nPrototype: %s\n' "$line" > "$D/design-summary.md"
  assert_eq "'$line' passes" "$(review)" "plan self-review: OK"
done <<'EOL'
run (parse_order -> OrderRepo.save, Order; pass mypy; fail ruff)
run (parse_order; 3 tests pass mypy)
run (parse_order; pass eslint@latest; pass compileTestKotlin; pass ./node_modules/.bin/tsc)
not needed (existing tests pass and no seam changes)
not run (the tests and mypy need a private index)
EOL

# plan-light: its own files, the same Prototype: and evidence rules.
light() {
  rm -rf "$D"; mkdir -p "$D"
  jq -n '{issue: 1, kind: "slice-light", plan_created_at: "t", source_signature: ("a" * 64), behavior_change_acs: ["AC1"]}' > "$D/plan-light.json"; printf 'x\n' > "$D/lite-notes.md"
  printf '## Assumptions\n- %s\n' "$1" > "$D/plan-light.md"
}
review() { ( cd "$REPO" && bash "$SELF_REVIEW" 1 light 2>&1 ); }

light 'Prototype: run (parse_order; pass mypy)'
assert_eq "a light plan passes" "$(review)" "plan self-review: OK"
light 'no seam'
assert_eq "a light plan without a prototype passes" "$(review)" "plan self-review: OK"
light 'x'; mkdir "$D/tasks"; echo stale > "$D/tasks/T10.md"
assert_eq "a heavy plan's leftover task is no part of a light plan" "$(review)" "plan self-review: OK"
light 'x'; printf '{}\n' > "$D/plan-light.json"
fails_naming "a light plan without the signature ship-light compares" "plan-light.json"
light 'x'; sed -i.bak 's/"AC1"/""/' "$D/plan-light.json"
fails_naming "a light plan with an empty AC ID" "plan-light.json"
light 'x'; rm "$D/lite-notes.md"
fails_naming "a light plan with a missing file" "lite-notes.md"
light 'Prototype: run (parse_order; 12 passed)'
fails_naming "a light plan with a malformed Prototype: line" "plan-light.md: the Prototype: line"
light 'x'; evidence seam.patch 'anything'
fails_naming "a light plan with a saved patch" "evidence/seam.patch"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
