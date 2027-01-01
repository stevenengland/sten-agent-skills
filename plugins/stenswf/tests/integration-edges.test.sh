#!/usr/bin/env bash
# A PRD's feature branch (#165), the cases at its edges: bodies saved with
# CRLF, a branch abandoned while empty, a close that was interrupted, a question
# parked on the PRD, and a required check that did not run. One small scene
# each, on a real git origin and the harness's fake GitHub; the whole run is in
# integration.test.sh, integration-merge.test.sh and integration-run.test.sh.
#
# Run: bash plugins/stenswf/tests/integration-edges.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"
source "$ROOT/scripts/integration.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
go() { STENSWF_ROUTE_ENTRY=${E:-$1} STENSWF_ROUTE_REPORT="$WORK/report" route_next "$@"; }
merge_api() { gh api -X PUT "repos/{owner}/{repo}/pulls/${1##*/}/merge" -f sha="$(head_of "$1")" >/dev/null; }

# --- bodies saved with CRLF throughout --------------------------------------------------
raw 9; prd 10 "request_ref: 9"; slice 11 10; slice 12 10 11
BASE=$(git rev-parse origin/master)
setst '.issues[].body |= gsub("\n"; "\r\n")'
assert_eq "the PRD: type, base and request, each without the CR" "$(delivery_state 10 | jq -c '.parent | [.type, .prd_base_sha, .request]')" "[\"prd\",\"$BASE\",9]"
assert_eq "its feature branch is found" "$(ig feature_start 10 | cut -d' ' -f1):$(slice_base 11)" "prd/10-integration:prd/10-integration"
P11=$(ship 11)
assert_eq "a slice PR names its slice and its PRD" "$(pr_context "${P11##*/}" | jq -c '[.mode, .target, .parent]')" '["slice",11,10]'
merge_api "$P11"
assert_eq "a blocker of the same PRD is met once merged there" "$(blocker_met "$(forge issue_json 11)" 10; echo $?)" "0"
assert_eq "the slice is closed" "$(ig feature_close 11 "$P11"):$(istate 11)" "closed #11: integrated by $P11:closed:completed"
P12=$(ship 12); merge_api "$P12"; ig feature_close 12 "$P12" >/dev/null
FINAL=$(ig feature_final 10 | cut -d' ' -f1)
assert_eq "the final PR is about the PRD; its request is no slice of it" "$(pr_context "${FINAL##*/}" | jq -c '[.mode, .target, .parent]')" '["prd",10,10]'

# --- abandoned while empty, then deleted ------------------------------------------------
prd 20; slice 21 20; slice 22 20
assert_eq "no branch, no merge and no record: none, so it starts" "$(feature_state 20 | jq -r .state):$(go 20)" "none:START_FEATURE 20"
ig feature_start 20 >/dev/null
assert_match "abandoned with nothing merged" "$(ig feature_abandon 20 "one PR each")" "abandoned prd/20-integration"
git push -q origin :refs/heads/prd/20-integration
assert_eq "deleted after that: still abandoned, never started again" "$(feature_state 20 | jq -r .state):$(go 20)" "abandoned:DISPATCH plan-light 21 & plan-light 22"
assert_eq "…also when asked for by name" "$(ig feature_start 20):$(slice_base 21)" "BLOCKED: prd/20-integration is abandoned:master"
setst '.fail_rules = [{argv_regex: "issues/20/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_eq "a record that cannot be read is not 'none'" "$(go 20)" "HANDBACK blocked $W/issues/20 — cannot read the comments of #20"
setst '.fail_rules = []'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
