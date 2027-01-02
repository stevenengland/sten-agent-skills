#!/usr/bin/env bash
# The acceptance run of #165: a driver takes a PRD from its slices to the one
# pull request the owner merges. The driver, its workers and the owner are
# played here; every decision is route_next's and every driver action
# integration.sh's.
#
# Run: bash plugins/stenswf/tests/integration-run.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"
source "$ROOT/scripts/integration.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
go() { STENSWF_ROUTE_ENTRY=$1 route_next "$1"; }
merges() { git log --merges --format=%s "$1" | grep -c "$2"; }

# The loop pair on <pr-url>: the specialists due, each thread and each piece of
# feedback handled, then convergence.
pair() {
  local n=${1##*/} ctx due k v rest
  ctx=$(pr_context "$n") || { echo "pair: no context" >&2; return 1; }
  due=$(specialists_due "$ctx" full); [ -z "$due" ] || note_specialists "$n" "$(head_of "$1")" "ran" $due >/dev/null
  echo "$n $(echo $due)" >> "$WORK/specialists"
  resolve_all "$1"
  while IFS=$'\t' read -r k v rest; do [ -z "$k" ] || { echo "$rest" >> "$WORK/fed"; feedback_handled "$n" "$k" "$v" applied "Done." >/dev/null; }; done < <(feedback_open "$n")
  converge_or_hold "$n" "$(head_of "$1")" >/dev/null
}
# drive <prd> [<stop-at-action>]: route and act until a hand-back, or until an
# action that starts with the second argument, which is not carried out. Each
# action goes to $LOG; on_<word> functions play what happens around it.
drive() {
  local act s i; : > "$LOG"
  for i in $(seq 80); do
    act=$(go "$1"); echo "$act" >> "$LOG"
    [ -z "${2:-}" ] || [[ $act != "$2"* ]] || { echo "$act"; return; }
    set -- "$1" "${2:-}" $act
    case $3 in
      START_FEATURE) ig feature_start "$4" >/dev/null ;;
      MERGE_SLICE) ig feature_merge "$4" "$5" "$6" > "$WORK/out" || cat "$WORK/out" >&2 ;;
      CLOSE_SLICE) ig feature_close "$4" "$5" >/dev/null ;;
      SYNC_FEATURE) ig feature_sync "$4" "${VERIFY:-true}" > "$WORK/out" 2>/dev/null || { cat "$WORK/out"; return; } ;;
      FINAL_PR) ig feature_final "$4" > "$WORK/out" || { cat "$WORK/out"; return; } ;;
      CLOSE) forge issue_close "$4" completed ;;
      DISPATCH)
        case $4 in
          review-loop+apply-loop) pair "$5" ;;
          ship-light) ship "$5" "$(file_of "$5")" >/dev/null; on_shipped "$5" ;;
        esac
        for s in $(grep -oE 'plan-light [0-9]+' <<<"$act" | cut -d' ' -f2); do planned "$s"; done ;;
      *) echo "$act"; return ;;
    esac
    set -- "$1" "$2"
  done; echo "no end after 80 actions"
}
LOG="$WORK/log"; file_of() { echo "s$1"; }; on_shipped() { :; }
did() { grep -c "^$1" "$WORK"/log*; }

