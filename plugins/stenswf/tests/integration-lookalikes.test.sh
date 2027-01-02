#!/usr/bin/env bash
# What must not pass for a feature branch's own (#165): an unrelated PR from a branch
# of the same name, and a marker that a person quotes. Also a check that was still to
# be run, from the slice PR to the final PR.
#
# Run: bash plugins/stenswf/tests/integration-lookalikes.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

pr_set() { setst --arg n "${1##*/}" ".pulls[\$n] |= ($2)"; }
issue_set() { setst --arg n "$1" --arg s "$2" --arg r "$3" '.issues[$n] |= (.state = $s | .state_reason = (if $r == "" then null else $r end))'; }
refs() { git -C "$WORK/origin.git" for-each-ref; }
# direct <branch> <body>: an open PR into the default branch.
direct() { git fetch -q origin; git checkout -q -b "$1" origin/master; git commit -q --allow-empty -m x; git push -q origin "$1" 2>/dev/null; git checkout -q master
  echo "$2" | forge pr_create "$1" master "T" -; }

# --- a PR from an unrelated branch of the same name ------------------------------------------------------
# merged_final <pr-url>: the owner merged it into the default branch.
merged_final() { pr_set "$1" '.state = "merged" | .merged_at = "2026-06-01T00:00:00Z" | .merge_commit_sha = .head_sha'; }
prd 50; slice 51 50; slice 52 50
OLD=$(direct prd/50-integration "Long ago"); merged_final "$OLD"; issue_set 51 closed completed; issue_set 52 closed completed
assert_eq "its branch is still there: no delivery, and what to do with it" "$(go 50)" \
  "HANDBACK blocked $W/issues/50 — origin has a branch prd/50-integration that the driver did not start for #50: rename or delete it"
git push -q origin :refs/heads/prd/50-integration; git branch -qD prd/50-integration
assert_eq "deleted: the PRD has none, and is not closed for it" "$(feature_state 50 | jq -c '[.state, .final]'):$(go 50 | cut -d' ' -f1)" '["none",null]:DISPATCH'
issue_set 51 open ""; issue_set 52 open ""
assert_match "a branch is started all the same" "$(go 50):$(ig feature_start 50)" "START_FEATURE 50:prd/50-integration "
assert_eq "the old PR is not its final one" "$(feature_state 50 | jq -c '[.state, .final]')" '["open",null]'
pr_set "$OLD" '.state = "closed" | .merged_at = null'
assert_eq "nor when it was closed without a merge" "$(feature_state 50 | jq -c '[.state, .final]')" '["open",null]'
merged_final "$OLD"; for s in 51 52; do P=$(ship "$s"); merge_api "$P"; ig feature_close "$s" "$P" >/dev/null; done
F50=$(ig feature_final 50 | cut -d' ' -f1); merged_final "$F50"; git push -q origin :refs/heads/prd/50-integration
git clone -q "$WORK/origin.git" "$WORK/clone2" 2>/dev/null
assert_eq "the real one merged, its branch deleted: delivered, from a fresh clone too" "$(cd "$WORK/clone2" && bash "$ROOT/scripts/feature.sh" feature_state 50 | jq -c '[.state, .final.url]')" "[\"delivered\",\"$F50\"]"
assert_eq "…which closes the PRD" "$(go 50)" "CLOSE 50 — its final PR $F50 has merged"
# The branch a driver started, merged with no slice in it.
prd 60; slice 61 60; slice 62 60; ig feature_start 60 >/dev/null; git fetch -q origin
F60=$(echo "Part of #60" | forge pr_create prd/60-integration master "T" -); merged_final "$F60"; issue_set 61 closed completed; issue_set 62 closed completed
assert_eq "a final PR that took no slice along closes nothing" "$(go 60)" "HANDBACK blocked $W/issues/60 — every slice is closed, but none has merged into prd/60-integration"

