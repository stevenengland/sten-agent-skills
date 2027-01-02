#!/usr/bin/env bash
# The driver's route (scripts/route.sh) through a PRD in PRD scope: a re-route, blockers
# and the terminal lines, its slices just in time, and where triage left a request.
#
# Run: bash plugins/stenswf/tests/route-prd.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

issue 121 "slice — HITL" true 107

# --- re-route, blockers and every other terminal line ------------------------------
assert_eq "ROUTE_HEAVY: re-plan the slice with the full planner" \
  "$(route_next 108 "$(env_file "ROUTE_HEAVY: scope >6 tasks — needs heavy plan")" plan-light)" "DISPATCH plan 108"
assert_eq "ROUTE_HEAVY on an unresolved HITL slice: blocked, for the owner" \
  "$(route_next 121 "$(env_file "ROUTE_HEAVY: HITL slice unresolved and run is unattended — re-run /stenswf:plan-light attended to resolve, or route heavy")" plan-light)" \
  "HANDBACK blocked $U/121 — HITL slice #121 unresolved: resolve its judgment calls with /stenswf:plan-light 121"
issue 110 "slice — AFK" true 107
WHY="retry /stenswf:coordinate 108 once #110 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
assert_eq "PRD scope, BLOCKED by a slice of the same PRD: that slice's next step" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")" plan-light)" \
  "DISPATCH plan-light 110"
# In slice scope a blocker is met only once closed as completed (its own PR
# merged), which no step of the run can do: hand back at once, naming it,
# so no blocker PR is opened and left unreviewed.
assert_eq "slice scope, BLOCKED by a slice on the route: blocked, naming what must happen first" \
  "$(STENSWF_PR_SCOPE=slice route_next 108 "$(env_file "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")" plan-light)" \
  "HANDBACK blocked $U/108 — blocked by #110: $WHY"
issue 108 "slice — AFK" true 107 "blocked_by: 110"
assert_eq "slice scope, entry on a slice whose blocker is open: blocked the same way, nothing dispatched" \
  "$(STENSWF_PR_SCOPE=slice route_next 108)" \
  "HANDBACK blocked $U/108 — blocked by #110: $WHY"
issue 108 "slice — AFK" true 107
# The driven slice stays the goal across its blocker, with no state of its
# own: its PRD's route (in PRD scope) retries it once the blocker has pushed,
# and holds review until it has pushed too. PRD 107 lists both slices here.
issue 108 "slice — AFK" true 107 "blocked_by: 110"; set_issue 107 '.sub_issues = [108, 110]'
PRG=https://github.com/o/r/pull/140
# prdpr <closes>...: PRD 107's open PR.
prdpr() { jq --argjson c "$(printf '%s\n' "$@" | jq -sc 'map({number: .})')" --arg u "$PRG" \
  '.pulls["140"] = {number: 140, url: $u, state: "OPEN", headRefName: "impl/107-dark-mode", baseRefName: "master",
   headRefOid: "5eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee", closingIssuesReferences: $c, comments: [], checks: []}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
seq_step() { route_next "$1" "$(env_file "${@:3}")" "$2"; }
assert_eq "108 blocked by #110: route #110" \
  "$(seq_step 108 plan-light "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")" "DISPATCH plan-light 110"
assert_eq "#110 planned: ship it" "$(seq_step 110 plan-light "NEXT_STEP: /stenswf:ship-light 110")" "DISPATCH ship-light 110 @master"
plan_lite 110; prdpr 110
assert_eq "#110 pushed: back to 108, review held" \
  "$(seq_step 110 ship-light "PR_OPENED $PRG" "NEXT_STEP: /stenswf:review-loop $PRG")" "DISPATCH plan-light 108"
plan_lite 108; prdpr 110 108 107
assert_eq "108 pushed: now the review pair" \
  "$(seq_step 108 ship-light "PR_OPENED $PRG" "NEXT_STEP: /stenswf:review-loop $PRG")" "DISPATCH review-loop+apply-loop $PRG @impl/107-dark-mode"
jq 'del(.pulls["140"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; rm -f .stenswf/108/plan-light.md
assert_eq "a blocker with a plan, not pushed: its shipper (the driver skips it while its worker runs)" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")" plan-light)" \
  "DISPATCH ship-light 110 @master"
