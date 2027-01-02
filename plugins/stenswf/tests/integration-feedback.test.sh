#!/usr/bin/env bash
# The final PR of a feature branch (#165) carries what was written on the slice PRs:
# up to the second of the merge, over the size of one argument, and over what a PR
# body holds. Also the manual shipper's reconcile, and the archive sweep.
#
# Run: bash plugins/stenswf/tests/integration-feedback.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

# --- the manual shipper's reconcile, next to a slice the owner reopened ---------------------------
prd 70; slice 71 70; slice 72 70; ig feature_start 70 >/dev/null
P71=$(ship 71); merge_api "$P71"; ig feature_close 71 "$P71" >/dev/null; forge issue_reopen 71
assert_eq "reconcile: a reopened slice stays open, with a note, and is no failure" "$(ig feature_reconcile 72; echo "rc $?"):$(istate 71)" \
  "#71 stays open: it was reopened after $P71 merged"$'\n'"rc 0:open:reopened"
P72=$(ship 72); merge_api "$P72"
assert_eq "…and a slice beside it is still closed" "$(ig feature_reconcile 72 | tail -1; istate 72)" "closed #72: integrated by $P72"$'\n'"closed:completed"
setst '.fail_rules = [{argv_regex: "issues/71/events", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_eq "…but a history that cannot be read fails" "$(ig feature_reconcile 72; echo "rc $?")" "BLOCKED: cannot read when #71 was reopened"$'\n'"rc 1"
setst '.fail_rules = []'; forge issue_close 71 completed

# --- a reply in the second of the merge -----------------------------------------------------------
# summary <prd>: what its final PR says now.
summary() { feature_summary "$(delivery_state "$1")"; }
M71=$(get ".pulls[\"${P71##*/}\"].merged_at")
thread "$P71" "Same second"; thread "$P71" "Second before"; thread "$P71" "Edited in that second"; resolve_all "$P71"
setst --arg n "${P71##*/}" --arg at "$M71" '.pulls[$n].threads[].comments[] |= if .body == "Same second" then .created_at = $at elif .body == "Edited in that second" then .updated_at = $at else . end'
assert_eq "inline comments written or edited in the second of the merge are carried, earlier ones are not" \
  "$(summary 70 | grep -oE 'Same second|Second before|Edited in that second' | sort | paste -sd, -)" "Edited in that second,Same second"
setst --arg n "${P71##*/}" '.pulls[$n].threads = []'

# --- bodies over the size of one argument ---------------------------------------------------------
git fetch -q origin; F70=$(ig feature_final 70 | cut -d' ' -f1); cp "$S" "$WORK/keep.json"
jq -rn '[range(50000) | "漢"] | add' > "$WORK/big"
setst --rawfile b "$WORK/big" --arg n "${F70##*/}" '.pulls[$n].body += $b'
assert_eq "a final PR with 50,000 characters of Unicode is read" "$(feature_state 70 2>&1 | jq -c '[.state, .final.url]')" "[\"open\",\"$F70\"]"
cp "$WORK/keep.json" "$S"; setst --rawfile b "$WORK/big" '.issues["70"].body += $b'
assert_eq "…and so is a PRD with as many" "$(delivery_state 70 2>&1 | jq -c '[.parent.type, .parent.feature.state]')" '["prd","open"]'
cp "$WORK/keep.json" "$S"

# --- more feedback than a PR body holds -----------------------------------------------------------
CAP=$(bash "$ROOT/skills/visual-pr/scripts/pr-body.sh" cap summary)
# many <n>: that many comments by the owner on #71's PR. threads <n>: open threads on it.
many() { setst --arg n "${P71##*/}" --argjson k "$1" '.pulls[$n].comments += [range($k) | {id: (70000000 + .), author: "test-owner", body: "Comment \(.) \("é" * 200)", created_at: "2026-01-02T00:00:00Z", updated_at: "2026-01-02T00:00:00Z"}]'; }
threads() { setst --arg n "${P71##*/}" --argjson k "$1" '.pulls[$n].threads = [range($k) | {id: "PRRT_x\(.)", path: "src/base", line: 1, review_id: 1, commit_id: "x", is_resolved: false, resolved_by: null,
  comments: [{id: (80000000 + .), author: "test-owner", body: "Thread \(.) \("x" * 200)", created_at: "2026-01-02T00:00:00Z"}]}]'; }
