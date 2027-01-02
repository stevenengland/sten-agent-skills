#!/usr/bin/env bash
# Behavior tests for the driver's routing module (scripts/route.sh).
#
# route_next <issue> [<envelope-file> <skill>] prints the one action that comes next:
# DISPATCH <skill> <args>, WAIT <what> or HANDBACK <kind> <url>. It runs on
# real git (the sandbox repo, where .stenswf/ lives) and reads GitHub through
# a fake `gh` on PATH that answers from one JSON state file, so a test sets
# the state it needs and reads the action back, as the driver does.
#
# Here: one slice's route, from entry to its loop pair's outcome. The other
# route-*.test.sh suites have the rest.
#
# Run: bash plugins/stenswf/tests/route.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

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
RRUN=$(bash "$RR" run_start coordinate)
C=$(bash "$RR" checkpoint_open "$RRUN" "Re-route #150 to plan and ship
scope >6 tasks" 150)
assert_eq "a re-route opened, not yet applied: both plans still stop" "$(route_next 150)" \
  "HANDBACK stopped $U/150 — slice #150 has both a lite and a heavy plan; keep the one that applies"
bash "$RR" checkpoint_answer "$C" "plan and ship" "Coordinator: a full re-plan fits" >/dev/null
bash "$RR" checkpoint_applied "$C" >/dev/null
assert_eq "after a recorded re-route, re-entry ships the heavy plan" "$(route_next 150)" "DISPATCH ship 150 @master"
rm .stenswf/150/manifest.json
assert_eq "…and plans it heavy while only the lite plan is there" "$(route_next 150)" "DISPATCH plan 150"
rm .stenswf/150/plan-light.*
assert_eq "…or none" "$(route_next 150)" "DISPATCH plan 150"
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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
