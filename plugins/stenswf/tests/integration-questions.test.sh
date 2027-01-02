#!/usr/bin/env bash
# A question of a loop that nobody has parked yet holds the final PR, the cleanup PR
# and the PRD-scope PR back from the owner (#165).
#
# Run: bash plugins/stenswf/tests/integration-questions.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

# --- a loop's question that nobody has parked yet, before a PR is handed to the owner ----------------
prd 100; slice 101 100; slice 102 100; ig feature_start 100 >/dev/null
P=$(ship 101); merge_api "$P"; ig feature_close 101 "$P" >/dev/null; git fetch -q origin
setst '.issues["102"] |= (.state = "closed" | .state_reason = "not_planned")'
F100=$(ig feature_final 100 | cut -d' ' -f1); converge "$F100"
holds "the final PR" 100 "$F100" prd/100-integration 100 100
prd 110; slice 111 110; U=$(opened prd/110-cleanup 110); converge "$U"; setst '.issues["111"] |= (.state = "closed" | .state_reason = "not_planned")'
holds "the cleanup PR" 110 "$U" prd/110-cleanup 110 110
prd 120; slice 121 120; U=$(opened impl/120-x 120); setst --arg n "${U##*/}" '.pulls[$n].body += "\nCloses #121"'; converge "$U"
export STENSWF_PR_SCOPE=prd; holds "the PRD-scope PR" 120 "$U" impl/120-x 121 120; unset STENSWF_PR_SCOPE

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