# --- A → B → C ---------------------------------------------------------------------------------
raw 5; prd 10 "request_ref: 5"; slice 11 10; slice 12 10 11; slice 13 10 12
setst '.issues["5"].comments = [{id: 1, author: "test-owner", body: "Triaged → PRD #10", created_at: "2026-01-01T00:00:00Z", updated_at: "2026-01-01T00:00:00Z"}]'
M0=$(git rev-parse origin/master)
assert_match "A is planned, shipped and reviewed on the feature branch" "$(drive 10 MERGE_SLICE)" "MERGE_SLICE $W/pull/"
assert_eq "…which was started first, once" "$(head -3 "$LOG")" $'START_FEATURE 10\nDISPATCH plan-light 11\nDISPATCH ship-light 11 @prd/10-integration'
cp "$LOG" "$WORK/log1"; PA=$(sed -n 's/^MERGE_SLICE \([^ ]*\) .*/\1/p' "$LOG")
GH_FAKE_USER=test-peer submit_approval "${PA##*/}" "reviewer loop: nothing more to say"
note_capped "${PA##*/}" "Capped once: one thread was open" >/dev/null
# The driver dies right after GitHub merged A, before A's issue is closed.
forge pr_merge "$PA" "$(head_of "$PA")" >/dev/null
assert_eq "crash after A's merge: merged, its issue still open" "$(forge pr_get state "$PA"):$(istate 11)" "MERGED:open:"
# The owner wrote on A before it merged too, and commanded a bot; an approval and
# a cap summary are stenswf's own.
owner gh api -X POST "repos/{owner}/{repo}/issues/${PA##*/}/comments" -f body="the colour is wrong, do not merge yet" >/dev/null
owner gh api -X POST "repos/{owner}/{repo}/issues/${PA##*/}/comments" -f body="@coderabbitai full review" >/dev/null
setst --arg n "${PA##*/}" '(.pulls[$n].comments[] | select(.body | test("colour|coderabbit"))) |= (.created_at = "2026-01-01T00:00:00Z" | .updated_at = .created_at)
  | .pulls[$n].reviews += [{id: 70, author: "test-owner", state: "COMMENTED", body: "early review text", submitted_at: "2026-01-01T00:00:00Z", commit_id: "x"}]'
thread "$PA" "early inline, resolved by the pair"; resolve_all "$PA"
# The owner writes on A after it merged, in all three places; the device check is deferred on B.
sleep 1
owner gh api -X POST "repos/{owner}/{repo}/issues/${PA##*/}/comments" -f body="Please also log the theme. Closes #10" >/dev/null
setst --arg n "${PA##*/}" '.pulls[$n].reviews += [{id: 77, author: "test-owner", state: "COMMENTED", body: "And a shortcut", submitted_at: "2099-01-01T00:00:00Z", commit_id: "x"}]'
thread "$PA" "inline: name it dark"; setst --arg n "${PA##*/}" '.pulls[$n].threads[-1].comments[0].created_at = "2099-01-02T00:00:00Z"'
on_shipped() { [ "$1" != 12 ] || { land elsewhere; note_unverified "$(forge pr_get number impl/12-x)" abc12 "Unverified (environment): looks right on a phone — needs a device" >/dev/null; }; }
OUT=$(drive 10)
FINAL=$(get '.pulls[] | select(.base_ref == "master" and .state == "open") | .number'); FURL=$W/pull/$FINAL
assert_eq "the restart closes A's issue first" "$(head -1 "$LOG")" "CLOSE_SLICE 11 $PA"
assert_eq "and never ships A again" "$(cat "$WORK"/log* | grep -c 'ship-light 11 ')" "1"
assert_eq "the run ends in one hand-back: the final PR" "$OUT" "HANDBACK merge $FURL — no checks reported at $(head_of "$FURL")"
assert_eq "no slice was handed to the owner on the way" "$(cat "$WORK"/log1 "$LOG" | grep -c '^HANDBACK')" "1"
assert_eq "the default branch moved during B: taken in once, before the final PR" \
  "$(grep -c '^SYNC_FEATURE' "$LOG"):$(grep -nE '^(SYNC_FEATURE|FINAL_PR)' "$LOG" | head -1 | cut -d: -f2):$(git fetch -q; git merge-base --is-ancestor origin/master origin/prd/10-integration && echo in)" "1:SYNC_FEATURE 10:in"