rm -rf .stenswf/110 .stenswf/108; issue 108 "slice — AFK" true 107; set_issue 107 '.sub_issues = []'
issue 210 "slice — AFK" true 200
assert_eq "BLOCKED by an issue off the route: blocked, with the reason" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #210 — re-run /stenswf:plan-light 108 once it is met")" plan-light)" \
  "HANDBACK blocked $U/108 — blocked by #210: retry /stenswf:coordinate 108 once #210 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
assert_eq "BLOCKED by an issue gh cannot read: the same hand-back" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #998 — re-run once it is met")" plan-light 2>/dev/null)" \
  "HANDBACK blocked $U/108 — blocked by #998: retry /stenswf:coordinate 108 once #998 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
assert_eq "any other BLOCKED: blocked, with its reason" \
  "$(route_next 108 "$(env_file "BLOCKED: could not resolve default branch")" plan-light)" \
  "HANDBACK blocked $U/108 — could not resolve default branch"
assert_eq "ROUTE_HEAVY on an issue gh cannot read: blocked, never re-planned blind" \
  "$(route_next 999 "$(env_file "ROUTE_HEAVY: scope >6 tasks")" plan-light 2>/dev/null)" \
  "HANDBACK blocked #999 — cannot read or validate the HITL status of #999"
issue 125 "slice — AFK" true 107 "disqualifier: hitl-cat3"
assert_eq "ROUTE_HEAVY on invalid HITL front-matter: blocked" \
  "$(route_next 125 "$(env_file "ROUTE_HEAVY: scope >6 tasks")" plan-light 2>/dev/null)" \
  "HANDBACK blocked $U/125 — cannot read or validate the HITL status of #125"
assert_eq "PARKED: parked, with the decision" \
  "$(route_next 108 "$(env_file "PARKED: retry policy for webhooks")" plan-light)" "HANDBACK parked $U/108 — retry policy for webhooks"
assert_eq "ABORT_NOT_SLICE: stopped, with the reason" \
  "$(route_next 108 "$(env_file "ABORT_NOT_SLICE: route to prd-to-issues")" plan-light)" \
  "HANDBACK stopped $U/108 — ABORT_NOT_SLICE: route to prd-to-issues"
assert_eq "a line no rule knows (READY with no NEXT_STEP): stopped, quoting it" \
  "$(route_next 108 "$(env_file "Plan written." "READY")" plan-light)" "HANDBACK stopped $U/108 — no route for the terminal line: READY"
: > "$WORK/empty.txt"
assert_eq "an empty envelope: stopped" "$(route_next 108 "$WORK/empty.txt" plan-light)" "HANDBACK stopped $U/108 — no route for the terminal line: (none)"
assert_eq "a missing envelope file: stopped" "$(route_next 108 "$WORK/nope.txt" plan-light)" "HANDBACK stopped $U/108 — no route for the terminal line: (none)"

