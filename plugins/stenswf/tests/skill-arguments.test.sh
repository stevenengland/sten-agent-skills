#!/usr/bin/env bash
# No SKILL.md may contain `$<digit>` or `${<digit>` (#30).
#
# Loading a skill substitutes its arguments for `$0`…`$9` and `${N}` in the
# SKILL.md body, inside code blocks too, so `awk '{print $1}'` prints an
# argument word. Files read by path are not substituted.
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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