assert_eq "no separate capstone review, apply or cleanup PR" "$(grep -cE 'DISPATCH (review|apply) ' "$LOG")" "0"
assert_eq "thermo ran once, on the final PR, with security" "$(grep -l thermo "$WORK/specialists" | wc -l):$(grep thermo "$WORK/specialists")" "1:$FINAL security thermo"
assert_eq "every slice PR had the rest" "$(grep -c 'deepening rubric security' "$WORK/specialists")" "3"
assert_eq "what the owner wrote on A reached the pair, before the merge and after it" "$(wc -l < "$WORK/fed"):$(grep -cE 'the colour is wrong|early review text' "$WORK/fed")" "5:2"
BODY=$(forge pr_get body "$FURL")
assert_match "the final PR names each slice's PR" "$BODY" "- #11: [PR #${PA##*/}]($PA)"
assert_match "the deferred device check, never called passed" "$BODY" "not verified: \`Unverified (environment): looks right on a phone"
assert_match "the feedback, with its answer" "$BODY" "- [x] #11 ([PR #${PA##*/}]($PA)), test-owner: \`Please also log the theme. Closes #10\`"
assert_match "under its heading" "$BODY" "## Written on the slice pull requests"
assert_nomatch "no command to a bot" "$BODY" "coderabbitai"
assert_match "and when the slice PRs were read" "$BODY" "_Slice pull requests last read: 20"
assert_eq "it closes the PRD and its request, and nothing a comment says" "$(forge pr_closes "$FURL" | paste -sd' ' -)" "10 5"
assert_eq "until it merges both are open, and the default branch holds no slice" "$(istate 10):$(istate 5):$(git ls-tree -r --name-only origin/master | grep -c 'src/s1')" "open::open::0"
assert_eq "asked again, clean: the same hand-back, no second pair" "$(go 10)" "$OUT"
# A browser saves the body with CRLF.
sum() { forge pr_get body "$FURL" | tr -d '\r' | grep -cE "$1"; }
setst --arg n "$FINAL" '.pulls[$n].body |= gsub("\n"; "\r\n")'
assert_eq "a body with CRLF: one region, its closing lines once, and unchanged" \
  "$(ig feature_final 10):$(ig feature_final 10):$(sum '^<!-- stenswf:feature:start'):$(sum '^Closes #10$'):$(sum '^Closes #5$')" "$FURL unchanged:$FURL unchanged:1:1:1"
