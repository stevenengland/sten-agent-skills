#!/usr/bin/env bash
# The driver's route (scripts/route.sh) unattended: a parked question holds back its
# slice and what depends on it. Also unfinished planners, and which PR scope applies.
#
# Run: bash plugins/stenswf/tests/route-parks.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

issue 110 "slice — AFK" true 107; prd 490; issue 491 "slice — AFK" true 490

# --- unattended: a park holds back its slice and what depends on it -----------------
# The driver parks a worker's human-tier checkpoint with the block
# coordination-route.md#unattended gives, replayed. PRD 500: 502 waits for
# 501, 503 for 502 (transitively for 501); 504 is independent.
unset STENSWF_UNATTENDED
assert_match "the route reference has the park block" "$PARK_BLOCK" "run_effect"
prd 500
issue 501 "slice — AFK" true 500; issue 502 "slice — AFK" true 500 "blocked_by: 501"
issue 503 "slice — AFK" true 500 "blocked_by: 502"; issue 504 "slice — AFK" true 500
set_issue 500 '.sub_issues = [501, 502, 503, 504]'
DRUN=$(bash "$RR" run_start coordinate)
P501=$(park 501 plan-light)
assert_eq "unattended: the parked slice and its direct and transitive dependents wait; an independent slice goes on" \
  "$(unattended 500)" "DISPATCH plan-light 504"
assert_eq "unattended: entry on the parked slice routes its PRD's other work" "$(unattended 501)" "DISPATCH plan-light 504"
assert_eq "unattended: entry on a dependent of the parked slice, the same" "$(unattended 503)" "DISPATCH plan-light 504"
assert_eq "unattended: slicing's planner line takes the same route, the park holding back its dependents" \
  "$(unattended 500 "$(env_file "NEXT_STEP: /stenswf:plan-light 502")" prd-to-issues)" "DISPATCH plan-light 504"
assert_eq "attended: the parked slice's worker resumes and asks again; the rest goes on" \
  "$(route_next 500)" "DISPATCH plan-light 501 & plan-light 504"