# --- a marker that a person quotes ----------------------------------------------------------------------
prd 70; slice 71 70; slice 72 70; ig feature_start 70 >/dev/null; P71=$(ship 71); merge_api "$P71"; N71=${P71##*/}
say() { printf '%s' "$1" | forge comment pr "$N71" - >/dev/null; }
MARK='<!-- stenswf-converged: abc -->'
say "Rerun the device check. The earlier comment ended with \`$MARK\`"
say "> nothing more to say
>
> $MARK

Please look again at the menu"
say "See what it wrote:

\`\`\`
$MARK
\`\`\`"
say "$MARK
Why does this say converged?"
say "Is this right?
> $MARK"
assert_eq "a marker in a quotation, in code or before more text: the comment is carried" "$(feature_summary "$(delivery_state 70)" | grep -c 'stenswf-fb: comment-')" "5"
assert_match "…with its text" "$(feature_summary "$(delivery_state 70)")" "Why does this say converged?"
setst --arg n "$N71" '.pulls[$n].comments = []'
# One text of every kind stenswf posts on a PR.
H71=$(head_of "$P71"); echo '{"path": "src/base", "line": 1, "fp": "abc1", "body": "A finding\n\n<!-- stenswf-fp: abc1 -->"}' > "$WORK/q"
( forge() { case "$1" in review_post) printf '%s' "$3" > "$WORK/review"; echo "COMMENTED 1" ;; pr_approve) printf '%s' "$3" > "$WORK/approval" ;; *) bash "$ROOT/scripts/forge.sh" "$@" ;; esac; }
  post_findings "$N71" "$WORK/q" >/dev/null 2>&1; submit_approval "$N71" "Fine" )
for f in review approval; do setst --arg n "$N71" --rawfile b "$WORK/$f" '.pulls[$n].reviews += [{id: (.pulls[$n].reviews | length + 1), author: "test-owner", state: "COMMENTED", body: $b, submitted_at: "2026-01-01T00:00:00Z", commit_id: "x"}]'; done
converge "$P71"
note_specialists "$N71" "$H71" "Specialists ran." security >/dev/null
note_unverified "$N71" abc2 "Unverified (environment): a claim — needs a phone" >/dev/null
note_capped "$N71" "The loop is capped." >/dev/null
feedback_handled "$N71" comment-1 7 applied "Done." >/dev/null
say "Proven on a later pass.

<!-- stenswf-unverified-cleared: abc2 -->"
printf 'DECISION_NEEDED\nDecision: blue or red\n' > "$WORK/park"; bash "$ROOT/scripts/park.sh" post pr "$N71" 71/D1 "$WORK/park" >/dev/null
say "CI_BLOCKER (ship cap reached)
Cycles: 3 of 3 exhausted.
<!-- stenswf:ci-blocker -->
"
thread "$P71" "A finding

<!-- stenswf-fp: abc1 -->" "a matter of taste: <!-- stenswf-left-open: house style -->" "Disputed.

<!-- stenswf-reraise: abc1 -->" "Taken up.

<!-- stenswf-delib: d1 -->"
setst --arg n "$N71" '.pulls[$n].threads[].comments[].created_at = "2099-01-01T00:00:00Z"'
assert_eq "what stenswf wrote is not: $(get ".pulls[\"$N71\"] | \"\(.comments | length) comments, \(.reviews | length) reviews, 4 inline\"")" \
  "$(get ".pulls[\"$N71\"].comments | length"):$(feature_summary "$(delivery_state 70)" | sed '1,/^## Written/d')" "8:"$'\n'"Nothing."

# --- a check that was still to be run when the slice PR opened --------------------------------------------
prd 80; slice 81 80; slice 82 80; ig feature_start 80 >/dev/null; P81=$(ship 81); N81=${P81##*/}
C81=$(pending_check 81 "rotates on a device" "a phone"); F81=$(sed -n 's/.*unverified: \(.*\) -->$/\1/p' <<<"$C81")
L81="Unverified (environment): pending check: rotates on a device — needs a phone"
# The shipper died right after opening the PR: all there is, is its body.
setst --arg n "$N81" --arg c "$C81" '.pulls[$n].body += "\n## Not run yet\n\n\($c)\n"'
checks "$P81" test:SUCCESS; converge "$P81"
assert_match "it does not hold the merge into the feature branch" "$(go 80)" "MERGE_SLICE $P81 "
merge_api "$P81"; ig feature_close 81 "$P81" >/dev/null; P82=$(ship 82); merge_api "$P82"; ig feature_close 82 "$P82" >/dev/null
git fetch -q origin; F80=$(ig feature_final 80 | cut -d' ' -f1)
assert_match "the final PR says it was not verified, and where" "$(forge pr_get body "$F80")" "- #81 ([PR #$N81]($P81)): not verified: \`$L81\`"
H80=$(head_of "$F80")
# The reviewer may approve: another identity than the PR's author.
rev() { ( export GH_FAKE_USER=reviewer; converge_or_hold "${F80##*/}" "$H80" ); }
assert_eq "and is not approved" "$(rev):$(needs_a_human "${F80##*/}" | tail -1)" "needs-human 1:- $L81 ([PR #$N81]($P81))"
check_verified "$N81" "$F81" "turned it on a Pixel 8: the menu follows" >/dev/null
assert_eq "verified, on the slice PR: the hold on the final PR is gone" "$(needs_a_human "${F80##*/}"):$(rev)" ":approved-route"
assert_eq "…and its summary no longer lists it" "$(ig feature_final 80 | cut -d' ' -f2):$(forge pr_get body "$F80" | grep -c "pending check")" "changed:0"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
