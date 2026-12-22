#!/usr/bin/env bash
# Checks for the extra-reviewer slot in review-loop (#141), on the ways it can
# break: the reports are read after the pass's own findings are queued and
# before it posts; no report is skipped by a cache, so every pass reads every
# report; the summary counts unverified findings apart from dropped ones; and
# the other references link to the one description instead of restating it.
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

# --- 1. Order: own queue, then extra reports, then the post -------------------
line_of() { grep -nF -- "$1" "$SK" | head -1 | cut -d: -f1; }
Q=$(line_of 'queue_finding "$FINDINGS"'); X=$(line_of "$HEAD_LINE"); P=$(line_of 'post_findings "$PR" "$FINDINGS"')
if [ -n "$Q" ] && [ -n "$X" ] && [ -n "$P" ] && [ "$Q" -lt "$X" ] && [ "$X" -lt "$P" ]; then
  ok "review-loop queues its own findings, then reads extra reports, then posts"
else
  fail "review-loop queues its own findings, then reads extra reports, then posts"
  printf '    queue %s, extra %s, post %s\n' "$Q" "$X" "$P"
fi

# --- 2. No report cache ---------------------------------------------------------
for f in "$SK" "$ROOT/references/pr-conversation-loop.md" "$ROOT/references/reviewer-environment.md"; do
  assert_nomatch "$(basename "$f") keeps no report cache" "$(read_file "$f")" "extra_reviews"
done
SECTION=$(between "^$HEAD_LINE\$" "$SK" '^## ')
assert_nomatch "the slot skips no report by hash" "$SECTION" "hash-object"

# --- 3. The listing block, run: every report, every pass -----------------------
BLOCK=$(given "$(fenced_bash "$HEAD_LINE" "$SK")" ISSUE PR)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
git init -q "$W"
D="$W/.stenswf/5/pr-9"; mkdir -p "$D/extra-reviews"
printf 'a\n' > "$D/extra-reviews/a.md"; printf 'x\n' > "$D/extra-reviews/notes.txt"
# A cache left by an older version names a.md; it must not hide the report.
jq -n --arg h "$(git -C "$W" hash-object "$D/extra-reviews/a.md")" \
  '{cycle: 1, extra_reviews: {".stenswf/5/pr-9/extra-reviews/a.md": $h}}' > "$D/loop-state.reviewer.json"
listing() { (cd "$W" && ISSUE=5 PR=9 bash -c "$BLOCK" 2>&1); }
assert_eq "an unchanged report is read again" "$(listing)" "read: .stenswf/5/pr-9/extra-reviews/a.md"
rm -rf "$D/extra-reviews"
assert_eq "an empty slot lists nothing" "$(listing)" ""

# --- 4. The summary counts unverified findings apart ---------------------------
if printf '%s\n' "$SECTION" | grep -qE 'posted, .*merged, .*unverified, .*dropped'; then
  ok "the per-report summary counts posted, merged, unverified and dropped"
else
  fail "the per-report summary counts posted, merged, unverified and dropped"
fi

# --- 5. One description: the others link to it ---------------------------------
ANCHOR='review-loop/SKILL.md#extra-reviewer-reports'
assert_eq "the anchor exists" "$(grep -cxF "$HEAD_LINE" "$SK")" "1"
for f in pr-conversation-loop.md reviewer-environment.md; do
  assert_match "$f links the one description" "$(read_file "$ROOT/references/$f")" "$ANCHOR"
  assert_nomatch "$f does not restate it" "$(read_file "$ROOT/references/$f")" "untrusted text"
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
