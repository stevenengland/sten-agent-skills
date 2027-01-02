#!/usr/bin/env bash
# No SKILL.md may contain `$<digit>` or `${<digit>` (#30).
#
# Loading a skill substitutes its arguments for `$0`…`$9` and `${N}` in the
# SKILL.md body, inside code blocks too, so `awk '{print $1}'` prints an
# argument word. Files read by path are not substituted.
#
# It inserts `$ARGUMENTS` as typed, too. `coordinate` takes owner context after
# the issue number, so its brief template and driver steps must come out the
# same whatever was typed (#163).
#
# Run: bash plugins/stenswf/tests/skill-arguments.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO=$(CDPATH= cd -- "$HERE/../../.." && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"

cd "$REPO" || exit 1
assert_file "found stenswf skills" plugins/stenswf/skills/review/SKILL.md
grep -rnHE --include=SKILL.md '\$\{?[0-9]' skills plugins/*/skills
assert_eq "only grep's no-match status passes" "$?" 1

# --- coordinate: free text after the issue number (#163) ----------------------
CO=plugins/stenswf/skills/coordinate/SKILL.md
TYPED='28 Also look into `a & b` — "no $HOME", C:\tmp\1 <args>'
loaded() { T=$1 awk '{ while ((i = index($0, "$ARGUMENTS"))) { printf "%s%s", substr($0, 1, i - 1), ENVIRON["T"]; $0 = substr($0, i + 10) } print }' "$CO"; }
LOADED=$(loaded "$TYPED")
outside() { awk '/^## / { skip = ($0 == "## Arguments") } !skip'; }
assert_eq "what was typed changes nothing outside coordinate's Arguments section" \
  "$(cmp <(printf '%s\n' "$LOADED" | outside) <(outside < "$CO") 2>&1 && echo same)" "same"
assert_eq "the Arguments section carries it once, on its own line" "$(printf '%s\n' "$LOADED" | grep -cxF -- "$TYPED")" "1"
BRIEF=$(printf '%s\n' "$LOADED" | awk '/^## / { on = ($0 == "## Brief") } on')
assert_match "the brief still names the worker's arguments" "$BRIEF" 'SKILL.md with ARGUMENTS=<args>'
assert_match "the brief has the owner context line" "$BRIEF" $'\nOwner context: <'
INTAKE=$(awk '/^## / { on = ($0 == "## Intake") } on' plugins/stenswf/references/coordination.md)
assert_match "the contract tells the worker what ARGUMENTS= sets" "$INTAKE" '`$ARGUMENTS`'
assert_match "the contract tells the worker what the owner context is" "$INTAKE" '`Owner context:`'

# --- the other skills that take an issue number (#173) ------------------------
RULE='**Issue:** the first word of `$ARGUMENTS`, without `#`. Write only that number in every path and command, in linked files too; the rest is flags or owner context.'
for s in plan plan-light ship ship-light review apply triage-issue; do
  assert_eq "$s keeps free text out of its paths, and says so before the first one" \
    "$(grep -F '$ARGUMENTS' "plugins/stenswf/skills/$s/SKILL.md" | head -n1)" "$RULE"
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
