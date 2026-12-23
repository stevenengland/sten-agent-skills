#!/usr/bin/env bash
# Behavior and wiring tests for the capstone review comment
# (scripts/capstone-summary.sh).
#
# `apply` PRD-mode used to post `prd-review.xml` raw as one PR comment. A
# large review has no bound and GitHub caps a comment at 65,536 characters,
# so the post would fail late; raw XML is also hard to read. The comment is
# now a compact summary: a counts line, one table row per finding with a
# fixed per-row budget, and a pointer to the local review. Guards:
#
#   1. the render of a fixture gives the expected rows, dispositions included;
#   2. sixty findings at every field's maximum stay under the comment cap;
#   3. an oversize summary is split into numbered comments under the cap,
#      posted in order, and a failure midway is reported;
#   4. apply/prd.md posts through the script, not the raw XML.
#
# Run: bash plugins/stenswf/tests/capstone-summary.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
SUMMARY="$ROOT/scripts/capstone-summary.sh"
PRBODY="$ROOT/skills/visual-pr/scripts/pr-body.sh"
APPLY_PRD="$ROOT/skills/apply/prd.md"

W=$(mktemp -d); git init -q "$W"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/.stenswf/9/review" "$W/bin"
XML="$W/.stenswf/9/review/prd-review.xml"
STATE="$W/.stenswf/9/apply-state.json"
OUT="$W/.stenswf/9/review/prd-review-comment.md"

# A fake gh that only logs its calls, `<method> <path> <body field>`: "nothing
# was posted" is an empty log.
GHLOG="$W/gh-calls"
loggh() { printf '#!/usr/bin/env bash\necho "$3 $4 $6" >> "%s"\necho "{\\"html_url\\": \\"u\\"}"\n%s\n' "$GHLOG" "${1:-}" > "$W/bin/gh"; }
loggh
chmod +x "$W/bin/gh"
run() { (cd "$W" && PATH="$W/bin:$PATH" bash "$SUMMARY" "$@"); }

# --- 1. render ---------------------------------------------------------------
cat > "$XML" <<'EOF'
<prd-review for="#9" reviewed-at="abc" base="def">
<summary>Delivered the export flow; one error path is missing.</summary>

<coverage-matrix>
  <row id="US1" status="covered" evidence="src/foo.ts:42"/>
  <row id="US2" status="partially covered" evidence="src/bar.ts:10" gap="error path missing"/>
  <row id="US3" status="not covered"/>
</coverage-matrix>

<axis name="alignment">
<finding id="F1" severity="high" class="behaviour">
<what>Export drops rows with a &lt;null&gt; | empty owner</what>
<why>y</why>
<evidence>src/export.ts L42–L55; PRD user story #7</evidence>
<proof>.stenswf/9/review/proofs/F1.sh.txt — bash F1.sh → observed output</proof>
</finding>
</axis>

<axis name="architectural-coherence">
<finding id="F2" severity="medium" class="maintainability">
<what>Two parsers
for the same header</what>
<why>y</why>
<evidence>lib/parse.py:12</evidence>
<proof>p</proof>
</finding>
<follow-up module="lib/parse">friction — /stenswf:improve-codebase-architecture lib/parse</follow-up>
</axis>

<axis name="ops-readiness">
<finding id="F3" severity="low" class="docs">
<what>README names the old flag</what>
<why>y</why>
<evidence>the README install section</evidence>
<proof>p</proof>
</finding>
</axis>

<unverified needs="a broker">Unverified (environment): retries — needs a broker</unverified>

<counts>critical: 0 | high: 1 | medium: 1 | low: 1</counts>
</prd-review>
EOF
cat > "$STATE" <<'EOF'
{"mode":"prd","entries":{
  "F1":{"status":"applied","commit_sha":"0123456789abcdef0123456789abcdef01234567","reason":null},
  "F2":{"status":"skipped","commit_sha":null,"reason":"already addressed in slice #12"},
  "US2":{"status":"applied","commit_sha":"fedcba9876543210fedcba9876543210fedcba98","reason":null}}}
EOF

R=$(run render 9) && ok "render exits 0" || fail "render exits 0"
assert_match "a heading names the PRD" "$R" "## Capstone review — PRD #9"
assert_match "the summary is kept" "$R" "Delivered the export flow; one error path is missing."
assert_match "one counts line" "$R" "Findings: 0 critical · 1 high · 1 medium · 1 low. Coverage gaps: 2. Unverified: 1. Follow-ups: 1."
assert_match "the table header" "$R" "| ID | Severity | Finding | Where | Disposition |"
assert_match "F1: brackets stay entities, pipe escaped, path:line, applied with a short SHA" "$R" \
  '| F1 | high | Export drops rows with a &lt;null&gt; \| empty owner | `src/export.ts:42` | applied 0123456 |'