# Only 501 has pushed to the PRD's PR, its question still parked: what waits
# for it still waits, from the PRD and from a slice that waits for it.
PR5=https://github.com/o/r/pull/530
pr530() { jq --arg u "$PR5" --argjson c "$1" '.pulls["530"] = {number: 530, url: $u, state: "OPEN", headRefName: "impl/500-x",
  baseRefName: "master", headRefOid: "5eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
  closingIssuesReferences: ($c | map({number: .})), comments: [], checks: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
pr530 '[501, 500]'
assert_eq "unattended: a parked slice that has pushed still holds back what waits for it" "$(unattended 500)" "DISPATCH plan-light 504"
assert_eq "unattended: entry on a dependent of a pushed parked slice, the same" "$(unattended 502)" "DISPATCH plan-light 504"
: > "$WORK/sub-issues-fail-once"
assert_eq "unattended: a slice lookup that fails once blocks; it is never taken for an unlisted slice" "$(unattended 502)" \
  "HANDBACK blocked $U/502 — cannot read the slices of #500"
rm -f "$WORK/sub-issues-fail-once"
assert_eq "attended: a pushed parked slice's worker resumes before its shipped work is skipped" \
  "$(route_next 500)" "DISPATCH plan-light 501 & plan-light 504"
assert_eq "attended: the same from the pushed parked slice itself" "$(route_next 501)" "DISPATCH plan-light 501 & plan-light 504"
set_issue 504 '.state = "closed" | .state_reason = "completed"'
assert_eq "unattended: a pushed parked slice, nothing independent left: parked" "$(unattended 502)" \
  "HANDBACK parked $U/500 — waiting on the owner: $P501 posted on $U/501"
set_issue 504 '.state = "open" | .state_reason = null'
jq 'del(.pulls["530"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
set_issue 504 '.state = "closed" | .state_reason = "completed"'
assert_eq "unattended, nothing independent left: parked, each checkpoint ID and where it is posted" \
  "$(unattended 500)" "HANDBACK parked $U/500 — waiting on the owner: $P501 posted on $U/501"
W=$(bash "$RR" run_start plan-light); bash "$RR" checkpoint_open "$W" "Not parked yet" 502 >/dev/null
D=$(bash "$RR" checkpoint_open "$DRUN" "effect: issue_comment"); W=$(bash "$RR" checkpoint_open "$W" "Post failed" 502)
bash "$RR" checkpoint_answer "$D" effect "" issue_comment "park-$W" 502 /dev/null >/dev/null
assert_eq "unattended: a checkpoint the driver has not parked, or whose post failed, holds back nothing" \
  "$(unattended 500)" "HANDBACK parked $U/500 — waiting on the owner: $P501 posted on $U/501"
# Every slice has pushed to the PRD's PR, 501 with its question still parked:
# the loop pair waits, also after the last shipper names it.
pr530 '[501, 502, 503, 504, 500]'
assert_eq "unattended: a parked slice that has pushed holds back the loop pair" "$(unattended 500)" \
  "HANDBACK parked $U/500 — waiting on the owner: $P501 posted on $U/501"
assert_eq "unattended: the last shipper's review is held while a slice is parked" \
  "$(unattended 504 "$(env_file "PR_OPENED $PR5" "NEXT_STEP: /stenswf:review-loop $PR5")" ship-light)" \
  "HANDBACK parked $U/500 — waiting on the owner: $P501 posted on $U/501"
jq 'del(.pulls["530"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
bash "$RR" checkpoint_answer "$P501" "90 days" "Human (via coordinator): owner answered" >/dev/null
assert_eq "unattended: once the parked checkpoint is answered, its slice goes on" "$(unattended 500)" "DISPATCH plan-light 501"
# 501 and 502 have pushed, 502's shipper with its question parked: 503 waits.
pr530 '[501, 502, 500]'; set_issue 504 '.state = "open" | .state_reason = null'; P502=$(park 502 ship-light)
assert_eq "unattended: a pushed parked intermediate slice holds back the slice that waits for it" \
  "$(unattended 500)" "DISPATCH plan-light 504"
assert_eq "attended: the pushed intermediate's shipper resumes, first as the one shipper" \
  "$(route_next 503)" "DISPATCH ship-light 502 @impl/500-x & plan-light 504"
# A parked writer resumes only on a named branch: when its branch cannot be
# read, the route hands back blocked rather than dispatch it without one.
assert_eq "attended: a parked shipper whose branch cannot be read is not resumed without one" \
  "$( _route_at() { return 1; }; route_next 503 )" \
  "HANDBACK blocked $U/502 — cannot tell which branch ship-light 502 resumes on"
assert_eq "attended, entry on the parked slice: blocked the same way" \
  "$( _route_at() { return 1; }; route_next 502 )" \
  "HANDBACK blocked $U/502 — cannot tell which branch ship-light 502 resumes on"
bash "$RR" checkpoint_answer "$P502" "yes" "Human (via coordinator): owner answered" >/dev/null
assert_eq "unattended: once answered, the slice that waited goes on" "$(unattended 500)" "DISPATCH plan-light 503 & plan-light 504"
jq 'del(.pulls["530"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; set_issue 504 '.state = "closed" | .state_reason = "completed"'
set_issue 504 '.state = "open" | .state_reason = null'
P500=$(park 500 prd-to-issues)
assert_eq "unattended: a park on the PRD itself blocks every slice" "$(unattended 500)" \
  "HANDBACK parked $U/500 — waiting on the owner: $P500 posted on $U/500"
assert_eq "unattended: a park on the PRD blocks entry on a ready slice too" "$(unattended 504)" \
  "HANDBACK parked $U/500 — waiting on the owner: $P500 posted on $U/500"
mkdir .stenswf/_runs/coordinate-20991231T000000Z   # a driver run whose record cannot be read
assert_eq "unattended: parks that cannot be read block" "$(unattended 500)" "HANDBACK blocked $U/500 — cannot read the driver's parks"
assert_eq "attended: the same" "$(route_next 504)" "HANDBACK blocked $U/504 — cannot read the driver's parks"
rmdir .stenswf/_runs/coordinate-20991231T000000Z
raw 510; P510=$(park 510 triage-issue)
assert_eq "unattended: a park on a raw request hands back" "$(unattended 510)" \
  "HANDBACK parked $U/510 — waiting on the owner: $P510 posted on $U/510"
assert_eq "attended: the raw request's triage resumes" "$(route_next 510)" "DISPATCH triage-issue 510"
issue 520 "slice — AFK" true 107; P520=$(park 520 plan-light)
assert_eq "unattended: a parked slice its PRD does not list hands back itself" "$(unattended 520)" \
  "HANDBACK parked $U/520 — waiting on the owner: $P520 posted on $U/520"

# --- review findings on #118 ------------------------------------------------------
# A planner whose run is still open has not finished: its plan may predate
# its plan review. Re-entry resumes the planner, never ships its draft.
issue 162 "slice — AFK" true 107; plan_lite 162; mkrun plan-light-20261201T000000Z step-5 162
assert_eq "a lite plan whose planner's run is still open: resume plan-light, not ship-light" "$(route_next 162)" "DISPATCH plan-light 162"
mkrun plan-light-20261201T000000Z done 162
assert_eq "its planner's run done: ship-light" "$(route_next 162)" "DISPATCH ship-light 162 @master"
issue 163 "slice — AFK" false 107; plan_heavy 163; mkrun plan-20261201T000000Z step-3 163
assert_eq "a heavy plan whose planner's run is still open: resume plan, not ship" "$(route_next 163)" "DISPATCH plan 163"
prd 480; issue 481 "slice — AFK" true 480; set_issue 480 '.sub_issues = [481]'; plan_lite 481
mkrun plan-light-20261202T000000Z step-5 481
assert_eq "in a PRD's route too: the unfinished planner, not the shipper" "$(route_next 480)" "DISPATCH plan-light 481"
rm -rf .stenswf/_runs/plan-light-2026120[12]T000000Z .stenswf/_runs/plan-20261201T000000Z
mkdir -p .stenswf/_runs/plan-light-20261203T000000Z   # a planner run whose record is gone
assert_eq "a planner run that cannot be read: blocked, never shipped" "$(route_next 162 2>/dev/null)" \
  "HANDBACK blocked $U/162 — cannot read the planner runs of #162"
assert_eq "the same in a PRD's route" "$(route_next 480 2>/dev/null)" \
  "HANDBACK blocked $U/481 — cannot read the planner runs of #481"
rmdir .stenswf/_runs/plan-light-20261203T000000Z
mv .stenswf/_runs "$WORK/runs.saved" && : > .stenswf/_runs   # a run listing that cannot be read
assert_eq "runs that cannot be listed: blocked at the first run read (the driver's parks), never shipped" "$(route_next 162 2>/dev/null)" \
  "HANDBACK blocked $U/162 — cannot read the driver's parks"
rm .stenswf/_runs && mv "$WORK/runs.saved" .stenswf/_runs

# A failed read never lets review start early: the hold cannot be checked.
assert_eq "NEXT_STEP review-loop from an issue gh cannot read: blocked, not the pair" \
  "$(route_next 997 "$(env_file "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")" ship-light 2>/dev/null)" \
  "HANDBACK blocked #997 — cannot read #997 to tell whether its PRD has slices left before review"
assert_eq "in slice scope there is no hold, so no read: the pair" \
  "$(STENSWF_PR_SCOPE=slice route_next 997 "$(env_file "NEXT_STEP: /stenswf:review-loop $PR")" ship-light 2>/dev/null)" \
  "DISPATCH review-loop+apply-loop $PR @impl/130-x"

# In slice scope a slice's own open PR means it has pushed, though
# blockers_unmet counts it met only once closed: its loop pair, not its shipper.
issue 164 "slice — AFK" true 107; plan_lite 164
P164=https://github.com/o/r/pull/165
jq --arg u "$P164" '.pulls["165"] = {number: 165, url: $u, state: "OPEN", headRefName: "impl/164-x", baseRefName: "master",
  headRefOid: "5fffffffffffffffffffffffffffffffffffffff", closingIssuesReferences: [{number: 164}], comments: [], checks: []}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "slice scope, a planned slice with its own open PR: the loop pair on it" \
  "$(STENSWF_PR_SCOPE=slice route_next 164)" "DISPATCH review-loop+apply-loop $P164 @impl/164-x"
