#!/usr/bin/env bash
# Behavior tests for plan's self-review validator
# (`skills/plan/scripts/plan-self-review.sh`): it accepts a plan tree that
# follows the task template and the artifact schema, and names each rule a
# tree breaks — every AC on exactly one task, one `Done when: (ACn)` line per AC a
# task covers (IDs compared, duplicates included), and a final documentation task with no AC.
# Plus plan-time lint conflicts (#140): `design-summary.md` carries a
# `Prototype:` line, and a decision naming an `evidence/lint-<conflict>.txt`
# record gets a real record of one conflict; a `Source: lint-escape`
# escalation must name one with three failed checks or a structural reason.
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
  "$(review)" "design-summary.md has no Prototype: line"

seed
printf 'x\nPrototype: maybe\n' > "$D/design-summary.md"
assert_match "a Prototype: line with no outcome and reason fails" \
  "$(review)" "design-summary.md has no Prototype: line"

for line in 'Prototype: run (parse_order -> OrderRepo.save)' 'Prototype: not run (mypy needs a private index)'; do
  seed
  printf 'x\n%s\n' "$line" > "$D/design-summary.md"
  assert_eq "a design summary with '${line%% (*}' passes" "$(review)" "plan self-review: OK"
done

# Plan-time lint conflicts. Assertions name the decision or record, not the
# wording, so the messages can change.
CONFLICT='LINT_CONFLICT | orders.py | ANN401 | Dynamically typed expressions (Any) are disallowed'
FAILED3='LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: fail
LINT_ATTEMPT 2/3 | design change: split parse from validate | check: fail
LINT_ATTEMPT 3/3 | design change: moved the dict behind a Protocol | check: fail'
# decision <id> <source> <refs>: append an anchor entry to decisions.md.
decision() {
  printf '### %s — Resolve ANN401 in orders\n\n- **Category:** decision\n- **Source:** %s\n- **Rationale:** r\n- **Refs:** %s\n\n' \
    "$1" "$2" "$3" >> "$D/decisions.md"
}
record() { mkdir -p "$D/evidence"; printf '%s\n' "$2" > "$D/evidence/lint-$1.txt"; }
fails_naming() { local out; out=$(review)
  assert_nomatch "$1 (fails)" "$out" "plan self-review: OK"; assert_match "$1 (names it)" "$out" "$2"; }

seed; : > "$D/decisions.md"; record ANN401-parse "$CONFLICT
$FAILED3"
decision D1 lint-escape "T10, evidence/lint-ANN401-parse.txt"
assert_eq "a suppression after three failed checked attempts passes" "$(review)" "plan self-review: OK"

seed; : > "$D/decisions.md"; record ANN401-parse "$CONFLICT
LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: pass"
decision D1 plan "T10, evidence/lint-ANN401-parse.txt"
assert_eq "a clean fix on the first attempt passes" "$(review)" "plan self-review: OK"

seed; : > "$D/decisions.md"
decision D1 lint-escape "T10, evidence/lint-ANN401-parse.txt"
fails_naming "a decision naming a missing record" "D1"

seed; : > "$D/decisions.md"; record ANN401 "$CONFLICT
LINT_ATTEMPT 1/3 | design change: typed the payload as Order | check: fail
LINT_ATTEMPT 2/3 | design change: split parse from validate | check: fail
LINT_CONFLICT | invoices.py | ANN401 | Dynamically typed expressions (Any) are disallowed
LINT_ATTEMPT 3/3 | design change: moved the dict behind a Protocol | check: fail"
decision D1 lint-escape "evidence/lint-ANN401.txt"
fails_naming "two conflicts under one rule sharing a record" "evidence/lint-ANN401.txt"

seed; : > "$D/decisions.md"; record ANN401-parse "$CONFLICT
structural: pydantic validators take Any"
decision D1 lint-escape "evidence/lint-ANN401-parse.txt"
fails_naming "a structural reason without a tool constraint" "D1"

seed; : > "$D/decisions.md"; record ANN401-parse "$CONFLICT
structural: pydantic validators take Any | tool constraint: pydantic v2 field_validator(mode=\"before\") passes the raw value as Any"
decision D1 lint-escape "evidence/lint-ANN401-parse.txt"
assert_eq "a structural reason with a tool constraint passes" "$(review)" "plan self-review: OK"

seed; : > "$D/decisions.md"; record ANN401-parse "$CONFLICT
${FAILED3//check: fail/check: not run (no lockfile)}"
decision D1 lint-escape "evidence/lint-ANN401-parse.txt"
fails_naming "a suppression after unchecked attempts" "D1"

seed; : > "$D/decisions.md"
decision D2 lint-escape "T10, orders.py"
fails_naming "a suppression decision naming no record" "D2"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
