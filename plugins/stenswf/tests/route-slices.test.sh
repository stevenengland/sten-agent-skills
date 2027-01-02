#!/usr/bin/env bash
# The driver's route (scripts/route.sh) in slice scope: one PR per slice, each with its
# own loop pair, and one observation per call.
#
# Run: bash plugins/stenswf/tests/route-slices.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

unset STENSWF_PR_SCOPE   # slice, the default
DRUN=$(bash "$RR" run_start coordinate)
issue 210 "slice — AFK" true 200   # another PRD's

# --- slice scope: one PR per slice, each with its own loop pair (#126) ----------
# PRD 600: 601 and 602 are independent; 603 waits for 601. The driver is
# started on the PRD (STENSWF_ROUTE_ENTRY), so every slice is driven; each
# slice ships on its own PR, which closes only that slice.
prd 600
issue 601 "slice — AFK" true 600; issue 602 "slice — AFK" true 600; issue 603 "slice — AFK" true 600 "blocked_by: 601"
set_issue 600 '.sub_issues = [601, 602, 603]'
drive() { STENSWF_ROUTE_ENTRY=600 route_next "$@"; }
# The report comes from the same call as the hand-back: route_next writes it
# to STENSWF_ROUTE_REPORT, from the observation it routed.
REPORT="$WORK/report.txt"
report() { STENSWF_ROUTE_ENTRY=600 STENSWF_ROUTE_REPORT="$REPORT" route_next 600 >/dev/null; cat "$REPORT"; }
PA=https://github.com/o/r/pull/611; PB=https://github.com/o/r/pull/612

assert_eq "slice scope, nothing set: a multi-slice PRD is routed, not refused: the ready slices' planners" \
  "$(drive 600)" "DISPATCH plan-light 601 & plan-light 602"
plan_lite 601; plan_lite 602
assert_eq "slice scope: one shipper at a time, the lowest ready slice first" "$(drive 600)" "DISPATCH ship-light 601 @master"
slicepr 611 601 "$HA"
assert_eq "depth first: the first slice's PR gets its loop pair before the next slice ships" \
  "$(drive 600)" "DISPATCH review-loop+apply-loop $PA @impl/601-x"
assert_eq "the shipper's NEXT_STEP: the pair on its own PR" \
  "$(drive 601 "$(env_file "PR_OPENED $PA" "NEXT_STEP: /stenswf:review-loop $PA")" ship-light)" "DISPATCH review-loop+apply-loop $PA @impl/601-x"
assert_eq "re-entry on a slice of the driven PRD routes the PRD" "$(drive 602)" "DISPATCH review-loop+apply-loop $PA @impl/601-x"
converged 611 "$HA" test:IN_PROGRESS
assert_eq "converged, its checks running: wait for them before shipping on" "$(drive 600)" "WAIT checks $PA"
converged 611 "$HA" test:SUCCESS
assert_eq "the first PR ready: the next independent slice ships" "$(drive 600)" "DISPATCH ship-light 602 @master"
assert_eq "LOOP_CONVERGED of a driven slice: the PRD's route, not a hand-back" \
  "$(drive 601 "$(env_file "LOOP_CONVERGED $PA $HA")" review-loop)" "DISPATCH ship-light 602 @master"
threads 611 "$T_NEW"
assert_eq "re-entry after the owner opened a thread on a converged PR: its pair, before the next slice ships" \
  "$(drive 600)" "DISPATCH review-loop+apply-loop $PA @impl/601-x"
threads 611 "$T_LEFT"
assert_eq "once it is left open on purpose, the route goes on" "$(drive 600)" "DISPATCH ship-light 602 @master"
slicepr 612 602 "$HB"; converged 612 "$HB" test:SUCCESS
assert_eq "nothing else can start: one merge hand-back for the PRD, with counts" "$(drive 600)" \
  "HANDBACK merge $U/600 — 2 PRs ready, 1 slice waits"
