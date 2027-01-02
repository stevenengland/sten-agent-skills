#!/usr/bin/env bash
# What the final PR of a feature branch (#165) closes when the PRD, its request or a
# merged slice PR's closing line changed after the fact.
#
# Run: bash plugins/stenswf/tests/integration-final.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

# --- the final PR closes the PRD and its request as they are now ------------------------------------
# closes <pr-url>: what it closes, as GitHub reads the body.
closes() { forge pr_closes "$1" | paste -sd' ' -; }
body_set() { setst --arg n "${1##*/}" ".pulls[\$n].body |= ($2)"; }
raw 4; raw 5; prd 80 "request_ref: 4"; slice 81 80; slice 82 80; ig feature_start 80 >/dev/null; integrated 81 82
F80=$(ig feature_final 80 | cut -d' ' -f1); converge "$F80"
assert_eq "it closes the PRD and its request" "$(closes "$F80"):$(go 80 | cut -d' ' -f1-3)" "80 4:HANDBACK merge $F80"
front 80 'sub("request_ref: 4"; "request_ref: 5")'
assert_eq "the request was corrected, at an unchanged head: the PR is out of date" "$(go 80)" "FINAL_PR 80"
assert_eq "brought up to date once: the old request is not closed any more" "$(ig feature_final 80):$(closes "$F80"):$(ig feature_final 80)" "$F80 changed:80 5:$F80 unchanged"
assert_eq "…and the PR is about the PRD" "$(go 80 | cut -d' ' -f1-3):$(pr_context "${F80##*/}" | jq -c '[.mode, .target]')" "HANDBACK merge $F80:[\"prd\",80]"
front 80 'sub("request_ref: 5\n"; "")'
assert_eq "the request was removed: the same" "$(go 80):$(ig feature_final 80):$(closes "$F80"):$(ig feature_final 80)" "FINAL_PR 80:$F80 changed:80:$F80 unchanged"
STRAY="it also closes #5, which is neither PRD #80 nor the request it came from: take that closing reference out of the PR's body"
body_set "$F80" '. + "\nAlso fixes #5, I think."'
assert_eq "another reference beside the summary: held, naming it" "$(go 80)" "HANDBACK blocked $F80 — $STRAY"
assert_eq "…by the function too, which leaves the owner's text" "$(ig feature_final 80):$(forge pr_get body "$F80" | tail -1)" "BLOCKED: $F80: $STRAY:Also fixes #5, I think."
body_set "$F80" 'sub("\nAlso fixes #5, I think."; "\nCloses #80, as agreed.")'
assert_eq "one to the PRD itself is fine, and stays" "$(go 80 | cut -d' ' -f1-3):$(ig feature_final 80):$(forge pr_get body "$F80" | tail -1)" "HANDBACK merge $F80:$F80 unchanged:Closes #80, as agreed."
# A final PR as the earlier version of this branch wrote it: the lines after the region.
earlier() { setst --arg n "${F80##*/}" --arg more "$1" '.pulls[$n].body |= (sub("\nCloses #80, as agreed."; "") | sub("(?<s>feature:start -->\n)Closes #80\n(Closes #[0-9]+\n)?\n"; "\(.s)") | rtrimstr("\n") + "\n\nCloses #80\n\nCloses #4\n" + $more)'; }
front 80 'sub("class:"; "request_ref: 4\nclass:")'; earlier $'\nSigned off by me\n'
assert_eq "an earlier version's closing lines are taken over, and only they" \
  "$(go 80):$(ig feature_final 80):$(closes "$F80"):$(forge pr_get body "$F80" | grep -c '^Closes #'):$(forge pr_get body "$F80" | tail -1)" "FINAL_PR 80:$F80 changed:80 4:2:Signed off by me"
body_set "$F80" 'sub("\nSigned off by me"; "")'; front 80 'sub("request_ref: 4"; "request_ref: 5")'; earlier ""
assert_match "…one for a request that was corrected since is held, since it may be the owner's" "$(ig feature_final 80)" "BLOCKED: $F80: it also closes #4, which is neither"

# --- the closing line of a merged slice PR is taken out, or changed ----------------------------------
body_is() { setst --arg n "${1##*/}" --arg b "$2" '.pulls[$n].body = $b'; }
met() { blocker_met "$(forge issue_json "$1")" "$2" 2>/dev/null; echo $?; }
prd 150; slice 151 150; slice 152 150; slice 153 150; prd 160; slice 161 160 151; ig feature_start 150 >/dev/null
integrated 151; P151=$(get '.pulls[] | select(.head_ref == "impl/151-x") | .html_url // "'"$W"'/pull/\(.number)"')
assert_eq "another PRD waits for the final PR" "$(met 151 160)" "1"
LOST="#${P151##*/}, merged into prd/150-integration, shipped #151, but its body does not say so: put the line \`Closes #151\` back in it, as its only closing line, or abandon it"
for b in "Integrated #151" "Closes #152" "Closes #4"; do
  body_is "$P151" "$b"
  assert_eq "'$b': the slice has not been delivered by that" "$(met 151 160):$(blockers_unmet 161 151 2>/dev/null || echo unread)" "2:unread"
  assert_eq "…the PRD is held, naming the PR and the line" "$(go 150)" "HANDBACK blocked $W/issues/150 — $LOST"
  assert_match "…and so is the one that waits for it" "$(go 160)" "HANDBACK blocked $W/issues/160 — cannot tell whether #151 has been delivered: #${P151##*/}, merged into"
done
body_is "$P151" "Closes #151"; assert_eq "put back: as before" "$(met 151 160):$(go 150 | cut -d' ' -f1)" "1:DISPATCH"
# Closed by hand, no merge: as before, though somebody quotes the marker.
forge issue_close 153 completed; echo "Is \`<!-- stenswf:integrated: ${P151##*/} -->\` right here?" | forge comment issue 153 - >/dev/null
: > "$GH_FAKE_LOG"; feature_state 150 >/dev/null
assert_eq "only the comments of a closed slice that no merged PR names are read" "$(jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -oE 'issues/15[1-3]/comments' | sort -u)" "issues/153/comments"
assert_eq "a slice closed by hand counts as delivered" "$(met 153 160)" "0"
setst '.fail_rules = [{argv_regex: "issues/153/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_match "comments that cannot be read: held" "$(go 150)" "HANDBACK blocked $W/issues/150 — cannot read the comments of #153"
setst '.fail_rules = []'; cp "$S" "$WORK/keep.json"; body_is "$P151" "Closes #4"
assert_eq "abandoned after the line was changed: the slice comes back" "$(ig feature_abandon 150 x 2>/dev/null):$(istate 151)" "abandoned prd/150-integration; open again: #151:open:reopened"
cp "$WORK/keep.json" "$S"; body_is "$P151" "Integrated #151"
assert_eq "after it was taken out: so it does, and the one closed by hand does not" "$(ig feature_abandon 150 x 2>/dev/null):$(istate 151):$(istate 153)" \
  "abandoned prd/150-integration; open again: #151:open:reopened:closed:completed"
# Delivered: the final PR took the code along, whatever the body says since.
prd 170; slice 171 170; slice 172 170; ig feature_start 170 >/dev/null; integrated 171 172; F170=$(ig feature_final 170 | cut -d' ' -f1)
setst --arg n "${F170##*/}" '.pulls[$n] |= (.state = "merged" | .merged_at = "2026-06-01T00:00:00Z" | .merge_commit_sha = .head_sha)'
body_is "$(get '.pulls[] | select(.head_ref == "impl/171-x") | "'"$W"'/pull/\(.number)"')" "Integrated #171"
assert_eq "after the delivery it holds nothing" "$(feature_state 170 | jq -r .state):$(met 171 160)" "delivered:0"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
