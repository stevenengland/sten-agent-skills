#!/usr/bin/env bash
# Behavior tests for the coordinated run record (`scripts/run-record.sh`).
#
# A replacement worker must resume at the recorded phase, and an answer must be
# applied exactly once: a repeated or unknown checkpoint ID is refused without
# touching the record, so a dead worker never loses or repeats a decision. Its
# external actions replay default-deny: only registered handlers run again.
#
# Run: bash plugins/stenswf/tests/run-record.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SCRIPT="$HERE/../scripts/run-record.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
git init -q "$WORK/repo"

# Each call is a fresh process, as a replacement worker would be.
rr() { ( cd "$WORK/repo" && bash "$SCRIPT" "$@" ); }

# --- run_start ----------------------------------------------------------------
RUN=$(rr run_start prd-from-grill-me)
[[ "$RUN" =~ ^prd-from-grill-me-[0-9]{8}T[0-9]{6}Z$ ]] \
  && ok "run_start returns <skill>-<yyyymmddThhmmssZ>" \
  || fail "run_start returns <skill>-<yyyymmddThhmmssZ> (got '$RUN')"
REC="$WORK/repo/.stenswf/_runs/$RUN/state.md"
assert_file "run_start creates the run record" "$REC"
assert_eq "a new run starts at intake" "$(rr run_phase "$RUN")" "intake"
assert_eq "the run record is ignored by git" \
  "$(git -C "$WORK/repo" check-ignore -q ".stenswf/_runs/$RUN/state.md" && echo ignored)" "ignored"
RUN2=$(rr run_start prd-from-grill-me)
assert_eq "two runs started in the same second get distinct IDs" \
  "$([ "$RUN" != "$RUN2" ] && [ -f "$WORK/repo/.stenswf/_runs/$RUN2/state.md" ] && echo distinct)" "distinct"

# --- run_phase ----------------------------------------------------------------
rr run_phase "$RUN" step-2a
assert_eq "run_phase records the phase" "$(rr run_phase "$RUN")" "step-2a"
rr run_phase "$RUN" step-3 77
assert_eq "run_phase records the issue once known" "$(grep '^issue:' "$REC")" "issue: 77"

# --- checkpoint_open ------------------------------------------------------------
C1=$(rr checkpoint_open "$RUN")
assert_eq "the first checkpoint is <run>/C1" "$C1" "$RUN/C1"
C2=$(rr checkpoint_open "$RUN")
assert_eq "the next checkpoint is <run>/C2" "$C2" "$RUN/C2"
assert_match "an open checkpoint is pending in the record" "$(read_file "$REC")" "pending: $C1"

# --- checkpoint_answer: resume and answer once ---------------------------------
assert_eq "a replacement worker resumes at the recorded phase" "$(rr run_phase "$RUN")" "step-3"
rr checkpoint_answer "$C1" "B: keep the PRD scope" >/dev/null; RC=$?
assert_eq "an answer to a pending ID is applied" "$RC" "0"
assert_match "the answered ID is recorded with its answer" "$(read_file "$REC")" "answered: $C1 B: keep the PRD scope"
assert_nomatch "the answered ID is no longer pending" "$(read_file "$REC")" "pending: $C1"
assert_match "the other checkpoint stays pending" "$(read_file "$REC")" "pending: $C2"

BEFORE=$(cat "$REC")
ERR=$(rr checkpoint_answer "$C1" "A: something else" 2>&1); RC=$?
assert_eq "a repeated answer fails" "$RC" "1"
assert_match "a repeated answer is reported as ignored" "$ERR" "ignored: $C1 already answered"
assert_eq "a repeated answer leaves the record untouched" "$(cat "$REC")" "$BEFORE"

ERR=$(rr checkpoint_answer "$RUN/C9" "A" 2>&1); RC=$?
assert_eq "an unknown checkpoint ID fails" "$RC" "1"
assert_match "an unknown checkpoint ID is reported as ignored" "$ERR" "ignored: $RUN/C9 unknown"
assert_eq "an unknown checkpoint ID leaves the record untouched" "$(cat "$REC")" "$BEFORE"

ERR=$(rr checkpoint_answer "nope-20260101T000000Z/C1" "A" 2>&1); RC=$?
assert_eq "an unknown run fails" "$RC" "1"
assert_match "an unknown run is reported" "$ERR" "unknown run"

# Answers and phases are recorded verbatim, one line each.
C3=$(rr checkpoint_open "$RUN")
rr checkpoint_answer "$C3" "$(printf 'path C:\\temp\\new\nsecond line')" >/dev/null
assert_match "an answer keeps its backslashes and folds a newline" "$(read_file "$REC")" "answered: $C3 path C:\\temp\\new\\nsecond line"
rr run_phase "$RUN" 'step-3\t'
assert_eq "a phase keeps its backslashes" "$(rr run_phase "$RUN")" 'step-3\t'
rr run_phase "$RUN" step-3
assert_eq "the record keeps one line per field" "$(grep -c '' "$REC")" "7"

# --- answer once under failure --------------------------------------------------
# A failed state write propagates: non-zero, no answer output, still pending.
C4=$(rr checkpoint_open "$RUN" "$(printf 'Which scope?\nA: slice\nB: prd')")
mkdir "$REC.tmp"
OUT=$(rr checkpoint_answer "$C4" "B" 2>/dev/null); RC=$?
rmdir "$REC.tmp"
assert_eq "a failed write fails the answer and prints nothing" "$([ "$RC" -ne 0 ] && echo failed):$OUT" "failed:"
assert_match "and the checkpoint stays pending" "$(read_file "$REC")" "pending: $C4"

# A replacement worker of an inline brief reads the question back.
assert_eq "a checkpoint keeps its question for a replacement worker" \
  "$(rr checkpoint_question "$C4")" "$(printf 'Which scope?\nA: slice\nB: prd')"

# Competing answers: exactly one is recorded.
for i in 1 2 3 4 5 6 7 8; do ( rr checkpoint_answer "$C4" "answer-$i" > "$WORK/ans.$i" 2>/dev/null ) & done; wait
assert_eq "of competing answers exactly one is accepted" "$(cat "$WORK"/ans.* | grep -c "^answered: $C4\$")" "1"
assert_eq "and the record holds exactly one answer for it" "$(grep -cE "^(pending|answered|applied): $C4( |\$)" "$REC")" "1"

# Answered before the effects, applied after: a replacement worker re-applies
# what was answered but never applied, then marks it applied once.
assert_match "an accepted answer is listed as not yet applied" "$(rr checkpoint_unapplied "$RUN")" "$C4 answer-"
assert_eq "marking it applied reports it" "$(rr checkpoint_applied "$C4")" "applied: $C4"
assert_eq "marking it again is a no-op" "$(rr checkpoint_applied "$C4"):$(grep -c "^applied: $C4 " "$REC")" "applied: $C4:1"
assert_nomatch "an applied answer is no longer listed" "$(rr checkpoint_unapplied "$RUN")" "$C4"
ERR=$(rr checkpoint_answer "$C4" "late" 2>&1); RC=$?
assert_eq "an answer to an applied checkpoint is ignored" "$RC:$ERR" "1:ignored: $C4 already answered"

# --- the pending anchor --------------------------------------------------------------
# Given the issue, checkpoint_open writes the pending anchor (Status: parked)
# in its decisions.md, before any digest; checkpoint_applied resolves it only.
DEC="$WORK/repo/.stenswf/77/decisions.md"; mkdir -p "${DEC%/*}"
printf '# Decisions — #77\n\n### D1 — Old fork\n\n- **Category:** decision\n- **Status:** parked\n\n## Decided by coordinator\n\n- x\n' > "$DEC"
C5=$(rr checkpoint_open "$RUN" "$(printf 'Which origin wins?\nA: env')" 77)
assert_eq "an issue's checkpoint still prints its ID" "$C5" "$RUN/C5"
D2=$(between '^### D2 ' "$DEC" '^#')
assert_match "and writes its pending anchor in the issue's decisions.md" "$D2" "### D2 — Which origin wins?"
assert_match "parked while open" "$D2" "- **Status:** parked"
assert_match "naming the checkpoint" "$D2" "$C5"
assert_eq "before the coordinator digest" "$(grep -n '^##' "$DEC" | tail -1 | cut -d: -f2-)" "## Decided by coordinator"
rr checkpoint_answer "$C5" A >/dev/null; rr checkpoint_applied "$C5" >/dev/null
assert_nomatch "applying the answer resolves its anchor" "$(between '^### D2 ' "$DEC" '^#')" "Status:"
assert_match "and only its own" "$(between '^### D1 ' "$DEC" '^#')" "- **Status:** parked"