assert_eq "under bash -e, the PRD's hand-back prints the same line" "$(STENSWF_ROUTE_ENTRY=600 under_e 600 "")" \
  "HANDBACK merge $U/600 — 2 PRs ready, 1 slice waits"
touch "$WORK/comments-fail"
assert_eq "slice scope, the PRs' comments unreadable: each PR blocked, none back to the pair" "$(drive 600)" \
  "HANDBACK blocked $U/600 — 2 PRs blocked, 1 slice waits"
assert_eq "the report names the failed read" "$(report | sed -n 1p)" \
  "#601 $PA at $HA: blocked — cannot read the PR's comments to tell whether the pair converged"
rm -f "$WORK/comments-fail"
assert_eq "the report: a block per slice PR, then what waits" "$(report)" \
"#601 $PA at $HA: ready
#602 $PB at $HB: ready
#603 blocked by #601 → merge $PA, then re-run /stenswf:coordinate 600"
assert_eq "an entry on the request that became the PRD drives it the same" \
  "$(raw 690 "Triaged → PRD #600"; STENSWF_ROUTE_ENTRY=690 route_next 690)" "HANDBACK merge $U/600 — 2 PRs ready, 1 slice waits"
# Mixed results: the worst kind wins; each PR keeps its own verdict.
converged 612 "$HB" test:FAILURE
assert_eq "worst kind wins: one PR ready, one red: blocked" "$(drive 600)" \
  "HANDBACK blocked $U/600 — 1 PR ready, 1 PR blocked, 1 slice waits"
assert_eq "the report gives each PR its own verdict" "$(report | sed -n 2p)" \
  "#602 $PB at $HB: blocked — CI red at $HB: test"
jq '.pulls["612"].mergeable = "CONFLICTING"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; converged 612 "$HB" test:SUCCESS
assert_eq "a conflicting slice PR: blocked too" "$(report | sed -n 2p)" \
  "#602 $PB at $HB: blocked — the PR conflicts with master: merge origin/master into impl/602-x, push, then re-run the driver"
jq '.pulls["612"].mergeable = "MERGEABLE"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
# The survey stops at a later slice: the report still gives what it saw.
slicepr 613 603 "$HA"; slicepr 614 603 "$HA"
assert_eq "several PRs for a later slice: blocked, naming it" "$(drive 600)" "HANDBACK blocked $U/603 — #603 has several open PRs"
assert_eq "the report keeps the verdicts observed before it, and names the slice not inspected" "$(report)" \
"#601 $PA at $HA: ready
#602 $PB at $HB: ready
#603 not inspected: the route stopped first"
dropr 614; jq '.pulls["613"] += {closingIssuesReferences: [], body: "Part of #603"}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "a PR on a slice's own branch that does not close it: blocked, never shipped again" "$(drive 600)" \
  "HANDBACK blocked $U/603 — https://github.com/o/r/pull/613 is on #603's branch but does not close it: add \"Closes #603\" to its body"
slicepr 614 603 "$HA"
dropr 613; dropr 614
# A shipper whose branch cannot be told is never dispatched.
assert_eq "a ready shipper whose branch cannot be read: blocked, naming the branch lookup" \
  "$(_route_at() { return 1; }; plan_lite 699; issue 699 "slice — AFK" true 600; STENSWF_ROUTE_ENTRY=699 route_next 699)" \
  "HANDBACK blocked $U/699 — cannot tell which branch ship-light 699 starts on"
