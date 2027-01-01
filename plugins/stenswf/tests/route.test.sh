#!/usr/bin/env bash
# Behavior tests for the driver's routing module (scripts/route.sh).
#
# route_next <issue> [<envelope-file> <skill>] prints the one action that comes next:
# DISPATCH <skill> <args>, WAIT <what> or HANDBACK <kind> <url>. It runs on
# real git (the sandbox repo, where .stenswf/ lives) and reads GitHub through
# a fake `gh` on PATH that answers from one JSON state file, so a test sets
# the state it needs and reads the action back, as the driver does.
#
# Also here: the lite workers end a tool or environment failure
# `BLOCKED: <reason>`, never `ROUTE_HEAVY`, so the route can tell a failure
# from a re-plan. Their bash blocks are extracted and executed.
#
# Run: bash plugins/stenswf/tests/route.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
# shellcheck source=../scripts/route.sh
source "$ROOT/scripts/route.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# The PR scope comes from stenswf_config prScope: isolate it from the
# developer's own git config. PRD scope until the slice-scope sections, which
# unset it; a test that needs one scope names it.
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = Route Test\n\temail = route@test.invalid\n' > "$GIT_CONFIG_GLOBAL"
export STENSWF_PR_SCOPE=prd
# One owner merge per slice: the route of a PRD without a feature branch. The
# other one is integration*.test.sh's.
export STENSWF_OWNER_REVIEW=slice

. "$HERE/lib/fake-gh.sh"
# The sandbox repo is the driver's checkout; prd_target reads its origin,
# and the driver's first step fetches its default branch.
git init -q --bare "$WORK/sandbox-origin.git" && git remote add origin "$WORK/sandbox-origin.git"
git commit -q --allow-empty -m init && git push -q origin HEAD:master 2>/dev/null
prd 107   # the tracer's PRD lists no slices
issue 108 "slice — AFK" true 107

env_file() { printf '%s\n' "$@" > "$WORK/envelope.txt"; echo "$WORK/envelope.txt"; }
# Under `bash -e`, as a driver may run it, route_next still prints its one line.
under_e() { bash -ec 'source "$1/scripts/route.sh"; route_next "${@:2}"' _ "$ROOT" "$@" 2>/dev/null; }
plan_lite()  { mkdir -p ".stenswf/$1" && echo plan > ".stenswf/$1/plan-light.md"; }
plan_heavy() { mkdir -p ".stenswf/$1" && echo '{"tasks": []}' > ".stenswf/$1/manifest.json"; }
U=https://github.com/o/r/issues

# --- entry ---------------------------------------------------------------------
assert_eq "an unplanned lite AFK slice: plan it with plan-light" "$(route_next 108)" "DISPATCH plan-light 108"
issue 120 "slice — AFK" false 107 "disqualifier: cross-module"
assert_eq "an unplanned slice that is not lite-eligible: plan it with plan" "$(route_next 120)" "DISPATCH plan 120"
issue 121 "slice — HITL" true 107
assert_eq "an unresolved HITL slice goes to the owner" "$(route_next 121)" \
  "HANDBACK blocked $U/121 — HITL slice #121 unresolved: resolve its judgment calls with /stenswf:plan-light 121"
prd 122
assert_eq "a PRD without slices: slice it" "$(route_next 122)" "DISPATCH prd-to-issues 122"
prd 126 bug-brief
assert_eq "a bug brief without slices: slice it, as a PRD" "$(route_next 126)" "DISPATCH prd-to-issues 126"
raw 123
assert_eq "a raw request (no stenswf front-matter): triage it" "$(route_next 123)" "DISPATCH triage-issue 123"
issue 124 "slice — AFK" true 107
mkdir -p .stenswf/124 && echo plan > .stenswf/124/plan-light.md
assert_eq "a slice with a lite plan that has not pushed: ship it with ship-light" "$(route_next 124)" "DISPATCH ship-light 124 @master"
issue 125 "slice — AFK" false 107
mkdir -p .stenswf/125 && echo '{}' > .stenswf/125/manifest.json
assert_eq "a slice with a heavy plan that has not pushed: ship it with ship" "$(route_next 125)" "DISPATCH ship 125 @master"
assert_eq "an issue gh cannot read: stop with the reason" "$(route_next 999 2>/dev/null)" \
  "HANDBACK stopped #999 — cannot read issue #999"

# --- ambiguous and foreign shapes stop, with a one-line reason -------------------
issue 130 "wayfinder" true 107
assert_eq "a wayfinder map: stopped, nothing dispatched" "$(route_next 130)" \
  "HANDBACK stopped $U/130 — #130 is a wayfinder issue; the driver routes requests, PRDs, bug briefs and slices"
issue 131 "wayfinder-ticket" true 107
assert_eq "a wayfinder ticket: stopped" "$(route_next 131)" \
  "HANDBACK stopped $U/131 — #131 is a wayfinder-ticket issue; the driver routes requests, PRDs, bug briefs and slices"
issue 132 "slice — AFK" true 107
mkdir -p .stenswf/132 && echo plan > .stenswf/132/plan-light.md && echo '{}' > .stenswf/132/manifest.json
assert_eq "a slice with both a heavy and a lite plan: stopped" "$(route_next 132)" \
  "HANDBACK stopped $U/132 — slice #132 has both a lite and a heavy plan; keep the one that applies"
