#!/usr/bin/env bash
# The driver's merge of a slice PR into the PRD's feature branch (#165): with CI left
# to others, where the owner merges slices, and the merge itself.
#
# Run: bash plugins/stenswf/tests/integration-merge.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

ready_pr; checks "$P11" test:SUCCESS
# PRs into the default branch get `test`.
for i in 1 2 3; do old_pr "$i" test:SUCCESS; done

# --- ciMode=skip: workers do not watch CI, the driver's own merge still reads it ------------
export STENSWF_CI_MODE=skip
checks "$P11" test:FAILURE; held "skip, a red check" "CI red at $H11: test"
assert_eq "started on that slice alone, skip leaves CI to the owner" "$(go 11)" "HANDBACK merge $P11 — CI not checked: ciMode=skip leaves it to the caller"
checks "$P11" test:IN_PROGRESS; assert_eq "skip, a pending check: wait" "$(go 10)" "WAIT checks $P11"
assert_eq "…and feature_merge merges nothing" "$(ig feature_merge "$P11" "$H11" "$FB")" "RETRY: $P11 is not ready any more (wait)"
checks "$P11"; held "skip, no check reported" "no checks reported at $H11, though PRs into master get test"
checks "$P11" test:SUCCESS; assert_eq "skip, checks green: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
unset STENSWF_CI_MODE

# --- whose merge it is now ----------------------------------------------------------------------
export STENSWF_OWNER_REVIEW=slice
assert_eq "ownerReview=slice by now: the PR stays the owner's, the rest goes on" "$(go 10)" "DISPATCH ship-light 12 @$FB"
mv .stenswf/12 .stenswf/12.off; setst '.issues["12"].state = "closed" | .issues["12"].state_reason = "not_planned"'
assert_eq "nothing else to start: handed back with the counts" "$(go 10)" "HANDBACK merge $W/issues/10 — 1 PR ready, 1 slice waits"
mv .stenswf/12.off .stenswf/12; setst '.issues["12"].state = "open" | .issues["12"].state_reason = null'
assert_eq "…and feature_merge refuses" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: ownerReview is slice: merging $P11 is the owner's"
assert_eq "its target stays the feature branch" "$(slice_base 11)" "$FB"
export STENSWF_OWNER_REVIEW=both
assert_match "an invalid setting: no merge" "$(go 10)" "HANDBACK blocked $W/issues/10 — stenswf_config: invalid ownerReview 'both'"
assert_match "…by either" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: stenswf_config: invalid ownerReview 'both'"
unset STENSWF_OWNER_REVIEW
assert_eq "nothing was merged" "$(forge pr_get state "$P11"):$(istate 11)" "OPEN:open:"

# --- the merge -----------------------------------------------------------------------------------
# The answer gets lost after GitHub merged: its state decides, nothing twice.
lost() { ( forge() { if [ "$1" = pr_merge ]; then bash "$ROOT/scripts/forge.sh" "$@" >/dev/null; return 1; fi; bash "$ROOT/scripts/forge.sh" "$@"; }; feature_merge "$@" ); }
assert_eq "the merge's answer is lost: reconciled from the PR" "$(lost "$P11" "$H11" "$FB")" "merged $P11 into $FB"$'\n'"closed #11: integrated by $P11"
assert_eq "its slice alone is closed" "$(istate 11):$(istate 12):$(istate 10)" "closed:completed:open::open:"
git fetch -q origin
assert_eq "a merge commit keeps the slice's history" "$(git merge-base --is-ancestor "$H11" "origin/$FB" && echo in)" "in"
assert_eq "asked again: nothing more" "$(ig feature_merge "$P11" "$H11" "$FB")" "#11 is closed already"
assert_eq "what it blocked is planned next, on its code" "$(go 10)" "DISPATCH ship-light 12 @$FB & plan-light 13"
P12=$(ship 12); checks "$P12" test:SUCCESS; converge "$P12"
setst '.repo.allow_merge_commit = false'
assert_match "merge commits disabled: squashed" "$(ig feature_merge "$P12" "$(head_of "$P12")" "$FB")" "merged $P12"
git fetch -q origin; assert_eq "…one parent, the slice's code" "$(git rev-list --parents -1 "origin/$FB" | wc -w):$(git show "origin/$FB:src/s12")" "2:slice 12"
# A spent loop budget holds its slice for the invocation.
setst '.repo.allow_merge_commit = true'; planned 13; P13=$(ship 13); slice 14 10; E=10
SHAS="$P13 $(head_of "$P13")"; RUN=$(bash "$RR" run_start coordinate); bash "$RR" run_goal "$RUN" parent 10; bash "$RR" run_settled "$RUN" $SHAS capped
assert_eq "a capped loop: held, the rest goes on" "$(go 10)" "DISPATCH plan-light 14"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