rm -rf .stenswf/699
# Settled verdicts: a capped loop or a spent CI budget is known from the
# envelope alone. In a driven PRD the route asks the driver to record it in
# its run (SETTLE), then routes the PRD again; the record holds for that
# head, in this invocation only.
assert_eq "LOOP_CAPPED of a driven slice: settle it, capped" "$(drive 602 "$(env_file "LOOP_CAPPED $PB $HB")" review-loop)" "SETTLE $PB $HB capped"
# A spent CI budget is bound to the head the worker reports (#126 review,
# finding 5): a push that lands after it never takes the verdict.
assert_eq "CI_BLOCKER of a driven slice: settled at the head the worker reports" "$(drive 602 "$(env_file "CI_BLOCKER $PB $HB")" ship-light)" \
  "SETTLE $PB $HB blocked — CI_BLOCKER: the CI budget is spent"
jq '.pulls["612"].headRefOid = "5b03cccccccccccccccccccccccccccccccccccc"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "a push landed since: still settled at the reported head, so the new head gets the pair" \
  "$(drive 602 "$(env_file "CI_BLOCKER $PB $HB")" ship-light)" "SETTLE $PB $HB blocked — CI_BLOCKER: the CI budget is spent"
jq --arg h "$HB" '.pulls["612"].headRefOid = $h' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "an older CI_BLOCKER naming no head: nothing settled, that PR handed back blocked for this invocation" \
  "$(drive 602 "$(env_file "CI_BLOCKER $PB")" ship-light)" "HANDBACK blocked $PB — CI_BLOCKER names no head: the CI budget is spent; re-run the driver to start its pair afresh"
# A final-only verification is evidence, not an invocation's record: the
# writer keeps it outside the run, and the route regenerates a missing one.
assert_eq "final-only: the convergence routes the PRD, which regenerates the verification no one kept" \
  "$(STENSWF_CI_MODE=final-only drive 602 "$(env_file "ci-green $HB" "LOOP_CONVERGED $PB $HB")" review-loop)" "VERIFY $PA $HA"
assert_eq "a slice driven alone: LOOP_CAPPED still hands back at once" \
  "$(STENSWF_ROUTE_ENTRY=602 route_next 602 "$(env_file "LOOP_CAPPED $PB $HB")" review-loop)" "HANDBACK capped $PB"
SRUN=$(driver_entry 600)
settle() { bash "$RR" run_settled "$SRUN" "$@" >/dev/null; }
settle "$PB" "$HB" capped
assert_eq "a settled capped PR, the rest ready: capped" "$(drive 600)" \
  "HANDBACK capped $U/600 — 1 PR ready, 1 PR capped, 1 slice waits"
assert_eq "the report says capped" "$(report | sed -n 2p)" "#602 $PB at $HB: capped"
assert_eq "final-only, no verification kept on re-entry: regenerated before any hand-back" "$(STENSWF_CI_MODE=final-only drive 600)" \
  "VERIFY $PA $HA"
evidence 611 "$HA" "ci-green $HA"
assert_eq "final-only: re-entry reads the kept verification" "$(STENSWF_CI_MODE=final-only drive 600)" \
  "HANDBACK capped $U/600 — 1 PR ready, 1 PR capped, 1 slice waits"
converged 611 "$HA" test:FAILURE
assert_eq "capped and blocked: blocked wins" "$(drive 600)" \
  "HANDBACK blocked $U/600 — 1 PR blocked, 1 PR capped, 1 slice waits"
converged 611 "$HA" test:SUCCESS
settle "$PB" 5b0fffffffffffffffffffffffffffffffffffff capped
assert_eq "a settled record for an older head is ignored" "$(report | sed -n 2p)" "#602 $PB at $HB: ready"
settle "$PB" "$HB" blocked — "CI_BLOCKER: the CI budget is spent"
assert_eq "a settled blocked PR keeps its reason" "$(report | sed -n 2p)" "#602 $PB at $HB: blocked — CI_BLOCKER: the CI budget is spent"
jq '.pulls["612"].headRefOid = "5b03cccccccccccccccccccccccccccccccccccc"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "the owner pushed a new head: the settled record no longer holds, the pair runs" "$(drive 600)" \
  "DISPATCH review-loop+apply-loop $PB @impl/602-x"