assert_match "F2: a multi-line title on one line, path:line kept, skipped with its reason" "$R" \
  '| F2 | medium | Two parsers for the same header | `lib/parse.py:12` | skipped: already addressed in slice #12 |'
assert_match "F3: prose evidence as text, no disposition yet" "$R" \
  '| F3 | low | README names the old flag | the README install section | — |'
assert_match "a partial coverage row is listed with its gap" "$R" \
  '| US2 | partially covered | error path missing | `src/bar.ts:10` | applied fedcba9 |'
assert_match "an uncovered row is listed" "$R" '| US3 | not covered | not covered | — | — |'
assert_nomatch "a covered row is not" "$R" "US1"
assert_nomatch "no proof reaches the comment" "$R" "observed output"
assert_nomatch "no XML reaches the comment" "$R" "<finding"
assert_match "the note names the local review" "$R" '`.stenswf/9/review/prd-review.xml`'
rows=$(printf '%s\n' "$R" | grep -c '^| [FU]')
assert_eq "one row per finding and coverage gap" "$rows" "5"

rm "$STATE"
R=$(run render 9)
assert_match "without apply-state every disposition is a dash" "$R" '| F1 | high | Export drops rows with a &lt;null&gt; \| empty owner | `src/export.ts:42` | — |'

rm -f "$XML"
run render 9 >/dev/null 2>&1 && fail "a missing review is refused" || ok "a missing review is refused"

# A pipe inside a location's code span is escaped too, or GFM splits the cell.
mkdir -p "$W/.stenswf/8/review"
cat > "$W/.stenswf/8/review/prd-review.xml" <<'EOF2'
<prd-review for="#8"><summary>s</summary><axis name="a">
<finding id="F1" severity="low" class="c"><what>w</what><evidence>src/a|b.ts L3</evidence></finding>
<finding id="F2" severity="low" class="c"><what>w</what><evidence>src/c|d.ts</evidence></finding>
</axis></prd-review>
EOF2
R=$(run render 8)
assert_match "a path:line location escapes its pipe" "$R" '| F1 | low | w | `src/a\|b.ts:3` | — |'
assert_match "a path-only location escapes its pipe" "$R" '| F2 | low | w | `src/c\|d.ts` | — |'

# --- 2. per-row budget and the cap -------------------------------------------
long() { head -c "$1" /dev/zero | tr '\0' "$2"; }   # long <n> <char>
big_xml() { # <findings>
  { printf '<prd-review for="#9" reviewed-at="a" base="b">\n<summary>%s</summary>\n<axis name="alignment">\n' "$(long 2000 s)"
    for i in $(seq 1 "$1"); do
      printf '<finding id="F%s" severity="critical" class="behaviour">\n<what>%s</what>\n<why>%s</why>\n' "$i" "$(long 1000 w)" "$(long 3000 y)"
      printf '<evidence>%s.ts L9999</evidence>\n<proof>%s</proof>\n</finding>\n' "$(long 500 p)" "$(long 3000 r)"
    done
    printf '</axis>\n<counts>critical: %s | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' "$1"
  } > "$XML"
  printf '{"mode":"prd","entries":{' > "$STATE"
  for i in $(seq 1 "$1"); do
    [ "$i" -gt 1 ] && printf ',' >> "$STATE"
    printf '"F%s":{"status":"skipped","commit_sha":null,"reason":"%s"}' "$i" "$(long 500 z)" >> "$STATE"
  done
  printf '}}\n' >> "$STATE"
}
big_xml 60
R=$(run render 9)
widest=$(printf '%s\n' "$R" | awk '/^\| F/ && length > m { m = length } END { print m + 0 }')
[ "$widest" -le 260 ] && ok "a row at every field's maximum stays within its budget ($widest bytes)" \
  || fail "a row at every field's maximum stays within its budget ($widest bytes)"
summary_line=$(printf '%s\n' "$R" | grep '^ss' | head -1)
[ "${#summary_line}" -le 400 ] && ok "the summary is truncated (${#summary_line} bytes)" \
  || fail "the summary is truncated (${#summary_line} bytes)"
assert_match "a truncated field ends in an ellipsis" "$R" "w…"
: > "$GHLOG"
run post 9 77 >/dev/null 2>&1 && ok "sixty findings at every maximum post" || fail "sixty findings at every maximum post"
N=$(wc -c < "$OUT" | tr -d ' ')
bash "$PRBODY" check comment "$OUT" && ok "and stay under the comment cap ($N bytes)" \
  || fail "and stay under the comment cap ($N bytes)"