prd 482; issue 483 "slice — AFK" true 482; set_issue 482 '.sub_issues = [483]'; plan_lite 483
jq '.pulls["165"].closingIssuesReferences = [{number: 483}]' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "slice scope, a PRD's one slice with its own open PR: the loop pair on it" \
  "$(STENSWF_PR_SCOPE=slice route_next 482)" "DISPATCH review-loop+apply-loop $P164 @impl/164-x"
jq 'del(.pulls["165"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"

# A restart on a slice created after the run's last record: its PRD names the run.
prd 500; RUN5=$(driver_entry 500)
issue 501 "slice — AFK" true 500; issue 502 "slice — AFK" true 500 "blocked_by: 501"; set_issue 500 '.sub_issues = [501, 502]'
assert_eq "a restart on a slice the run never recorded: its PRD's run" "$(driver_entry 502)" "$RUN5"
assert_eq "route_issues: a slice and its PRD" "$(route_issues 502 | paste -sd' ' -)" "502 500"
assert_eq "route_issues: an issue gh cannot read is still named" "$(route_issues 999 | paste -sd' ' -)" "999"
mkdir -p .stenswf/_runs/coordinate-20991231T000000Z   # a driver run whose record is gone
assert_eq "route_run: a driver run that cannot be read fails, never starts a second run" \
  "$(route_run 502 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir .stenswf/_runs/coordinate-20991231T000000Z
