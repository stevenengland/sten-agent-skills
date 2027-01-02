#!/usr/bin/env bash
# What holds a slice PR that is ready (#165): a blocker that is open again or new, and
# a question of its loop, on a slice driven alone and where the owner merges slices.
#
# Run: bash plugins/stenswf/tests/integration-blockers.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

# --- a blocker that is open again, or new, holds a slice PR that is ready ----------------------------
raw 6; prd 90; slice 91 90; slice 92 90; ig feature_start 90 >/dev/null; planned 91 92
P91=$(ship 91); converge "$P91"; H91=$(head_of "$P91"); MERGE="MERGE_SLICE $P91 $H91 prd/90-integration"
: > "$GH_FAKE_LOG"; assert_eq "no blocker: to be merged" "$(go 90)" "$MERGE"
assert_eq "…its checks were read once" "$(jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -c "commits/$H91/check-runs")" "1"
# waits <name>: #91 is not merged for #6, by the route nor a replayed line; #92 goes on.
waits() {
  assert_eq "$1: held, independent work goes on" "$(go 90)" "DISPATCH ship-light 92 @prd/90-integration"
  assert_eq "$1: the replayed line merges nothing" "$(ig feature_merge "$P91" "$H91" prd/90-integration; echo "rc $?"):$(forge pr_get state "$P91"):$(istate 91)" \
    "BLOCKED: #91 is blocked by #6, which is not done"$'\n'"rc 1:OPEN:open:"
}
front 91 'sub("blocked_by: "; "blocked_by: 6")'; waits "a blocker added since"
setst '.issues["92"] |= (.state = "closed" | .state_reason = "not_planned")'
assert_eq "nothing else to do: handed back, the report naming it" "$(go 90):$(grep '^#91 ' "$WORK/report")" \
  "HANDBACK blocked $W/issues/90 — 1 PR blocked:#91 $P91 at $H91: blocked — #91 is blocked by #6, which is not done"
setst '.issues["92"] |= (.state = "open" | .state_reason = null)'
forge issue_close 6 completed; assert_eq "it is done: to be merged" "$(go 90)" "$MERGE"
forge issue_reopen 6; waits "the blocker was reopened"
forge issue_close 6 completed; assert_match "done again: merged" "$(ig feature_merge "$P91" "$H91" prd/90-integration)" "merged $P91"

# --- a loop's question that nobody has parked yet, before a PR is handed to the owner ----------------
prd 130; slice 131 130; slice 132 130 131; U=$(opened impl/131-x 131); converge "$U"
holds "a slice driven alone" 131 "$U" impl/131-x 131 131
printf 'done\nLOOP_CONVERGED %s %s\n' "$U" "$(head_of "$U")" > "$WORK/env"; asks 130 prd-from-grill-me
assert_eq "…also when its loop has just converged" "$(STENSWF_UNATTENDED=1 go 131 "$WORK/env" review-loop)" "HANDBACK parked $W/issues/131 — waiting on the owner: $C open on $W/issues/130"
answered; assert_match "…answered, the owner's to merge" "$(go 131 "$WORK/env" review-loop)" "HANDBACK merge $U"
# The owner merges each slice: no feature branch, or ownerReview=slice by now.
asks 131 apply-loop
assert_eq "slices the owner merges: the pair resumes" "$(go 130)" "DISPATCH review-loop+apply-loop $U @impl/131-x"
assert_eq "…unattended, held" "$(STENSWF_UNATTENDED=1 go 130)" "HANDBACK parked $W/issues/130 — waiting on the owner: $C open on $W/issues/131"
answered; assert_eq "…answered, handed over" "$(go 130)" "HANDBACK merge $W/issues/130 — 1 PR ready, 1 slice waits"
prd 140; slice 141 140; slice 142 140; ig feature_start 140 >/dev/null; P=$(ship 141); converge "$P"; asks 141 review-loop
setst '.issues["142"] |= (.state = "closed" | .state_reason = "not_planned")'
assert_eq "ownerReview=slice on a feature branch: the same" "$(STENSWF_OWNER_REVIEW=slice go 140):$(STENSWF_OWNER_REVIEW=slice STENSWF_UNATTENDED=1 go 140)" \
  "DISPATCH review-loop+apply-loop $P @impl/141-x:HANDBACK parked $W/issues/140 — waiting on the owner: $C open on $W/issues/141"; answered

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