fits() { [ "$(wc -c <<<"$1")" -le "$((CAP + 1))" ] && echo fits || echo "$(wc -c <<<"$1") bytes"; }
many 20; SUM=$(summary 70)
assert_eq "what fits is not shortened" "$(grep -c 'test-owner: `Comment .*\.\.\.` (\[comment\]' <<<"$SUM"):$(grep -c 'left out' <<<"$SUM")" "20:0"
cp "$WORK/keep.json" "$S"; many 300; SUM=$(summary 70)
assert_eq "300 comments fit, each with its key and version" "$(fits "$SUM"):$(grep -cE '^- \[ \] .*<!-- stenswf-fb: comment-7[0-9]+ [0-9]+ -->$' <<<"$SUM")" "fits:300"
assert_eq "the final PR takes them, and its next summary is the same" "$(ig feature_final 70):$(ig feature_final 70):$(feedback_open "$F70" | wc -l)" "$F70 changed:$F70 unchanged:300"
assert_nomatch "so the route goes on" "$(go 70)" "FINAL_PR"
# 280 of them answered: these go first, and the others are whole again.
setst --arg n "${F70##*/}" --argjson a "$(feedback_open "$F70" | head -280 | cut -f1,2 | jq -Rsc 'split("\n") | map(select(. != "") | split("\t"))')" \
  '.pulls[$n].comments += [$a | to_entries[] | {id: (90000000 + .key), author: "test-owner", body: "Done.\n\n<!-- stenswf-feedback: \(.value[0]) \(.value[1]) applied -->", created_at: "2026-01-03T00:00:00Z", updated_at: "2026-01-03T00:00:00Z"}]'
SUM=$(summary 70)
assert_eq "answered ones are shortened first, to their number" "$(fits "$SUM"):$(grep -c 'test-owner: `Comment ' <<<"$SUM"):$(grep -- 'are answered' <<<"$SUM")" \
  "fits:20:- 280 more are answered, left out for length: 280 on [PR #${P71##*/}]($P71)"
cp "$WORK/keep.json" "$S"; many 200; threads 400; SUM=$(summary 70)
LEFT=$(sed -nE "s/^- ([0-9]+) more, left out for length, to be read there: \\1 on \\[PR #${P71##*/}\\]\\(.*\\)\$/\\1/p" <<<"$SUM")
assert_eq "open threads over that: how many were left out, and where; no feedback is lost" \
  "$(fits "$SUM"):$((LEFT > 0 && LEFT < 400)):$((LEFT + $(grep -c ': not handled when it merged' <<<"$SUM"))):$(grep -c 'stenswf-fb: ' <<<"$SUM")" "fits:1:400:200"
cp "$WORK/keep.json" "$S"; many 1000
WHY="what the final PR has to say about its slice PRs is over $CAP bytes, with 1000 comments there not answered: delete those that need no answer, or answer some on $F70 (feedback_handled)"
assert_eq "too many even so: refused, saying what to do" "$(ig feature_final 70; echo "rc $?")" "BLOCKED: $WHY"$'\n'"rc 1"
assert_eq "…and by the route" "$(go 70)" "HANDBACK blocked $F70 — $WHY"
cp "$WORK/keep.json" "$S"; many 3; setst --arg n "${F70##*/}" '.pulls[$n].body = ("y" * 65000) + "\n" + .pulls[$n].body'
assert_match "a body full of other text: refused, saying what to do" "$(ig feature_final 70)" "BLOCKED: the body of $F70 would have "
cp "$WORK/keep.json" "$S"

# --- the archive sweep, once the feature branch is abandoned -----------------------------------------
redone 71
assert_match "the PRD is open: kept, and no plan any more" "$(sweep 71):$(ls .stenswf/71/spent)" "kept #71: its PRD #70 is still open:.stenswf/71/spent"
issue_closed 70
assert_match "the PRD closed, merged into an open feature branch: archived" "$(sweep 71)" "archived #71"
redone 72; setst '.fail_rules = [{argv_regex: "issues/70/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_match "the branch's state cannot be read: kept" "$(sweep 72)" "kept #72: holds review/ and its merged PR cannot be read"
setst '.fail_rules = []'; setst --arg n "${F70##*/}" '.pulls[$n].state = "closed"'; rm -rf .stenswf/72
ig feature_abandon 70 "one PR each" >/dev/null 2>&1; redone 72
assert_match "abandoned: its old merge is no delivery, the new work's tree stays" "$(sweep 72)" "kept #72: holds review/ and no merged PR closes it"
U=$(opened impl/72-again 72); merged "$U"
assert_match "…until the new PR merges" "$(sweep 72)" "archived #72"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
