#!/usr/bin/env bash
# The driver's route (scripts/route.sh) once every slice of a PRD or bug brief is
# closed: the capstone review, its apply, the cleanup PR and the close.
#
# Run: bash plugins/stenswf/tests/route-capstone.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

unset STENSWF_PR_SCOPE   # slice, the default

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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