jq --arg h "$HB" '.pulls["612"].headRefOid = $h' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "the driver's next invocation clears its settled records" "$(driver_entry 600 >/dev/null; bash "$RR" run_settled "$SRUN")" ""
assert_eq "cleared: the verdict is derived again" "$(report | sed -n 2p)" "#602 $PB at $HB: ready"
assert_eq "a kept verification outlives the invocation: only the PR without one is verified" \
  "$(STENSWF_CI_MODE=final-only drive 600)" "VERIFY $PB $HB"
evidence 612 "$HB" "ci-unconfirmed $HB lint: missing"
assert_eq "a kept verification that did not pass decides within the invocation" "$(STENSWF_CI_MODE=final-only drive 600)" \
  "HANDBACK blocked $U/600 — 1 PR ready, 1 PR blocked, 1 slice waits"
assert_eq "the next invocation retries it: verified again, on the same head" \
  "$(driver_entry 600 >/dev/null; STENSWF_CI_MODE=final-only drive 600)" "VERIFY $PB $HB"
assert_eq "while the verification that passed is kept" "$(cat .stenswf/_checks/611)" "611 $HA final-only ci-green $HA"
rm -rf .stenswf/_checks
# A blocker on the route, in a driven PRD: the PRD's route decides.
assert_eq "BLOCKED by a slice in a driven PRD: the PRD's route" \
  "$(drive 603 "$(env_file "BLOCKED: blocked by #601")" plan-light)" "HANDBACK merge $U/600 — 2 PRs ready, 1 slice waits"
# The owner merges PR-A: its slice closes as completed, and 603 can start.
dropr 611; set_issue 601 '.state = "closed" | .state_reason = "completed"'
assert_eq "after the merge, the re-run plans the slice that waited" "$(drive 600)" "DISPATCH plan-light 603"
P603=$(park 603 plan-light)
assert_eq "unattended: a parked slice beside a ready PR: parked wins" "$(STENSWF_UNATTENDED=1 drive 600)" \
  "HANDBACK parked $U/600 — waiting on the owner: $P603 posted on $U/603"
assert_eq "attended: the parked worker resumes" "$(drive 600)" "DISPATCH plan-light 603"
bash "$RR" checkpoint_answer "$P603" "yes" "Human (via coordinator): owner answered" >/dev/null
assert_eq "no report outside slice scope" "$(STENSWF_PR_SCOPE=prd report)" ""
assert_eq "no report for a slice driven alone" \
  "$(STENSWF_ROUTE_ENTRY=602 STENSWF_ROUTE_REPORT="$REPORT" route_next 602 >/dev/null; cat "$REPORT")" ""
# Slice entry drives that slice only.
assert_eq "slice entry, its own PR ready: that PR's merge hand-back, nothing else" \
  "$(STENSWF_ROUTE_ENTRY=602 route_next 602)" "HANDBACK merge $PB"
assert_eq "slice entry, a planned slice: its own step only" "$(STENSWF_ROUTE_ENTRY=603 route_next 603)" "DISPATCH plan-light 603"
set_issue 601 '.state = "open" | .state_reason = null'
assert_eq "slice entry, its blocker not merged: blocked, naming it" "$(STENSWF_ROUTE_ENTRY=603 route_next 603)" \
  "HANDBACK blocked $U/603 — blocked by #601: retry /stenswf:coordinate 603 once #601 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
set_issue 602 '.state = "closed" | .state_reason = "completed"'; dropr 612
assert_eq "slice entry on a merged slice: done" "$(STENSWF_ROUTE_ENTRY=602 route_next 602)" "HANDBACK done $U/602 — slice #602 has shipped"
# A PRD that still has an open PRD-scope PR: finish it in that scope.
jq '.pulls["680"] = {number: 680, url: "https://github.com/o/r/pull/680", state: "OPEN", headRefName: "impl/600-dark-mode",
  baseRefName: "master", headRefOid: "5c00000000000000000000000000000000000000", closingIssuesReferences: [{number: 601}], comments: [], checks: []}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "slice scope, an open PRD-scope PR: stopped, naming it" "$(drive 600)" \
  "HANDBACK stopped $U/600 — #600 has an open PRD-scope PR (https://github.com/o/r/pull/680): finish it with prScope=prd, or close it"