issue 133 "epic" true 107
assert_eq "an unrecognised type: stopped" "$(route_next 133)" "HANDBACK stopped $U/133 — no entry rule: #133 has type 'epic'"
# A ROUTE_HEAVY re-route leaves both plans; the driver's run records the
# re-route (coordination-route.md#re-route), so the heavy plan wins there.
issue 150 "slice — AFK" true 107; plan_lite 150; plan_heavy 150
RR="$ROOT/scripts/run-record.sh"
RRUN=$(bash "$RR" run_start coordinate)
C=$(bash "$RR" checkpoint_open "$RRUN" "Re-route #150 to plan and ship
scope >6 tasks" 150)
assert_eq "a re-route opened, not yet applied: both plans still stop" "$(route_next 150)" \
  "HANDBACK stopped $U/150 — slice #150 has both a lite and a heavy plan; keep the one that applies"
bash "$RR" checkpoint_answer "$C" "plan and ship" "Coordinator: a full re-plan fits" >/dev/null
bash "$RR" checkpoint_applied "$C" >/dev/null
assert_eq "after a recorded re-route, re-entry ships the heavy plan" "$(route_next 150)" "DISPATCH ship 150 @master"
assert_eq "another slice's re-route does not count" "$(route_next 132)" \
  "HANDBACK stopped $U/132 — slice #132 has both a lite and a heavy plan; keep the one that applies"
rm -rf ".stenswf/_runs/$RRUN"
for n in 130 131 132 133; do assert_nomatch "#$n: nothing dispatched" "$(route_next $n)" "DISPATCH"; done

# --- NEXT_STEP: the skill's own edge, dispatched as it is -------------------------
assert_eq "NEXT_STEP is dispatched unchanged" \
  "$(route_next 108 "$(env_file "Plan written." "NEXT_STEP: /stenswf:ship-light 108")" plan-light)" "DISPATCH ship-light 108 @master"
assert_eq "NEXT_STEP to any skill, args and all, is dispatched unchanged" \
  "$(route_next 108 "$(env_file "NEXT_STEP: /stenswf:prd-to-issues 7 --dry")" triage-issue)" "DISPATCH prd-to-issues 7 --dry"
assert_eq "trailing blank lines do not hide the last line" \
  "$(route_next 108 "$(env_file "NEXT_STEP: /stenswf:ship-light 108" "" "  ")" plan-light)" "DISPATCH ship-light 108 @master"
PR=https://github.com/o/r/pull/130
jq '.pulls["130"] = {number: 130, url: "https://github.com/o/r/pull/130", state: "OPEN", headRefName: "impl/130-x"}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "PR_OPENED, then NEXT_STEP review-loop: the review-loop / apply-loop pair on that PR" \
  "$(route_next 108 "$(env_file "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")" ship-light)" \
  "DISPATCH review-loop+apply-loop $PR @impl/130-x"

# Evidence lines (reasoning-effects.md#evidence-line) sit above the envelope;
# the terminal line is still the one read.
assert_eq "evidence lines above PR_OPENED and NEXT_STEP: still the loop pair" \
  "$(route_next 108 "$(env_file "Seams: 4 tasks; unowned 0" "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")" ship)" \
  "DISPATCH review-loop+apply-loop $PR @impl/130-x"
assert_eq "evidence lines above a bare NEXT_STEP: dispatched unchanged" \
  "$(route_next 108 "$(env_file "Pre-mortem: 3 recommendations; flipped 0" "Reflection plan: 2 tasks; not zero-context 0; Done-when gaps 0; oversized 0; missing first-read 0; implicit deps 0; ponytail: lean already" "NEXT_STEP: /stenswf:ship 108")" plan)" \
  "DISPATCH ship 108 @master"

# The route checks that the ended skill's envelope repeats the lines its edge
# owes (#139): a missing one is printed and logged, and never changes the route.
# checked <skill> <line>...: route #108 on an envelope of those lines, the
# driver's own issue being #107. Sets OUT, RC, ERR and LOG, one line per entry.
checked() { rm -rf .stenswf/_feedback
  OUT=$(STENSWF_ISSUE=107 STENSWF_TRACE=coordinate-139 route_next 108 "$(env_file "${@:2}")" "$1" 2>"$WORK/err"); RC=$?
  ERR=$(cat "$WORK/err")
  LOG=$(cat .stenswf/_feedback/*.jsonl 2>/dev/null | jq -r '"\(.issue) \(.skill) \(.trace) \(.category) \(.evidence): \(.summary)"'); }
missed() { echo "$1 ended without its evidence line \`$2\`"; }
entry() { echo "108 coordinate coordinate-139 contract_violation $1: $2: $(missed "$@")"; }
RT="Reflection triage: class bug; gaps 0"; PM="Pre-mortem: 3 recommendations; flipped 0"
while IFS='|' read -r s next a b; do
  end="NEXT_STEP: /stenswf:$next"
  checked "$s" "$a" "$b" "$end"; full=$OUT
  assert_eq "$s, then $next: every owed line there, nothing printed or logged" "$ERR$LOG" ""
  assert_eq "$s, then $next: one action line" "$(grep -c . <<<"$OUT")" "1"
  for miss in "$a" ${b:+"$b"}; do
    [ "$miss" = "$a" ] && kept=$b || kept=$a
    p=${miss%%:*}:; checked "$s" "$kept" "$end"
    assert_eq "$s, then $next, without '$p': printed" "$ERR" "route: #108: $(missed "$s" "$p")"
    assert_eq "$s, then $next, without '$p': logged on the worker's issue and the run's trace" "$LOG" "$(entry "$s" "$p")"
    assert_eq "$s, then $next, without '$p': the same route" "$RC $OUT" "0 $full"
  done
done <<EOT
triage-issue|plan-light 108|$RT|
triage-issue|plan 108|$RT|
triage-issue|prd-to-issues 107|$RT|
prd-from-grill-me|prd-to-issues 107|$PM|Reflection 4b: yes; gaps 0
prd-to-issues|plan-light 108|Reflection 5b: 2 slices; gaps 0|
prd-to-issues|plan 108|Reflection 5b: 2 slices; gaps 0|
plan-light|ship-light 108|Reflection plan-light: 2 tasks; gaps 0|
plan|ship 108|$PM|Reflection plan: 2 tasks; gaps 0
ship|review-loop $PR|Seams: 4 tasks; unowned 0|
EOT
checked plan "NEXT_STEP: /stenswf:ship 108"
assert_eq "plan without both its lines: two entries" "$LOG" "$(entry plan Pre-mortem:; entry plan "Reflection plan:")"
# Endings that owe nothing.
while IFS='|' read -r s end; do
  checked "$s" "$end"
  assert_eq "$s ending '$end' owes nothing: silent" "$ERR$LOG" ""
done <<EOT
ship|NEXT_STEP: /stenswf:ship 108
ship-light|NEXT_STEP: /stenswf:review-loop $PR
triage-issue|NEXT_STEP: /stenswf:prd-from-grill-me 108
plan-light|NEXT_STEP: /stenswf:ship 108
plan-light|ROUTE_HEAVY: scope >6 tasks
plan|PARKED: retry policy
review-loop+apply-loop|LOOP_CAPPED $PR 5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
EOT
checked ship "  Seams: 4 tasks; unowned 0" "NEXT_STEP: /stenswf:review-loop $PR"
assert_eq "an indented evidence line counts" "$ERR$LOG" ""
for l in "Seams:  " "I printed Seams: 4 tasks; unowned 0"; do
  checked ship "$l" "NEXT_STEP: /stenswf:review-loop $PR"
  assert_eq "'$l' is no evidence line" "$LOG" "$(entry ship Seams:)"
done
# The driver names the skill it dispatched: without a name the route knows,
# nothing is routed, checked or cleared, and the driver calls again.
echo kept > "$WORK/kept.txt"
for s in "" shipp apply-loop; do
  STENSWF_ROUTE_REPORT="$WORK/kept.txt" checked "$s" "NEXT_STEP: /stenswf:review-loop $PR"
  assert_eq "an envelope with the skill '$s': refused" "$RC $OUT$LOG" "2 "
  assert_match "'$s' refused with the usage" "$ERR" "usage: route_next <issue> [<envelope-file> <skill>]"
done
assert_eq "a refused call leaves the hand-back's report" "$(cat "$WORK/kept.txt")" "kept"
# A log that cannot be written never stops the route.
rm -rf .stenswf/_feedback; : > .stenswf/_feedback
E=$(env_file "NEXT_STEP: /stenswf:ship 108")
assert_eq "no friction log: still routed" "$(route_next 108 "$E" plan 2>"$WORK/err"; echo "rc=$?")" "DISPATCH ship 108 @master"$'\n'"rc=0"
assert_match "no friction log: said so" "$(cat "$WORK/err")" "route: cannot log it"
assert_eq "no friction log, under bash -e: still routed" "$(under_e 108 "$E" plan; echo "rc=$?")" "DISPATCH ship 108 @master"$'\n'"rc=0"
rm .stenswf/_feedback

# --- BATCH_DONE: ship's own NEXT_STEP, dispatched as it is (#111) ---------------
BD="$WORK/batch-envelope.txt"; printf 'BATCH_DONE T30\nNEXT_STEP: /stenswf:ship 108\n' > "$BD"
assert_eq "BATCH_DONE: the next ship worker" "$(route_next 108 "$BD" ship)" "DISPATCH ship 108 @master"
assert_eq "under bash -e, a missing envelope still stops with the reason" "$(under_e 108 "$WORK/nope.txt" plan-light)" \
  "HANDBACK stopped $U/108 — no route for the terminal line: (none)"

# --- the loop pair's outcome, and the checks on the converged head ----------------
# Watch mode (the default) unless a test sets STENSWF_CI_MODE.
unset STENSWF_CI_MODE
H=5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
# pr <head> [<name>:<STATE>[:req]...]: the PR's head and its checks.
pr() { local h=$1 c; shift
  c=$(for x in "$@"; do IFS=: read -r n st r <<<"$x"
    jq -nc --arg n "$n" --arg s "$st" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -sc .)
  jq --arg u "$PR" --arg h "$h" --argjson c "$c" '.pulls[$u | split("/") | last] += {number: ($u | split("/") | last | tonumber),
    url: $u, state: "CLOSED", headRefOid: $h, checks: $c}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
CONV="$WORK/converged.txt"; printf 'LOOP_CONVERGED %s %s\n' "$PR" "$H" > "$CONV"
pr "$H" lint:SUCCESS:req test:IN_PROGRESS:req
assert_eq "LOOP_CONVERGED while a check runs: wait for the checks" "$(route_next 108 "$CONV" review-loop)" "WAIT checks $PR"
pr "$H" lint:SUCCESS:req test:SUCCESS:req docs:SKIPPED
assert_eq "every required check green at the converged head: the merge hand-back" "$(route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
pr "$H" lint:SUCCESS:req test:FAILURE:req e2e:CANCELLED deploy:PENDING
assert_eq "any red check at the converged head: blocked, naming them" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — CI red at $H: test, e2e"
pr "$H" lint:SUCCESS:req test:SKIPPED:req
assert_eq "a required check skipped: nothing confirms it, blocked" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — CI unconfirmed at $H: test: skipped"
pr "$H"
assert_eq "no checks at all, nothing to confirm in watch mode: the merge hand-back, saying so" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK merge $PR — no checks reported at $H"
# Mergeability: GitHub runs no pull_request CI on a conflicting PR and cannot
# merge it, so green or no checks never hand it back for merge.
pr "$H" lint:SUCCESS:req
# The head has not moved since the pair converged, but the threads may have
# (#163 A1): they are read again, whichever way the route got here.
T_NEW='[{"id": 1100, "comments": [{"body": "please rename this"}]}]'
T_LEFT='[{"id": 1100, "comments": [{"body": "x"}, {"body": "no: <!-- stenswf-left-open: out of scope -->"}]}]'
T_DISPUTED='[{"id": 1100, "comments": [{"body": "x"}, {"body": "<!-- stenswf-left-open: y -->"}, {"body": "<!-- stenswf-reraise: ab -->"}]}]'
threads 130 "$T_NEW"
assert_eq "converged and green, but a new review thread is open: the pair again, never merge" \
  "$(route_next 108 "$CONV" review-loop)" "DISPATCH review-loop+apply-loop $PR @impl/130-x"
assert_eq "skip: CI is not read, the threads are" "$(STENSWF_CI_MODE=skip route_next 108 "$CONV" review-loop)" \
  "DISPATCH review-loop+apply-loop $PR @impl/130-x"
threads 130 "$T_DISPUTED"
assert_eq "a disputed thread: the pair again" "$(route_next 108 "$CONV" review-loop)" "DISPATCH review-loop+apply-loop $PR @impl/130-x"
threads 130 "$T_LEFT"
assert_eq "a thread left open on purpose is handled: the merge hand-back, no second pair" \
  "$(route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
threads 130 '[{"id": 1100, "resolved": true, "comments": [{"body": "x"}]}]'
assert_eq "a resolved one too" "$(route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
touch "$WORK/threads-fail"
assert_eq "threads that cannot be read: blocked, never taken for none" "$(route_next 108 "$CONV" review-loop 2>/dev/null)" \
  "HANDBACK blocked $PR — cannot read the review threads at $H"
rm "$WORK/threads-fail"; threads 130 '[]'
set_pr() { jq --arg u "${PR##*/}" ".pulls[\$u] |= ($1)" "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
set_pr '.mergeable = "CONFLICTING" | .baseRefName = "master" | .headRefName = "impl/107-dark-mode"'
assert_eq "green checks on a PR that conflicts with its base: blocked, naming the fix, never merge" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — the PR conflicts with master: merge origin/master into impl/107-dark-mode, push, then re-run the driver"
pr "$H"
assert_eq "no checks on a conflicting PR (its CI never ran): blocked, never merge" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — the PR conflicts with master: merge origin/master into impl/107-dark-mode, push, then re-run the driver"
assert_eq "skip: a conflicting PR is blocked too" "$(STENSWF_CI_MODE=skip route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — the PR conflicts with master: merge origin/master into impl/107-dark-mode, push, then re-run the driver"
pr "$H" lint:SUCCESS:req
set_pr '.mergeable = "MERGEABLE"'
assert_eq "green checks on a mergeable PR: the merge hand-back" "$(route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
export STENSWF_MERGEABLE_WAIT=0
CI_READS=4   # before the merge check does, the checks read the PR three times and the threads' test once
echo $((CI_READS + 2)) > "$WORK/mergeable-unknown"
assert_eq "mergeability not computed yet (UNKNOWN): read again, then the merge hand-back" "$(route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
assert_eq "the reads again used the UNKNOWN answers up" "$(cat "$WORK/mergeable-unknown")" "0"
echo $((CI_READS + 3)) > "$WORK/mergeable-unknown"
assert_eq "mergeability still UNKNOWN after the last read: blocked, never merge" "$(route_next 108 "$CONV" review-loop)" \
  "HANDBACK blocked $PR — GitHub has not said whether the PR conflicts with its base (mergeable: UNKNOWN); re-run the driver"
rm "$WORK/mergeable-unknown"; set_pr 'del(.mergeable, .baseRefName, .headRefName)'
pr 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb lint:SUCCESS:req
assert_eq "the head moved past the converged SHA: run the pair again" "$(route_next 108 "$CONV" review-loop)" \
  "DISPATCH review-loop+apply-loop $PR @impl/130-x"
pr "$H" lint:SUCCESS:req
touch "$WORK/push-during-checks"
assert_eq "a push lands while the checks are read: the newer head's checks never count, the pair runs again" \
  "$(route_next 108 "$CONV" review-loop)" "DISPATCH review-loop+apply-loop $PR @impl/130-x"
rm "$WORK/push-during-checks"
pr "$H" lint:SUCCESS:req
printf 'HTTP 200 but not JSON\n' > "$WORK/checks-raw"
assert_eq "malformed check output with exit 0: blocked, never merge" "$(route_next 108 "$CONV" review-loop 2>/dev/null)" \
  "HANDBACK blocked $PR — CI unknown at $H: forge: GitHub's answer for commits/$H/check-runs?filter=latest is not the list expected"
rm "$WORK/checks-raw"
assert_eq "an unreadable PR: blocked, with the reason" \
  "$(route_next 108 "$(env_file "LOOP_CONVERGED https://github.com/o/r/pull/404 $H")" review-loop 2>/dev/null)" \
  "HANDBACK blocked https://github.com/o/r/pull/404 — CI unknown at $H: gh: Not Found (HTTP 404)"
# final-only: apply-loop, the writer, watched the deferred checks; its outcome
# line comes before the reviewer's terminal line in the envelope.
pr "$H" lint:SUCCESS:req
assert_eq "final-only: the writer's deferred job missing: blocked, quoting it" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$(env_file "CI: ci-unconfirmed $H actionlint: missing" "LOOP_CONVERGED $PR $H")" review-loop)" \
  "HANDBACK blocked $PR — the writer's final checks: ci-unconfirmed $H actionlint: missing"
# evidence <pr-number> <sha> <outcome line>: a final-only verification kept
# for that PR and head (final_checks_save, scripts/pr-threads.sh).
evidence() { mkdir -p .stenswf/_checks && printf '%s %s final-only %s\n' "$1" "$2" "$3" > ".stenswf/_checks/$1"; }
assert_eq "final-only: no outcome from the writer, none kept: the driver regenerates it" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$CONV" review-loop)" "VERIFY $PR $H"
evidence 130 "$H" "ci-green $H"
assert_eq "final-only: the kept verification, green at this head: the merge hand-back" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR"
rm -rf .stenswf/_checks
assert_eq "final-only: the writer's checks green at this head: the merge hand-back" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$(env_file "ci-green $H" "LOOP_CONVERGED $PR $H")" review-loop)" "HANDBACK merge $PR"
pr "$H" lint:FAILURE:req
assert_eq "skip: CI is left to the caller, said so, and not read" \
  "$(STENSWF_CI_MODE=skip route_next 108 "$CONV" review-loop)" "HANDBACK merge $PR — CI not checked: ciMode=skip leaves it to the caller"
assert_eq "LOOP_CAPPED: capped, to the owner" "$(route_next 108 "$(env_file "LOOP_CAPPED $PR $H")" review-loop)" "HANDBACK capped $PR"
assert_eq "CI_BLOCKER, as a shipper ends it: blocked, to the owner" \
  "$(route_next 108 "$(env_file "Posted CI_BLOCKER (ship-light cap reached) on the PR." "CI_BLOCKER $PR $H")" ship-light)" "HANDBACK blocked $PR"
assert_eq "an older CI_BLOCKER with no head: the same" "$(route_next 108 "$(env_file "CI_BLOCKER $PR")" ship-light)" "HANDBACK blocked $PR"
assert_match "apply-loop puts final_checks' outcome line in its summary as printed" \
  "$(tr -s '[:space:]' ' ' < "$ROOT/skills/apply-loop/SKILL.md")" "put its outcome line, as printed, in the summary"
for f in references/pr-ci-merge.md skills/ship-light/SKILL.md; do
  assert_match "$f: CI_BLOCKER ends the turn" "$(tr -s '[:space:]' ' ' < "$ROOT/$f")" 'after `CI_BLOCKER`, run `run_close "$RUN"` and end with it'
done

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
# The driver's first step, run as written: it finds its run or starts one and
# records the route's issues, so a restart on any of them keeps the run.
driver_entry() { local b
  b=$(awk '/^## Driver/ { d = 1 } d && $0 == "   ```bash" { on = 1; next } on && $0 == "   ```" { exit } on { print substr($0, 4) }' \
    "$ROOT/skills/coordinate/SKILL.md")
  b=${b//<issue>/$1}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}
  bash -c "$b"$'\n''echo "$RUN"' 2>/dev/null | tail -n1; }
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

# --- unattended: a park holds back its slice and what depends on it -----------------
# The driver parks a worker's human-tier checkpoint with the block
# coordination-route.md#unattended gives, replayed. PRD 500: 502 waits for
# 501, 503 for 502 (transitively for 501); 504 is independent.
unset STENSWF_UNATTENDED
PARK_BLOCK=$(given "$(fenced_bash "comment to a file and post it on the checkpoint's issue, keyed by its ID:" "$ROOT/references/coordination-route.md")" RUN)
assert_match "the route reference has the park block" "$PARK_BLOCK" "run_effect"
prd 500
issue 501 "slice — AFK" true 500; issue 502 "slice — AFK" true 500 "blocked_by: 501"
issue 503 "slice — AFK" true 500 "blocked_by: 502"; issue 504 "slice — AFK" true 500
set_issue 500 '.sub_issues = [501, 502, 503, 504]'
DRUN=$(bash "$RR" run_start coordinate)
# park <issue> <worker skill>: the worker's open checkpoint on <issue>, parked by the driver.
park() { local w c f b
  w=$(bash "$RR" run_start "$2"); c=$(bash "$RR" checkpoint_open "$w" "Which retention period?" "$1")
  f=$(mktemp); printf 'Which retention period?\n\nDECISION_NEEDED\nDecision:       Which retention period?\n' > "$f"
  b=${PARK_BLOCK//\{plugin\}\/scripts/$ROOT/scripts}; b=${b//\{plugin\}\/skills\/visual-pr/$ROOT/skills/visual-pr}; b=${b//<checkpoint-id>/$c}; b=${b//<issue>/$1}; b=${b//<comment-file>/$f}
  RUN=$DRUN bash -c "$b" >/dev/null 2>&1; rm -f "$f"
  printf '%s\n' "$c"; }
unattended() { STENSWF_UNATTENDED=1 route_next "$@"; }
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

# --- review findings on #118 ------------------------------------------------------
# A planner whose run is still open has not finished: its plan may predate
# its plan review. Re-entry resumes the planner, never ships its draft.
mkrun() { mkdir -p ".stenswf/_runs/$1"; printf '# Run x\n\nphase: %s\nissue: %s\n' "$2" "$3" > ".stenswf/_runs/$1/state.md"; }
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
HA=5a01aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; HB=5b02bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
PA=https://github.com/o/r/pull/611; PB=https://github.com/o/r/pull/612
# converged <pr> <head> [<check>:<STATE>...]: the pair converged on <head>, with those checks.
converged() { local n=$1 h=$2 c; shift 2
  c=$(for x in "$@"; do jq -nc --arg n "${x%%:*}" --arg s "${x#*:}" '{name: $n, state: $s, required: true}'; done | jq -sc .)
  jq --arg n "$n" --arg m "reviewer loop: nothing more to say

<!-- stenswf-converged: $h -->" --argjson c "$c" '.pulls[$n].comments = [{body: $m}] | .pulls[$n].checks = $c' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }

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

# --- slice scope: the PRD capstone, once every slice is closed (#126) ------------
# Slice PRs close only their slice, so the PRD stays open: the driver routes
# the capstone review, then apply. Its cleanup PR gets the pair and the
# checks like any PR; a capstone that finds nothing closes the PRD: done.
# The capstone reviews merged code: a review counts only for this PRD, from
# its prd_base_sha, at a commit that holds every merged slice PR (#126
# review, finding 3). Real commits stand in for the merges.
B650=$(git rev-parse HEAD); git commit -q --allow-empty -m "merge #651"; M651=$(git rev-parse HEAD)
prd 650; set_issue 650 ".body |= sub(\"class: capability\"; \"class: capability\\nprd_base_sha: $B650\")"
issue 651 "slice — AFK" true 650; issue 652 "slice — AFK" true 650; set_issue 650 '.sub_issues = [651, 652]'
mergedpr 6510 651 "$M651"; set_issue 652 '.state = "closed" | .state_reason = "not_planned"'
# capstone <reviewed-at> [<for>]: the capstone review on disk.
capstone() { mkdir -p .stenswf/650/review
  printf '<prd-review for="#%s" reviewed-at="%s" base="%s">\n<summary>s</summary>\n<counts>critical: 0 | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' \
    "${2:-650}" "$1" "$B650" > .stenswf/650/review/prd-review.xml; }
cap() { STENSWF_ROUTE_ENTRY=650 route_next "$@"; }
assert_eq "every slice closed, the PRD open, no capstone review yet: review it" "$(cap 650)" "DISPATCH review 650"
assert_eq "the same from a closed slice of the driven PRD" "$(cap 651)" "DISPATCH review 650"
REVIEWED=$(tr -s '[:space:]' ' ' < "$ROOT/skills/review/prd.md" | grep -oE '`NEXT_STEP: /stenswf:apply [$]ARGUMENTS`' | head -1 | tr -d '`')
assert_eq "the capstone review's coordinated end is found" "$REVIEWED" 'NEXT_STEP: /stenswf:apply $ARGUMENTS'
assert_eq "its end, replayed: apply" "$(cap 650 "$(env_file "${REVIEWED//\$ARGUMENTS/650}")" review)" "DISPATCH apply 650 @master"
capstone "$M651"
assert_eq "a fresh capstone review on disk: apply it" "$(cap 650)" "DISPATCH apply 650 @master"
capstone "$B650"
assert_eq "a review from before a slice PR merged: review again" "$(cap 650)" "DISPATCH review 650"
capstone "$M651" 640
assert_eq "a review of another PRD: review again" "$(cap 650)" "DISPATCH review 650"
capstone "$M651"
APPLY_CLOSE=$(between '^## Short-circuit: zero findings' "$ROOT/skills/apply/prd.md" '^## Phase 1' | tr -s '[:space:]' ' ')
assert_match "apply checks the review is still fresh right before it closes the PRD" "$APPLY_CLOSE" \
  'bash "{plugin}/scripts/delivery.sh" capstone_fresh "$ARGUMENTS" .stenswf/$ARGUMENTS/review/prd-review.xml'
assert_match "and a stale one ends BLOCKED, so the driver reviews again" "$APPLY_CLOSE" '`BLOCKED: capstone review is stale;'
# A failed comment or close stops the zero-findings sequence before the PRD
# state is archived. The comment-and-close block runs as written against a
# stub run-record.sh (whose path holds a space) that fails the named effect.
CLOSE_FX=$(awk '/^   ```bash$/ { n++; if (n == 1) { on = 1; next } } on && /^   ```$/ { exit } on' "$ROOT/skills/apply/prd.md")
CLOSE_FX=${CLOSE_FX//\/tmp\//$WORK/}; CLOSE_FX=$(given "$CLOSE_FX" RUN)
assert_match "apply's comment-and-close block is found" "$CLOSE_FX" 'issue_close "$ARGUMENTS" completed'
STUB="$WORK/stub plugin"; mkdir -p "$STUB/scripts"
printf '%s\n' 'case " $* " in *" $STUB_FAIL "*) exit 1 ;; esac; echo "$4" >> "$STUB_LOG"' > "$STUB/scripts/run-record.sh"
for fx in issue_comment issue_close; do
  : > "$WORK/fx.log"
  OUT=$(cd "$WORK" && STUB_FAIL=$fx STUB_LOG="$WORK/fx.log" ARGUMENTS=651 bash -c "${CLOSE_FX//\{plugin\}/\$1}" _ "$STUB" 2>&1; echo "rc=$?")
  assert_match "a failed $fx stops apply before the archive" "$OUT" "nothing archived"
  assert_match "…with a failing exit" "$OUT" "rc=1"
done
OUT=$(cd "$WORK" && STUB_FAIL=none STUB_LOG="$WORK/fx.log" ARGUMENTS=651 bash -c "${CLOSE_FX//\{plugin\}/\$1}" _ "$STUB" 2>&1; echo "rc=$?")
assert_eq "both effects succeeding: apply goes on to the archive" "$OUT" "rc=0"
assert_match "the archive step waits for both effects" "$APPLY_CLOSE" "Archive, only once both effects succeeded"
mkrun review-20261210T000000Z step-4 650
assert_eq "a capstone review whose run is still open: resume it" "$(cap 650)" "DISPATCH review 650"
rm -rf .stenswf/_runs/review-20261210T000000Z; mkrun apply-20261210T000000Z phase-2 650
assert_eq "an apply whose run is still open: resume it" "$(cap 650)" "DISPATCH apply 650 @master"
capstone "$B650"
assert_eq "an apply whose run is still open, its review stale: review again first, never apply stale findings" \
  "$(cap 650)" "DISPATCH review 650"
capstone "$M651"
rm -rf .stenswf/_runs/apply-20261210T000000Z
APPLIED=$(awk '/^## Coordinated end/ { on = 1 } on' "$ROOT/skills/apply/prd.md" | tr -s '[:space:]' ' ')
assert_match "apply's coordinated end with a cleanup PR: PR_OPENED, then review" "$APPLIED" \
  '`PR_OPENED <pr-url>`, then `NEXT_STEP: /stenswf:review-loop <pr-url>`'
PC=https://github.com/o/r/pull/655; HC=5c55555555555555555555555555555555555555
jq --arg h "$HC" '.pulls["655"] = {number: 655, url: "https://github.com/o/r/pull/655", state: "OPEN", headRefName: "prd/650-cleanup",
  baseRefName: "master", headRefOid: $h, closingIssuesReferences: [{number: 650}], comments: [], checks: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "apply's end, replayed: the pair on the cleanup PR" \
  "$(cap 650 "$(env_file "PR_OPENED $PC" "NEXT_STEP: /stenswf:review-loop $PC")" apply)" "DISPATCH review-loop+apply-loop $PC @prd/650-cleanup"
assert_eq "re-entry with the cleanup PR open: its pair" "$(cap 650)" "DISPATCH review-loop+apply-loop $PC @prd/650-cleanup"
converged 655 "$HC" test:IN_PROGRESS
assert_eq "the cleanup PR converged, its checks running: wait" "$(cap 650)" "WAIT checks $PC"
converged 655 "$HC" test:SUCCESS
assert_eq "the cleanup PR converged and green: its merge hand-back" "$(cap 650 "$(env_file "LOOP_CONVERGED $PC $HC")" review-loop)" "HANDBACK merge $PC"
assert_eq "LOOP_CAPPED on the cleanup PR: settled like any PR" "$(cap 650 "$(env_file "LOOP_CAPPED $PC $HC")" review-loop)" "SETTLE $PC $HC capped"
dropr 655
DONE_LINE=$(awk '/^## Coordinated end/ { on = 1 } on' "$ROOT/skills/apply/prd.md" | tr -s '[:space:]' ' ' | grep -oE '`DONE: [^`]*`' | tr -d '`')
assert_match "apply's coordinated zero-findings end is found" "$DONE_LINE" "DONE: #"
DONE_LINE=${DONE_LINE//\$ARGUMENTS/650}
assert_eq "its end, replayed: done" "$(cap 650 "$(env_file "$DONE_LINE")" apply)" "HANDBACK done $U/650 — ${DONE_LINE#DONE: }"
set_issue 650 '.state = "closed" | .state_reason = "completed"'
assert_eq "re-entry once the PRD is closed (a clean capstone, or a merged cleanup PR): done" "$(cap 650)" \
  "HANDBACK done $U/650 — #650 is closed, and every slice of it"
assert_eq "in PRD scope the capstone is still never routed" "$(STENSWF_PR_SCOPE=prd route_next 650 2>/dev/null | grep -cE '^DISPATCH (review|apply) ')" "0"

# A bug brief gets the capstone by evidence, never by count (#130): when a
# delivered slice's PR lacks thermo. When every one ran it, once its slices
# merged the driver closes it (CLOSE), then routes it again: done.
prd 660 bug-brief; issue 661 "slice — AFK" true 660; set_issue 660 '.sub_issues = [661]'
bb() { STENSWF_ROUTE_ENTRY=660 route_next "$@"; }
# Closing it claims the slice was delivered: it needs the merged PR that
# closed it. Dependencies still count a slice closed by hand as met.
set_issue 661 '.state = "closed" | .state_reason = "completed"'
assert_eq "a one-slice bug brief, its slice closed as completed by hand, no merged PR: blocked, never closed" "$(bb 660)" \
  "HANDBACK blocked $U/660 — every slice of bug brief #660 is closed, but #661 has no merged PR (closed by hand): close #660 yourself, or link the PR that delivered it"
mergedpr 6610 661 5e61eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
assert_eq "a one-slice bug brief whose PR has no thermo marker: the capstone" "$(bb 660)" "DISPATCH review 660"
marked 6610 "deepening rubric thermo"
assert_eq "a one-slice bug brief whose PR ran thermo: close it, naming the merged PR" "$(bb 660)" \
  "CLOSE 660 — every slice of bug brief #660 has merged: #661 by https://github.com/o/r/pull/6610"
assert_eq "the same after the slice's pair converged" "$(bb 661 "$(env_file "BLOCKED: blocked by #662")" plan-light)" \
  "CLOSE 660 — every slice of bug brief #660 has merged: #661 by https://github.com/o/r/pull/6610"
assert_eq "capstone_due: its one PR ran thermo: none" "$(capstone_due 660)" "no"
CLOSE_BLOCK=$(between '^   - `CLOSE <N>' "$ROOT/skills/coordinate/SKILL.md" '^   - `HANDBACK')
assert_match "coordinate's CLOSE block comments first" "$CLOSE_BLOCK" 'bash "{plugin}/scripts/run-record.sh" run_effect "$RUN" issue_comment "close-<N>" <N>'
assert_match "and closes only once the comment is on the issue" "$CLOSE_BLOCK" '&& bash "{plugin}/scripts/run-record.sh" run_effect "$RUN" issue_close <N> completed'
set_issue 660 '.state = "closed" | .state_reason = "completed"'
assert_eq "routed again once closed: done" "$(bb 660)" "HANDBACK done $U/660 — #660 is closed, and every slice of it"
set_issue 660 '.state = "open" | .state_reason = null'
touch "$WORK/comments-fail"
assert_eq "its PR's marker cannot be read at route time: the capstone" "$(bb 660)" "DISPATCH review 660"
rm -f "$WORK/comments-fail"
# The defect of #137: A's PR is reviewed while B is open, so it defers thermo
# to the capstone; A merges; B is closed as not planned or as a duplicate.
# The count drops to one, but the end reads the evidence: A lacks thermo.
issue 662 "slice — AFK" true 660; set_issue 660 '.sub_issues = [661, 662]'
set_issue 661 '.state = "open" | .state_reason = null'
assert_eq "A reviewed while B is open: thermo waits for the capstone" "$(STENSWF_PR_SCOPE=slice thermo_waits 660 no)" "yes"
set_issue 661 '.state = "closed" | .state_reason = "completed"'; marked 6610 "deepening rubric"
for why in not_planned duplicate; do
  set_issue 662 ".state = \"closed\" | .state_reason = \"$why\""
  assert_eq "A deferred thermo, B closed as $why: the capstone, never a lost thermo" "$(bb 660)" "DISPATCH review 660"
done
marked 6610 "deepening rubric thermo"; set_issue 662 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "capstone_due: every delivered PR ran thermo: none" "$(capstone_due 660)" "no"
assert_eq "a two-slice bug brief, one closed as not planned, A ran thermo: no capstone; blocked, for the owner to close it" "$(bb 660)" \
  "HANDBACK blocked $U/660 — every slice of bug brief #660 is closed, #662 as not planned: close #660 by hand"
assert_eq "in PRD scope a bug brief is never closed by the driver" "$(STENSWF_PR_SCOPE=prd route_next 660 2>/dev/null | grep -c '^CLOSE')" "0"
set_issue 661 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "every slice closed as not planned: nothing delivered, the owner's call" "$(bb 660)" \
  "HANDBACK blocked $U/660 — every slice of bug brief #660 is closed, #661, #662 as not planned: close #660 by hand"
set_issue 661 '.state = "closed" | .state_reason = "completed"'
# A slice added after an earlier slice PR ran thermo: its own PR counted two
# and deferred thermo, so the end runs it.
issue 663 "slice — AFK" true 660; set_issue 660 '.sub_issues = [661, 662, 663]'
assert_eq "a slice added later: its review defers thermo" "$(STENSWF_PR_SCOPE=slice thermo_waits 660 no)" "yes"
mergedpr 6630 663 5e63eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee; marked 6630 "deepening rubric"
assert_eq "…and once it merged, the end runs thermo" "$(bb 660)" "DISPATCH review 660"
set_issue 663 '.state = "closed" | .state_reason = "not_planned"'
# The bug-brief skills' Step 1 iterates only the children that count
# (delivery_eligible), and stops when none does.
for sk in review apply; do
  B=$(between '^## Step 1' "$ROOT/skills/$sk/bug-brief.md" '^## Step 2' | awk '/^```bash$/ { on = 1; next } on && /^```$/ { exit } on')
  OUT=$(ARGUMENTS=660 bash -c "${B//\{plugin\}\/scripts\//$ROOT/scripts/}" 2>&1)
  assert_nomatch "$sk bug-brief: the child closed as not planned is never iterated" "$OUT" "662"
  set_issue 661 '.state = "closed" | .state_reason = "not_planned"'
  OUT=$(ARGUMENTS=660 bash -c "${B//\{plugin\}\/scripts\//$ROOT/scripts/}" 2>&1; echo "rc=$?")
  assert_match "$sk bug-brief: no child that counts: it stops" "$OUT" "stopped: no eligible child of #660; close it by hand."
  assert_match "…failing" "$OUT" "rc=1"
  set_issue 661 '.state = "closed" | .state_reason = "completed"'
done
assert_match "review bug-brief: the child that counts is iterated" \
  "$(ARGUMENTS=660 bash -c "$(between '^## Step 1' "$ROOT/skills/review/bug-brief.md" '^## Step 2' | awk '/^```bash$/ { on = 1; next } on && /^```$/ { exit } on' | sed "s#{plugin}/scripts/#$ROOT/scripts/#")" 2>&1)" "CHILDREN=661"

# A bug brief whose delivered PRs lack thermo gets the capstone, exactly as a
# PRD (#130): thermo runs once, at the end of the delivery.
B665=$(git rev-parse HEAD); git commit -q --allow-empty -m "merge #666"; M666=$(git rev-parse HEAD)
git commit -q --allow-empty -m "merge #667"; M667=$(git rev-parse HEAD)
prd 665 bug-brief; set_issue 665 ".body |= sub(\"class: capability\"; \"class: bug-brief\\nprd_base_sha: $B665\")"
issue 666 "slice — AFK" true 665; issue 667 "slice — AFK" true 665; set_issue 665 '.sub_issues = [666, 667]'
bb2() { STENSWF_ROUTE_ENTRY=665 route_next "$@"; }
assert_eq "capstone_due: nothing delivered yet: none" "$(capstone_due 665)" "no"
mergedpr 6660 666 "$M666"; mergedpr 6670 667 "$M667"; marked 6660 thermo; marked 6670 thermo
assert_eq "a two-slice bug brief, both slice PRs ran thermo: the light path" "$(bb2 665)" \
  "CLOSE 665 — every slice of bug brief #665 has merged: #666 by https://github.com/o/r/pull/6660, #667 by https://github.com/o/r/pull/6670"
mkdir -p .stenswf/665/review/prd-review.xml   # a review that cannot be read: grep exits 2 for every user, root included
assert_eq "a capstone review that cannot be read: blocked, never CLOSE without its findings" "$(bb2 665 2>/dev/null)" \
  "HANDBACK blocked $U/665 — cannot tell whether bug brief #665 gets the capstone"
rm -rf .stenswf/665/review
marked 6660 "deepening rubric"; marked 6670 "deepening rubric"
assert_eq "a two-slice bug brief whose slice PRs deferred thermo, every slice merged: its capstone review, never CLOSE" "$(bb2 665)" "DISPATCH review 665"
assert_eq "capstone_due from the route's observation" "$(capstone_due 665 "$(delivery_state 665)")" "yes"
mkdir -p .stenswf/665/review
printf '<prd-review for="#665" reviewed-at="%s" base="%s">\n<summary>s</summary>\n<counts>critical: 0 | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' \
  "$M666" "$B665" > .stenswf/665/review/prd-review.xml
assert_eq "a capstone review from before the last slice merged: review again" "$(bb2 665)" "DISPATCH review 665"
sed -i.bak "s/reviewed-at=\"$M666\"/reviewed-at=\"$M667\"/" .stenswf/665/review/prd-review.xml
assert_eq "a fresh capstone review on disk: apply it" "$(bb2 665)" "DISPATCH apply 665 @master"
# The capstone's thermo block (review/prd.md, Axis 3), run as written. A
# re-review whose prior review is fresh for the delivered slices skips it; a
# changed delivery runs it on the whole delivered patch.
THERMO_BLOCK=$(between '^[*][*]Thermo subagent pass' "$ROOT/skills/review/prd.md" '^- Empty' \
  | awk '/^```bash$/ { on = 1; next } on && /^```$/ { exit } on')
thermo_block() { local b=${THERMO_BLOCK//\/tmp\//$WORK/}
  b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}; b=${b//<the PRD_BASE Step 2 printed>/$B665}; b=${b//<the REVIEW_SHA Step 2 printed>/$M667}
  ARGUMENTS=665 bash -c "$b" 2>&1 | tail -1; }
assert_eq "a repeat capstone review over the same delivery: thermo skipped" "$(thermo_block)" "THERMO=prior THERMO_DIFF=$WORK/prd-665-thermo.patch"
sed -i.bak "s/reviewed-at=\"$M667\"/reviewed-at=\"$M666\"/" .stenswf/665/review/prd-review.xml
assert_eq "a slice merged since the prior review: thermo runs" "$(thermo_block)" "THERMO=thermo THERMO_DIFF=$WORK/prd-665-thermo.patch"
assert_match "…on the whole delivered patch, whatever delta the axes review" "$THERMO_BLOCK" 'git diff "$PRD_BASE..$REVIEW_SHA" > "$THERMO_DIFF"'
rm .stenswf/665/review/prd-review.xml
assert_eq "no prior review: thermo runs" "$(thermo_block)" "THERMO=thermo THERMO_DIFF=$WORK/prd-665-thermo.patch"
jq '.pulls["6670"].comments = [{body: "x\n\n<!-- stenswf-specialists: 5e61eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee thermo -->"}]' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
set_issue 666 '.state = "closed" | .state_reason = "not_planned"'
touch "$WORK/comments-fail"
assert_eq "one slice PR whose marker cannot be read: thermo runs" "$(thermo_block)" "THERMO=thermo THERMO_DIFF=$WORK/prd-665-thermo.patch"
rm -f "$WORK/comments-fail"
assert_eq "one slice PR that ran thermo: the capstone skips it" "$(thermo_block)" "THERMO= THERMO_DIFF=$WORK/prd-665-thermo.patch"
set_issue 666 '.state = "closed" | .state_reason = "completed"'
printf '<prd-review for="#665" reviewed-at="%s" base="%s">\n<summary>s</summary>\n<counts>critical: 0 | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' \
  "$M667" "$B665" > .stenswf/665/review/prd-review.xml
assert_eq "the capstone review's end, replayed: apply" "$(bb2 665 "$(env_file "NEXT_STEP: /stenswf:apply 665")" review)" "DISPATCH apply 665 @master"
PB=https://github.com/o/r/pull/668; HB=5c68888888888888888888888888888888888888
jq --arg h "$HB" '.pulls["668"] = {number: 668, url: "https://github.com/o/r/pull/668", state: "OPEN", headRefName: "prd/665-cleanup",
  baseRefName: "master", headRefOid: $h, closingIssuesReferences: [{number: 665}], comments: [], checks: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "its open cleanup PR: the pair" "$(bb2 665)" "DISPATCH review-loop+apply-loop $PB @prd/665-cleanup"
converged 668 "$HB" test:SUCCESS
assert_eq "the cleanup PR converged and green: its merge hand-back" "$(bb2 665)" "HANDBACK merge $PB"
dropr 668; set_issue 665 '.state = "closed" | .state_reason = "completed"'
assert_eq "closed by the capstone: done" "$(bb2 665)" "HANDBACK done $U/665 — #665 is closed, and every slice of it"
issue 669 "slice — AFK" true 665; set_issue 669 '.state = "closed" | .state_reason = "not_planned"'
set_issue 665 '.state = "open" | .state_reason = null | .sub_issues = [666, 667, 669]'
assert_eq "a third slice, not planned: #666's PR still lacks thermo, still the capstone" "$(bb2 665)" "DISPATCH apply 665 @master"
rm -rf .stenswf/665

# A started capstone stays required (#137 review): a brief that entered the
# capstone because a marker could not be read stays in it once the marker
# reads thermo, until its review is consumed; a stale review is reviewed
# again, never applied. A brief that never entered it keeps the light flow.
B675=$(git rev-parse HEAD); git commit -q --allow-empty -m "merge #676"; M676=$(git rev-parse HEAD)
prd 675 bug-brief; set_issue 675 ".body |= sub(\"class: capability\"; \"class: bug-brief\\nprd_base_sha: $B675\")"
issue 676 "slice — AFK" true 675; set_issue 675 '.sub_issues = [676]'
mergedpr 6760 676 "$M676"; marked 6760 "deepening rubric thermo"
bb3() { STENSWF_ROUTE_ENTRY=675 route_next "$@"; }
touch "$WORK/comments-fail"
assert_eq "recovery: its slice PR's marker cannot be read: the capstone review" "$(bb3 675)" "DISPATCH review 675"
rm -f "$WORK/comments-fail"
mkdir -p .stenswf/675/review
printf '<prd-review for="#675" reviewed-at="%s" base="%s">\n<summary>s</summary>\n<counts>critical: 0 | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' \
  "$M676" "$B675" > .stenswf/675/review/prd-review.xml
assert_eq "recovery: the marker now reads thermo, a fresh capstone review on disk: apply it, never CLOSE" "$(bb3 675)" "DISPATCH apply 675 @master"
MODE=$(fenced_bash 'Then decide the mode, once the gate passed:' "$ROOT/skills/apply/bug-brief.md")
assert_eq "recovery: a direct apply on the brief stays in the capstone" \
  "$(ARGUMENTS=675 bash -c "${MODE//\{plugin\}\/scripts\//$ROOT/scripts/}" 2>&1)" "capstone: yes"
sed -i.bak "s/reviewed-at=\"$M676\"/reviewed-at=\"$B675\"/" .stenswf/675/review/prd-review.xml
assert_eq "recovery: a stale capstone review: reviewed again, never applied, never CLOSE" "$(bb3 675)" "DISPATCH review 675"
rm -rf .stenswf/675/review
assert_eq "no capstone artifact, every slice PR marked thermo: CLOSE as before" "$(bb3 675)" \
  "CLOSE 675 — every slice of bug brief #675 has merged: #676 by https://github.com/o/r/pull/6760"
assert_eq "…and a direct apply runs on the children" \
  "$(ARGUMENTS=675 bash -c "${MODE//\{plugin\}\/scripts\//$ROOT/scripts/}" 2>&1)" "capstone: no"
rm -rf .stenswf/675

# --- the lite workers end tool failures BLOCKED, never ROUTE_HEAVY -----------------
# Each block runs as the skill runs it, from the repo root, with the scripts
# path made absolute and /tmp moved into the work directory.
SL="$ROOT/skills/ship-light/SKILL.md"; PL="$ROOT/skills/plan-light/SKILL.md"
# The indented bash block of the list item starting with $1.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
run_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}   # /tmp first: $ROOT may be under /tmp
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1) | awk 'NF { l = $0 } END { print l }'; }
SHIP="$WORK/ship"
git init -q -b master "$SHIP" && git -C "$SHIP" commit -q --allow-empty -m init
git clone -q --bare "$SHIP" "$WORK/origin.git" && git -C "$SHIP" remote add origin "$WORK/origin.git"
BRANCH_BLOCK=$(item_bash "- Branch off default" "$SL")
set_issue 108 '.title = "Route test"'
assert_match "ship-light's branch block is found" "$BRANCH_BLOCK" 'git checkout -b "$BR"'
: > "$WORK/default-branch"
assert_eq "ship-light: an unresolved default branch ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: could not resolve default branch"
echo master > "$WORK/default-branch"; git -C "$SHIP" branch impl/108-route-test
assert_match "ship-light: a failed branch creation ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: branch creation failed"
GATE_BLOCK=$(given "$(fenced_bash "## Phase 1 exit gate — HARD INVARIANT" "$SL")" BR DEFAULT)
# replay <issue> <skill> <output>: a worker's output through route_next, as the driver passes it.
replay() { printf '%s\n' "$3" > "$WORK/replay.txt"; route_next "$1" "$WORK/replay.txt" "$2"; }
# The whole output of a block, run as run_block runs it.
out_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}; b=${b//@SPACED@/$WORK/plug in}
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1); }
assert_eq "ship-light: a failed phase-1 gate, replayed, hands back blocked (its hint comes first)" \
  "$(replay 108 ship-light "$(out_block "$GATE_BLOCK" BR=impl/108-route-test DEFAULT=master)")" \
  "HANDBACK blocked $U/108 — phase 1 gate failed (on=master, ahead=0) — recover with the command above"
PUSH_BLOCK=$(given "$(fenced_bash 'When `$PR_URL` is still empty:' "$ROOT/references/pr-ci-merge.md")" RUN PR_TITLE PR_BODY_FILE)
assert_match "the shared push block is found" "$PUSH_BLOCK" 'bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" push "$BR"'
git -C "$SHIP" checkout -q -b impl/108-route-test-2
git -C "$SHIP" remote set-url origin "$WORK/no-such-remote.git"
assert_eq "the shared push block, remote unavailable, replayed: blocked, not re-planned" \
  "$(replay 108 ship-light "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — git push failed (network or branch protection rejected)"
# The same with a plugin root that holds a space: the quoted path keeps it
# one word, so the failure is still the push's own.
ln -s "$ROOT" "$WORK/plug in"
SPACED=${PUSH_BLOCK//\{plugin\}/@SPACED@}
assert_eq "the shared push block, plugin root with a space, replayed: still the push's own failure" \
  "$(replay 108 ship-light "$(out_block "$SPACED" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — git push failed (network or branch protection rejected)"
git -C "$SHIP" remote set-url origin "$WORK/origin.git"
assert_eq "the shared push block, PR creation failing, replayed: blocked, not re-planned" \
  "$(replay 108 ship-light "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — creating the PR failed"
for loop in review-loop apply-loop; do
  LOOP_BLOCK=$(fenced_bash "## Phase 0 — Resolve target + mode" "$ROOT/skills/$loop/SKILL.md")
  assert_eq "$loop without a PR, replayed: blocked, not re-planned" \
    "$(replay 108 review-loop+apply-loop "$(out_block "$LOOP_BLOCK" ARGUMENTS=)")" "HANDBACK blocked $U/108 — no PR for arg/current branch"
done
for f in "$PL" "$SL"; do
  LINE=$(tr -s '[:space:]' ' ' < "$f" | grep -oE '`[A-Z_]+: untagged AC[^`]*`' | tr -d '`')
  assert_eq "${f#"$ROOT"/}: an untagged AC, its documented line replayed: blocked, not re-planned" \
    "$(replay 108 "$(basename "${f%/*}")" "$LINE")" "HANDBACK blocked $U/108 — untagged AC — re-run prd-to-issues / triage-issue"
done
assert_eq "no ROUTE_HEAVY line left in the shipping, loop and PR scripts" "$(grep -nE 'ROUTE_HEAVY: [^<]' \
  "$ROOT/references/pr-ci-merge.md" "$ROOT/skills/review-loop/SKILL.md" "$ROOT/skills/apply-loop/SKILL.md" "$ROOT/scripts/pr-threads.sh")" ""
HITL_BLOCK=$(fenced_bash "Gate:" "$PL")
assert_match "plan-light's type block is found" "$HITL_BLOCK" "hitl_status"
printf '<!-- stenswf:v1\ntype: slice — AFK\ndisqualifier: hitl-cat3\n-->\n' > "$WORK/slice-108.md"
assert_eq "plan-light: invalid HITL front-matter ends BLOCKED" \
  "$(run_block "source \"{plugin}/scripts/extractors.sh\"; TYPE='slice — AFK'; $HITL_BLOCK" ARGUMENTS=108)" \
  "BLOCKED: invalid HITL front-matter — see log"
assert_match "plan-light: a failed artifact write ends BLOCKED" \
  "$(tr -s '[:space:]' ' ' < "$PL")" \
  'Print `BLOCKED: plan-light artifact write failed — <which files>`'

# --- a heavy re-route reaches review without a merge wait ---------------------------
# ROUTE_HEAVY → plan → ship, each step's documented coordinated end replayed;
# ship's merge-wait block runs coordinated (a run ID set) and standalone.
WAIT_BLOCK=$(given "$(fenced_bash '## Merge wait (`WAIT_FOR_MERGE=yes` only)' "$ROOT/references/pr-ci-merge.md")" RUN T | grep -v '^source ')
assert_match "the merge-wait block is found" "$WAIT_BLOCK" "no merge wait"
# The PR reads as merged at once; the manifest write is not under test.
mw() { (prd_waits() { return 0; }; bash() { echo MERGED; }; jq() { :; }; mv() { :; }
  ARGUMENTS=108 T='{"prd":107}' RUN=$1; eval "$WAIT_BLOCK"; echo waited); }
assert_eq "coordinated ship skips the merge wait, also for the slice that closes the PRD" "$(mw ship-20261216T000000Z)" "no merge wait"
assert_eq "standalone ship still waits for the slice that closes the PRD" "$(mw "")" waited
step=$(route_next 108 "$(env_file "ROUTE_HEAVY: scope >6 tasks — needs heavy plan")" plan-light)
assert_eq "re-route step 1: ROUTE_HEAVY dispatches plan" "$step" "DISPATCH plan 108"
END=$(tr -s '[:space:]' ' ' < "$ROOT/skills/plan/SKILL.md" | grep -oE '`NEXT_STEP: /stenswf:ship [$]ARGUMENTS`' | tr -d '`')
step=$(replay 108 plan "${END//\$ARGUMENTS/108}")
assert_eq "re-route step 2: plan's coordinated end dispatches ship" "$step" "DISPATCH ship 108 @master"
SHIPEND=$(awk '/^[*][*]Coordinated:[*][*]/ { on = 1 } on && /^$/ { exit } on' "$ROOT/skills/ship/SKILL.md" | tr -s '[:space:]' ' ')
assert_match "ship's coordinated end is PR_OPENED, then review" "$SHIPEND" 'ends `PR_OPENED <pr-url>`, then `NEXT_STEP: /stenswf:review-loop <pr-url>`'
step=$(replay 108 ship "$(printf 'PR_OPENED %s\nNEXT_STEP: /stenswf:review-loop %s' "$PR" "$PR")")
assert_eq "re-route step 3: ship's end reaches the review pair, no MERGED" "$step" "DISPATCH review-loop+apply-loop $PR @impl/130-x"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
