#!/usr/bin/env bash
# The driver's route (scripts/route.sh) in slice scope: what a run's goal is and which
# run a restart finds, the branch each writer starts on, and recovery.
#
# Run: bash plugins/stenswf/tests/route-runs.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

unset STENSWF_PR_SCOPE   # slice, the default
DRUN=$(bash "$RR" run_start coordinate)

# --- orchestration identity (#126 review, finding 4) ---------------------------
# A driver run records its goal: a parent (the PRD or bug brief) or, for a
# slice entry in slice scope, that slice. route_run finds only a run with the
# same goal, so a slice-only invocation never resumes or closes the PRD's
# run. A park holds while its worker's checkpoint is pending, whatever became
# of the driver run that posted it.
prd 700; issue 701 "slice — AFK" true 700; issue 702 "slice — AFK" true 700; set_issue 700 '.sub_issues = [701, 702]'
assert_eq "route_goal: a PRD is a parent goal" "$(route_goal 700)" "parent 700"
assert_eq "route_goal: in slice scope a slice is its own goal" "$(route_goal 702)" "slice 702"
assert_eq "route_goal: in PRD scope a slice's goal is its PRD" "$(STENSWF_PR_SCOPE=prd route_goal 702)" "parent 700"
assert_eq "route_goal: a request triaged into a PRD names both" "$(raw 790 "Triaged → PRD #700"; route_goal 790)" "parent 790 700"
PRUN=$(driver_entry 700)
assert_eq "the PRD's run records its goal" "$(bash "$RR" run_goal "$PRUN")" "parent 700"
SAVED_DRUN=$DRUN; DRUN=$PRUN; P701=$(park 701 plan-light); DRUN=$SAVED_DRUN
sleep 1; SRUN702=$(driver_entry 702)
assert_match "a slice-only invocation on a sibling starts a run of its own" "$SRUN702" "coordinate-"
assert_nomatch "it never resumes the PRD's run" "$SRUN702" "$PRUN"
assert_eq "its run records the slice goal" "$(bash "$RR" run_goal "$SRUN702")" "slice 702"
assert_eq "the request triaged into the PRD finds the PRD's run" "$(route_run 790)" "$PRUN"
bash "$RR" run_close "$SRUN702" >/dev/null
assert_eq "the slice run's close leaves the PRD's run open" "$(bash "$RR" run_phase "$PRUN")" "intake"
assert_eq "the PRD's park still holds: A waits, B goes on" "$(STENSWF_UNATTENDED=1 STENSWF_ROUTE_ENTRY=700 route_next 700)" \
  "DISPATCH plan-light 702"
bash "$RR" run_phase "$PRUN" done >/dev/null
assert_eq "a park holds while its checkpoint is pending, even once the run that posted it is closed" \
  "$(STENSWF_UNATTENDED=1 STENSWF_ROUTE_ENTRY=700 route_next 700)" "DISPATCH plan-light 702"
bash "$RR" checkpoint_answer "$P701" "yes" "Human (via coordinator): owner answered" >/dev/null
assert_eq "answered: A goes on" "$(STENSWF_UNATTENDED=1 STENSWF_ROUTE_ENTRY=700 route_next 700)" "DISPATCH plan-light 701 & plan-light 702"