# The question's first line is the anchor's title, whole (#86 K9). Given the
# rationale, applying completes the anchor and lists it in the digest, once.
LONG="Should the archive skip a closed issue whose heartbeat is fresh, or archive it anyway?"
C6=$(rr checkpoint_open "$RUN" "$(printf '%s\nA: skip\nB: archive' "$LONG")" 77)
assert_match "the title is the question's whole first line" "$(between '^### D3 ' "$DEC" '^#')" "### D3 — $LONG"
rr checkpoint_answer "$C6" "A: skip" >/dev/null
assert_eq "applying with a rationale reports it" "$(rr checkpoint_applied "$C6" "Coordinator: a live run may still need it.")" "applied: $C6"
D3=$(between '^### D3 ' "$DEC" '^#')
assert_match "and writes the rationale" "$D3" "- **Rationale:** Coordinator: a live run may still need it."
assert_nomatch "in place of the open note" "$D3" "Open checkpoint"
assert_nomatch "resolving it" "$D3" "Status:"
DIG=$(awk '/^## Decided by coordinator/ { on = 1; next } on' "$DEC")
assert_match "and lists it in the digest" "$DIG" "- $C6 $LONG — A: skip — #77/D3"
rr checkpoint_applied "$C6" "Coordinator: again." >/dev/null
assert_eq "once" "$(grep -c "^- $C6 " "$DEC")" "1"
DEC2="$WORK/repo/.stenswf/78/decisions.md"
C7=$(rr checkpoint_open "$RUN" "Keep it?" 78); rr checkpoint_answer "$C7" yes >/dev/null
rr checkpoint_applied "$C7" "Human (via coordinator): keep it." >/dev/null
assert_eq "a decisions.md without a digest gains one at its end" \
  "$(tail -n3 "$DEC2")" "$(printf '## Decided by coordinator\n\n- %s Keep it? — yes (owner) — #78/D1' "$C7")"
# An answer recorded without a rationale is applied unfinalized; a rationale
# given later still completes the anchor (#86 K9).
C8=$(rr checkpoint_open "$RUN" "Close it?" 78); rr checkpoint_answer "$C8" yes >/dev/null
rr checkpoint_applied "$C8" >/dev/null
rr checkpoint_applied "$C8" "Coordinator: nothing left on it." >/dev/null
assert_match "a rationale after the effect still completes the anchor" \
  "$(between '^### D2 ' "$DEC2" '^#')" "- **Rationale:** Coordinator: nothing left on it."
assert_match "and lists it in the digest" "$(tail -n1 "$DEC2")" "- $C8 Close it? — yes — #78/D2"
C7D=$(rr checkpoint_open "$RUN" "Split it?" 78); rr checkpoint_answer "$C7D" no >/dev/null
rr checkpoint_applied "$C7D" "Human (via coordinator): delegated to plan. One slice is enough." >/dev/null
assert_eq "a delegated owner answer is labelled in the digest" \
  "$(grep "^- $C7D " "$DEC2")" "- $C7D Split it? — no (owner delegated) — #78/D3"
C7C=$(rr checkpoint_open "$RUN" "Rename it?" 78); rr checkpoint_answer "$C7C" no >/dev/null
rr checkpoint_applied "$C7C" "Coordinator: the name is fine." >/dev/null
assert_eq "a coordinator answer is not labelled" \
  "$(grep "^- $C7C " "$DEC2")" "- $C7C Rename it? — no — #78/D4"
# A replaced rationale refreshes the one digest line, label included (#123).
rr checkpoint_applied "$C7C" "Human (via coordinator): keep the name." >/dev/null
assert_eq "a coordinator answer replaced by the owner's gains the label" \
  "$(grep "^- $C7C " "$DEC2")" "- $C7C Rename it? — no (owner) — #78/D4"
rr checkpoint_applied "$C7" "Coordinator: kept on review." >/dev/null
assert_eq "an owner answer replaced by the coordinator's loses the label" \
  "$(grep "^- $C7 " "$DEC2")" "- $C7 Keep it? — yes — #78/D1"
rr checkpoint_applied "$C7" >/dev/null
assert_eq "applying without a rationale leaves the line" \
  "$(grep "^- $C7 " "$DEC2")" "- $C7 Keep it? — yes — #78/D1"
# A superseded anchor keeps its digest line on re-apply: no title lost, no
# label changed (#123).
sed -i.bak 's/^### D1 /### ~~D1~~ /' "$DEC2" && rm -f "$DEC2.bak"
rr checkpoint_applied "$C7" "Human (via coordinator): keep it after all." >/dev/null
assert_eq "re-applying a superseded decision keeps its digest line" \
  "$(grep "^- $C7 " "$DEC2")" "- $C7 Keep it? — yes — #78/D1"
assert_match "and its anchor" "$(between '^### ~~D1~~ ' "$DEC2" '^#')" "- **Rationale:** Coordinator: kept on review."

# --- default-deny replay of external actions ------------------------------------
# A worker records an answer's external action (type, stable key, arguments)
# with the answer, then acts through its handler. A replacement worker replays
# only registered handlers: idempotent ones run again, verifiable ones run only
# when their check finds the effect missing, and anything else parks.
# The fake gh logs every call and keeps a PR body and the PRs per head branch.
mkdir "$WORK/bin" "$WORK/gh"; printf 'Why.\n' > "$WORK/pr-body"; printf 'Suite green.\n' > "$WORK/ev"
printf 'Ship it.\n' > "$WORK/body.md"
cat > "$WORK/bin/gh" <<GHEOF
#!/usr/bin/env bash
. "$HERE/lib/gh-api.sh"
gh_api "\$@"
D="$WORK/gh"; I=https://github.com/o/r/issues; url() { jq -n --arg u "\$1" '{html_url: \$u}'; }
echo "\$METHOD \$P\${PARAM[state]:+ \${PARAM[state]}}" >> "\$D/calls"
case "\$METHOD \$P" in
  "GET user") echo '{"login": "me"}' ;;
  "GET ") echo '{"default_branch": "master"}' ;;
  "GET pulls/7") jq -n --rawfile b "$WORK/pr-body" "\$REST_JQ"'{number: 7, body: \$b} | rest_pull("master")' ;;
  "PATCH pulls/7") param body > "$WORK/pr-body"; url u ;;
  "GET pulls") [ ! -f "\$D/list-fails" ] || http 502 "Bad Gateway"
    h=\$(param head); h="\$D/pr-\${h//[:\/%]/_}"; [ -f "\$h" ] || { echo '[]'; exit; }
    jq -n --arg u "\$(cat "\$h")" "\$REST_JQ"'[{number: 9, url: \$u} | rest_pull("master")]' ;;
  "POST pulls") h=o_\$(param head); h=\${h//\//_2F}
    echo "https://github.com/o/r/pull/9" > "\$D/pr-\$h"
    # The worker dies with the PR open: gh's caller, and every shell above it in $WORK/repo.
    [ ! -f "\$D/die" ] || { rm "\$D/die"; kill -9 "\$(cat "\$D/worker")" \$PPID; }
    url "https://github.com/o/r/pull/9" ;;
  "GET issues") jq -n --rawfile b <(cat "\$D/issues" 2>/dev/null) '[{number: 41, html_url: "'\$I/41'", body: \$b, state: "open"}]' ;;
  "POST issues") param body >> "\$D/issues"; url "\$I/41" ;;
  "GET issues/12/comments") jq -n --rawfile b <(cat "\$D/comments-12" 2>/dev/null) '[{id: 1, html_url: "'\$I/12#issuecomment-1'", body: \$b, user: {login: "me"}}]' ;;
  "POST issues/12/comments") [ ! -f "\$D/comment-fails" ] || http 502 "Bad Gateway"
    param body >> "\$D/comments-12"; url "\$I/12#issuecomment-1" ;;
  "PATCH issues/12") param state_reason > "\$D/closed-12"; url "\$I/12" ;;
  "GET issues/12") jq -n --arg s "\$([ -f "\$D/closed-12" ] && echo closed || echo open)" '{number: 12, html_url: "'\$I/12'", body: "b", state: \$s}' ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/bin/gh"
worker() { ( cd "$WORK/repo" && PATH="$WORK/bin:$PATH" bash -c "echo \$\$ > '$WORK/gh/worker'; . '$SCRIPT'; $1" ); }
creates() { grep -c '^POST pulls' "$WORK/gh/calls" 2>/dev/null; }
state() { cat "$WORK/repo/.stenswf/_runs/$1/state.md"; }

