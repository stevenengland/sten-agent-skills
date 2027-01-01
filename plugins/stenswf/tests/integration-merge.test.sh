#!/usr/bin/env bash
# The driver's merge of a slice PR into the PRD's feature branch (#165): what
# the route hands out as MERGE_SLICE, what holds it back, and that
# feature_merge (scripts/integration.sh) checks all of it again.
#
# Run: bash plugins/stenswf/tests/integration-merge.test.sh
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
FB=prd/10-integration

prd 10; slice 11 10; slice 12 10; slice 13 10 11; ig feature_start 10 >/dev/null; planned 11 12
P11=$(ship 11); converge "$P11"; H11=$(head_of "$P11")
verdict() { go 10 >/dev/null; sed -n 's/^#11 [^ ]* at [0-9a-f]*: //p' "$WORK/report"; }
# held <name> <verdict>: #11 is not merged, #12 goes on; the function refuses too.
held() {
  assert_eq "$1: the slice is held, independent work goes on" "$(go 10)" "DISPATCH ship-light 12 @$FB"
  local out; out=$(ig feature_merge "$P11" "$H11" "$FB"); assert_match "$1: feature_merge refuses, saying why" "$out" "BLOCKED: $2"
  assert_eq "$1: nothing was merged" "$(forge pr_get state "$P11"):$(istate 11)" "OPEN:open:"
}

# --- the five CI cases ---------------------------------------------------------------
assert_eq "1. no CI anywhere, none reported: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
assert_eq "started on that slice alone, its merge is the owner's" "$(go 11)" "HANDBACK merge $P11 — no checks reported at $H11"
# Three PRs into the default branch, each with a check `test`; `docs` only on two.
for i in 1 2 3; do
  git checkout -q -b "old/$i" origin/master; echo "$i" > "src/old$i"; git add -A; git commit -qm "old $i"; git push -q origin "old/$i" 2>/dev/null; git checkout -q master
  O=$(echo old | forge pr_create "old/$i" master "old $i" -)
  if [ "$i" = 2 ]; then checks "$O" test:SUCCESS; else checks "$O" test:SUCCESS docs:SUCCESS; fi
  # Merged by the owner, on a default branch that did not move meanwhile.
  owner_merges "$O"; git fetch -q origin
  [ "$i" != 2 ] || held_two=$(_route_ci_expected master)
  OLD="${OLD:-} $O"
done
assert_eq "two PRs are no habit yet" "$held_two" '{"each":[],"any":[]}'
assert_eq "what each of the last three had is" "$(_route_ci_expected master)" '{"each":[],"any":[{"name":"test","app":"github-actions"}]}'
held "2. CI runs for PRs into the default branch only" "no checks reported at $H11, though PRs into master get test"
# 3. Delayed: the check appears while the gap is looked into.
late() { ci_snapshot() { [ -f "$WORK/late" ] && { echo '{"req": [], "all": [{"name": "test", "state": "QUEUED"}]}'; return 0; }; : > "$WORK/late"; echo '{"req": [], "all": []}'; }; _route_gate "$P11" "$H11" "ready — no checks reported at $H11" master; }
assert_eq "3. a check that was only starting: wait for it" "$(late)" "wait"
checks "$P11" test:IN_PROGRESS
assert_eq "…as for any pending one" "$(go 10)" "WAIT checks $P11"
assert_eq "…and feature_merge says to route again" "$(ig feature_merge "$P11" "$H11" "$FB"; echo $?)" "RETRY: $P11 is not ready any more (wait)"$'\n3'
checks "$P11" test:SKIPPED:req
held "4. a required check that did not succeed" "CI unconfirmed at $H11"
checks "$P11" test:FAILURE
held "a red check" "CI red at $H11: test"
checks "$P11"
setst '.fail_rules = [{argv_regex: "rules/branches/master", stderr: "gh: Bad Gateway (HTTP 502)"}]'
held "5. the expected checks cannot be read" "no checks reported at $H11, and cannot read which ones"
setst --arg h "$H11" '.fail_rules = [{argv_regex: ("commits/" + $h + "/check-runs"), stderr: "gh: Bad Gateway (HTTP 502)"}]'
held "…nor the PR's own" "CI unknown at $H11"
setst '.fail_rules = []'
# A review bot reports everywhere; its status is no CI.
bot() { setst --arg h "$(head_of "$1")" '.checks_by_sha[$h] += [{name: "CodeRabbit", state: "SUCCESS", status: true}]'; }
for O in $OLD; do bot "$O"; done; bot "$P11"
assert_eq "a commit status beside Actions runs is no CI to expect" "$(_route_ci_expected master)" '{"each":[],"any":[{"name":"test","app":"github-actions"}]}'
held "a review bot's status alone" "CI incomplete at $H11, though PRs into master get test"
checks "$P11" lint:SUCCESS; held "a check PRs into the default branch do not have" "CI incomplete at $H11, though PRs into master get test"
checks "$P11" test:SUCCESS
assert_eq "its CI ran, the bot did not: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
for O in $OLD; do checks "$O" test:SUCCESS lint:SUCCESS; done
assert_eq "one habitual check of two, as a path filter leaves it: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
for O in $OLD; do checks "$O"; bot "$O"; done; checks "$P11"
held "habits of commit statuses only, which may be CI: each is wanted" "no checks reported at $H11, though PRs into master get CodeRabbit"
for O in $OLD; do checks "$O" test:SUCCESS; done
required() { ( forge() { if [ "$1" = required_checks ]; then echo '[{"name": "security", "app": null}]'; else bash "$ROOT/scripts/forge.sh" "$@"; fi; }; _route_gate "$P11" "$H11" ready master ); }
checks "$P11" test:SUCCESS
assert_match "a check the default branch requires is wanted beside the habitual one" "$(required)" "blocked — CI incomplete at $H11, though PRs into master get security"
checks "$P11" test:SUCCESS security:SUCCESS; assert_eq "…and both there: ready" "$(required)" "ready"
checks "$P11" test:SUCCESS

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

