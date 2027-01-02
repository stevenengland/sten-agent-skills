#!/usr/bin/env bash
# A MERGE_SLICE that must not merge any more (#165): a settled verdict, what the host
# refuses, and what feature_merge refuses by itself.
#
# Run: bash plugins/stenswf/tests/integration-refusals.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

ready_pr

# --- a settled verdict, and a MERGE_SLICE replayed after it -------------------------------------
D=$(bash "$RR" run_start coordinate); bash "$RR" run_goal "$D" parent 10
bash "$RR" run_settled "$D" "$P11" "$H11" capped; held "a capped loop" "$P11 is capped at $H11"
bash "$RR" run_settled "$D" "$P11" "$H11" blocked — CI_BLOCKER: spent; held "a blocked one" "CI_BLOCKER: spent"
setst '.issues["10"].body |= sub("class:"; "request_ref: 9\nclass:")'; raw 9; bash "$RR" run_phase "$D" done
D=$(bash "$RR" run_start coordinate); bash "$RR" run_goal "$D" parent 9; bash "$RR" run_settled "$D" "$P11" "$H11" capped
assert_match "a driver started on the request, before it was the PRD" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: $P11 is capped"
bash "$RR" run_settled "$D" -
unread() { ( _route_settled() { return 1; }; "$@" ); }
assert_eq "verdicts that cannot be read: no merge" "$(unread go 10)" "HANDBACK blocked $W/issues/10 — cannot read the driver's run"
assert_eq "…by either" "$(unread feature_merge "$P11" "$H11" "$FB")" "BLOCKED: cannot read the driver's run"
assert_match "the shared rule without them: never ready" "$(_route_eligible 11 10 "$P11" "$H11" master "")" "blocked — "
assert_eq "cleared: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
bash "$RR" run_phase "$D" done

# --- the host, and what the function refuses by itself ------------------------------------------
pr_set() { setst --arg n "${P11##*/}" ".pulls[\$n] |= ($1)"; }
pr_set '.mergeable = "CONFLICTING"'; held "a conflict" "the PR conflicts with $FB"; pr_set 'del(.mergeable)'
pr_set '.mergeable_state = "blocked"'
assert_eq "a repository rule not met: refused, no override" "$(ig feature_merge "$P11" "$H11" "$FB")" \
  "BLOCKED: PR ${P11##*/} not merged: a rule of $FB is not met (a review or a check it requires)"
pr_set 'del(.mergeable_state)'
M0=$(git -C "$WORK/origin.git" rev-parse master)
assert_eq "the default branch is no feature branch" "$(ig feature_merge "$P11" "$H11" master)" "BLOCKED: master is no feature branch"
pr_set '.base_ref = "master"'
assert_match "a PR into the default branch is not the driver's" "$(ig feature_merge "$P11" "$H11" "$FB")" "it targets master, not $FB"
assert_match "nor does the forge merge it" "$(bash "$ROOT/scripts/forge.sh" pr_merge "$P11" "$H11" 2>&1)" "its base is master, the default branch"
pr_set '.base_ref = "prd/10-integration"'
setst '.repo.default_branch = "prd/10-integration"'
assert_match "a default branch that is named like a feature branch stays refused" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: "
setst '.repo.default_branch = "master"'
pr_set '.body = "Closes #11\nCloses #12"'; assert_match "a PR of two slices" "$(ig feature_merge "$P11" "$H11" "$FB")" "does not close exactly one issue"
pr_set '.body = "Closes #10"'; assert_match "a PR that closes the PRD" "$(ig feature_merge "$P11" "$H11" "$FB")" "#10 is no slice of this PRD"
pr_set '.body = "Closes #11"'
assert_match "a head nobody reviewed" "$(ig feature_merge "$P11" 5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$FB")" "RETRY: $P11 has a newer head"
assert_eq "none of it reached the default branch" "$(git -C "$WORK/origin.git" rev-parse master)" "$M0"
setst '.repo.allow_merge_commit = false | .repo.allow_squash_merge = false'
assert_match "only rebase merges allowed: handed back" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: PR ${P11##*/} not merged: this repository allows only rebase"
setst 'del(.repo.allow_merge_commit, .repo.allow_squash_merge)'

# The base changes after feature_merge looked, before the forge's own last read.
setst '.repo.default_branch = "master"'; git push -q origin origin/master:refs/heads/other 2>/dev/null; HEADS=$(git -C "$WORK/origin.git" for-each-ref)
moved() { ( forge() { [ "$1" != pr_merge ] || pr_set '.base_ref = "other"'; bash "$ROOT/scripts/forge.sh" "$@"; }; feature_merge "$@" ); }
assert_eq "a base changed to another branch meanwhile: nothing merges" "$(moved "$P11" "$H11" "$FB")" "BLOCKED: PR ${P11##*/} not merged: its base is other, not $FB"
assert_eq "no branch moved, nothing closed" "$(git -C "$WORK/origin.git" for-each-ref | diff - <(echo "$HEADS") && forge pr_get state "$P11"):$(istate 11)" "OPEN:open:"
pr_set '.base_ref = "prd/10-integration"'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