# --- each git writer names the branch it starts on (#126 review, finding 1) ------
# The driver checks that branch out before it dispatches the writer
# (scripts/writer-checkout.sh): a new slice from the default branch, a slice
# with a branch of its own on it, the loop pair on its PR's head branch.
prd 720; issue 721 "slice — AFK" true 720; issue 722 "slice — AFK" false 720; set_issue 720 '.sub_issues = [721, 722]'
plan_lite 721; plan_heavy 722
w() { STENSWF_ROUTE_ENTRY=720 route_next "$@"; }
assert_eq "a new slice's shipper starts on the default branch" "$(w 720)" "DISPATCH ship-light 721 @master"
slicepr 731 721 "$HA"
assert_eq "its PR's loop pair starts on the PR's head branch" "$(w 720)" "DISPATCH review-loop+apply-loop https://github.com/o/r/pull/731 @impl/721-x"
converged 731 "$HA" test:SUCCESS
jq '.branch = "impl/722-recorded"' .stenswf/722/manifest.json > "$WORK/m.t" && mv "$WORK/m.t" .stenswf/722/manifest.json
assert_eq "a heavy slice whose manifest records its branch: its shipper starts there" "$(w 720)" "DISPATCH ship 722 @impl/722-recorded"
plan_heavy 722; git branch impl/722-left-over 2>/dev/null || git commit -q --allow-empty -m init && git branch -f impl/722-left-over
assert_eq "a slice with a branch of its own from an earlier run: its shipper resumes there" "$(w 720)" "DISPATCH ship 722 @impl/722-left-over"
git branch -D -q impl/722-left-over
assert_eq "a planner writes no git state: no branch" "$(rm .stenswf/722/manifest.json; w 720)" "DISPATCH plan 722"
assert_eq "a NEXT_STEP to a shipper names its branch too" \
  "$(STENSWF_ROUTE_ENTRY=108 route_next 108 "$(env_file "NEXT_STEP: /stenswf:ship-light 108")" plan-light)" "DISPATCH ship-light 108 @master"
dropr 731

# --- a report nobody routed (#173) ---------------------------------------------
prd 760; issue 761 "slice — AFK" true 760; issue 762 "slice — AFK" true 760 "blocked_by: 761"; set_issue 760 '.sub_issues = [761, 762]'
E761="$PWD/.stenswf/_runs/$(driver_entry 760)/envelope-plan-light-761.txt"
steps() { driver_step1 760 | grep -E '^(UNROUTED|DISPATCH|HANDBACK)'; }
report() { rm -f "$E761.routed"; printf 'done\n%s\n\n' "$1" > "$E761"; }
route761() { STENSWF_ROUTE_ENTRY=760 route_next 761 "$E761" plan-light; }
for l in "ROUTE_HEAVY: cross-module" "  BLOCKED: no network"; do
  report "$l"
  assert_eq "'$l' never routed: re-entry names it, and pays for no second worker" "$(steps)" "UNROUTED: 761 $E761 plan-light"
done
assert_eq "a report that cannot be read hands back" "$(_route_last() { return 1; }; route761)" \
  "HANDBACK blocked $U/761 — cannot read the report $E761"
assert_eq "…and stays pending" "$(steps)" "UNROUTED: 761 $E761 plan-light"
assert_eq "its route hands the reason back" "$(route761)" "HANDBACK blocked $U/761 — no network"
assert_eq "once routed, re-entry goes on" "$(steps)" "DISPATCH plan-light 761"
chmod 000 "$E761"; rm "$E761.routed"
[ -r "$E761" ] || assert_eq "a report that cannot be read: nothing is dispatched over it" "$(steps)" ""
chmod 644 "$E761"
report "ROUTE_HEAVY: cross-module"
assert_eq "a HITL status that cannot be read hands back" "$(_route_load() { return 1; }; route761)" \
  "HANDBACK blocked $U/761 — cannot read or validate the HITL status of #761"
