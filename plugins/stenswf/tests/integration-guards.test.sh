#!/usr/bin/env bash
# A PRD's feature branch (#165), what its state and the driver's replayed lines
# are checked against: a slice dropped after routing, a PR body that names
# several slices, a required check of another app, a PRD that began another way,
# an unrelated PR from a branch of the same name, and a quoted marker. One small
# scene each, as in integration-edges.test.sh.
#
# Run: bash plugins/stenswf/tests/integration-guards.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"
source "$ROOT/scripts/integration.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
go() { STENSWF_ROUTE_ENTRY=${E:-$1} STENSWF_ROUTE_REPORT="$WORK/report" route_next "$@"; }
merge_api() { gh api -X PUT "repos/{owner}/{repo}/pulls/${1##*/}/merge" -f sha="$(head_of "$1")" >/dev/null; }
pr_set() { setst --arg n "${1##*/}" ".pulls[\$n] |= ($2)"; }
issue_set() { setst --arg n "$1" --arg s "$2" --arg r "$3" '.issues[$n] |= (.state = $s | .state_reason = (if $r == "" then null else $r end))'; }
refs() { git -C "$WORK/origin.git" for-each-ref; }
merge_calls() { jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -c '/merge '; }
# direct <branch> <body>: an open PR into the default branch.
direct() { git fetch -q origin; git checkout -q -b "$1" origin/master; git commit -q --allow-empty -m x; git push -q origin "$1" 2>/dev/null; git checkout -q master
  echo "$2" | forge pr_create "$1" master "T" -; }

# --- a MERGE_SLICE replayed after the owner changed something ------------------------------
prd 10; slice 11 10; slice 12 10; ig feature_start 10 >/dev/null; planned 11 12
P11=$(ship 11); converge "$P11"; H11=$(head_of "$P11"); FB=prd/10-integration
assert_eq "routed" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
# replayed <name> <answer>: the line is run now; nothing merges, no branch moves.
replayed() {
  local r out; r=$(refs); : > "$GH_FAKE_LOG"; out=$(ig feature_merge "$P11" "$H11" "$FB"; echo "rc $?")
  assert_eq "$1" "$out" "$2"
  assert_eq "…without a merge call or a moved branch" "$(merge_calls):$([ "$r" = "$(refs)" ] && echo same)" "0:same"
}
issue_set 11 closed not_planned
replayed "the slice was dropped" "RETRY: $P11 is not ready any more (moved — #11 is closed)"$'\n'"rc 3"
issue_set 11 open ""
git fetch -q origin; git checkout -q -b impl/11-y "origin/$FB"; git commit -q --allow-empty -m y; git push -q origin impl/11-y 2>/dev/null; git checkout -q master
P11b=$(echo "Closes #11" | forge pr_create impl/11-y "$FB" "Again" -)
replayed "a second PR of the slice" "RETRY: $P11 is not ready any more (moved — it is not the one open PR of #11 at $H11)"$'\n'"rc 3"
assert_match "the route holds both" "$(go 10)" "HANDBACK blocked $W/issues/11 — #11 has several open PRs"
pr_set "$P11b" '.state = "closed"'; issue_set 10 closed completed
WHY="PRD #10 is closed: reopen it, or merge or close the PR yourself"
replayed "the PRD was closed" "BLOCKED: $WHY"$'\n'"rc 1"
issue_set 12 closed not_planned; go 10 >/dev/null
assert_match "…the route judges alike, by the same rule" "$(cat "$WORK/report")" "blocked — $WHY"
issue_set 10 open ""; issue_set 12 open ""
assert_eq "all as it was: merged" "$(ig feature_merge "$P11" "$H11" "$FB" | tail -1)" "closed #11: integrated by $P11"
assert_eq "asked again, it is merged already" "$(ig feature_merge "$P11" "$H11" "$FB")" "#11 is closed already"

# --- a merged PR whose body names two slices -------------------------------------------------
prd 20; slice 21 20; slice 22 20; slice 23 20 22; ig feature_start 20 >/dev/null; planned 21 22 23; raw 4
P21=$(ship 21); merge_api "$P21"
pr_set "$P21" '.body = "Closes #21, closes #4"'
assert_eq "an issue that is no slice, beside the slice: it counts for the slice" "$(feature_state 20 | jq -c '.merged[0].closes'):$(go 20)" "[21]:CLOSE_SLICE 21 $P21"
pr_set "$P21" '.body = "Closes #21, closes #22"'
TWO="#${P21##*/} closes #21 and #22, merged into prd/20-integration, but a PR there ships one slice: leave only that one's closing line in its body, or abandon it"
assert_eq "two slices: a hold that says what to correct, nothing shipped or closed" "$(go 20)" "HANDBACK blocked $W/issues/20 — $TWO"
assert_eq "…nor by the functions" "$(ig feature_close 22 "$P21"):$(ig feature_close 21 "$P21"):$(ig feature_reconcile 23)" "BLOCKED: $TWO:BLOCKED: $TWO:BLOCKED: $TWO"
assert_eq "the sibling stays open and its dependent waits" "$(istate 22):$(blocker_met "$(forge issue_json 22)" 20 2>/dev/null; echo $?):$(blockers_unmet 23 22 2>/dev/null || echo unread)" "open::2:unread"
assert_eq "a manual shipper is told too" "$(slice_base 22 2>&1)" "feature: $TWO"
pr_set "$P21" '.body = "Closes #21"'
assert_eq "corrected: it goes on" "$(go 20)" "CLOSE_SLICE 21 $P21"
pr_set "$P21" '.body = "Closes #21, closes #22"'
assert_eq "the owner can abandon the branch as it is" "$(ig feature_abandon 20 x 2>/dev/null)" "abandoned prd/20-integration; open again: #21 #22"

