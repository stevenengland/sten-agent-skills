#!/usr/bin/env bash
# No SKILL.md body may contain `$<digit>` or `${<digit>` (#30).
#
# The skill loader replaces `$0`…`$9` and `${N}` in a SKILL.md body with the
# invocation's arguments, inside code blocks too. `awk '{print $1}'` became
# `awk '{print want}'`, and a concept hash went silently empty. Files read by
# path (references, sub-files) are not expanded, so only SKILL.md is checked.
#
# Run: bash plugins/stenswf/tests/skill-arguments.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"

SKILLS=$(find "$REPO/skills" "$REPO/plugins" -name SKILL.md -path '*/skills/*' 2>/dev/null | sort)
assert_eq "the guard finds the stenswf skills" \
  "$(printf '%s\n' "$SKILLS" | grep -c '/plugins/stenswf/skills/')" \
  "$(find "$ROOT/skills" -name SKILL.md | wc -l | tr -d ' ')"

hits=$(printf '%s\n' "$SKILLS" | xargs grep -nE '\$[0-9]|\$\{[0-9]' 2>/dev/null | sed "s|^$REPO/||")
assert_eq "no SKILL.md holds a \$-digit token the loader would expand" "$hits" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