assert_eq "…and keeps the report" "$(steps)" "UNROUTED: 761 $E761 plan-light"
assert_eq "ROUTE_HEAVY dispatches the full planner" "$(route761)" "DISPATCH plan 761"
assert_eq "…and stays pending until the re-route is applied" "$(steps)" "UNROUTED: 761 $E761 plan-light"
bash "$RR" run_reroute "$(driver_entry 760)" 761 "cross-module" "x" >/dev/null
assert_eq "…then re-entry plans it heavy" "$(steps)" "DISPATCH plan 761"
printf 'BLOCKED: x\n' > "${E761/plan-light/review-loop}"
assert_eq "one loop's own file is never routed alone" "$(steps)" "DISPATCH plan 761"
PAIR761="${E761/plan-light/review-loop+apply-loop}"; printf 'BLOCKED: x\n' > "$PAIR761"
assert_eq "the pair's joined file is" "$(steps)" "UNROUTED: 761 $PAIR761 review-loop+apply-loop"
# replayed <prd> <blocked> <heavy>: what the two reports, routed in the printed order, dispatch for <heavy>.
replayed() { local run i f s
  prd "$1"; issue "$2" "slice — AFK" true "$1" "blocked_by: $3"; issue "$3" "slice — AFK" true "$1"; set_issue "$1" ".sub_issues = [$2, $3]"
  run=$(driver_entry "$1")
  echo "BLOCKED: blocked by #$3" > ".stenswf/_runs/$run/envelope-plan-light-$2.txt"
  echo "ROUTE_HEAVY: cross-module" > ".stenswf/_runs/$run/envelope-plan-light-$3.txt"
  route_unrouted "$run" | while read -r _ i f s; do
    STENSWF_ROUTE_ENTRY=$1 route_next "$i" "$f" "$s"
    [ "$i" != "$3" ] || bash "$RR" run_reroute "$run" "$i" "cross-module" "x" >/dev/null
  done | grep -oE "plan(-light)? $3" | sort -u; }
assert_eq "a blocked report never dispatches plan-light over a heavy one" "$(replayed 770 771 772)" "plan 772"
assert_eq "…in either issue order" "$(replayed 780 782 781)" "plan 781"

# --- dependencies and recovery (#126 review, finding 2) -----------------------------
# The driver's first step fetches the default branch, so GitHub's view and the
# clone's origin/<default> agree before it routes; each new planner then pins
# that fresh code (base_ref, tests/base-ref.test.sh).
git clone -q "$WORK/sandbox-origin.git" "$WORK/owner" 2>/dev/null
( cd "$WORK/owner" && git commit -q --allow-empty -m "merge A" && git push -q origin HEAD:master 2>/dev/null )
prd 740; issue 741 "slice — AFK" true 740; issue 742 "slice — AFK" true 740; issue 743 "slice — AFK" true 740 "blocked_by: 741"
set_issue 740 '.sub_issues = [741, 742, 743]'
RUN740=$(driver_entry 740)
assert_eq "the driver's first step fetched the owner's merge" "$(git rev-parse origin/master)" "$(git -C "$WORK/owner" rev-parse HEAD)"
assert_eq "an interrupted driver run on the PRD: its restart finds it" "$(driver_entry 740)" "$RUN740"
x() { STENSWF_ROUTE_ENTRY=740 route_next "$@"; }
plan_lite 741; plan_lite 742
slicepr 751 741 "$HA"
assert_eq "a pair interrupted before its envelope: re-entry runs it again" "$(x 740)" \
  "DISPATCH review-loop+apply-loop https://github.com/o/r/pull/751 @impl/741-x"
converged 751 "$HA" test:SUCCESS; slicepr 752 742 "$HB"; converged 752 "$HB" test:FAILURE
assert_eq "mixed: A ready, B red, C waits on A: blocked" "$(x 740)" "HANDBACK blocked $U/740 — 1 PR ready, 1 PR blocked, 1 slice waits"
dropr 751; mergedpr 761 741 5e41eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
assert_eq "the owner merged A, B still red: the re-run plans C, which A held" "$(x 740)" "DISPATCH plan-light 743"
plan_lite 743
assert_eq "C planned: its shipper starts from the default branch" "$(x 740)" "DISPATCH ship-light 743 @master"
mkrun ship-light-20261211T000000Z phase-2 743
assert_eq "C's shipper interrupted (its run open): the route gives it again, the driver resumes its run" "$(x 740)" \
  "DISPATCH ship-light 743 @master"
rm -rf .stenswf/_runs/ship-light-20261211T000000Z; dropr 752

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
