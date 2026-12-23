#!/usr/bin/env bash
# Behavior and wiring tests for parked write-ups (`scripts/park.sh`, #51).
#
# A PARK write-up used to go into the PR body in full. A run that parks
# several decisions kept growing the body until GitHub refused it (65,536
# characters), late, after the push. Now each write-up is its own comment
# and the body holds one short line per park. These tests guard:
#
#   1. The size limit: a write-up over its cap, or without a one-line
#      `Decision:`, is refused before any gh call.
#   2. The body stays bounded: N parks add N short lines, never a write-up.
#   3. A rerun is idempotent: one comment and one line per key.
#   4. Every reader is redirected: no skill or reference still parks into
#      the PR body.
#
# gh is the integration harness's fake (tests/harness/bin/gh), so the forms
# park.sh uses are the ones the harness serves.
#
# Run: bash plugins/stenswf/tests/park.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
PARK="$ROOT/scripts/park.sh"
PRBODY="$ROOT/skills/visual-pr/scripts/pr-body.sh"

WORK=$(mktemp -d); git init -q "$WORK"
trap 'rm -rf "$WORK"' EXIT

# --- the harness's fake gh, on a state of its own -----------------------------
mkdir -p "$WORK/bin" "$WORK/state"
ln -s "$HERE/harness/bin/gh" "$WORK/bin/gh"
git init -q --bare "$WORK/origin.git"
export GH_FAKE_STATE="$WORK/state" GH_FAKE_LOG="$WORK/gh.log" GH_FAKE_ORIGIN="$WORK/origin.git"
unset GH_FAKE_USER GH_REPO GH_HOST
export PATH="$WORK/bin:$PATH"
PR_BODY0='<!-- stenswf:visual-pr:start -->
## Why the change

Adds the worker.
<!-- stenswf:visual-pr:end -->

Closes #5'
jq -n --arg b "$PR_BODY0" '
  {repo: {owner: "test-owner", name: "stenswf-it", default_branch: "master", review_required: true},
   viewer: "stenswf-it-bot", next_number: 8, next_id: 100,
   checks_default: [], checks_by_sha: {}, fail_rules: [],
   issues: {"5": {number: 5, title: "Slice", body: "Do X.", state: "open", state_reason: null,
                  labels: [], assignees: [], author: "alex-user", created_at: "t", updated_at: "t",
                  closed_at: null, comments: [], parent: null, sub_issues: []}},
   pulls: {"7": {number: 7, title: "Slice", body: $b, state: "open", head_ref: "impl/5-x", base_ref: "master",
                 head_sha: "", base_sha: "", author: "stenswf-it-bot", draft: false, labels: [], comments: [],
                 reviews: [], created_at: "t", updated_at: "t", closed_at: null}}}' > "$WORK/state/state.json"
S="$WORK/state/state.json"
body()     { jq -r '.pulls["7"].body' "$S"; }
comments() { jq -r --arg n "$1" '(.issues[$n] // .pulls[$n]).comments | length' "$S"; }
calls()    { [ -f "$WORK/gh.log" ] && wc -l < "$WORK/gh.log" | tr -d ' ' || echo 0; }
park()     { ( cd "$WORK" && bash "$PARK" "$@" ); }

# write_up <file> <decision> [<filler bytes>]: a cold-reader write-up and its
# folded DECISION_NEEDED block, as PARK step 1 writes it.
write_up() {
  { printf 'The run stopped at a choice only you can make.\n\n'
    [ "${3:-0}" -eq 0 ] || head -c "$3" /dev/zero | tr '\0' 'x'
    printf '\n<details><summary>Record for the resumed run</summary>\n\n```\nDECISION_NEEDED\n'
    printf 'Decision:       %s\nReversible:     yes\nAlternatives:\n  A) Keep — cheap\n  B) Drop — clean\n' "$2"
    printf 'Recommendation: A — cheap\n```\n</details>\n'; } > "$1"
}

# --- 1. the size limit ---------------------------------------------------------
write_up "$WORK/ok.md" "Keep the legacy importer?"
SIZE=$(wc -c < "$WORK/ok.md" | tr -d ' ')
CAP=$(sed -n 's/^PARK_CAP=//p' "$PRBODY")
DCAP=$(sed -n 's/^PARK_DECISION_CAP=//p' "$PRBODY")
# Without both caps the fixtures below cannot be sized: stop here.
case "$CAP$DCAP" in ''|*[!0-9]*) fail "pr-body.sh holds PARK_CAP and PARK_DECISION_CAP"
  printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"; exit 1 ;; esac
