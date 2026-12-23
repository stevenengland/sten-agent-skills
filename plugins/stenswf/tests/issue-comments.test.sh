#!/usr/bin/env bash
# Behavior + wiring tests for reading issue comments (`get_comments`).
#
# Comments carry clarifications and corrections the body never gets, and the
# failure is silent: a skill that reads only the body still runs, just on a
# stale spec. Two ways that happens are tested here:
#
#   1. A filter creeps into the helper. Any comment may carry the user's design
#      marker — including a minimized one, or one that looks like stenswf
#      bookkeeping — so the helper must print every comment.
#   2. A content read loses its `get_comments` line, or one is added where the
#      body is hashed (concept.md, drift check), turning every new comment
#      into false drift.
#
# Deliberately NOT wired, because the comments are already read elsewhere:
# prd-to-issues' conventions step (step 1 already read the same PRD's
# comments) and wayfinder's frontier scan (it filters candidates by
# front-matter; the chosen ticket's comments are read at resolution).
#
# Run: bash plugins/stenswf/tests/issue-comments.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)

# shellcheck source=../scripts/extractors.sh
source "$ROOT/scripts/extractors.sh"

. "$HERE/lib/assert.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Fake gh: issue <n>'s comments from $WORK/comments-<n>.json, its body from
# $WORK/body-<n>.
cat > "$WORK/gh" <<GHEOF
#!/usr/bin/env bash
. "$HERE/lib/gh-api.sh"
gh_api "\$@"
n=\${P#issues/}; n=\${n%%/*}
case "\$METHOD \$P" in
  "GET user") echo '{"login": "me"}' ;;
  "GET issues/"*/comments) [ ! -f "$WORK/comments-fail" ] || http 502 "Bad Gateway"
    jq '[.comments[] | {id: 1, html_url: "u", user: .author, author_association: "NONE", body, created_at: "t"}]' "$WORK/comments-\$n.json" ;;
  "GET issues/"*) jq -n --rawfile b "$WORK/body-\$n" '{number: 1, html_url: "u", body: \$b, state: "open"}' ;;
  *) echo "fake gh: unexpected call: \$*" >&2; exit 99 ;;
esac
GHEOF
chmod +x "$WORK/gh"; PATH="$WORK:$PATH"

# ---------------------------------------------------------------------------
# 1. get_comments — every comment, compact, in order
# ---------------------------------------------------------------------------

cat > "$WORK/comments-1.json" <<'EOF'
{"comments": [
  {"author": {"login": "alice"}, "body": "Please also handle the empty case.", "isMinimized": false},
  {"author": {"login": "bob"}, "body": "Outdated idea, but keep X.", "isMinimized": true, "minimizedReason": "OUTDATED"},
  {"author": {"login": "me"}, "body": "<!-- stenswf:decisions:start -->\nD1\n<!-- stenswf:decisions:end -->", "isMinimized": false},
  {"author": {"login": "me"}, "body": "Claiming.\n\n<!-- stenswf-claim: s1 -->", "isMinimized": false},
  {"author": {"login": "me"}, "body": "Holding.\n\n<!-- stenswf-maplock: lock-s1 at 1 -->", "isMinimized": false},
  {"author": {"login": "me"}, "body": "Answer.\n\n<!-- stenswf-resolved:v1 -->", "isMinimized": false},
  {"author": null, "body": "From a deleted account.", "isMinimized": false}
]}
EOF
OUT=$(get_comments 1)

assert_eq "the header comes first" "$(printf '%s\n' "$OUT" | head -1 | cut -c1-12)" "## Comments "
assert_match "the header carries the conflict rule" "$OUT" "check the code, else escalate"
assert_match "a comment prints as @login + body" "$OUT" "$(printf '@alice:\nPlease also handle the empty case.')"
assert_match "a minimized comment is kept" "$OUT" "Outdated idea, but keep X."
assert_match "a decisions-render comment is kept" "$OUT" "<!-- stenswf:decisions:start -->"
assert_match "a claim comment is kept" "$OUT" "<!-- stenswf-claim: s1 -->"
assert_match "a map-lock comment is kept" "$OUT" "<!-- stenswf-maplock: lock-s1 at 1 -->"
assert_match "a resolution comment is kept" "$OUT" "<!-- stenswf-resolved:v1 -->"
assert_match "a deleted author prints as @ghost" "$OUT" "@ghost:"
assert_eq "every comment prints, oldest first" \
  "$(printf '%s\n' "$OUT" | grep '^@' | tr '\n' ' ')" \
  "@alice: @bob: @me: @me: @me: @me: @ghost: "
