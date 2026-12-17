#!/usr/bin/env bash
# The suites must not write into the repo's real feedback log.
#
# log-issue.sh appends to the .stenswf/_feedback of the git repo that holds
# the working directory, tagged with STENSWF_SKILL/PHASE/ISSUE. A suite that
# trips a contract_violation on purpose (hitl-escape-hatch) therefore left
# "hitl contract violated on #0" lines in the developer's real log. Every suite
# sources tests/lib/sandbox.sh, which reruns it from a throwaway repo.
#
# Run: bash plugins/stenswf/tests/feedback-isolation.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"

# 1. Every suite runs sandboxed.
missing=""
for t in "$HERE"/*.test.sh; do
  grep -qF '. "$HERE/lib/sandbox.sh"' "$t" || missing="$missing $(basename "$t")"
done
assert_eq "every suite sources lib/sandbox.sh" "$missing" ""

# 2. The suite that logs on purpose, run from the repo with the variables
#    exported, leaves the real log as it was.
snap() { find "$REPO/.stenswf/_feedback" -type f -exec sha256sum {} + 2>/dev/null | sort; }
before=$(snap)
( cd "$REPO" && unset STENSWF_SANDBOXED \
    && STENSWF_SKILL=suite STENSWF_ISSUE=0 bash "$HERE/hitl-escape-hatch.test.sh" >/dev/null 2>&1 )
assert_eq "an exported-variable run leaves .stenswf/_feedback untouched" "$(snap)" "$before"

# 3. A run's ambient variables stay out of the suites. A shipper's shell in a
#    coordinated run exports RUN; route.test.sh replays the shared push block,
#    which records its effects against "${RUN:--}", and failed with
#    "git push failed" for a run the sandbox repo lacks.
probe=$(mktemp -d)
printf '%s\n' '. "$1/lib/sandbox.sh"' 'env | grep -E "^(RUN|STENSWF_[A-Z_]+)=" | grep -v "^STENSWF_SANDBOXED=" | sort' \
  > "$probe/probe.test.sh"
seen=$(unset STENSWF_SANDBOXED; RUN=coordinate-20261216T000000Z STENSWF_TRACE=coordinate-20261216T000000Z \
  STENSWF_UNATTENDED=1 STENSWF_PR_SCOPE=1 bash "$probe/probe.test.sh" "$HERE" 2>&1)
rm -rf "$probe"
assert_eq "a sandboxed suite sees no RUN and no STENSWF_* run variable" "$seen" ""

# 4. No local state ships inside the plugin (issue #26: a stray feedback log
#    once sat in skills/plan-light/.stenswf/).
assert_eq "no .stenswf/ directory under plugins/" "$(find "$REPO/plugins" -name .stenswf)" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