# One newest-first scan for the issue or its PRD: every entry finds the same run.
mkdir -p .stenswf/_runs/coordinate-20990101T000000Z .stenswf/_runs/coordinate-20990102T000000Z
printf '# Run x\n\nphase: intake\nissue: 490\nissues: 491\ngoal: parent 490\n' > .stenswf/_runs/coordinate-20990101T000000Z/state.md
printf '# Run x\n\nphase: intake\nissue: 490\ngoal: parent 490\n' > .stenswf/_runs/coordinate-20990102T000000Z/state.md
assert_eq "route_run on the PRD: the newest run with its goal" "$(route_run 490)" "coordinate-20990102T000000Z"
assert_eq "route_run on its slice, in PRD scope, named by an older run only: the same newest run" "$(route_run 491)" "coordinate-20990102T000000Z"
rm -rf .stenswf/_runs/coordinate-2099010[12]T000000Z
BEFORE=$(ls .stenswf/_runs | grep -c '^coordinate-')
assert_eq "route_run: an issue gh cannot read fails, naming it" "$(route_run 999 2>&1; echo "rc=$?")" \
  "route: cannot read issue #999 to find its PRD"$'\n'"rc=1"
driver_entry 999 >/dev/null
assert_eq "the driver's entry on an issue gh cannot read starts no run" "$(ls .stenswf/_runs | grep -c '^coordinate-')" "$BEFORE"

# --- the PR scope: one precedence rule, in the brief and the route (#126) -----
# env, then the clone's git config, then the global one, then slice.
ENV_BLOCK=$(fenced_bash "prints the line from the scope the driver resolved:" "$ROOT/skills/coordinate/SKILL.md")
ENV_BLOCK=${ENV_BLOCK//\{plugin\}\/scripts\//$ROOT/scripts/}
assert_match "coordinate's brief has the Environment: block" "$ENV_BLOCK" "prScope"
envline() { echo "Environment: STENSWF_PR_SCOPE=$1 (export it at the top of every shell call)"; }
scope_of() { env -u STENSWF_PR_SCOPE "$@" bash -c ". '$ROOT/scripts/route.sh' && _route_scope"; }
assert_eq "nothing set: the brief names slice" "$(env -u STENSWF_PR_SCOPE bash -c "$ENV_BLOCK")" "$(envline slice)"
assert_eq "nothing set: route.sh routes in slice scope" "$(scope_of)" "slice"
git config --global stenswf.prScope prd
assert_eq "global git config prd: the brief names prd" "$(env -u STENSWF_PR_SCOPE bash -c "$ENV_BLOCK")" "$(envline prd)"
assert_eq "global git config prd: route.sh routes in PRD scope" "$(scope_of)" "prd"
git config stenswf.prScope slice
assert_eq "the clone's git config beats the global one" "$(scope_of)" "slice"
git config stenswf.prScope prd; git config --global --unset stenswf.prScope
assert_eq "the clone's git config prd: the brief names prd" "$(env -u STENSWF_PR_SCOPE bash -c "$ENV_BLOCK")" "$(envline prd)"
assert_eq "the clone's git config prd: route.sh routes in PRD scope" "$(scope_of)" "prd"
assert_eq "git config prd, no env: a slice's blocker on the route is routed, as in PRD scope" \
  "$(env -u STENSWF_PR_SCOPE bash -c ". '$ROOT/scripts/route.sh' && route_next 108 '$(env_file "BLOCKED: blocked by #110")' plan-light")" \
  "DISPATCH plan-light 110"
assert_eq "STENSWF_PR_SCOPE=slice beats git config prd: the brief names slice" \
  "$(STENSWF_PR_SCOPE=slice bash -c "$ENV_BLOCK")" "$(envline slice)"
assert_eq "STENSWF_PR_SCOPE=slice beats git config prd: route.sh routes in slice scope" "$(scope_of STENSWF_PR_SCOPE=slice)" "slice"
assert_eq "STENSWF_PR_SCOPE=slice beats git config prd: the blocker hands back, as in slice scope" \
  "$(STENSWF_PR_SCOPE=slice route_next 108 "$(env_file "BLOCKED: blocked by #110")" plan-light)" \
  "HANDBACK blocked $U/108 — blocked by #110: retry /stenswf:coordinate 108 once #110 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
git config --unset stenswf.prScope
assert_eq "an invalid scope: blocked, naming it" "$(STENSWF_PR_SCOPE=repo route_next 108)" \
  "HANDBACK blocked $U/108 — stenswf_config: invalid prScope 'repo'; allowed values: slice prd"
STENSWF_PR_SCOPE=repo driver_entry 108 >/dev/null
assert_eq "the driver's first step stops on an invalid scope, starting no run" \
  "$(ls .stenswf/_runs | grep -c '^coordinate-')" "$BEFORE"
# From here on nothing sets the scope: slice, the default.
unset STENSWF_PR_SCOPE

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