dropr 680
# Slices that cannot start, in slice scope.
prd 640; issue 641 "slice — AFK" true 640 "blocked_by: 210"; set_issue 640 '.sub_issues = [641]'
assert_eq "slice scope, a blocker no slice ships: blocked, naming it" "$(STENSWF_ROUTE_ENTRY=640 route_next 640)" \
  "HANDBACK blocked $U/640 — slice #641 is blocked by #210, which no ready slice of #640 ships"
issue 642 "slice — AFK" true 640; plan_lite 642; set_issue 640 '.sub_issues = [641, 642]'
slicepr 643 642 "$HA"; converged 643 "$HA" test:SUCCESS
assert_eq "slice scope, a PR ready and a slice no slice ships: blocked" "$(STENSWF_ROUTE_ENTRY=640 route_next 640)" \
  "HANDBACK blocked $U/640 — 1 PR ready, 1 slice blocked"
dropr 643

# --- one observation per call (#126 review, finding 6) ---------------------------
# The route reads the parent's delivery once (delivery_state) and decides from
# that read alone: one read of the open PRs, one of the sub-issues. A read
# that fails hands back blocked, never routes a partial view; the hand-back's
# report comes from the same observation.
mkdir -p "$WORK/count"; : > "$WORK/gh-calls"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s"\nexec %s "$@"\n' "$WORK/gh-calls" "$WORK/bin/gh" > "$WORK/count/gh"
chmod +x "$WORK/count/gh"
calls() { grep -c -- "$1" "$WORK/gh-calls"; }
PATH="$WORK/count:$PATH" drive 600 >/dev/null
assert_eq "one route call reads the open PRs once" "$(calls '/pulls?state=open')" "1"
assert_eq "and the parent's sub-issues once" "$(calls '/sub_issues')" "1"
: > "$WORK/sub-issues-fail-once"
assert_eq "the slices cannot be read: blocked, naming it" "$(STENSWF_ROUTE_REPORT="$REPORT" drive 600)" \
  "HANDBACK blocked $U/600 — cannot read the slices of #600"
assert_eq "and no report is written from a partial view" "$(cat "$REPORT")" ""
prd 670 bug-brief; issue 671 "slice — AFK" true 670; set_issue 670 '.sub_issues = [671]'
set_issue 671 '.state = "closed" | .state_reason = "completed"'
mkdir -p .stenswf/670 && echo '{"issue": 670, "kind": "bug-brief", "slices": [672]}' > .stenswf/670/manifest.json
assert_eq "a bug brief whose open slice cannot be read: blocked, never closed" "$(STENSWF_ROUTE_ENTRY=670 route_next 670)" \
  "HANDBACK blocked $U/670 — cannot read slice #672"
rm -rf .stenswf/670
# The PRD-scope PR guard holds from every entry, a slice entry included.
jq '.pulls["681"] = {number: 681, url: "https://github.com/o/r/pull/681", state: "OPEN", headRefName: "impl/640-dark-mode",
  baseRefName: "master", headRefOid: "5c01000000000000000000000000000000000000", closingIssuesReferences: [{number: 642}], comments: [], checks: []}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "slice entry on a PRD with an open PRD-scope PR: stopped, naming it, nothing driven" \
  "$(STENSWF_ROUTE_ENTRY=642 route_next 642)" \
  "HANDBACK stopped $U/640 — #640 has an open PRD-scope PR (https://github.com/o/r/pull/681): finish it with prScope=prd, or close it"
dropr 681

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