# Crash before the action: worker A records the answer and its PR-open action,
# then dies. Worker B replays it: the PR opens exactly once.
RUN4=$(worker 'R=$(run_start ship-light); C=$(checkpoint_open "$R" "Open the PR?")
  checkpoint_answer "$C" yes "" pr_open impl/53-a master "feat: a (#53)" "'"$WORK/body.md"'" >/dev/null \
  && echo "$R" && kill -9 $$')
OUT=$(worker "checkpoint_replay '$RUN4'" 2>&1); RC=$?
assert_eq "a crash before the action: the replay opens the PR once" "$RC:$(creates)" "0:1"
assert_match "and reports the replay" "$OUT" "replayed: $RUN4/C1"
assert_match "and the replacement marks it applied" "$(state "$RUN4")" "applied: $RUN4/C1 yes"
worker "checkpoint_replay '$RUN4'" >/dev/null 2>&1
assert_eq "a second replay finds nothing to do" "$(creates)" "1"

# Crash after the action, before the ack: worker A opens the PR through the
# handler, but its ack never lands. Worker B's check finds the PR: no duplicate.
RUN5=$(worker 'R=$(run_start ship-light); C=$(checkpoint_open "$R" "Open the PR?")
  checkpoint_answer "$C" yes "" pr_open impl/53-b master "feat: b (#53)" "'"$WORK/body.md"'" >/dev/null && echo "$R"')
REC5="$WORK/repo/.stenswf/_runs/$RUN5/state.md"
mkdir "$REC5.tmp"; worker "checkpoint_act '$RUN5/C1'" >/dev/null 2>&1; RC=$?; rmdir "$REC5.tmp"
assert_eq "the action ran, but its ack failed" "$([ "$RC" -ne 0 ] && echo failed):$(creates)" "failed:2"
assert_match "so the answer is still unapplied" "$(state "$RUN5")" "answered: $RUN5/C1 yes"
OUT=$(worker "checkpoint_replay '$RUN5'" 2>&1); RC=$?
assert_eq "a crash after the action: the replay opens no duplicate PR" "$RC:$(creates)" "0:2"
assert_match "and reports the effect as present" "$OUT" "present: $RUN5/C1"
assert_match "and marks it applied" "$(state "$RUN5")" "applied: $RUN5/C1 yes"

# A check that cannot read the existing state never acts.
RUN6=$(worker 'R=$(run_start ship-light); C=$(checkpoint_open "$R" "Open the PR?")
  checkpoint_answer "$C" yes "" pr_open impl/53-c master "feat: c (#53)" "'"$WORK/body.md"'" >/dev/null && echo "$R"')
touch "$WORK/gh/list-fails"; worker "checkpoint_replay '$RUN6'" >/dev/null 2>&1; RC=$?; rm "$WORK/gh/list-fails"
assert_eq "a failed check fails the replay and opens nothing" "$([ "$RC" -ne 0 ] && echo failed):$(creates)" "failed:2"
assert_match "and leaves the answer unapplied" "$(state "$RUN6")" "answered: $RUN6/C1 yes"

# run_effect records an effect at its phase and runs it through its handler.
# Worker A dies right after the PR opens; its replacement replays by handler,
# and re-running the phase's run_effect finds the PR too: one PR in all.
N=$(creates); touch "$WORK/gh/die"
RUN10=$(worker 'R=$(run_start ship-light); echo "$R"; run_phase "$R" phase4-pr
  run_effect "$R" pr_open impl/53-d master "feat: d (#53)" "'"$WORK/body.md"'" >/dev/null')
assert_eq "worker A opened the PR and died before its ack" "$(creates):$(rr checkpoint_unapplied "$RUN10" | cut -d' ' -f1)" "$((N + 1)):$RUN10/C1"
OUT=$(worker "checkpoint_replay '$RUN10'; run_effect '$RUN10' pr_open impl/53-d master 'feat: d (#53)' '$WORK/body.md'" 2>&1)
assert_eq "a crash after the PR opened: the replacement opens no second PR" "$(creates)" "$((N + 1))"
assert_match "the replay finds it by handler" "$OUT" "present: $RUN10/C1"
assert_match "and so does the re-run effect" "$OUT" "present: $RUN10/C2"
ERR=$(worker "run_effect '$RUN10' deploy prod-1" 2>&1); RC=$?
assert_eq "an effect without a handler is refused, unrecorded" "$RC:$(rr checkpoint_unapplied "$RUN10")" "3:"
assert_match "and says so" "$ERR" "refused: deploy has no handler"
worker "run_effect - pr_open impl/53-e master 'feat: e' '$WORK/body.md'" >/dev/null
assert_eq "without a run the handler runs unrecorded" "$(creates)" "$((N + 2))"

# An effect prints what its handler prints, so the caller keeps the new URL
# (#86 K14); a first-time effect reports that it acted, not a replay (K29).
OUT=$(worker 'R=$(run_start prd-to-issues); run_effect "$R" issue_create k14 "Slice K" "'"$WORK/body.md"'"' 2>"$WORK/err")
assert_eq "run_effect prints the handler's output" "$OUT" "https://github.com/o/r/issues/41"
assert_match "and reports a first-time effect as acted" "$(cat "$WORK/err")" "acted: prd-to-issues-"
assert_nomatch "not as replayed" "$(cat "$WORK/err")" "replayed:"
OUT=$(worker "run_effect - issue_create k14b 'Slice L' '$WORK/body.md'" 2>/dev/null)
assert_eq "so does an unrecorded one" "$OUT" "https://github.com/o/r/issues/41"

# One answer may authorise several effects: each names the answer's
# checkpoint instead of the run, which links it to that answer (#86 K61).
OUT=$(worker 'R=$(run_start prd-to-issues); C=$(checkpoint_open "$R" "Create the slices?")
  checkpoint_answer "$C" yes >/dev/null
  run_effect "$C" issue_create k61a "Slice A" "'"$WORK/body.md"'" >/dev/null 2>&1
  run_effect "$C" issue_create k61b "Slice B" "'"$WORK/body.md"'" >/dev/null 2>&1
  checkpoint_applied "$C" >/dev/null; echo "$R"')
assert_match "an effect named by its answer is recorded in that run" "$(state "$OUT")" "applied: $OUT/C3 effect"
assert_match "and linked to the answer" "$(rr checkpoint_question "$OUT/C2")" "effect of $OUT/C1: issue_create k61a"

# A later PRD-scope slice refreshes the shared PR's visual-pr region for the
# whole PR (pr_region): every evidence block and Closes line stays, and the
# description on disk is the PR body, each evidence block once.
printf 'Closes #2\n\n<!-- stenswf:visual-pr:start -->\nOnly #2.\n<!-- stenswf:visual-pr:end -->\n\n## Validation\n- ran #2\n\n<!-- stenswf:evidence:3:start -->\n## Evidence — #3\n\n- ran #3\n<!-- stenswf:evidence:3:end -->\nCloses #3\n' > "$WORK/pr-body"
printf 'Both #2 and #3.\n' > "$WORK/region.md"
worker "run_effect - pr_region 7 '$WORK/region.md' '$WORK/desc.md'"
assert_eq "pr_region replaces only the region of the shared PR" "$(cat "$WORK/pr-body")" \
  "$(printf 'Closes #2\n\n<!-- stenswf:visual-pr:start -->\nBoth #2 and #3.\n<!-- stenswf:visual-pr:end -->\n\n## Validation\n- ran #2\n\n<!-- stenswf:evidence:3:start -->\n## Evidence — #3\n\n- ran #3\n<!-- stenswf:evidence:3:end -->\nCloses #3')"
assert_eq "and the description on disk is that body, each evidence block once" \
  "$(cmp -s "$WORK/desc.md" "$WORK/pr-body" && grep -c 'ran #' "$WORK/desc.md")" "2"

# The same for an issue: the replay finds the issue by the key it carries.
NI=$(grep -c '^POST issues$' "$WORK/gh/calls")
RUN9=$(worker 'R=$(run_start prd-to-issues); C=$(checkpoint_open "$R" "Create the slice?")
  checkpoint_answer "$C" yes "" issue_create "$R/C1" "Slice A" "'"$WORK/body.md"'" >/dev/null && echo "$R"')
REC9="$WORK/repo/.stenswf/_runs/$RUN9/state.md"
mkdir "$REC9.tmp"; worker "checkpoint_act '$RUN9/C1'" >/dev/null 2>&1; rmdir "$REC9.tmp"
worker "checkpoint_replay '$RUN9'" >/dev/null 2>&1
assert_eq "a crash after creating an issue: the replay creates no duplicate" "$(grep -c '^POST issues$' "$WORK/gh/calls")" "$((NI + 1))"

# Issue comments and closes are registered effects too (#86 K13): a comment
# carries its key, so the replay after a lost ack posts no second one; a
# close is present once the issue is closed.
RUN11=$(worker 'R=$(run_start plan); C=$(checkpoint_open "$R" "Post the digest?")
  checkpoint_answer "$C" yes "" issue_comment "$R/digest" 12 "'"$WORK/body.md"'" >/dev/null && echo "$R"')
REC11="$WORK/repo/.stenswf/_runs/$RUN11/state.md"
mkdir "$REC11.tmp"; worker "checkpoint_act '$RUN11/C1'" >/dev/null 2>&1; rmdir "$REC11.tmp"
OUT=$(worker "checkpoint_replay '$RUN11'" 2>&1)
assert_eq "a commented issue: the replay posts no second comment" "$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")" "1"
assert_match "and finds the comment by its key" "$OUT" "present: $RUN11/C1"
assert_match "the comment carries its key" "$(cat "$WORK/gh/comments-12")" "<!-- stenswf:action:$RUN11/digest -->"
OUT=$(worker "R=\$(run_start plan); run_effect \"\$R\" issue_close 12 completed; run_effect \"\$R\" issue_close 12 completed" 2>&1)
assert_eq "an issue closes once" "$(grep -c '^PATCH issues/12 closed' "$WORK/gh/calls")" "1"
assert_match "and a second close finds it closed" "$OUT" "present: plan-"

# An issue_comment key is scoped to its run (PR #88 review 2): a retry in the
# run finds its comment, a later run's decision posts its own reason, and a
# failed comment stops the close that the skills chain after it.
NC=$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")
printf 'Needs info.\n' > "$WORK/info.md"; printf 'Duplicate of #5.\n' > "$WORK/dup.md"
RUN12=$(worker 'R=$(run_start triage-issue); run_effect "$R" issue_comment triage-12-R-info 12 "'"$WORK/info.md"'" >/dev/null 2>&1
  run_effect "$R" issue_comment triage-12-R-info 12 "'"$WORK/info.md"'" >/dev/null 2>&1; echo "$R"')
assert_eq "a retried comment in one run posts once" "$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")" "$((NC + 1))"
assert_match "its key is scoped to the run" "$(cat "$WORK/gh/comments-12")" "<!-- stenswf:action:$RUN12/triage-12-R-info -->"
sleep 1
RUN13=$(worker 'R=$(run_start triage-issue); run_effect "$R" issue_comment triage-12-R-info 12 "'"$WORK/dup.md"'" >/dev/null 2>&1; echo "$R"')
assert_eq "a later run's decision posts its own comment, same key or not" \
  "$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")" "$((NC + 2))"
assert_match "carrying its own reason" "$(cat "$WORK/gh/comments-12")" "Duplicate of #5."
NX=$(grep -c '^PATCH issues/12 closed' "$WORK/gh/calls")
touch "$WORK/gh/comment-fails"
worker 'R=$(run_start triage-issue); run_effect "$R" issue_comment triage-12-R-dup 12 "'"$WORK/dup.md"'" >/dev/null 2>&1 \
  && run_effect "$R" issue_close 12 "not planned" >/dev/null 2>&1'; RC=$?
rm -f "$WORK/gh/comment-fails"
assert_eq "a failed comment fails the effect and blocks the close" \
  "$([ "$RC" -ne 0 ] && echo failed):$(grep -c '^PATCH issues/12 closed' "$WORK/gh/calls")" "failed:$NX"

# The rationale is recorded with the answer, so a replacement worker finalizes
# the anchor and the digest along with the effect (PR #88 review 2).
DEC79="$WORK/repo/.stenswf/79/decisions.md"; printf 'Outcome.\n' > "$WORK/outcome.md"
digest79() { grep -c "^- $1 " "$DEC79"; }
NC=$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")
# Replacement before the effect lands.
RUN14=$(worker 'R=$(run_start triage-issue); C=$(checkpoint_open "$R" "Close as a duplicate?" 79)
  checkpoint_answer "$C" R-dup "Coordinator: same stack trace as #5." issue_comment dup 12 "'"$WORK/outcome.md"'" >/dev/null \
  && echo "$R" && kill -9 $$')
worker "checkpoint_replay '$RUN14'" >/dev/null 2>&1
assert_eq "replacement before the effect: it posts once" "$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")" "$((NC + 1))"
assert_match "and finalizes the anchor with the recorded rationale" "$(cat "$DEC79")" "- **Rationale:** Coordinator: same stack trace as #5."
assert_nomatch "leaving no open note" "$(cat "$DEC79")" "Open checkpoint $RUN14/C1"
assert_eq "and lists one digest line" "$(digest79 "$RUN14/C1")" "1"
assert_eq "and the run closes" "$(rr run_close "$RUN14")" "closed: $RUN14"
# Replacement after the effect lands, before its ack.
RUN15=$(worker 'R=$(run_start triage-issue); C=$(checkpoint_open "$R" "Close as out of scope?" 79)
  checkpoint_answer "$C" R-oos "Coordinator: rejected in #3." issue_comment oos 12 "'"$WORK/outcome.md"'" >/dev/null && echo "$R"')
REC15="$WORK/repo/.stenswf/_runs/$RUN15/state.md"
mkdir "$REC15.tmp"; worker "checkpoint_act '$RUN15/C1'" >/dev/null 2>&1; rmdir "$REC15.tmp"
worker "checkpoint_replay '$RUN15'" >/dev/null 2>&1
assert_eq "replacement after the effect: it posts no second comment" "$(grep -c '^POST issues/12/comments' "$WORK/gh/calls")" "$((NC + 2))"
assert_match "and finalizes the anchor" "$(cat "$DEC79")" "- **Rationale:** Coordinator: rejected in #3."
assert_nomatch "leaving no open note" "$(cat "$DEC79")" "Open checkpoint $RUN15/C1"
assert_eq "and lists one digest line" "$(digest79 "$RUN15/C1")" "1"
assert_eq "and the run closes" "$(rr run_close "$RUN15")" "closed: $RUN15"
# Applied without a rationale: the run refuses to close until it is finalized.
RUN16=$(worker 'R=$(run_start triage-issue); C=$(checkpoint_open "$R" "Close it?" 79)
  checkpoint_answer "$C" yes >/dev/null && checkpoint_applied "$C" >/dev/null && echo "$R"')
ERR=$(rr run_close "$RUN16" 2>&1); RC=$?
assert_eq "an applied checkpoint without its rationale blocks the close" "$RC:$(rr run_phase "$RUN16")" "1:intake"
assert_match "naming it" "$ERR" "unfinalized: $RUN16/C1"
assert_eq "the replay hands it back to finalize" "$(worker "checkpoint_replay '$RUN16'")" "finalize: $RUN16/C1 yes"
rr checkpoint_applied "$RUN16/C1" "Coordinator: nothing left." >/dev/null
assert_eq "once finalized the run closes" "$(rr run_close "$RUN16")" "closed: $RUN16"

# triage-issue 4.2 as written (PR #88 review 3): R-dup and R-oos comment and
# close as not planned, R-info comments and leaves the issue open, and a failed
# comment closes nothing. Only the outcome and the body path are filled in.
TRIAGE=$(given "$(fenced_bash "### 4.2 Apply outcome" "$HERE/../skills/triage-issue/SKILL.md")" RUN)
assert_match "the triage outcome block is extractable" "$TRIAGE" 'OUTCOME=R-dup'
triage42() {  # <outcome>: run the block for it against a fresh issue #12
  # /tmp first: $HERE may be under /tmp.
  rm -f "$WORK/gh/closed-12" "$WORK/gh/comments-12"; printf 'Outcome %s.\n' "$1" > "$WORK/triage-12-outcome.md"
  worker 'RUN=$(run_start triage-issue); ARGUMENTS=12
    '"$(sed -e "s|^OUTCOME=.*|OUTCOME=$1|" -e "s|/tmp/|$WORK/|g" -e "s|{plugin}/scripts/|$HERE/../scripts/|g" <<<"$TRIAGE")" >/dev/null 2>&1
}
for o in R-dup R-oos; do
  triage42 "$o"
  assert_eq "triage $o comments, then closes as not planned" \
    "$(grep -c "Outcome $o." "$WORK/gh/comments-12" 2>/dev/null):$(cat "$WORK/gh/closed-12" 2>/dev/null)" "1:not_planned"
done
triage42 R-info
assert_eq "triage R-info comments and leaves the issue open" \
  "$(grep -c "Outcome R-info." "$WORK/gh/comments-12" 2>/dev/null):$([ -f "$WORK/gh/closed-12" ] && echo CLOSED || echo OPEN)" "1:OPEN"
touch "$WORK/gh/comment-fails"
for o in R-dup R-oos R-info; do
  triage42 "$o"
  assert_eq "triage $o with a failed comment leaves the issue open" \
    "$([ -f "$WORK/gh/closed-12" ] && echo CLOSED || echo OPEN)" "OPEN"
done
rm -f "$WORK/gh/comment-fails"

# The archive sweep can move a decision before its run finalizes it (PR #88
# review 3): an issue-backed checkpoint closes its own issue, the ack fails,
# and archive-closed.sh archives the closed issue's tree. The replay finalizes
# the archived anchor, found by its checkpoint ID, before the run may close.
rm -f "$WORK/gh/closed-12"
RUN17=$(worker 'R=$(run_start prd-to-issues); C=$(checkpoint_open "$R" "Close the PRD?" 12)
  checkpoint_answer "$C" yes "Coordinator: every slice merged." issue_close 12 completed >/dev/null && echo "$R"')
REC17="$WORK/repo/.stenswf/_runs/$RUN17/state.md"
mkdir "$REC17.tmp"; worker "checkpoint_act '$RUN17/C1'" >/dev/null 2>&1; rmdir "$REC17.tmp"
worker "bash '$HERE/../scripts/archive-closed.sh'" >/dev/null 2>&1
ARC17=$(ls -d "$WORK/repo/.stenswf/.archive/12-"* 2>/dev/null)
assert_eq "the closed issue's tree is archived with its decision unfinished" \
  "$([ -d "$WORK/repo/.stenswf/12" ] || echo moved):$(grep -c "Open checkpoint $RUN17/C1" "$ARC17/decisions.md" 2>/dev/null)" "moved:1"
ERR=$(rr run_close "$RUN17" 2>&1)
assert_match "before the replay the run refuses to close" "$ERR" "open: $RUN17/C1"
NX=$(grep -c '^PATCH issues/12 closed' "$WORK/gh/calls")
worker "checkpoint_replay '$RUN17'" >/dev/null 2>&1; RC=$?
assert_eq "the replay finds the close and closes nothing again" "$RC:$(grep -c '^PATCH issues/12 closed' "$WORK/gh/calls")" "0:$NX"
assert_match "and finalizes the archived anchor with the rationale" "$(cat "$ARC17/decisions.md")" "- **Rationale:** Coordinator: every slice merged."
assert_nomatch "leaving no open note" "$(cat "$ARC17/decisions.md")" "Open checkpoint $RUN17/C1"
assert_nomatch "and no parked status" "$(cat "$ARC17/decisions.md")" "Status:** parked"
assert_eq "and lists one digest line" "$(grep -c "^- $RUN17/C1 " "$ARC17/decisions.md")" "1"
assert_eq "only then the run closes" "$(rr run_close "$RUN17")" "closed: $RUN17"
# An anchor that cannot be located keeps the run unfinalized.
rm -f "$WORK/gh/closed-12"
RUN18=$(worker 'R=$(run_start prd-to-issues); C=$(checkpoint_open "$R" "Close the PRD?" 12)
  checkpoint_answer "$C" yes "Coordinator: every slice merged." issue_close 12 completed >/dev/null && echo "$R"')
REC18="$WORK/repo/.stenswf/_runs/$RUN18/state.md"
mkdir "$REC18.tmp"; worker "checkpoint_act '$RUN18/C1'" >/dev/null 2>&1; rmdir "$REC18.tmp"
rm -rf "$WORK/repo/.stenswf/12"
ERR=$(worker "checkpoint_replay '$RUN18'" 2>&1); RC=$?
assert_eq "a replay that cannot locate the anchor fails" "$([ "$RC" -ne 0 ] && echo failed)" "failed"
assert_match "naming the anchor" "$ERR" "cannot find the anchor of $RUN18/C1"
ERR=$(rr run_close "$RUN18" 2>&1); RC=$?
assert_eq "and the run refuses to close" "$RC:$(rr run_phase "$RUN18")" "1:intake"
assert_match "naming it unfinalized" "$ERR" "unfinalized: $RUN18/C1"

# Idempotent: worker A closes #12 on PR 7 through the handler and dies before
# the ack; worker B replays the edit. The effect lands once.
RUN3=$(worker 'R=$(run_start ship); C=$(checkpoint_open "$R" "Close #12 on PR 7?")
  checkpoint_answer "$C" yes "" prd_pr_close 7 12 "'"$WORK/ev"'" 12 >/dev/null || exit
  REC=.stenswf/_runs/$R/state.md; mkdir "$REC.tmp"; checkpoint_act "$C" >/dev/null 2>&1; rmdir "$REC.tmp"
  echo "$R"; kill -9 $$')
assert_eq "worker A died with its answer unapplied" "$(rr checkpoint_unapplied "$RUN3")" "$RUN3/C1 yes"
worker "checkpoint_replay '$RUN3'" >/dev/null 2>&1
assert_eq "a replayed idempotent effect lands exactly once" \
  "$(grep -c '^Closes #12$' "$WORK/pr-body"):$(grep -c '^## Evidence — #12$' "$WORK/pr-body")" "1:1"
assert_match "and the replacement marks it applied" "$(state "$RUN3")" "applied: $RUN3/C1 yes"

# Unknown action: never replayed; the checkpoint parks for reconciliation.
: > "$WORK/gh/calls"
RUN7=$(worker 'R=$(run_start ship); C=$(checkpoint_open "$R" "Deploy?")
  checkpoint_answer "$C" yes "" deploy prod-1 v2 >/dev/null && echo "$R" && kill -9 $$')
ERR=$(worker "checkpoint_replay '$RUN7'" 2>&1 >/dev/null); RC=$?
assert_eq "an unknown action refuses automatic replay" "$RC:$(grep -c . "$WORK/gh/calls")" "3:0"
assert_match "and reports it for reconciliation" "$ERR" "parked: $RUN7/C1 deploy prod-1"
assert_match "the checkpoint is parked in the record" "$(state "$RUN7")" "parked: $RUN7/C1 yes"
worker "checkpoint_act '$RUN7/C1'" >/dev/null 2>&1; RC=$?
assert_eq "it has no handler to run it either" "$RC:$(grep -c . "$WORK/gh/calls")" "3:0"
ERR=$(rr checkpoint_answer "$RUN7/C1" "again" 2>&1); RC=$?
assert_eq "a parked checkpoint takes no new answer" "$RC:$ERR" "1:ignored: $RUN7/C1 already answered"
assert_eq "once reconciled by hand it is marked applied" "$(rr checkpoint_applied "$RUN7/C1")" "applied: $RUN7/C1"

# An answer with only local effects is handed back for the worker to redo.
RUN8=$(worker 'R=$(run_start plan); C=$(checkpoint_open "$R" "Approve?")
  checkpoint_answer "$C" approve >/dev/null && echo "$R"')
assert_eq "a local-only answer is listed for redo, not replayed" "$(worker "checkpoint_replay '$RUN8'")" "redo: $RUN8/C1 approve"

# A run closes only when nothing is left to recover (#86 K40).
ERR=$(rr run_close "$RUN8" 2>&1); RC=$?
assert_eq "a run with an unapplied answer does not close" "$RC:$(rr run_phase "$RUN8")" "1:intake"
assert_match "and names it" "$ERR" "open: $RUN8/C1"
rr checkpoint_applied "$RUN8/C1" >/dev/null
assert_eq "once applied it closes" "$(rr run_close "$RUN8"):$(rr run_phase "$RUN8")" "closed: $RUN8:done"

# The dispatch directory survives a replacement worker.
rr run_dispatch "$RUN" /tmp/stenswf-77-dispatch.abc123
assert_eq "run_dispatch records the dispatch directory" "$(rr run_dispatch "$RUN")" "/tmp/stenswf-77-dispatch.abc123"
rr run_dispatch "$RUN" -
assert_eq "run_dispatch - clears it" "$(rr run_dispatch "$RUN")" ""

# A driver's settled verdicts (#126): one record per PR, kept for the
# invocation, cleared by the next one.
P=https://github.com/o/r/pull/9; S1=5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; S2=5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
assert_eq "run_settled: none recorded" "$(rr run_settled "$RUN")" ""
rr run_settled "$RUN" "$P" "$S1" capped
rr run_settled "$RUN" https://github.com/o/r/pull/10 "$S2" blocked — "CI_BLOCKER: the CI budget is spent"
assert_eq "run_settled records each PR's verdict at its head, reason and all" "$(rr run_settled "$RUN")" \
  "$P $S1 capped"$'\n'"https://github.com/o/r/pull/10 $S2 blocked — CI_BLOCKER: the CI budget is spent"
rr run_settled "$RUN" "$P" "$S2" green
assert_eq "a new record for a PR replaces its old one" "$(rr run_settled "$RUN" | grep -c "^$P ")" "1"
assert_eq "and holds the new head" "$(rr run_settled "$RUN" | grep "^$P ")" "$P $S2 green"
assert_eq "run_settled needs a PR, a head and a kind" "$(rr run_settled "$RUN" "$P" "$S1" 2>/dev/null; echo "rc=$?")" "rc=2"
rr run_settled "$RUN" -
assert_eq "run_settled - clears them all" "$(rr run_settled "$RUN")" ""
assert_eq "the rest of the record stays" "$(rr run_phase "$RUN")" "$(sed -n 's/^phase: //p' "$WORK/repo/.stenswf/_runs/$RUN/state.md")"

# A run directory that cannot be created fails instead of retrying for ever.
timeout 5 bash -c "cd '$WORK/repo' && bash '$SCRIPT' run_start a/b" 2>/dev/null; RC=$?
assert_eq "run_start fails when it cannot create the run" "$RC" "1"

# --- run_find and run_issues: the driver's run on re-entry --------------------
# run_issues records each issue a run's route names, once; run_find prints the
# newest open run of a skill that names an issue, in `issue:` or there.
F="$WORK/find"; git init -q "$F"
fr() { ( cd "$F" && bash "$SCRIPT" "$@" ); }
# mkrun <run> <phase> <issue>: a run record as run_start and run_phase leave it.
mkrun() { mkdir -p "$F/.stenswf/_runs/$1"; printf '# Run %s\n\nphase: %s\nissue: %s\n' "$1" "$2" "$3" > "$F/.stenswf/_runs/$1/state.md"; }
assert_eq "no runs yet: run_find prints nothing" "$(fr run_find coordinate 7):$?" ":0"
mkrun coordinate-20261201T100000Z intake 7
mkrun coordinate-20261202T100000Z intake 8
mkrun coordinate-20261203T100000Z done 7
mkrun plan-light-20261204T100000Z intake 7
assert_eq "the newest open run of the skill that names the issue" "$(fr run_find coordinate 7)" "coordinate-20261201T100000Z"
assert_eq "a closed run is never found" "$(fr run_find coordinate 9)" ""
assert_eq "another skill's run is not found, even one whose name the skill prefixes" "$(fr run_find plan 7)" ""
assert_eq "plan-light finds its own" "$(fr run_find plan-light 7)" "plan-light-20261204T100000Z"
fr run_issues coordinate-20261202T100000Z 12 13
fr run_issues coordinate-20261202T100000Z 13 14
assert_eq "run_issues prints the route's issues, each once" \
  "$(fr run_issues coordinate-20261202T100000Z | paste -sd' ' -)" "8 12 13 14"
assert_eq "an issue the route recorded finds the run" "$(fr run_find coordinate 13)" "coordinate-20261202T100000Z"
assert_eq "an issue number is matched whole, not as a prefix" "$(fr run_find coordinate 1)" ""
mkrun coordinate-20261205T100000Z intake 13
assert_eq "of two open runs naming the issue, the newer" "$(fr run_find coordinate 13)" "coordinate-20261205T100000Z"
assert_eq "several issues: the newest open run naming any of them" "$(fr run_find coordinate 8 13)" "coordinate-20261205T100000Z"
assert_eq "several issues, one named by an older run only: that run" "$(fr run_find coordinate 99 8)" "coordinate-20261202T100000Z"
assert_eq "run_issues on an unknown run fails" "$(fr run_issues nope 1 2>/dev/null; echo $?)" "1"

# run_applied: the applied checkpoints of a skill's open runs, with their
# question's first line and action, so the route never reads the record's files.
RA=$(fr run_start coordinate)
C1=$(fr checkpoint_open "$RA" "Re-route #5 to plan and ship
scope >6 tasks")
fr checkpoint_answer "$C1" "plan and ship" "a full re-plan fits" >/dev/null
fr checkpoint_applied "$C1" >/dev/null
C2=$(fr checkpoint_open "$RA" "effect: issue_comment park-x 5")
fr checkpoint_answer "$C2" effect "" issue_comment park-x 5 /tmp/park.md >/dev/null
fr checkpoint_applied "$C2" >/dev/null
fr checkpoint_open "$RA" "still pending" >/dev/null
TAB=$'\t'
assert_eq "run_applied: each applied checkpoint, its question's first line and its action" "$(fr run_applied coordinate)" \
  "$C1${TAB}Re-route #5 to plan and ship"$'\n'"$C2${TAB}effect: issue_comment park-x 5${TAB}issue_comment${TAB}$RA/park-x${TAB}5${TAB}/tmp/park.md"
assert_eq "run_applied: another skill's runs have none" "$(fr run_applied plan)" ""
fr run_phase "$RA" done >/dev/null
assert_eq "run_applied: a closed run is not read" "$(fr run_applied coordinate)" ""
assert_eq "run_applied --all: a closed run is read too" "$(fr run_applied coordinate --all | cut -f1 | paste -sd' ' -)" "$C1 $C2"
mkdir -p "$F/.stenswf/_runs/coordinate-20991231T000000Z"
assert_eq "run_applied: a record that cannot be read fails" "$(fr run_applied coordinate 2>/dev/null; echo "rc=$?")" "rc=1"
assert_eq "run_applied --all: the same" "$(fr run_applied coordinate --all 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir "$F/.stenswf/_runs/coordinate-20991231T000000Z"

# run_reroute, interrupted before <step>: a retry goes on with the same checkpoint.
for step in checkpoint_answer checkpoint_applied; do
  AR=$(fr run_start coordinate); N=9${#step}
  ( cd "$F" && . "$SCRIPT" && eval "$step() { return 1; }"; run_reroute "$AR" "$N" "too big" "fits" ) >/dev/null 2>&1
  fr run_reroute "$AR" "$N" "too big" "fits" >/dev/null 2>&1
  assert_eq "run_reroute, interrupted before $step: one applied checkpoint, one anchor, and the run closes" \
    "$(grep -E '^(pending|answered|applied):' "$F/.stenswf/_runs/$AR/state.md"; grep -c '^### ' "$F/.stenswf/$N/decisions.md"; fr run_close "$AR" 2>&1)" \
    "applied: $AR/C1 plan and ship"$'\n1\n'"closed: $AR"
done

# run_asked: what workers still wait for on an issue, parked or not.
AW=$(fr run_start ship-light); fr run_phase "$AW" step-1 5; A1=$(fr checkpoint_open "$AW" "Which colour?")
AX=$(fr run_start plan); fr run_phase "$AX" phase1 6; A2=$(fr checkpoint_open "$AX" "Which period?" 7)
# crashed <run>|<id> <type> <key>: the effect as run_effect leaves it when it dies
# before its answer: opened, pending, never run.
crashed() { ( cd "$F" && . "$SCRIPT" && checkpoint_answer() { return 1; }; run_effect "$@" ); }
E1=$(crashed "$AW" push impl/5-x; fr checkpoint_question "$AW/C2"); E2=$(crashed "$AW/C2" issue_close 5 completed; fr checkpoint_question "$AW/C3")
assert_eq "run_effect, interrupted: both forms are left pending" "$E1:$E2:$(fr checkpoint_status "$AW/C2"):$(fr checkpoint_status "$AW/C3")" \
  "effect: push impl/5-x:effect of $AW/C2: issue_close 5 completed:pending:pending"
AD=$(fr run_start coordinate); fr run_phase "$AD" route 5; fr checkpoint_open "$AD" "Re-route #5 to plan and ship" 5 >/dev/null
assert_eq "run_asked: by the run's issue; neither an effect nor the driver's own" "$(fr run_asked 5)" "$A1${TAB}5"
assert_eq "run_asked: an anchor names the issue, not the run" "$(fr run_asked 6 7)" "$A2${TAB}7"
# A crash while the anchor was written leaves it empty.
cp "$F/.stenswf/_runs/$AX/C1.anchor" "$WORK/anchor"; : > "$F/.stenswf/_runs/$AX/C1.anchor"
assert_eq "run_asked: an empty anchor: the run's issue" "$(fr run_asked 6 7)" "$A2${TAB}6"
AY=$(fr run_start plan); fr checkpoint_open "$AY" "Which one?" >/dev/null
assert_eq "run_asked: a question that never named an issue is about none" "$(fr run_asked 7; echo "rc=$?")" "rc=0"
: > "$F/.stenswf/_runs/$AY/C1.anchor"
assert_eq "run_asked: an empty anchor in a run without an issue fails, saying what to do" "$(fr run_asked 7 2>&1; echo "rc=$?")" \
  "run-record: cannot tell which issue $AY/C1 asks about: name it with run_issues $AY <issue>"$'\n'"rc=1"
fr run_issues "$AY" 7
assert_eq "…and then finds it" "$(fr run_asked 7)" "$AY/C1${TAB}7"
rm -rf "$F/.stenswf/_runs/$AY"; cp "$WORK/anchor" "$F/.stenswf/_runs/$AX/C1.anchor"
# A worker's words may start like an effect's, and an ID may be used again after a crash.
: > "$F/.stenswf/_runs/$AW/C4.effect"
A3=$(fr checkpoint_open "$AW" "effect of removing the old endpoint"); A4=$(fr checkpoint_open "$AW" "effect: push now or later?")
assert_eq "run_asked: a question that starts like an effect is a question" "$(fr run_asked 5)" "$A1${TAB}5"$'\n'"$A3${TAB}5"$'\n'"$A4${TAB}5"
# old <text>...: how run_asked takes an unmarked entry, as older versions left them.
old() { local t c; for t; do c=$(fr checkpoint_open "$AW" "$t"); rm -f "$F/.stenswf/_runs/$AW/${c##*/}".{effect,question}
  if fr run_asked 5 | grep -qF "$c$TAB"; then echo question; else echo effect; fi; fr checkpoint_answer "$c" x >/dev/null; done | paste -sd' ' -; }
assert_eq "run_asked: an older version's interrupted effect is no question" \
  "$(old "effect: push impl/5-x" "effect of $AW/C2: issue_close 5 completed" "effect: pr_open impl/5-x master A title /tmp/b.md")" "effect effect effect"
assert_eq "run_asked: any other entry of an older version is one" \
  "$(old "Which colour?" "effect: push now or later?" "effect of removing the old endpoint" "effect: rename x" "effect: push" $'effect: push x\nor wait')" \
  "question question question question question question"
fr checkpoint_answer "$A3" yes >/dev/null; fr checkpoint_answer "$A4" later >/dev/null
fr checkpoint_answer "$A1" blue >/dev/null; assert_eq "run_asked: an answered one is none" "$(fr run_asked 5; echo "rc=$?")" "rc=0"
mkdir -p "$F/.stenswf/_runs/ship-20991231T000000Z"
assert_eq "run_asked: a record that cannot be read fails" "$(fr run_asked 5 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir "$F/.stenswf/_runs/ship-20991231T000000Z"; rm -rf "$F"/.stenswf/_runs/{"$AW","$AX","$AD"}

# run_goal: what a driver run drives (#126 review, finding 4): a parent (its
# PRD or bug brief, and the request it came from) or one slice. run_find_goal
# finds the open run with the same goal, never one that only names the issue.
G="$WORK/goal"; git init -q "$G"
gr() { ( cd "$G" && bash "$SCRIPT" "$@" ); }
GP=$(gr run_start coordinate)
assert_eq "run_goal: none recorded yet" "$(gr run_goal "$GP")" ""
gr run_goal "$GP" parent 40
gr run_goal "$GP" parent 40 41
assert_eq "run_goal records the kind and each issue, once" "$(gr run_goal "$GP")" "parent 40 41"
assert_eq "run_goal refuses another kind" "$(gr run_goal "$GP" slice 42 2>&1; echo "rc=$?")" \
  "run-record: $GP drives a parent goal, not a slice goal"$'\n'"rc=1"
assert_eq "run_goal needs a kind it knows" "$(gr run_goal "$GP" epic 42 2>/dev/null; echo "rc=$?")" "rc=2"
gr run_issues "$GP" 40 42
sleep 1; GS=$(gr run_start coordinate); gr run_goal "$GS" slice 42
assert_eq "run_find_goal: the parent goal's run, by any of its issues" "$(gr run_find_goal coordinate parent 41)" "$GP"
assert_eq "run_find_goal: a slice goal finds the slice run, not the parent run that names it" \
  "$(gr run_find_goal coordinate slice 42)" "$GS"
assert_eq "run_find_goal: a parent goal never finds a slice run" "$(gr run_find_goal coordinate parent 42)" ""
gr run_phase "$GS" done >/dev/null
assert_eq "run_find_goal: a closed run is never found" "$(gr run_find_goal coordinate slice 42)" ""
mkdir -p "$G/.stenswf/_runs/coordinate-20991231T000000Z"
assert_eq "run_find_goal: a record that cannot be read fails" "$(gr run_find_goal coordinate parent 40 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir "$G/.stenswf/_runs/coordinate-20991231T000000Z"
# A run an older driver left open has no goal: it drove its PRD, whatever
# issue it was started on. A parent goal adopts it by its issues, so an
# upgrade keeps the run and its history; a slice goal never does.
mkdir -p "$G/.stenswf/_runs/coordinate-20261101T000000Z"
printf '# Run x\n\nphase: intake\nissues: 52 50\n' > "$G/.stenswf/_runs/coordinate-20261101T000000Z/state.md"
assert_eq "run_find_goal: a parent goal finds a goal-less run of an older driver by its issues" \
  "$(gr run_find_goal coordinate parent 50)" "coordinate-20261101T000000Z"
assert_eq "run_find_goal: a slice goal never finds one" "$(gr run_find_goal coordinate slice 52)" ""
gr run_goal coordinate-20261101T000000Z parent 50
assert_eq "the driver then records its goal" "$(gr run_goal coordinate-20261101T000000Z)" "parent 50"
assert_eq "and it is found as any parent run" "$(gr run_find_goal coordinate parent 50)" "coordinate-20261101T000000Z"
assert_eq "no longer by an issue outside its goal" "$(gr run_find_goal coordinate parent 52)" ""
gr run_phase coordinate-20261101T000000Z done >/dev/null

# checkpoint_status: a checkpoint's state, so the route never reads a record.
RS=$(fr run_start plan); S1=$(fr checkpoint_open "$RS" "first"); S2=$(fr checkpoint_open "$RS" "second")
fr checkpoint_answer "$S1" "yes" "because" >/dev/null
assert_eq "checkpoint_status: a pending checkpoint" "$(fr checkpoint_status "$S2")" "pending"
assert_eq "checkpoint_status: an answered one" "$(fr checkpoint_status "$S1")" "answered"
fr run_note "$RS" "$S2 planner: the full one"
assert_eq "checkpoint_status: a note that starts with the ID is no state" "$(fr checkpoint_status "$S2")" "pending"
assert_eq "checkpoint_status: an ID the record does not hold prints nothing" "$(fr checkpoint_status "$RS/C9"; echo "rc=$?")" "rc=0"
assert_eq "checkpoint_status: a run with no record fails" "$(fr checkpoint_status "plan-20990101T000000Z/C1" 2>/dev/null; echo "rc=$?")" "rc=1"
assert_eq "checkpoint_status needs an ID" "$(fr checkpoint_status 2>/dev/null; echo "rc=$?")" "rc=2"

# A checkout path with a space still finds its run.
SP="$WORK/with space"; mkdir -p "$SP"; git init -q "$SP/repo"
mkdir -p "$SP/repo/.stenswf/_runs/coordinate-20261201T100000Z"
printf '# Run x\n\nphase: intake\nissue: 7\n' > "$SP/repo/.stenswf/_runs/coordinate-20261201T100000Z/state.md"
assert_eq "run_find in a checkout whose path has a space" \
  "$( cd "$SP/repo" && bash "$SCRIPT" run_find coordinate 7 )" "coordinate-20261201T100000Z"

# "No open run" must be a confirmed answer: a run directory whose record
# cannot be read fails run_find, naming it, rather than being skipped.
mkdir -p "$F/.stenswf/_runs/coordinate-20261206T100000Z"
ERR=$(fr run_find coordinate 99 2>&1 >/dev/null); RC=$?
assert_eq "a run whose record cannot be read: run_find fails" "$RC" "1"
assert_match "and names it" "$ERR" "coordinate-20261206T100000Z"
rmdir "$F/.stenswf/_runs/coordinate-20261206T100000Z"
# --- run_restart: one replacement per dead worker's step ------------------------
# The driver records each replacement in its own run; the budget is the named
# constant RR_RESTARTS, read from the script.
D=coordinate-20261202T100000Z
assert_eq "the restart budget is the named constant RR_RESTARTS, one" \
  "$(bash -c ". '$SCRIPT' && echo \$RR_RESTARTS")" "1"
assert_eq "a first death: the replacement is recorded" "$(fr run_restart "$D" ship-20261202T110000Z)" "restart: ship-20261202T110000Z 1/1"
OUT=$(fr run_restart "$D" ship-20261202T110000Z 2>&1); RC=$?
assert_eq "a second death at the same step: refused, exit 1" "$RC" "1"
assert_eq "refused, it names the step and the budget" "$OUT" "exhausted: ship-20261202T110000Z replaced 1 of 1"
assert_eq "refused, nothing more is recorded" "$(grep -c '^restart: ' "$F/.stenswf/_runs/$D/state.md")" "1"
assert_eq "another step has its own budget" "$(fr run_restart "$D" plan-20261202T110000Z)" "restart: plan-20261202T110000Z 1/1"
assert_eq "the recorded restarts leave the run findable" "$(fr run_find coordinate 13)" "coordinate-20261205T100000Z"
assert_eq "run_restart needs a step" "$(fr run_restart "$D" 2>/dev/null; echo $?)" "2"

# The run listing itself must be read: no _runs yet is a confirmed nothing,
# a _runs that cannot be listed is an error, not "no match".
N="$WORK/noruns"; git init -q "$N"
assert_eq "no _runs directory yet: nothing, exit 0" "$( cd "$N" && bash "$SCRIPT" run_find coordinate 7; echo "rc=$?")" "rc=0"
mkdir -p "$N/.stenswf" && : > "$N/.stenswf/_runs"
ERR=$( cd "$N" && bash "$SCRIPT" run_find coordinate 7 2>&1 >/dev/null ); RC=$?
assert_eq "a _runs that is not a directory: run_find fails" "$RC" "1"
assert_match "and says the runs cannot be listed" "$ERR" "cannot list the runs"
rm "$N/.stenswf/_runs"; mkdir "$N/.stenswf/_runs"
mkdir "$WORK/badfind"; printf '#!/bin/sh\necho "find: boom" >&2\nexit 1\n' > "$WORK/badfind/find"; chmod +x "$WORK/badfind/find"
RC=$( cd "$N" && PATH="$WORK/badfind:$PATH" bash "$SCRIPT" run_find coordinate 7 >/dev/null 2>&1; echo $? )
assert_eq "a find that exits non-zero: run_find fails" "$RC" "1"

# --- run_evidence: the lines a run's workers printed -------------------------
# The worker that ends a run repeats every evidence line the run owes, so the
# route_next checks one output; the lines printed by earlier workers reach it here.
E=$(rr run_start prd-from-grill-me)
EREC="$WORK/repo/.stenswf/_runs/$E/state.md"
assert_eq "a run with no evidence line prints nothing" "$(rr run_evidence "$E"; echo "rc=$?")" "rc=0"
rr run_evidence "$E" "Pre-mortem: 3 recommendations; flipped 0"
rr run_evidence "$E" "Reflection 4b: class bug; implicit decisions 1 (retry cap); unlocked conventions 0; contested defaults 0"
assert_eq "a later worker (a fresh process) prints every line, in order" "$(rr run_evidence "$E")" \
"Pre-mortem: 3 recommendations; flipped 0
Reflection 4b: class bug; implicit decisions 1 (retry cap); unlocked conventions 0; contested defaults 0"
assert_match "each line is kept in the run record" "$(read_file "$EREC")" "evidence: Pre-mortem: 3 recommendations; flipped 0"
rr run_evidence "$E" "Pre-mortem: 3 recommendations; flipped 0"
assert_eq "a line printed again by a resumed worker is kept once" \
  "$(grep -c '^evidence: Pre-mortem: ' "$EREC")" "1"
rr run_evidence "$E" "Pre-mortem: 3 recommendations; flipped 1 (Q3 A→B)"
assert_eq "an updated line replaces its prefix's line in place; other prefixes untouched" "$(rr run_evidence "$E")" \
"Pre-mortem: 3 recommendations; flipped 1 (Q3 A→B)
Reflection 4b: class bug; implicit decisions 1 (retry cap); unlocked conventions 0; contested defaults 0"
BEFORE=$(cat "$EREC")
ERR=$(rr run_evidence "$E" "no prefix here" 2>&1); RC=$?
assert_eq "a line with no colon is refused, exit 2" "$RC" "2"
assert_match "and says why" "$ERR" "prefix and a colon"
assert_eq "a refused line leaves the record as it was" "$(cat "$EREC")" "$BEFORE"
ERR=$(rr run_evidence "$E" "Seams: 2 tasks; unowned 0
injected: x" 2>&1); RC=$?
assert_eq "a line holding a newline is refused, exit 2" "$RC" "2"
assert_match "and says why" "$ERR" "newline"
assert_eq "a refused line leaves the record as it was" "$(cat "$EREC")" "$BEFORE"
assert_eq "an attended run (-) records nothing, exit 0" \
  "$(rr run_evidence - "Seams: 2 tasks; unowned 0"; echo "rc=$?")" "rc=0"
assert_eq "an attended run (-) prints nothing, exit 0" "$(rr run_evidence -; echo "rc=$?")" "rc=0"
assert_eq "an attended run (-) writes no record" "$(ls "$WORK/repo/.stenswf/_runs" | grep -c '^-')" "0"
ERR=$(rr run_evidence prd-from-grill-me-20000101T000000Z "Seams: 2 tasks; unowned 0" 2>&1); RC=$?
assert_eq "an unknown run fails" "$RC" "1"
assert_match "and names it" "$ERR" "unknown run"
assert_eq "an unknown run fails when printing too" \
  "$(rr run_evidence prd-from-grill-me-20000101T000000Z 2>/dev/null; echo "rc=$?")" "rc=1"
assert_eq "run_evidence needs a run" "$(rr run_evidence 2>/dev/null; echo $?)" "2"
assert_eq "the other record lines are untouched" "$(rr run_phase "$E")" "intake"

# --- outside a git repository ---------------------------------------------------
mkdir "$WORK/plain"
ERR=$( cd "$WORK/plain" && bash "$SCRIPT" run_start plan 2>&1 ); RC=$?
assert_eq "outside a git repository it fails" "$RC" "1"
assert_match "outside a git repository it says so" "$ERR" "not inside a git repository"
assert_eq "outside a git repository it writes nothing" "$(ls -A "$WORK/plain")" ""

# Sourcing exposes the functions callers use.
assert_eq "sourcing defines run_phase" \
  "$( cd "$WORK/repo" && . "$SCRIPT" && run_phase "$RUN" )" "step-3"

# --- run_note: what a later brief needs, kept for a fresh session (#164) ------
N=$(rr run_start coordinate); NREC="$WORK/repo/.stenswf/_runs/$N/state.md"
assert_eq "a run with no note prints nothing" "$(rr run_note "$N"; echo "rc=$?")" "rc=0"
NOTE='suite: needs "PORT=8081", `a & b` and C:\new\1'
rr run_note "$N" "suite: needs nothing"; rr run_note "$N" "suite x: other"; rr run_note "$N" "$NOTE"; rr run_note "$N" "phase: done"
assert_eq "a fresh session reads the last note of each key, verbatim" "$(rr run_note "$N")" "suite x: other"$'\n'"$NOTE"$'\n'"phase: done"
assert_eq "a note never changes the record's own fields" "$(rr run_phase "$N")" "intake"
BEFORE=$(cat "$NREC")
ERR=$(rr run_note "$N" $'two\nlines' 2>&1); RC=$?
assert_eq "a note holding a newline is refused" "$RC" "2"
assert_match "the refusal says what to do" "$ERR" "one line per note"
assert_eq "a note without a key is refused" "$(rr run_note "$N" "see http://x" 2>/dev/null; echo $?)" "2"
assert_eq "an empty note is a usage error" "$(rr run_note "$N" "" 2>/dev/null; echo $?)" "2"
assert_eq "an unquoted note is a usage error, never cut short" "$(rr run_note "$N" two words 2>/dev/null; echo $?)" "2"
assert_eq "a refused note changes nothing" "$(cat "$NREC")" "$BEFORE"
assert_eq "an unknown run fails, never prints no notes" "$(rr run_note coordinate-20000101T000000Z 2>/dev/null; echo "rc=$?")" "rc=1"

# --- run_envelope, run_envelope_pair: each worker's own file (#163, #164) -----
V=$(rr run_start coordinate); VD="$(git -C "$WORK/repo" rev-parse --show-toplevel)/.stenswf/_runs/$V"; mkdir -p "$WORK/repo/sub"
echo "NEXT_STEP: /stenswf:ship 7" > "$VD/envelope-plan-7.txt"; touch "$VD/envelope-plan-7.txt.tmp" "$VD/envelope-plan-7.txt.routed"
echo "the parallel planner's" > "$VD/envelope-plan-8.txt"
assert_eq "run_envelope prints the brief's line, absolute, one file per skill and issue" \
  "$( cd "$WORK/repo/sub" && bash "$SCRIPT" run_envelope "$V" plan 7 )" "Envelope: $VD/envelope-plan-7.txt"
assert_eq "an earlier worker's file is gone, another worker's stays" "$(cd "$VD" && echo envelope-*)" "envelope-plan-8.txt"
mkdir "$VD/envelope-plan-9.txt"
assert_eq "a file it cannot remove: no line, and it fails" "$(rr run_envelope "$V" plan 9 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir "$VD/envelope-plan-9.txt"
printf 'applied\nLOOP_CONVERGED u a' > "$VD/envelope-apply-loop-7.txt"   # no final newline
PAIR="$VD/envelope-review-loop+apply-loop-7.txt"; echo "an earlier pair's" > "$PAIR"; touch "$PAIR.routed"
assert_eq "one loop's file missing: it is named, and it fails" "$(rr run_envelope_pair "$V" 7; echo "rc=$?")" "MISSING: review-loop"$'\n'"rc=1"
assert_eq "and no earlier pair's file or mark is left" "$(ls "$VD" | grep -F "review-loop+")" ""
printf 'reviewed\nLOOP_CONVERGED u b\n' > "$VD/envelope-review-loop-7.txt"
mkdir "$PAIR.tmp"
assert_eq "a join that fails with both files there names none missing" "$(rr run_envelope_pair "$V" 7 2>/dev/null; echo "rc=$?")" "rc=1"
rmdir "$PAIR.tmp"
assert_eq "run_envelope_pair prints the joined file" "$(rr run_envelope_pair "$V" 7)" "$PAIR"
assert_eq "apply-loop's output, then review-loop's" "$(grep . "$PAIR" | paste -sd'|' -)" \
  "applied|LOOP_CONVERGED u a|reviewed|LOOP_CONVERGED u b"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