# --- threads, claims, people -------------------------------------------------------------
thread "$P11" "please rename"
assert_eq "an unhandled thread: the pair again" "$(go 10)" "DISPATCH review-loop+apply-loop $P11 @impl/11-x"
assert_match "feature_merge says to route again" "$(ig feature_merge "$P11" "$H11" "$FB")" "RETRY: $P11 is not ready any more (pair)"
resolve_all "$P11"; thread "$P11" "a matter of taste" "no: <!-- stenswf-left-open: house style -->"
note_unverified "${P11##*/}" abc123 "Unverified (environment): rotates on a device — needs a phone" >/dev/null
assert_eq "left open on purpose, and a claim nobody could verify: no reason to hold" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
setst --arg n "${P11##*/}" '.pulls[$n].reviews += [{id: 1, author: "test-owner", state: "CHANGES_REQUESTED", body: "wait", submitted_at: "2026-01-01T00:00:00Z", commit_id: "x"}]'
held "a human hold" "a reviewer asks for changes"
setst --arg n "${P11##*/}" '.pulls[$n].reviews = []'
RR="$ROOT/scripts/run-record.sh"; R=$(bash "$RR" run_start ship-light); C=$(bash "$RR" checkpoint_open "$R" "Which colour?" 11)
# Open, and not parked yet: pending is what counts.
assert_eq "attended, an open question on a ready slice: its worker resumes" "$(go 10)" "DISPATCH ship-light 11 @impl/11-x"
assert_eq "unattended, it holds" "$(STENSWF_UNATTENDED=1 go 10)" "DISPATCH ship-light 12 @$FB"
assert_eq "feature_merge merges nothing" "$(ig feature_merge "$P11" "$H11" "$FB")" "RETRY: $P11 is not ready any more (asked — $C)"
mv .stenswf/12 .stenswf/12.off; setst '.issues["12"].state = "closed" | .issues["12"].state_reason = "not_planned"'
assert_eq "the hand-back names it" "$(STENSWF_UNATTENDED=1 go 10)" "HANDBACK parked $W/issues/10 — waiting on the owner: $C open on $W/issues/11"
mv .stenswf/12.off .stenswf/12; setst '.issues["12"].state = "open" | .issues["12"].state_reason = null'
mv ".stenswf/_runs/$R/state.md" "$WORK/state.md"; held "a worker's run record that cannot be read" "cannot read the workers' runs"; mv "$WORK/state.md" ".stenswf/_runs/$R/state.md"
D=$(bash "$RR" run_start coordinate); echo "Parked" > "$WORK/c"; bash "$RR" run_effect "$D" issue_comment "park-$C" 11 "$WORK/c" >/dev/null 2>&1
assert_eq "unattended, an open question to the owner: held, independent work goes on" "$(STENSWF_UNATTENDED=1 go 10)" "DISPATCH ship-light 12 @$FB"
assert_eq "feature_merge refuses too" "$(ig feature_merge "$P11" "$H11" "$FB")" "BLOCKED: #11 waits for the owner's answer"
bash "$RR" checkpoint_answer "$C" blue "Human (via coordinator): blue" >/dev/null
bash "$RR" run_phase "$D" done >/dev/null
R=$(bash "$RR" run_start review-loop); bash "$RR" run_phase "$R" step-3 11; C=$(bash "$RR" checkpoint_open "$R" "Drop the clause?")
assert_eq "a question of the loop, with no anchor: the pair resumes on the PR" "$(go 10)" "DISPATCH review-loop+apply-loop $P11 @impl/11-x"
bash "$RR" checkpoint_answer "$C" no >/dev/null
R=$(bash "$RR" run_start prd-from-grill-me); C=$(bash "$RR" checkpoint_open "$R" "Who may see it?" 10)
assert_eq "a question on the PRD holds each slice" "$(STENSWF_UNATTENDED=1 go 10):$(ig feature_merge "$P11" "$H11" "$FB")" \
  "DISPATCH ship-light 12 @$FB:RETRY: $P11 is not ready any more (asked — $C)"
bash "$RR" checkpoint_answer "$C" all >/dev/null
bash "$RR" run_goal "$D" parent 10; C=$(bash "$RR" checkpoint_open "$D" "Re-route #11 to plan and ship" 11)
assert_eq "the driver's own question is its to answer" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
bash "$RR" checkpoint_answer "$C" yes >/dev/null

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