GOOD=$(forge pr_get body "$FURL"); setst --arg n "$FINAL" '.pulls[$n].body += "\n<!-- stenswf:feature:start -->\nmine\n"'; BAD=$(forge pr_get body "$FURL")
assert_match "malformed markers: refused, the body left alone" "$(ig feature_final 10 2>/dev/null)" "BLOCKED: the summary markers in $FURL are malformed"
assert_eq "…as it was" "$(forge pr_get body "$FURL")" "$BAD"; printf '%s\n' "$GOOD" | forge pr_edit_body "$FURL" - >/dev/null
# One scan reads each collection of a slice PR once.
: > "$GH_FAKE_LOG"; feature_summary "$(delivery_state 10 | jq -c --arg n "${PA##*/}" '.parent.feature |= (.final = null | .merged |= map(select(.number == ($n | tonumber))))')" >/dev/null
assert_eq "one scan of a slice PR: comments, reviews and inline comments once, one viewer" \
  "$(jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -oE "(issues|pulls)/${PA##*/}/(comments|reviews)|api user" | sort | uniq -c | awk '{ printf "%s ", $1 }')" "1 1 1 1 "
# Comments too long for a command line.
cp "$S" "$WORK/keep.json"; head -c 180000 /dev/zero | tr '\0' x > "$WORK/big"
setst --rawfile b "$WORK/big" --arg n "${PA##*/}" '.pulls[$n].comments += [{id: 88, author: "test-owner", body: ("long " + $b), created_at: "2099-01-01T00:00:00Z", updated_at: "2099-01-01T00:00:00Z"}]'
assert_match "very long comments are carried" "$(feature_summary "$(delivery_state 10)" 2>&1)" '`long xxx'
mv "$WORK/keep.json" "$S"
# A reviewer who may approve does not, while a slice PR's claim is live.
CL=$(get '.pulls[] | select(.head_ref == "impl/12-x") | .number')
held_by() { GH_FAKE_USER=test-peer converge_or_hold "$FINAL" "$(head_of "$FURL")"; }
assert_eq "an inherited claim: converged, but not approved" "$(held_by):$(get ".pulls[\"$FINAL\"].reviews | length")" "needs-human 1:0"
assert_match "listing it, with its PR" "$(get ".pulls[\"$FINAL\"].comments[-1].body")" "looks right on a phone — needs a device ([PR #$CL]($W/pull/$CL))"
assert_eq "a slice PR that cannot be read is not 'no claims'" "$(list_unverified() { [ "$1" = "$FINAL" ]; }; held_by 2>/dev/null; echo "rc $?")" "rc 1"
cp "$S" "$WORK/keep.json"; setst --arg n "$CL" '.pulls[$n].comments |= map(select(.body | contains("stenswf-unverified") | not))'
assert_eq "its comment deleted: approved" "$(held_by):$(get ".pulls[\"$FINAL\"].reviews[-1].state")" "approved-route:APPROVED"
mv "$WORK/keep.json" "$S"
# Feedback edited after it was answered, at an unmoved head.
H=$(head_of "$FURL"); : > "$WORK/fed"
setst --arg n "${PA##*/}" '(.pulls[$n].comments[] | select(.body | startswith("Please"))) |= (.body = "Please log the theme and the time" | .updated_at = "2099-01-03T00:00:00Z")'
# An answer without a commit wakes the reviewer. `sleep` is where the other side acts.
cp "$S" "$WORK/before.json"; ig feature_final 10 >/dev/null; FB_K=$(feedback_open "$FINAL" | cut -f1,2); cp "$S" "$WORK/keep.json"
for how in answered declined; do
  cp "$WORK/keep.json" "$S"
  assert_eq "feedback $how, nothing pushed: the reviewer wakes" \
    "$(sleep() { feedback_handled "$FINAL" $FB_K "$how" "no change" >/dev/null; }; wait_for_implementer "$FINAL" "$H" 120 1)" "threads-changed"
done; cp "$WORK/keep.json" "$S"
assert_eq "nothing answered: it waits" "$(sleep() { command sleep 1; }; wait_for_implementer "$FINAL" "$H" 1 1)" "timeout"
mv "$WORK/before.json" "$S"
assert_match "an edited comment: the final PR is brought up to date, then the pair runs" "$(drive 10)" "HANDBACK merge $FURL"
assert_eq "…on the new text, once" "$(grep -cE '^(FINAL_PR|DISPATCH review-loop)' "$LOG"):$(cat "$WORK/fed")" \
  "3:- [ ] #11 ([PR #${PA##*/}]($PA)), test-owner: \`Please log the theme and the time\` ([comment]($(get ".pulls[\"${PA##*/}\"].comments[] | select(.body | startswith(\"Please\")) | \"$PA#issuecomment-\(.id)\"")))"
# The default branch moves again after the final review.
land later
assert_match "the base moved again: taken in, and the new head reviewed" "$(drive 10)" "HANDBACK merge $FURL"
assert_eq "…in that order" "$(grep -cE '^SYNC_FEATURE' "$LOG"):$(grep -c 'DISPATCH review-loop' "$LOG"):$([ "$(head_of "$FURL")" != "$H" ] && echo moved)" "1:1:moved"
owner_merges "$FURL"; git fetch -q origin
assert_eq "the owner's one merge delivers the PRD and closes it with its request" "$(istate 10):$(istate 5):$(git show origin/master:src/s13)" "closed:completed:closed:completed:slice 13"
assert_eq "re-entry: done" "$(go 10)" "HANDBACK done $W/issues/10 — #10 is closed, and every slice of it"
# Delivered: what counts is what the final PR took along, also once the branch is gone.
git push -q origin :refs/heads/prd/10-integration; git clone -q "$WORK/origin.git" "$WORK/clone2" 2>/dev/null
assert_eq "its branch deleted, a fresh clone still sees it delivered" "$(cd "$WORK/clone2" && bash "$ROOT/scripts/feature.sh" feature_state 10 | jq -c '[.state, (.merged | length)]')" '["delivered",3]'
cp "$S" "$WORK/keep.json"; setst --arg n "${PA##*/}" --arg m "$(git commit-tree "$M0^{tree}" -p "$M0" -m late)" '.pulls[$n].merge_commit_sha = $m'
assert_match "a slice PR the final PR did not take along: blocked, naming it" "$(go 10)" "the final PR #$FINAL did not deliver #${PA##*/}, merged into prd/10-integration"
assert_match "…and a delivered branch is never abandoned for it" "$(ig feature_abandon 10 x):$(istate 11)" "BLOCKED: the final PR #$FINAL did not deliver"
mv "$WORK/keep.json" "$S"
assert_eq "a slice's landing is found for the archive sweep" "$(delivery_landed_by 11 master | jq -r .url)" "$PA"

# --- another PRD waited for that merge -----------------------------------------------------------
prd 40; slice 41 40 13; slice 42 40
assert_eq "a slice of another PRD blocked by C may start now" "$(blockers_unmet 41 13)" ""

# --- eleven slices, one of them started by hand, a real conflict -----------------------------------
prd 60; for i in $(seq 61 71); do slice "$i" 60; done
ig feature_start 60 >/dev/null
# The manual start: ship-light joins, its owner merges by hand, and the driver takes over.
PM=$(ship 61); assert_eq "a manual shipper joins the feature branch" "$(forge pr_get baseRefName "$PM")" "prd/60-integration"
forge pr_merge "$PM" "$(head_of "$PM")" >/dev/null
# 62 to 70 are integrated already, as the driver leaves them.
git fetch -q origin; git checkout -q --detach origin/prd/60-integration
for i in $(seq 62 70); do echo "slice $i" > "src/s$i"; git add -A; git commit -qm "slice $i"; done; git push -q origin HEAD:prd/60-integration 2>/dev/null
setst --arg m "$(git rev-parse HEAD)" 'reduce range(62; 71) as $i (.; .issues[$i | tostring] |= (.state = "closed" | .state_reason = "completed")
  | .pulls[$i + 800 | tostring] = (.pulls[.pulls | to_entries | map(select(.value.base_ref == "prd/60-integration")) | first.key]
    | .number = $i + 800 | .title = "Slice \($i)" | .body = "Closes #\($i)" | .head_ref = "impl/\($i)-x" | .merge_commit_sha = $m | .threads = [] | .comments = []))'
git checkout -q master
file_of() { [ "$1" != 71 ] && echo "s$1" || echo clash; }
on_shipped() { [ "$1" != 71 ] || land clash theirs; }
VERIFY='test -f src/s70'
OUT=$(drive 60)
assert_eq "the driver closes what was merged by hand first" "$(head -1 "$LOG")" "CLOSE_SLICE 61 $PM"
assert_eq "a conflict with the default branch: handed back, naming the file, nothing guessed" "$OUT" \
  "BLOCKED: origin/master does not merge into prd/60-integration; in conflict: src/clash. Merge it there by hand and commit, then re-run the driver"
assert_eq "nothing half-merged is left" "$(git status --porcelain | wc -l):$(git rev-parse HEAD)" "0:$(git rev-parse origin/prd/60-integration)"
git merge -q origin/master >/dev/null 2>&1; echo both > src/clash; git add -A; git commit -qm "merge master"
VERIFY='test ! -f src/s70'
assert_match "checks that fail on the merge: not pushed" "$(drive 60)" "BLOCKED: the checks fail on prd/60-integration with master merged in"
assert_eq "…the feature branch is as it was" "$(git log -1 --format=%s origin/prd/60-integration)" "Merge pull request #$(forge pr_get number impl/71-x)"
VERIFY='test -f src/s70'
assert_match "repaired by hand: the driver goes on from there" "$(drive 60)" "HANDBACK merge $W/pull/"
F60=$(get '.pulls[] | select(.head_ref == "prd/60-integration") | .number')
assert_eq "more than ten slices: each listed, only the PRD closed by it" "$(forge pr_get body "$F60" | grep -cE '^- #(6[1-9]|7[01]): \[PR '):$(forge pr_closes "$F60")" "11:60"
setst --arg n "$F60" '.pulls[$n].state = "closed"'
assert_match "the owner closes the final PR: no new one is opened over their head" "$(go 60)" "HANDBACK blocked $W/pull/$F60 — the final PR was closed without merging"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