assert_eq "one gh call, the comment from the saved file" "$(cat "$GHLOG")" \
  "POST repos/{owner}/{repo}/issues/77/comments body=@.stenswf/9/review/prd-review-comment.md"

# --- 3. oversize splits into numbered comments, posted in order -----------------
big_xml 150
: > "$GHLOG"
run post 9 77 >/dev/null 2>&1 && ok "an oversize summary still posts" || fail "an oversize summary still posts"
PARTS=$(ls "$W/.stenswf/9/review/" | grep -c '^prd-review-comment\.[0-9]*\.md$')
[ "$PARTS" -ge 2 ] && ok "it is split into $PARTS comments" || fail "it is split into several comments ($PARTS)"
EXPECT=$(for i in $(seq 1 "$PARTS"); do echo "POST repos/{owner}/{repo}/issues/77/comments body=@.stenswf/9/review/prd-review-comment.$i.md"; done)
assert_eq "one gh call per part, in order" "$(cat "$GHLOG")" "$EXPECT"
ALL=""
for i in $(seq 1 "$PARTS"); do
  P="$W/.stenswf/9/review/prd-review-comment.$i.md"
  bash "$PRBODY" check comment "$P" 2>/dev/null && ok "part $i is under the comment cap" || fail "part $i is under the comment cap"
  assert_match "part $i is numbered" "$(head -1 "$P")" "## Capstone review — PRD #9 ($i/$PARTS)"
  assert_match "part $i has the table header" "$(cat "$P")" "| ID | Severity | Finding | Where | Disposition |"
  ALL="$ALL$(grep '^| F' "$P")"$'\n'
done
assert_match "the first part keeps the counts" "$(cat "$W/.stenswf/9/review/prd-review-comment.1.md")" "Findings: 150 critical"
assert_eq "every finding row is posted once" "$(printf '%s' "$ALL" | grep -c '^| F')" "150"
assert_eq "…none twice" "$(printf '%s' "$ALL" | cut -d'|' -f2 | sort | uniq -d)" ""

# A failure midway is reported, not silent.
loggh "[ \"\$(wc -l < '$GHLOG')\" -lt 2 ]"
: > "$GHLOG"
ERR=$(run post 9 77 2>&1 >/dev/null) && fail "a failed part fails the post" || ok "a failed part fails the post"
assert_match "naming how far it got" "$ERR" "posted 1 of $PARTS"
assert_eq "and posting stops there" "$(wc -l < "$GHLOG" | tr -d ' ')" "2"
loggh
# A smaller review afterwards leaves no stale part behind.
big_xml 60; run post 9 77 >/dev/null 2>&1
assert_eq "a later single post removes old parts" "$(ls "$W/.stenswf/9/review/" | grep -c '^prd-review-comment\.[0-9]')" "0"
run post 9 >/dev/null 2>&1 && fail "post without a PR number is refused" || ok "post without a PR number is refused"

# The cap is pr-body.sh's, the one place cap numbers live.
assert_match "pr-body.sh holds the comment cap" "$(cat "$PRBODY")" "COMMENT_CAP="
assert_nomatch "capstone-summary.sh holds no cap number of its own" "$(cat "$SUMMARY")" "_CAP="

# --- 4. doc contracts ----------------------------------------------------------
DOC=$(read_file "$APPLY_PRD")
assert_match "apply/prd.md posts the capstone summary through the script" "$DOC" \
  'bash "{plugin}/scripts/capstone-summary.sh" post "$ARGUMENTS" <pr-num>'
assert_nomatch "apply/prd.md no longer posts the raw XML" "$DOC" \
  "--body-file .stenswf/\$ARGUMENTS/review/prd-review.xml"
assert_match "apply/prd.md says an oversize review is split into numbered comments" \
  "$(tr -s '[:space:]' ' ' <<<"$DOC")" "splits the rows into numbered comments"
assert_nomatch "apply/prd.md no longer says an oversize review posts nothing" "$DOC" "posts nothing"
for f in "$ROOT/skills/review/prd.md" "$ROOT/references/local-id-hygiene.md" "$ROOT/README.md" "$ROOT/skills/apply/SKILL.md"; do
  assert_nomatch "$(basename "$(dirname "$f")")/$(basename "$f") no longer promises the raw XML on the PR" \
    "$(read_file "$f")" "XML onto the PR"
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
