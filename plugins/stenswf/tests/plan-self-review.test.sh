#!/usr/bin/env bash
# Behavior tests for plan's self-review validator
# (`skills/plan/scripts/plan-self-review.sh`): it accepts a plan tree that
# follows the task template and the artifact schema, and names each rule a
# tree breaks — every AC on exactly one task, one `Done when: (ACn)` line per AC a
# task covers (IDs compared, duplicates included), and a final documentation task with no AC.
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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