# --- a required check is its app's ------------------------------------------------------------------
prd 30; slice 31 30; slice 32 30; ig feature_start 30 >/dev/null; P31=$(ship 31); H31=$(head_of "$P31")
# gate <required app or null> [<check as JSON>]: the verdict, while the default branch requires `security` of that app.
gate() {
  setst --arg h "$H31" --argjson c "[${2:-}]" '.checks_by_sha[$h] = $c'
  setst --argjson a "$1" '.rulesets = $a'
  ( forge() { if [ "$1" = required_checks ]; then jq -nc --argjson a "$(get .rulesets)" '[{name: "security", app: $a}]'; else bash "$ROOT/scripts/forge.sh" "$@"; fi; }; _route_gate "$P31" "$H31" ready master )
}
check() { jq -nc --arg s "$1" --argjson more "${2:-{\}}" '{name: "security", state: $s} + $more'; }
MISS="blocked — CI incomplete at $H31, though PRs into master get security from app 123: "
assert_match "another app's check of that name does not count" "$(gate 123 "$(check SUCCESS '{"app_id": 456}')")" "$MISS"
assert_match "nor one that names no app" "$(gate 123 "$(check SUCCESS '{"status": true}')")" "$MISS"
assert_eq "the right app's does" "$(gate 123 "$(check SUCCESS '{"app_id": 123}')")" "ready"
assert_match "…when it succeeded" "$(gate 123 "$(check SKIPPED '{"app_id": 123}')")" "blocked — CI unconfirmed at $H31: security: skipped"
assert_eq "a requirement of no app takes any" "$(gate null "$(check SUCCESS '{"app_id": 456}')"):$(gate null "$(check SUCCESS '{"status": true}')")" "ready:ready"

# --- a START_FEATURE replayed after something changed ------------------------------------------------
prd 40; slice 41 40; slice 42 40
assert_eq "routed" "$(go 40)" "START_FEATURE 40"
# refused <name>: started now, it makes no branch and says to route again.
refused() { assert_eq "$1: no branch" "$(ig feature_start 40; echo "rc $?"):$(refs | grep -c prd/40-)" "RETRY: #40 is no new PRD that ships on a feature branch any more"$'\n'"rc 3:0"; }
STENSWF_OWNER_REVIEW=slice refused "ownerReview is slice by now"
STENSWF_PR_SCOPE=prd refused "the scope is the PRD by now"
assert_match "a setting that cannot be read" "$(STENSWF_OWNER_REVIEW=both ig feature_start 40)" "BLOCKED: stenswf_config: invalid ownerReview 'both'"
issue_set 42 closed not_planned; refused "one slice is left"; issue_set 42 open ""
P41=$(direct impl/41-x "Closes #41"); refused "a slice has a PR into the default branch"; pr_set "$P41" '.state = "closed"'
# A slice branch without a PR: the PRD is under way.
unpr() { assert_eq "$1: under way" "$(go 40 | cut -d' ' -f1)" "DISPATCH"; refused "$1"; }
unpr "a slice branch here and on origin"
git branch -qD impl/41-x; git update-ref -d refs/remotes/origin/impl/41-x; unpr "a slice branch on origin only"
mv "$WORK/origin.git" "$WORK/away.git"
assert_eq "an origin that cannot be read is not 'no branch'" "$(_ROUTE_S=$(jq -nc '{parent: {type: "prd", state: "open", html_url: "u"}, slices: [41, 42 | {number: ., member: true, state: "open"}]}'); _route_start 40)" \
  "HANDBACK blocked $W/issues/40 — cannot read whether origin has a branch of a slice of #40"
mv "$WORK/away.git" "$WORK/origin.git"
git push -q origin :refs/heads/impl/41-x; git branch -q impl/41-x master; unpr "a local slice branch"; git branch -qD impl/41-x
P40=$(direct impl/40-x "Closes #40"); refused "a PR delivers the whole PRD"; pr_set "$P40" '.state = "closed"'
assert_match "all as it was: started" "$(ig feature_start 40)" "prd/40-integration "
assert_match "resumed, whatever the setting says by now: the same branch" "$(STENSWF_OWNER_REVIEW=slice ig feature_start 40)" "prd/40-integration "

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
