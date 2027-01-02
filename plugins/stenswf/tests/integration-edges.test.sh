#!/usr/bin/env bash
# A PRD's feature branch (#165), the cases at its edges: bodies saved with
# CRLF, a branch abandoned while empty, a close that was interrupted, a question
# parked on the PRD, a required check that did not run, and what an issue or a
# merged PR says changed after the fact. One small scene
# each, on a real git origin and the harness's fake GitHub; the whole run is in
# integration.test.sh, integration-merge.test.sh and integration-run.test.sh.
#
# Run: bash plugins/stenswf/tests/integration-edges.test.sh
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

# --- bodies saved with CRLF throughout --------------------------------------------------
raw 9; prd 10 "request_ref: 9"; slice 11 10; slice 12 10 11
BASE=$(git rev-parse origin/master)
setst '.issues[].body |= gsub("\n"; "\r\n")'
assert_eq "the PRD: type, base and request, each without the CR" "$(delivery_state 10 | jq -c '.parent | [.type, .prd_base_sha, .request]')" "[\"prd\",\"$BASE\",9]"
assert_eq "its feature branch is found" "$(ig feature_start 10 | cut -d' ' -f1):$(slice_base 11)" "prd/10-integration:prd/10-integration"
P11=$(ship 11)
assert_eq "a slice PR names its slice and its PRD" "$(pr_context "${P11##*/}" | jq -c '[.mode, .target, .parent]')" '["slice",11,10]'
merge_api "$P11"
assert_eq "a blocker of the same PRD is met once merged there" "$(blocker_met "$(forge issue_json 11)" 10; echo $?)" "0"
assert_eq "the slice is closed" "$(ig feature_close 11 "$P11"):$(istate 11)" "closed #11: integrated by $P11:closed:completed"
P12=$(ship 12); merge_api "$P12"; ig feature_close 12 "$P12" >/dev/null
FINAL=$(ig feature_final 10 | cut -d' ' -f1)
assert_eq "the final PR is about the PRD; its request is no slice of it" "$(pr_context "${FINAL##*/}" | jq -c '[.mode, .target, .parent]')" '["prd",10,10]'

# --- abandoned while empty, then deleted ------------------------------------------------
prd 20; slice 21 20; slice 22 20
assert_eq "no branch, no merge and no record: none, so it starts" "$(feature_state 20 | jq -r .state):$(go 20)" "none:START_FEATURE 20"
ig feature_start 20 >/dev/null
assert_match "abandoned with nothing merged" "$(ig feature_abandon 20 "one PR each")" "abandoned prd/20-integration"
git push -q origin :refs/heads/prd/20-integration
assert_eq "deleted after that: still abandoned, never started again" "$(feature_state 20 | jq -r .state):$(go 20)" "abandoned:DISPATCH plan-light 21 & plan-light 22"
assert_eq "…also when asked for by name" "$(ig feature_start 20):$(slice_base 21)" "BLOCKED: prd/20-integration is abandoned:master"
setst '.fail_rules = [{argv_regex: "issues/20/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_eq "a record that cannot be read is not 'none'" "$(go 20)" "HANDBACK blocked $W/issues/20 — cannot read the comments of #20"
setst '.fail_rules = []'

# --- a close interrupted at every point ---------------------------------------------------
# left <n>: what a slice's issue says: its state, and how often the merge is recorded on it.
left() { echo "$(istate "$1"):$(get ".issues[\"$1\"].comments | length")"; }
# failing <forge operation> <command>...: that write fails, as after a crash before it.
failing() { ( OP=$1; shift; forge() { [ "$1" != "$OP" ] || return 1; bash "$ROOT/scripts/forge.sh" "$@"; }; "$@" ) >/dev/null; }
prd 30; slice 31 30; slice 32 30; slice 33 30; ig feature_start 30 >/dev/null; planned 32 33
P31=$(ship 31); merge_api "$P31"
failing comment feature_close 31 "$P31"
assert_eq "stopped before the record: still open, so the route finds it" "$(left 31):$(go 30)" "open::0:CLOSE_SLICE 31 $P31"
failing issue_close feature_close 31 "$P31"
assert_eq "stopped before the close: recorded, open, found again" "$(left 31):$(go 30)" "open::1:CLOSE_SLICE 31 $P31"
assert_eq "the next call closes it and records it no second time" "$(ig feature_close 31 "$P31"):$(left 31)" "closed #31: integrated by $P31:closed:completed:1"
assert_eq "so a closed slice always has its record, and nothing is left to do" "$(go 30)" "DISPATCH ship-light 32 @prd/30-integration"
forge issue_reopen 31
go 30 >/dev/null; STENSWF_UNATTENDED=1 go 31 > "$WORK/out"
assert_match "reopened by the owner: held" "$(cat "$WORK/out")" "HANDBACK blocked $P31 — #31 was reopened after that PR merged"
assert_match "…and not closed again" "$(ig feature_close 31 "$P31"):$(istate 31)" "BLOCKED: #31 was reopened after $P31 merged; it stays open:open:reopened"
setst '.issues["31"].comments = []'
assert_match "…nor when the record is missing" "$(ig feature_close 31 "$P31")" "BLOCKED: #31 was reopened"
setst '.fail_rules = [{argv_regex: "issues/31/events", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_match "a history that cannot be read: held" "$(go 31):$(ig feature_close 31 "$P31")" "HANDBACK blocked $P31 — cannot read when #31 was reopened:BLOCKED: cannot read when #31 was reopened"
setst '.fail_rules = []'; forge issue_close 31 completed
# Reopened before its PR merged: no word of the owner on that merge.
forge issue_close 32 completed; forge issue_reopen 32; setst '.issues["32"].events[].created_at = "2026-01-01T00:00:00Z"'
P32=$(ship 32); merge_api "$P32"
assert_eq "reopened before the merge: to be closed" "$(istate 32):$(go 30)" "open:reopened:CLOSE_SLICE 32 $P32"
failing issue_close feature_close 32 "$P32"
assert_eq "…also when the close was interrupted after the record" "$(left 32):$(go 30):$(ig feature_close 32 "$P32"):$(left 32)" \
  "open:reopened:1:CLOSE_SLICE 32 $P32:closed #32: integrated by $P32:closed:completed:1"
forge issue_reopen 32
assert_match "reopened again after it: held" "$(go 32)" "HANDBACK blocked $P32 — #32 was reopened after that PR merged"
forge issue_close 32 completed

# --- a loop's question parked on the PRD ------------------------------------------------------
# parked <issue> <skill>: a worker's question on it, which the driver posted.
parked() {
  local r d; r=$(bash "$RR" run_start "$2"); C=$(bash "$RR" checkpoint_open "$r" "Drop the clause?" "$1")
  d=$(bash "$RR" run_start coordinate); echo Parked > "$WORK/c"; bash "$RR" run_effect "$d" issue_comment "park-$C" "$1" "$WORK/c" >/dev/null 2>&1
  bash "$RR" run_phase "$d" done >/dev/null
}
answered() { bash "$RR" checkpoint_answer "$C" yes >/dev/null; }
RR="$ROOT/scripts/run-record.sh"
# opened <branch> <issue>: an open PR into the default branch that closes it.
opened() { git checkout -q -b "$1" origin/master; git commit -q --allow-empty -m x; git push -q origin "$1" 2>/dev/null; git checkout -q master
  echo "Closes #$2" | forge pr_create "$1" master "T" -; }
setst '.issues["33"] |= (.state = "closed" | .state_reason = "not_planned")'
git fetch -q origin; F30=$(ig feature_final 30 | cut -d' ' -f1)
for k in review-loop apply-loop; do
  parked 30 "$k"
  assert_eq "a question of $k on the final PR: the pair resumes there, on its branch" "$(go 30)" "DISPATCH review-loop+apply-loop $F30 @prd/30-integration"
  answered
done
prd 40; slice 41 40; U=$(opened prd/40-cleanup 40); parked 40 apply-loop
assert_eq "the same on a cleanup PR" "$(go 40)" "DISPATCH review-loop+apply-loop $U @prd/40-cleanup"; answered
prd 50; slice 51 50; slice 52 50; U=$(opened impl/50-x 51); parked 50 review-loop
assert_eq "…and on a PRD-scope PR" "$(STENSWF_PR_SCOPE=prd go 50)" "DISPATCH review-loop+apply-loop $U @impl/50-x"; answered
parked 51 review-loop
assert_eq "a slice's question still finds the slice's PR" "$(STENSWF_PR_SCOPE=prd go 50)" "DISPATCH review-loop+apply-loop $U @impl/50-x"; answered

# --- a check the default branch requires, which the feature branch does not ---------------------
prd 60; slice 61 60; slice 62 60; ig feature_start 60 >/dev/null; P61=$(ship 61); H61=$(head_of "$P61")
# gate [<check>...]: the verdict with those checks, while the default branch requires `security`.
gate() { checks "$P61" "$@"; ( forge() { if [ "$1" = required_checks ]; then echo '[{"name": "security", "app": null}]'; else bash "$ROOT/scripts/forge.sh" "$@"; fi; }; _route_gate "$P61" "$H61" ready master ); }
assert_eq "it succeeded: ready" "$(gate test:SUCCESS security:SUCCESS)" "ready"
assert_eq "skipped: not ready" "$(gate test:SUCCESS security:SKIPPED)" "blocked — CI unconfirmed at $H61: security: skipped"
assert_eq "neutral: not ready" "$(gate test:SUCCESS security:NEUTRAL)" "blocked — CI unconfirmed at $H61: security: neutral"
assert_eq "another check may be skipped" "$(gate test:SKIPPED security:SUCCESS)" "ready"
assert_match "not reported: not ready" "$(gate test:SUCCESS)" "blocked — CI incomplete at $H61, though PRs into master get security"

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
sweep() { bash "$ROOT/scripts/archive-closed.sh" 2>&1 | grep "#$1\b"; }
# redone <n>: a tree of <n> whose review is applied, its issue closed.
redone() { mkdir -p ".stenswf/$1/review"; echo x > ".stenswf/$1/review/slice.md"; touch -d 2026-01-01 ".stenswf/$1/review/slice.md"; echo '{"entries": [{"status": "applied"}]}' > ".stenswf/$1/apply-state.json"
  [ "$(istate "$1")" = closed:completed ] || forge issue_close "$1" completed; }
redone 71
assert_match "the PRD is open: kept, and no plan any more" "$(sweep 71):$(ls .stenswf/71/spent)" "kept #71: its PRD #70 is still open:.stenswf/71/spent"
issue_closed() { setst --arg n "$1" '.issues[$n] |= (.state = "closed" | .state_reason = "completed")'; }
issue_closed 70
assert_match "the PRD closed, merged into an open feature branch: archived" "$(sweep 71)" "archived #71"
redone 72; setst '.fail_rules = [{argv_regex: "issues/70/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_match "the branch's state cannot be read: kept" "$(sweep 72)" "kept #72: holds review/ and its merged PR cannot be read"
setst '.fail_rules = []'; setst --arg n "${F70##*/}" '.pulls[$n].state = "closed"'; rm -rf .stenswf/72
ig feature_abandon 70 "one PR each" >/dev/null 2>&1; redone 72
assert_match "abandoned: its old merge is no delivery, the new work's tree stays" "$(sweep 72)" "kept #72: holds review/ and no merged PR closes it"
# merged <pr-url>: the owner merged it into the default branch.
merged() { setst --arg n "${1##*/}" '.pulls[$n] |= (.state = "merged" | .merged_at = "2026-06-01T00:00:00Z" | .merge_commit_sha = .head_sha)'; }
U=$(opened impl/72-again 72); merged "$U"
assert_match "…until the new PR merges" "$(sweep 72)" "archived #72"
merged "$FINAL"; issue_closed 10; redone 11
assert_eq "merged into a delivered one: archived" "$(feature_state 10 | jq -r .state):$(sweep 11 | cut -d' ' -f1,2)" "delivered:archived #11"

# --- the final PR closes the PRD and its request as they are now ------------------------------------
# front <issue> <jq on its body>; closes <pr-url>: what it closes, as GitHub reads the body.
front() { setst --arg n "$1" ".issues[\$n].body |= ($2)"; }
closes() { forge pr_closes "$1" | paste -sd' ' -; }
body_set() { setst --arg n "${1##*/}" ".pulls[\$n].body |= ($2)"; }
# integrated <slice>...: each ships, merges into the feature branch and is closed there.
integrated() { local s p; for s; do p=$(ship "$s"); merge_api "$p"; ig feature_close "$s" "$p" >/dev/null; done; git fetch -q origin; }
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

# --- a blocker that is open again, or new, holds a slice PR that is ready ----------------------------
raw 6; prd 90; slice 91 90; slice 92 90; ig feature_start 90 >/dev/null; planned 91 92
P91=$(ship 91); converge "$P91"; H91=$(head_of "$P91"); MERGE="MERGE_SLICE $P91 $H91 prd/90-integration"
: > "$GH_FAKE_LOG"; assert_eq "no blocker: to be merged" "$(go 90)" "$MERGE"
assert_eq "…its checks were read once" "$(jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -c "commits/$H91/check-runs")" "1"
# waits <name>: #91 is not merged for #6, by the route nor a replayed line; #92 goes on.
waits() {
  assert_eq "$1: held, independent work goes on" "$(go 90)" "DISPATCH ship-light 92 @prd/90-integration"
  assert_eq "$1: the replayed line merges nothing" "$(ig feature_merge "$P91" "$H91" prd/90-integration; echo "rc $?"):$(forge pr_get state "$P91"):$(istate 91)" \
    "BLOCKED: #91 is blocked by #6, which is not done"$'\n'"rc 1:OPEN:open:"
}
front 91 'sub("blocked_by: "; "blocked_by: 6")'; waits "a blocker added since"
setst '.issues["92"] |= (.state = "closed" | .state_reason = "not_planned")'
assert_eq "nothing else to do: handed back, the report naming it" "$(go 90):$(grep '^#91 ' "$WORK/report")" \
  "HANDBACK blocked $W/issues/90 — 1 PR blocked:#91 $P91 at $H91: blocked — #91 is blocked by #6, which is not done"
setst '.issues["92"] |= (.state = "open" | .state_reason = null)'
forge issue_close 6 completed; assert_eq "it is done: to be merged" "$(go 90)" "$MERGE"
forge issue_reopen 6; waits "the blocker was reopened"
forge issue_close 6 completed; assert_match "done again: merged" "$(ig feature_merge "$P91" "$H91" prd/90-integration)" "merged $P91"

# --- a loop's question that nobody has parked yet, before a PR is handed to the owner ----------------
# asks <issue> <skill>: that worker stopped right after it opened a question there.
asks() { ASKS=$(bash "$RR" run_start "$2"); C=$(bash "$RR" checkpoint_open "$ASKS" "Drop the clause?" "$1"); }
# holds <name> <entry> <pr-url> <head-branch> <asked-on> <hand-back's issue>: the question, until its answer, stops the merge hand-back.
holds() {
  local m="HANDBACK merge $3 — no checks reported at $(head_of "$3")"
  assert_eq "$1: converged" "$(go "$2")" "$m"
  asks "$5" apply-loop
  assert_eq "$1: a question still open, the pair resumes there" "$(go "$2")" "DISPATCH review-loop+apply-loop $3 @$4"
  assert_eq "$1: …unattended, it holds" "$(STENSWF_UNATTENDED=1 go "$2")" "HANDBACK parked $W/issues/$6 — waiting on the owner: $C open on $W/issues/$5"
  mv ".stenswf/_runs/$ASKS/state.md" "$WORK/state.md"
  assert_match "$1: …a run record that cannot be read holds" "$(go "$2")" "HANDBACK blocked $3 — cannot read the workers' runs"
  mv "$WORK/state.md" ".stenswf/_runs/$ASKS/state.md"
  answered; assert_eq "$1: …answered, the owner's to merge" "$(go "$2")" "$m"
}
prd 100; slice 101 100; slice 102 100; ig feature_start 100 >/dev/null
P=$(ship 101); merge_api "$P"; ig feature_close 101 "$P" >/dev/null; git fetch -q origin
setst '.issues["102"] |= (.state = "closed" | .state_reason = "not_planned")'
F100=$(ig feature_final 100 | cut -d' ' -f1); converge "$F100"
holds "the final PR" 100 "$F100" prd/100-integration 100 100
prd 110; slice 111 110; U=$(opened prd/110-cleanup 110); converge "$U"; setst '.issues["111"] |= (.state = "closed" | .state_reason = "not_planned")'
holds "the cleanup PR" 110 "$U" prd/110-cleanup 110 110
prd 120; slice 121 120; U=$(opened impl/120-x 120); setst --arg n "${U##*/}" '.pulls[$n].body += "\nCloses #121"'; converge "$U"
export STENSWF_PR_SCOPE=prd; holds "the PRD-scope PR" 120 "$U" impl/120-x 121 120; unset STENSWF_PR_SCOPE
prd 130; slice 131 130; slice 132 130 131; U=$(opened impl/131-x 131); converge "$U"
holds "a slice driven alone" 131 "$U" impl/131-x 131 131
printf 'done\nLOOP_CONVERGED %s %s\n' "$U" "$(head_of "$U")" > "$WORK/env"; asks 130 prd-from-grill-me
assert_eq "…also when its loop has just converged" "$(STENSWF_UNATTENDED=1 go 131 "$WORK/env" review-loop)" "HANDBACK parked $W/issues/131 — waiting on the owner: $C open on $W/issues/130"
answered; assert_match "…answered, the owner's to merge" "$(go 131 "$WORK/env" review-loop)" "HANDBACK merge $U"
# The owner merges each slice: no feature branch, or ownerReview=slice by now.
asks 131 apply-loop
assert_eq "slices the owner merges: the pair resumes" "$(go 130)" "DISPATCH review-loop+apply-loop $U @impl/131-x"
assert_eq "…unattended, held" "$(STENSWF_UNATTENDED=1 go 130)" "HANDBACK parked $W/issues/130 — waiting on the owner: $C open on $W/issues/131"
answered; assert_eq "…answered, handed over" "$(go 130)" "HANDBACK merge $W/issues/130 — 1 PR ready, 1 slice waits"
prd 140; slice 141 140; slice 142 140; ig feature_start 140 >/dev/null; P=$(ship 141); converge "$P"; asks 141 review-loop
setst '.issues["142"] |= (.state = "closed" | .state_reason = "not_planned")'
assert_eq "ownerReview=slice on a feature branch: the same" "$(STENSWF_OWNER_REVIEW=slice go 140):$(STENSWF_OWNER_REVIEW=slice STENSWF_UNATTENDED=1 go 140)" \
  "DISPATCH review-loop+apply-loop $P @impl/141-x:HANDBACK parked $W/issues/140 — waiting on the owner: $C open on $W/issues/141"; answered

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

# --- a slice reopened while its tree is kept ---------------------------------------------------------
export STENSWF_OWNER_REVIEW=slice
prd 280; slice 281 280; slice 282 280 281; planned 281; echo '{"branch": "impl/281-old"}' > .stenswf/281/manifest.json; rm .stenswf/281/plan-light.md
U=$(opened impl/281-old 281); merged "$U"; forge issue_close 281 completed; sweep 281 >/dev/null
assert_eq "closed and kept: the files are there, the plan counts as none" "$(ls .stenswf/281 | paste -sd, -):$(delivery_state 280 | jq -r '.slices[0].plans')" "manifest.json,spent:none"
forge issue_reopen 281
assert_eq "reopened: planned anew, never the old plan again" "$(go 280)" "DISPATCH plan-light 281"
assert_eq "…nor on its old branch by its record" "$(delivery_recorded_branch 281)" ""
unset STENSWF_OWNER_REVIEW
# abandoned: its plan was written for that branch, so it goes at once, the PRD open or not.
prd 290; slice 291 290; slice 292 290; ig feature_start 290 >/dev/null; planned 291; P291=$(ship 291); merge_api "$P291"; ig feature_close 291 "$P291" >/dev/null; sweep 291 >/dev/null
assert_match "kept while the PRD is under way" "$(ls .stenswf/291 | paste -sd, -)" "plan-light.md,spent"
ig feature_abandon 290 "one PR each" >/dev/null 2>&1
assert_eq "abandoned: archived at once" "$([ -e .stenswf/291 ] && echo live):$(ls .stenswf/.archive | grep -c '^291-')" ":1"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