assert_nomatch "no JSON metadata leaks into the output" "$OUT" "isMinimized"

echo '{"comments": []}' > "$WORK/comments-2.json"
assert_eq "no comments prints nothing" "$(get_comments 2)" ""

# The intake hash covers the body and that text, as gh printed them, so a
# handoff stamped before the forge existed stays current; a partial read has none.
printf 'Do X.\n\n' > "$WORK/body-1"
assert_eq "intake_hash is the hash of the body, a newline and the comments" "$(intake_hash 1)" \
  "$({ printf 'Do X.\n\n\n'; get_comments 1; } | sha256sum | cut -d' ' -f1)"
touch "$WORK/comments-fail"; FAILED=$(intake_hash 1 2>/dev/null); assert_eq "unreadable comments: no hash" "$?:$FAILED" "1:"
FAILED=$(get_comments 1 2>/dev/null); assert_eq "and get_comments fails" "$?:$FAILED" "1:"; rm "$WORK/comments-fail"

# ---------------------------------------------------------------------------
# 2. The rule the header points at exists
# ---------------------------------------------------------------------------

SECTION=$(printf '%s\n' "$OUT" | head -1 | sed -n 's/.*§ \([^)]*\)).*/\1/p')
assert_eq "the header names a section" "$SECTION" "Issue comments"
grep -qx "## $SECTION" "$ROOT/references/decision-escalation.md" \
  && ok "decision-escalation.md has the section the header names" \
  || fail "decision-escalation.md has the section the header names"

# ---------------------------------------------------------------------------
# 3. Wiring — every content read calls the helper; no hash site does
# ---------------------------------------------------------------------------

# Bash-block call sites: must call the helper and source the library.
for f in skills/plan/SKILL.md skills/plan-light/SKILL.md skills/ship-light/SKILL.md \
         references/mode-detection.md skills/review-loop/SKILL.md \
         skills/apply-loop/SKILL.md skills/prd-from-grill-me/SKILL.md \
         skills/triage-issue/SKILL.md; do
  grep -q 'get_comments' "$ROOT/$f" && ok "$f reads comments" || fail "$f reads comments"
  grep -q 'source "{plugin}/scripts/extractors\.sh"' "$ROOT/$f" \
    && ok "$f sources extractors.sh" || fail "$f sources extractors.sh"
done
assert_match "plan reads the parent PRD's comments too" \
  "$(cat "$ROOT/skills/plan/SKILL.md")" 'get_comments $PRD_REF'

# Lite-path review is the only lite read of the parent PRD; its comments must
# reach the reviewer, not the synthesized conventions file.
RS="$ROOT/skills/review/slice.md"
SYNTH_END=$(grep -n '} > "\$SYNTH"' "$RS" | cut -d: -f1)
PRD_CMT=$(grep -n 'get_comments "\$PRD_REF"' "$RS" | cut -d: -f1)
[ -n "$PRD_CMT" ] && ok "review/slice.md reads the parent PRD's comments" \
  || fail "review/slice.md reads the parent PRD's comments"
[ -n "$SYNTH_END" ] && [ -n "$PRD_CMT" ] && [ "$PRD_CMT" -gt "$SYNTH_END" ] \
  && ok "PRD comments stay out of conventions.synth.md" \
  || fail "PRD comments stay out of conventions.synth.md"

# Prose call sites.
for f in skills/prd-to-issues/SKILL.md skills/wayfinder/SKILL.md; do
  grep -q 'get_comments' "$ROOT/$f" && ok "$f reads comments" || fail "$f reads comments"
done

assert_nomatch "drift-check never mixes comments into the hashed body" \
  "$(cat "$ROOT/references/drift-check.md")" "get_comments"
assert_eq "no concept.md or drift snapshot receives comments" \
  "$(grep -rn 'get_comments' "$ROOT/skills" "$ROOT/references" | grep -E 'concept\.md|-now\.md')" ""

printf '\n1..%s\n# pass %s fail %s\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