[ -n "$CAP" ] && [ -n "$DCAP" ] && ok "pr-body.sh holds the write-up and Decision line caps"
write_up "$WORK/cap.md" "Keep the legacy importer?" $((CAP - SIZE))
write_up "$WORK/over.md" "Keep the legacy importer?" $((CAP - SIZE + 1))
assert_eq "the at-cap fixture is exactly at the cap" "$(wc -c < "$WORK/cap.md" | tr -d ' ')" "$CAP"
write_up "$WORK/long-decision.md" "$(head -c "$DCAP" /dev/zero | tr '\0' 'y')z"
printf 'Just a question, no record block.\n' > "$WORK/no-decision.md"
for C in "cap.md 0" "over.md 1" "long-decision.md 1" "no-decision.md 1" "no-such.md 1"; do
  set -- $C
  bash "$PRBODY" check park "$WORK/$1" 2>/dev/null; RC=$?
  assert_eq "check park $1 exits $2" "$RC" "$2"
done
ERR=$(bash "$PRBODY" check park "$WORK/over.md" 2>&1 >/dev/null)
assert_match "an over-cap write-up names its size and the cap" "$ERR" "pr-body: park is $((CAP + 1)) bytes; the cap is $CAP"
ERR=$(bash "$PRBODY" check park "$WORK/no-decision.md" 2>&1 >/dev/null)
assert_match "a write-up without a Decision line says what is missing" "$ERR" "Decision:"

N0=$(calls)
for F in over.md long-decision.md no-decision.md; do
  park post pr 7 5/D1 "$WORK/$F" >/dev/null 2>&1; RC=$?
  assert_eq "post refuses $F" "$RC" "1"
done
assert_eq "a refused write-up makes no gh call" "$(calls)" "$N0"
assert_eq "a refused write-up leaves the PR alone" "$(body)/$(comments 7)" "$PR_BODY0/0"
park post pr 7 'bad key' "$WORK/ok.md" >/dev/null 2>&1; RC=$?
assert_eq "a key that is not <issue>/D<n> is a usage error" "$RC" "2"

# --- 2. post on a PR: one comment, one line ------------------------------------
URL=$(park post pr 7 5/D1 "$WORK/ok.md"); RC=$?
assert_eq "post on a PR succeeds" "$RC" "0"
assert_match "post prints the comment's URL" "$URL" "/pull/7#issuecomment-"
assert_eq "the write-up is one comment on the PR" "$(comments 7)" "1"
C=$(jq -r '.pulls["7"].comments[0].body' "$S")
assert_match "the comment holds the write-up" "$C" "The run stopped at a choice only you can make."
assert_match "the comment holds the record block" "$C" "DECISION_NEEDED"
assert_match "the comment carries its key's marker" "$C" "<!-- stenswf:park:5/D1 -->"
B=$(body)
assert_match "the body gets one parked line, linking the comment" "$B" "- ⚠ Keep the legacy importer? — [write-up]($URL)"
assert_nomatch "the body never holds the write-up" "$B" "DECISION_NEEDED"
assert_match "the body keeps the visual-pr region" "$B" "Adds the worker."
assert_match "the body keeps its closing line" "$B" "Closes #5"

# --- 3. a rerun is idempotent --------------------------------------------------
write_up "$WORK/ok2.md" "Keep the legacy importer, or drop it now?"
URL2=$(park post pr 7 5/D1 "$WORK/ok2.md")
assert_eq "a rerun edits the same comment" "$URL2" "$URL"
assert_eq "a rerun adds no comment" "$(comments 7)" "1"
assert_match "a rerun updates the comment" "$(jq -r '.pulls["7"].comments[0].body' "$S")" "or drop it now?"
B=$(body)
assert_eq "a rerun keeps one line per key" "$(grep -c 'stenswf:park:5/D1 ' <<<"$B")" "1"
assert_match "a rerun updates the line" "$B" "- ⚠ Keep the legacy importer, or drop it now? — "
assert_eq "one parks block" "$(grep -cxF '<!-- stenswf:parks:start -->' <<<"$B")" "1"

# A human's comment quoting the marker is never overwritten.
jq '.pulls["7"].comments += [{id: 90, author: "alex-user", body: "quoting <!-- stenswf:park:5/D1 -->", created_at: "t", updated_at: "t"}]' \
  "$S" > "$S.t" && mv "$S.t" "$S"
park post pr 7 5/D1 "$WORK/ok.md" >/dev/null
assert_eq "a human's comment quoting the marker is left alone" \
  "$(jq -r '.pulls["7"].comments[] | select(.id == 90) | .body' "$S")" "quoting <!-- stenswf:park:5/D1 -->"
assert_eq "and no second park comment is posted" "$(comments 7)" "2"

