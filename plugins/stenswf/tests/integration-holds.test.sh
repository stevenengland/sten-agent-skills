#!/usr/bin/env bash
# What holds a slice PR back from the driver's merge (#165): a thread, a person who
# asks for changes, and an open question; feature_merge checks it all again.
#
# Run: bash plugins/stenswf/tests/integration-holds.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

ready_pr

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
R=$(bash "$RR" run_start ship-light); C=$(bash "$RR" checkpoint_open "$R" "Which colour?" 11)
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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
