#!/usr/bin/env bash
# Checks for the extra-reviewer slot in review-loop (#141), on the ways it can
# break: the reports are read after the pass's own findings are queued and
# before it posts, and moved to read/ only after the post; the listing finds a
# report under any issue folder of the PR and nothing else; a claim already
# noted as unverified is merged, never noted again; the setup page links the
# one description.
#
# Not covered — by design: whether the reviewer judges a report's findings
# well. That is the review scenario tests/review-scenarios/extra-reviewer-reports.
#
# Run: bash plugins/stenswf/tests/extra-reviews.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
. "$HERE/lib/assert.sh"
SK="$ROOT/skills/review-loop/SKILL.md"
HEAD_LINE='### Extra reviewer reports'
MOVE_LINE='Once the review is posted, move each report this pass listed to `read/`'

# --- 1. Order: own queue, extra reports, the post, then the move ---------------
line_of() { grep -nF -- "$1" "$SK" | head -1 | cut -d: -f1; }
Q=$(line_of 'queue_finding "$FINDINGS"'); X=$(line_of "$HEAD_LINE")
P=$(line_of 'post_findings "$PR" "$FINDINGS"'); M=$(line_of "$MOVE_LINE")
if [ -n "$Q" ] && [ -n "$X" ] && [ -n "$P" ] && [ -n "$M" ] \
   && [ "$Q" -lt "$X" ] && [ "$X" -lt "$P" ] && [ "$P" -lt "$M" ]; then
  ok "review-loop queues its own findings, reads extra reports, posts, then moves them"
else
  fail "review-loop queues its own findings, reads extra reports, posts, then moves them"
  printf '    queue %s, extra %s, post %s, move %s\n' "$Q" "$X" "$P" "$M"
fi

# --- 2. The listing block, run: every report of this PR, under any issue -------
LIST=$(given "$(fenced_bash "$HEAD_LINE" "$SK")" PR)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
for d in 5/pr-9 7/pr-9 5/pr-90; do mkdir -p "$W/.stenswf/$d/extra-reviews/read"; done
printf 'a\n' > "$W/.stenswf/5/pr-9/extra-reviews/a.md"
printf 'b\n' > "$W/.stenswf/7/pr-9/extra-reviews/b.md"
printf 'x\n' > "$W/.stenswf/5/pr-9/extra-reviews/notes.txt"
printf 'o\n' > "$W/.stenswf/5/pr-90/extra-reviews/other-pr.md"
printf 'r\n' > "$W/.stenswf/5/pr-9/extra-reviews/read/old.md"
listing() { (cd "$W" && PR=9 bash -c "$LIST" 2>&1); }
assert_eq "the listing finds this PR's reports under any issue, not another PR's or read/" \
  "$(listing)" "read: .stenswf/5/pr-9/extra-reviews/a.md
read: .stenswf/7/pr-9/extra-reviews/b.md"

# --- 3. The move block, run: each report lands in read/ beside it -------------
MOVE=$(fenced_bash "$MOVE_LINE" "$SK" \
  | sed 's#<each report listed above>#.stenswf/5/pr-9/extra-reviews/a.md .stenswf/7/pr-9/extra-reviews/b.md#')
(cd "$W" && bash -c "$MOVE")
if [ -f "$W/.stenswf/5/pr-9/extra-reviews/read/a.md" ] && [ -f "$W/.stenswf/7/pr-9/extra-reviews/read/b.md" ]; then
  ok "each report read moves to read/ beside it"
else
  fail "each report read moves to read/ beside it"
fi
assert_eq "so the next pass lists none of them" "$(listing)" ""

# --- 4. Merged covers a claim already noted as unverified ----------------------
SECTION=$(between "^$HEAD_LINE\$" "$SK" '^## ')
MERGED=$(printf '%s\n' "$SECTION" | awk '/^- \*\*Merged\*\*/ { on = 1 } on && /^- \*\*Posted\*\*/ { exit } on')
assert_match "Merged includes a claim list_unverified still lists" "$MERGED" 'list_unverified'
assert_match "and posts no note for it" "$MERGED" 'no new thread or note'

# --- 5. The setup page names the folder and links the one description ---------
ENV=$(read_file "$ROOT/references/reviewer-environment.md")
assert_match "the setup page names the PR's report folder" "$ENV" '.stenswf/<any>/pr-<PR>/extra-reviews/'
assert_match "and links the one description" "$ENV" 'review-loop/SKILL.md#extra-reviewer-reports'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