# A park with several decisions names the first and counts the rest.
{ cat "$WORK/ok.md"; printf '```\nDECISION_NEEDED\nDecision:       Rename the column?\n```\n'; } > "$WORK/two.md"
park post pr 7 5/D2 "$WORK/two.md" >/dev/null
assert_match "a write-up parking two decisions shows the first and a count" "$(body)" "- ⚠ Keep the legacy importer? (+1 more) — "

# --- 4. the body stays bounded with N parks -------------------------------------
LEN0=$(body | wc -c)
LINE=$(grep -F 'stenswf:park:5/D1 ' <<<"$(body)")
for i in $(seq 3 22); do
  write_up "$WORK/big.md" "$(head -c "$DCAP" /dev/zero | tr '\0' 'q')" $((CAP - 600))
  bash "$PRBODY" check park "$WORK/big.md" 2>/dev/null || { fail "the max-size fixture fits the cap"; break; }
  park post pr 7 "5/D$i" "$WORK/big.md" >/dev/null || fail "post 5/D$i"
done
LEN=$(body | wc -c)
GROW=$((LEN - LEN0))
PER=$((DCAP + ${#LINE} + 20))
assert_eq "20 max-size parks add at most one bounded line each" "$([ "$GROW" -le $((20 * PER)) ] && echo bounded || echo "grew $GROW")" "bounded"
assert_eq "20 max-size parks add 20 lines" "$(body | grep -c 'stenswf:park:5/D')" "22"
assert_eq "no write-up reached the body" "$(body | grep -c 'DECISION_NEEDED')" "0"
assert_eq "each write-up is its own comment" "$(comments 7)" "23"

# --- 5. clear: the resumed run drops the line, the comment stays -----------------
park clear 7 5/D1 >/dev/null; RC=$?
assert_eq "clear succeeds" "$RC" "0"
assert_nomatch "clear drops the key's line" "$(body)" "stenswf:park:5/D1 "
assert_match "clear keeps the other lines" "$(body)" "stenswf:park:5/D2 "
assert_eq "clear keeps the comment: it is the record" "$(comments 7)" "23"
for i in $(seq 2 22); do park clear 7 "5/D$i" >/dev/null; done
assert_nomatch "the last clear removes the block" "$(body)" "stenswf:parks:start"
assert_eq "the body is back to what it was" "$(body)" "$PR_BODY0"
N0=$(calls); park clear 7 5/D1 >/dev/null; RC=$?
assert_eq "clearing a key with no line is a no-op" "$RC" "0"
assert_eq "a no-op clear edits nothing" "$(($(calls) - N0))" "1"

# --- 6. post on an issue: a comment, no body edit --------------------------------
URL=$(park post issue 5 5/D1 "$WORK/ok.md"); RC=$?
assert_eq "post on an issue succeeds" "$RC" "0"
assert_match "post on an issue prints its comment's URL" "$URL" "/issues/5#issuecomment-"
park post issue 5 5/D1 "$WORK/ok2.md" >/dev/null
assert_eq "a rerun on an issue keeps one comment" "$(comments 5)" "1"
assert_eq "the issue body is never edited (drift-check hashes it)" "$(jq -r '.issues["5"].body' "$S")" "Do X."

# A failed comment listing posts nothing: a blind POST would duplicate it.
jq '.fail_rules = [{argv_regex: "^api --paginate repos/[{]owner[}]/[{]repo[}]/issues/5/comments", exit: 1, stderr: "rate limit"}]' "$S" > "$S.t" && mv "$S.t" "$S"
park post issue 5 5/D1 "$WORK/ok.md" >/dev/null 2>&1; RC=$?
assert_eq "a failed listing fails the post" "$RC" "1"
assert_eq "a failed listing posts no second comment" "$(comments 5)" "1"
jq '.fail_rules = []' "$S" > "$S.t" && mv "$S.t" "$S"

# A failed login lookup cannot confirm whose comment carries the marker: it
# stops before any write rather than edit a human's comment.
jq '.issues["5"].comments += [{id: 91, author: "alex-user", body: "quoting <!-- stenswf:park:5/D1 -->", created_at: "t", updated_at: "t"}]
  | .fail_rules = [{argv_regex: "^api user", exit: 1, stderr: "HTTP 502"}]' "$S" > "$S.t" && mv "$S.t" "$S"
park post issue 5 5/D1 "$WORK/ok2.md" >/dev/null 2>&1; RC=$?
assert_eq "a failed login lookup fails the post" "$RC" "1"
assert_eq "…and leaves a human's comment quoting the marker alone" \
  "$(jq -r '.issues["5"].comments[] | select(.id == 91) | .body' "$S")" "quoting <!-- stenswf:park:5/D1 -->"
assert_eq "…and posts nothing" "$(comments 5)" "2"
# A failed edit of our comment fails the post, and the PR line keeps its text.
jq '.fail_rules = [{argv_regex: "^api -X PATCH", exit: 1, stderr: "HTTP 502"}]' "$S" > "$S.t" && mv "$S.t" "$S"
B0=$(body)
park post pr 7 5/D2 "$WORK/ok2.md" >/dev/null 2>&1; RC=$?
assert_eq "a failed comment edit fails the post" "$RC" "1"
assert_eq "…and leaves the PR body alone" "$(body)" "$B0"
jq '.fail_rules = []' "$S" > "$S.t" && mv "$S.t" "$S"

# The body line takes the same first Decision the check measured, spaced or not.
{ printf 'Decision:Keep importer?\n'; cat "$WORK/long-decision.md"; } > "$WORK/unspaced.md"
bash "$PRBODY" check park "$WORK/unspaced.md" 2>/dev/null; RC=$?
assert_eq "check park measures an unspaced first Decision" "$RC" "0"
park post pr 7 5/D3 "$WORK/unspaced.md" >/dev/null
assert_match "the body line shows that same first Decision" "$(grep -F 'stenswf:park:5/D3 ' <<<"$(body)")" "- ⚠ Keep importer? (+1 more) — "

# A PR body that does not decode to a string is never rebuilt from nothing.
mkdir -p "$WORK/bin2"
cat > "$WORK/bin2/gh" <<GHEOF
#!/usr/bin/env bash
case "\$*" in "api repos/{owner}/{repo}/pulls/7") printf '%s' "\$(cat "$WORK/view")"; exit 0 ;; esac
exec "$WORK/bin/gh" "\$@"
GHEOF
chmod +x "$WORK/bin2/gh"
for V in '{"number": 7}' '{"body": 5}' '{"body":'; do
  printf '%s' "$V" > "$WORK/view"; B0=$(body)
  ( cd "$WORK" && PATH="$WORK/bin2:$PATH" bash "$PARK" post pr 7 5/D4 "$WORK/ok.md" ) >/dev/null 2>&1; RC=$?
  assert_eq "a PR view of $V fails the post" "$RC" "1"
  assert_eq "…and leaves the PR body alone" "$(body)" "$B0"
done

# --- 7. readers redirected ------------------------------------------------------
ESC=$(between '^## PARK' "$ROOT/references/decision-escalation.md" '^## The `DECISION_NEEDED`')
assert_match "PARK step 1 posts with park.sh" "$ESC" 'scripts/park.sh" post'
assert_match "PARK step 1 checks the write-up first" "$ESC" 'pr-body.sh" check park'
assert_nomatch "PARK step 1 no longer writes to the PR body" "$ESC" "Write to the **PR body**"
assert_match "the resume clears the body line" "$ESC" 'park.sh" clear'
assert_match "the pending anchor points at the comment" "$ESC" "comment URL"
BUD=$(between '^### PR body budget' "$ROOT/references/pr-ci-merge.md" '^## ')
assert_match "the budget covers parked write-ups" "$BUD" "park.sh"
assert_match "the budget names the park check" "$BUD" "check park"
ROUTE=$(given "$(fenced_bash "comment to a file and post it on the checkpoint's issue, keyed by its ID:" "$ROOT/references/coordination-route.md")" RUN)
assert_match "the driver checks its park comment before posting" "$ROUTE" 'pr-body.sh" check park'
assert_match "the driver still records its park as a run effect" "$ROUTE" 'run_effect "$RUN" issue_comment "park-<checkpoint-id>"'
# Replayed, with the post stubbed: a refused comment is never posted.
driver() { local b=${ROUTE//\{plugin\}\/skills\/visual-pr/$ROOT/skills/visual-pr}
  b=${b//bash \"\{plugin\}\/scripts\/run-record.sh\" run_effect/echo POSTED}; b=${b//<comment-file>/$1}; b=${b//<issue>/5}; b=${b//<checkpoint-id>/C1}
  ( cd "$WORK" && bash -c "$b" 2>/dev/null ) | grep -c POSTED; }
assert_eq "the driver posts a write-up within the cap" "$(driver "$WORK/ok.md")" "1"
assert_eq "the driver posts no over-cap comment" "$(driver "$WORK/over.md")" "0"
assert_eq "the driver posts no comment without a Decision line" "$(driver "$WORK/no-decision.md")" "0"
assert_match "the README names the body's parked line" "$(cat "$ROOT/README.md")" "## Parked"
# No reader is still told that a park lands in the PR body.
HITS=$(grep -rniE "park.{0,80}(to|in|into) (the )?pr body|pr body.{0,40}(or an issue comment|/ issue)" \
  "$ROOT/skills" "$ROOT/references" "$ROOT/README.md" || true)
assert_eq "no skill or reference parks into the PR body" "$HITS" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