# --- a PRD's slices: just in time, in blocker order, one PR, one loop pair -------
# PRD 300: 301 (lite) and 302 (heavy) are independent; 303 waits for 301; 304
# for 302 and 303. Each position is re-entered from the PRD and from a slice:
# the same derivation gives only the next undone step.
prd 300
issue 301 "slice — AFK" true 300
issue 302 "slice — AFK" false 300 "disqualifier: cross-module"
issue 303 "slice — AFK" true 300 "blocked_by: 301"
issue 304 "slice — AFK" true 300 "blocked_by: 302 303"
set_issue 300 '.sub_issues = [301, 302, 303, 304]'
PR3=https://github.com/o/r/pull/310
H3=5ccccccccccccccccccccccccccccccccccccccc
# openpr <closes>...: the PRD's one open PR, closing those issues.
openpr() { jq --argjson c "$(printf '%s\n' "$@" | jq -sc 'map({number: .})')" --arg u "$PR3" --arg h "$H3" \
  '.pulls["310"] = {number: 310, url: $u, state: "OPEN", headRefName: "impl/300-dark-mode", baseRefName: "master",
   headRefOid: $h, closingIssuesReferences: $c, comments: (.pulls["310"].comments // []), checks: (.pulls["310"].checks // [])}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
SEEN=""
# at <position> <expected> <issue>...: route_next on each issue, with no envelope, prints <expected>.
at() { local pos=$1 want=$2 n got; shift 2
  for n in "$@"; do got=$(route_next "$n"); SEEN+="$got"$'\n'
    assert_eq "$pos: re-entry on #$n" "$got" "$want"; done; }

at "nothing planned: the independent slices' planners together, by lite_eligible" \
  "DISPATCH plan-light 301 & plan 302" 300 303 304
at "nothing planned: a ready slice's own planner" "DISPATCH plan-light 301" 301
# Slicing's coordinated end, replayed: the PRD's route, as fresh entry gives
# it, so a slice with no blocker never waits for the one the slicer named.
SLICED=$(tr -s '[:space:]' ' ' < "$ROOT/skills/prd-to-issues/SKILL.md" | grep -oE '`NEXT_STEP: /stenswf:plan(-light)? <N>`' | tr -d '`')
assert_eq "prd-to-issues ends naming either planner" "$(wc -l <<<"$SLICED")" "2"
while IFS= read -r l; do n=302; [[ $l != *plan-light* ]] || n=301
  assert_eq "slicing's end '${l//<N>/$n}', replayed: as fresh entry on the PRD" \
    "$(route_next 300 "$(env_file "${l//<N>/$n}")" prd-to-issues)" "DISPATCH plan-light 301 & plan 302"; done <<<"$SLICED"
RUN0=$(driver_entry 300)
assert_match "the driver's entry on the PRD starts a run" "$RUN0" "coordinate-"
assert_eq "it records the issue and its PRD, never the slice set" \
  "$(bash "$ROOT/scripts/run-record.sh" run_issues "$RUN0" | paste -sd' ' -)" "300"
assert_eq "a restart on 304, before 301 pushes and before 304 is dispatched: the same run" "$(driver_entry 304)" "$RUN0"
plan_lite 301
at "301 planned: its shipper, and 302's planner beside it" "DISPATCH ship-light 301 @master & plan 302" 300 303
assert_eq "plan-light's NEXT_STEP is dispatched as it is" \
  "$(route_next 301 "$(env_file "NEXT_STEP: /stenswf:ship-light 301")" plan-light)" "DISPATCH ship-light 301 @master"
openpr 301; plan_heavy 302
at "301 pushed: one shipper (302), and 303's planner, now unblocked" "DISPATCH ship 302 @impl/300-dark-mode & plan-light 303" 300 301 304
assert_eq "301's shipper names the loop pair: held while slices are left, the next steps instead" \
  "$(route_next 301 "$(env_file "PR_OPENED $PR3" "NEXT_STEP: /stenswf:review-loop $PR3")" ship-light)" "DISPATCH ship 302 @impl/300-dark-mode & plan-light 303"
assert_eq "a ship batch of a PRD slice ends BATCH_DONE: the next ship worker on that slice, not a new step" \
  "$(route_next 302 "$(env_file "BATCH_DONE T5" "NEXT_STEP: /stenswf:ship 302")" ship)" "DISPATCH ship 302 @impl/300-dark-mode"
assert_eq "under bash -e, a PRD's entry prints the same line" "$(under_e 300 "")" "DISPATCH ship 302 @impl/300-dark-mode & plan-light 303"
openpr 301 302; plan_lite 303
at "302 pushed, 303 planned: one shipper at a time" "DISPATCH ship-light 303 @impl/300-dark-mode" 300 302
openpr 301 302 303
at "303 pushed: 304's blockers have pushed, so its planner" "DISPATCH plan-light 304" 300 303 304
plan_lite 304
at "304 planned: its shipper" "DISPATCH ship-light 304 @impl/300-dark-mode" 300
openpr 301 302 303 304 300
at "the last slice pushed: the loop pair on the PRD's PR" "DISPATCH review-loop+apply-loop $PR3 @impl/300-dark-mode" 300 301 304
assert_eq "the last shipper's NEXT_STEP: the loop pair" \
  "$(route_next 304 "$(env_file "PR_OPENED $PR3" "NEXT_STEP: /stenswf:review-loop $PR3")" ship-light)" "DISPATCH review-loop+apply-loop $PR3 @impl/300-dark-mode"
set_issue 300 '.' ; jq --arg m "reviewer loop: nothing more to say

<!-- stenswf-converged: $H3 -->" '.pulls["310"].comments = [{body: $m}] | .pulls["310"].checks = [{name: "test", state: "IN_PROGRESS", required: true}]' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
at "converged on the PR's head, a check running: wait for the checks" "WAIT checks $PR3" 300 302
# Comments that cannot be read hide the marker: blocked, naming the read,
# never back to the pair, which may already have converged.
touch "$WORK/comments-fail"
at "the PR's comments cannot be read: blocked, not the pair" \
  "HANDBACK blocked $PR3 — cannot read the PR's comments to tell whether the pair converged" 300
rm -f "$WORK/comments-fail"
jq '.pulls["310"].checks = [{name: "test", state: "SUCCESS", required: true}]' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
at "converged, checks green: the merge hand-back" "HANDBACK merge $PR3" 300
# A green PR is never left blocked for want of evidence (#126 review,
# finding 5): re-entry with no verification kept for the converged head
# asks the driver to regenerate it.
assert_eq "final-only re-entry, no verification kept for the converged head: the driver regenerates it" \
  "$(STENSWF_CI_MODE=final-only route_next 300)" "VERIFY $PR3 $H3"
evidence 310 "$H3" "ci-green $H3"
assert_eq "final-only re-entry reads the kept verification: the merge hand-back" "$(STENSWF_CI_MODE=final-only route_next 300)" "HANDBACK merge $PR3"
evidence 310 "$H3" "ci-unconfirmed $H3 actionlint: missing"
assert_eq "a kept verification that is not green: blocked, quoting it" "$(STENSWF_CI_MODE=final-only route_next 300)" \
  "HANDBACK blocked $PR3 — the writer's final checks: ci-unconfirmed $H3 actionlint: missing"
rm -rf .stenswf/_checks
jq '.pulls["310"].headRefOid = "5ddddddddddddddddddddddddddddddddddddddd"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
at "the head moved past the convergence: the pair again" "DISPATCH review-loop+apply-loop $PR3 @impl/300-dark-mode" 300
# Two open PRD-scope PRs: which one delivers the PRD is ambiguous, as
# prd_target says; neither gets the pair, the checks or a shipper.
jq '.pulls["311"] = (.pulls["310"] | .number = 311 | .url = "https://github.com/o/r/pull/311" | .headRefName = "impl/300-again")' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
at "two open PRD-scope PRs: blocked, naming both" \
  "HANDBACK blocked $U/300 — #300 has several open PRD-scope PRs (https://github.com/o/r/pull/310, https://github.com/o/r/pull/311): close all but one" 300 301 304
dropr 311
assert_eq "the capstone review and apply are never dispatched" "$(grep -E '(DISPATCH| &) (review|apply) ' <<<"$SEEN")" ""
assert_eq "no position slices, triages or interviews again" "$(grep -E 'prd-to-issues|triage-issue|prd-from-grill-me' <<<"$SEEN")" ""

mkdir -p .stenswf/_runs/prd-to-issues-20261201T000000Z
printf '# Run x\n\nphase: step-6\nissue: 300\n' > .stenswf/_runs/prd-to-issues-20261201T000000Z/state.md
assert_eq "slicing left unfinished (its run is open): slice again, to resume it" "$(route_next 300)" "DISPATCH prd-to-issues 300"
rm -rf .stenswf/_runs/prd-to-issues-20261201T000000Z
prd 490; issue 491 "slice — AFK" true 490; set_issue 490 '.sub_issues = [491]'
mkdir -p .stenswf/_runs/prd-to-issues-20261204T000000Z   # a slicing run whose record is gone
assert_eq "one slice visible, a slicing run that cannot be read: blocked, nothing planned" "$(route_next 490 2>/dev/null)" \
  "HANDBACK blocked $U/490 — cannot read the slicing runs of #490"
assert_eq "the same on entry through the slice" "$(route_next 491 2>/dev/null)" \
  "HANDBACK blocked $U/490 — cannot read the slicing runs of #490"
printf '# Run x\n\nphase: step-6\nissue: 490\n' > .stenswf/_runs/prd-to-issues-20261204T000000Z/state.md
assert_eq "slicing still open, one slice visible: entry on the PRD resumes slicing" "$(route_next 490)" "DISPATCH prd-to-issues 490"
assert_eq "entry on the slice resumes slicing too, never plans early" "$(route_next 491)" "DISPATCH prd-to-issues 490"
rm .stenswf/_runs/prd-to-issues-20261204T000000Z/state.md
rmdir .stenswf/_runs/prd-to-issues-20261204T000000Z
assert_eq "PR scope slice: the shipper's loop pair is not held" \
  "$(STENSWF_PR_SCOPE=slice route_next 301 "$(env_file "NEXT_STEP: /stenswf:review-loop $PR3")" ship-light)" "DISPATCH review-loop+apply-loop $PR3 @impl/300-dark-mode"

# Slices that cannot start: a HITL slice waits for the owner, an off-route
# blocker or a blocker cycle hands back; nothing loops.
prd 470; issue 471 "slice — HITL" true 470; issue 472 "slice — AFK" true 470; set_issue 470 '.sub_issues = [471, 472]'
assert_eq "an unresolved HITL slice does not hold back a ready one" "$(route_next 470)" "DISPATCH plan-light 472"
set_issue 470 '.sub_issues = [471]'
assert_eq "only an unresolved HITL slice left: blocked, for the owner" "$(route_next 470)" \
  "HANDBACK blocked $U/471 — HITL slice #471 unresolved: resolve its judgment calls with /stenswf:plan-light 471"
prd 442; issue 440 "slice — AFK" true 442 "blocked_by: 441"; issue 441 "slice — AFK" true 442 "blocked_by: 440"
set_issue 442 '.sub_issues = [440, 441]'
assert_eq "a blocker cycle: blocked, naming it" "$(route_next 440)" \
  "HANDBACK blocked $U/442 — slice #440 is blocked by #441, which no ready slice of #442 ships"
prd 461; issue 210 "slice — AFK" true 200; issue 460 "slice — AFK" true 461 "blocked_by: 210"; set_issue 461 '.sub_issues = [460]'
assert_eq "a blocker of another PRD: blocked, naming it" "$(route_next 461)" \
  "HANDBACK blocked $U/461 — slice #460 is blocked by #210, which no ready slice of #461 ships"

# --- a raw request and a bug brief: where triage left them ------------------------
raw 401; mkdir -p .stenswf/401 && echo handoff > .stenswf/401/triage-handoff.md
assert_eq "triage left its handoff (a feature request): the PRD interview" "$(route_next 401)" "DISPATCH prd-from-grill-me 401"
raw 402 "Triaged → PRD #470. The request is preserved here as the intake record;"; set_issue 402 '.state = "closed"'
assert_eq "a request the interview turned into a PRD: that PRD's route, no second triage" \
  "$(route_next 402)" "$(route_next 470)"
raw 403; prd 410 bug-brief
mkdir -p .stenswf/410 && echo '{"issue": 410, "kind": "bug-brief", "bug_ref": 403, "slices": []}' > .stenswf/410/manifest.json
assert_eq "a bug triage fanned out, not yet sliced: slice its bug brief" "$(route_next 403)" "DISPATCH prd-to-issues 410"
raw 408; echo 408 2 > "$WORK/fail-state"
assert_eq "a raw request whose state cannot be read: blocked, never triaged" "$(route_next 408 2>/dev/null)" \
  "HANDBACK blocked $U/408 — cannot read #408"
prd 409; echo 409 2 > "$WORK/fail-state"
assert_eq "a PRD with no slices whose state cannot be read: blocked, never sliced" "$(route_next 409 2>/dev/null)" \
  "HANDBACK blocked $U/409 — cannot read #409"
rm "$WORK/fail-state"
raw 404; set_issue 404 '.state = "closed"'
assert_eq "a request closed with no PRD or bug brief (rejected): stopped" "$(route_next 404)" \
  "HANDBACK stopped $U/404 — #404 is closed and names no PRD or bug brief"
raw 405 "Triaged → bug-brief #411, slice #412."; set_issue 405 '.state = "closed"'
prd 411 bug-brief; issue 412 "slice — AFK" true 411
mkdir -p .stenswf/411 && echo '{"issue": 411, "kind": "bug-brief", "bug_ref": 405, "slices": [412]}' > .stenswf/411/manifest.json
assert_eq "a triaged bug: its one slice (listed by the bug brief's manifest), no second triage" "$(route_next 405)" "DISPATCH plan-light 412"
assert_eq "the bug brief routes the same slice" "$(route_next 411)" "DISPATCH plan-light 412"
raw 450 "Triaged → PRD #451"; raw 451 "Triaged → PRD #450"
assert_eq "links that lead back: stopped, not looped" "$(route_next 450)" "HANDBACK stopped $U/450 — the route leads back to #450"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
