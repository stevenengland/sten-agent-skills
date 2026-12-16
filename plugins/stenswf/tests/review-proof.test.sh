#!/usr/bin/env bash
# Guards for "no proof, no finding" (#87) and the review severity floor (#49).
# Reviewers raised findings nobody could hit, and implementers then wrote code
# for fictional edge cases. Every review mode now demands a reachable proof per
# finding, raises only Critical, High and Medium (Low for docs only), routes a
# proof the environment blocks to a human, and review-loop withholds approval
# while such a claim stands. The implementer never runs a reviewer's proof.
# Stored proof and evidence files under .stenswf/ end in .txt (#96).
# One review rubric holds the soundness, strategy and ADR questions (#109).
# This suite fails when any of those rules disappears.
#
# The schema checks are extracted from the review sub-files and executed on
# sample artifacts, so a weakened check fails here. The convergence decision
# is exercised in pr-threads.test.sh. Whether a reviewer proves well is for
# tests/review-scenarios/. Wiring checks pin stable markers only — headings
# other files link to, schema fields, wire formats, diagnosis tokens and
# function calls — never prose wording, so the instructions stay editable.
#
# Run: bash plugins/stenswf/tests/review-proof.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
. "$HERE/lib/assert.sh"
flat() { printf '%s' "$1" | tr -s '[:space:]' ' '; }
# has <label> <file> <token>...: every token occurs in the file, whitespace collapsed.
has() { local l=$1 x t; x=$(flat "$(read_file "$2")"); shift 2
  for t; do assert_match "$l: $t" "$x" "$(flat "$t")"; done; }

REF="$ROOT/references/review-proof.md"
VAL="$ROOT/references/review-finding-validation.md"
LOOPREF="$ROOT/references/pr-conversation-loop.md"
SK="$ROOT/skills"

# --- 1. The shared contract --------------------------------------------------
assert_file "the proof contract exists" "$REF"
has "contract" "$REF" \
  "| \`behaviour\`, \`security\`, \`ops\` |" "| \`spec\` |" "| \`maintainability\` |" "| \`docs\` |" \
  "## Reachability bar — real actor, real boundary" "## Severity floor" \
  "## When the environment blocks a proof" \
  "git worktree add --quiet --detach" "git worktree remove --force"
assert_nomatch "contract: an uncovered AC is not its own proof" "$(flat "$(read_file "$REF")")" "the AC is the proof"
# The ladder: provision, fake the boundary, then a human — never a finding.
LADDER=$(between '^## When the environment blocks a proof' "$REF" '^## NEVER')
has "ladder" <(printf '%s' "$LADDER") "Unverified (environment): <claim> — needs <X>" \
  "\`Kind: decision\`, \`Tier: human\`" "(pr-conversation-loop.md#needs-a-human)"
# Every relative link in the contract resolves.
bad=""; while IFS= read -r l; do [ -e "$ROOT/references/$l" ] || bad="$bad $l"; done \
  < <(grep -oE '\]\([^)#:]+' "$REF" | sed 's/^](//' | sort -u)
assert_eq "the contract's links resolve" "$bad" ""

# --- 2. Every review mode wires the contract -----------------------------------
for f in review/SKILL.md review/slice.md review/prd.md review-loop/SKILL.md; do
  assert_match "$f links the proof contract" "$(read_file "$SK/$f")" "../../references/review-proof.md"
done
for f in review/slice.md review/prd.md; do
  assert_nomatch "$f: an uncovered AC is not its own proof" "$(flat "$(read_file "$SK/$f")")" "is its own proof"
done
has "slice" "$SK/review/slice.md" "**Class:**" "**Proof:**" \
  ".stenswf/\$ARGUMENTS/review/proofs/S<n>.<ext>.txt" "## Unverified (environment, not counted)"
assert_nomatch "slice: no plain nit severity" "$(read_file "$SK/review/slice.md")" "**Low** — nit, style."
has "prd" "$SK/review/prd.md" "<proof>" "class=\"behaviour\"" \
  ".stenswf/\$ARGUMENTS/review/proofs/F<n>.<ext>.txt" "<unverified needs="

# --- 3. The schema checks are executed, not restated -------------------------
schema() { awk '/^### Schema validation/ { s = 1; next } s && /^```bash$/ { on = 1; next } on && /^```$/ { exit } on' "$1"; }
SLICE_CHECK=$(schema "$SK/review/slice.md")
PRD_CHECK=$(schema "$SK/review/prd.md")
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/.stenswf/9/review"
SA="$W/.stenswf/9/review/slice.md"
slice_art() { # <class-of-S2> <priority-of-S2> <proof-of-S2>
  cat > "$SA" <<EOF
# Review plan for issue 9

## Suggestions
1. **What:** reject a negative page size
   **Why:** GET /orders?limit=-1 returns 500
   **Class:** behaviour
   **Proof:** \`.stenswf/9/review/proofs/S1.sh.txt\` — \`bash S1.sh\` → \`HTTP 500\`
   **Priority:** high
2. **What:** fix the README's port
   **Why:** it says 8000; the server binds 8080
   **Class:** $1
   **Proof:** $3
   **Priority:** $2

Summary: 1 high | $([ "$2" = medium ] && echo 1 || echo 0) medium | $([ "$2" = low ] && echo 1 || echo 0) low
EOF
}
run_slice() { (cd "$W" && ARGUMENTS=9 bash -c "$SLICE_CHECK") >/dev/null 2>&1 && echo pass || echo fail; }
slice_art docs low "README.md:3 says 8000; server.py:40 binds 8080"
assert_eq "slice schema: a docs finding may be low" "$(run_slice)" "pass"
slice_art maintainability low "orders.py:12 duplicates paging"
assert_eq "slice schema: a low that is not docs fails" "$(run_slice)" "fail"
slice_art docs low ""
assert_eq "slice schema: a finding without a proof fails" "$(run_slice)" "fail"
slice_art docs low "   "
assert_eq "slice schema: a whitespace-only proof fails" "$(run_slice)" "fail"
slice_art nit medium "orders.py:12"
assert_eq "slice schema: a finding without a valid class fails" "$(run_slice)" "fail"
# Two proofs on S1 must not cover for none on S2.
slice_art docs low "README.md:3 says 8000"
awk '/\*\*Proof:\*\*/ && ++k == 1 { print; print "   **Proof:** a second proof"; next }
     /\*\*Proof:\*\*/ { next } { print }' "$SA" > "$SA.t" && mv "$SA.t" "$SA"
assert_eq "slice schema: S1 with two proofs and S2 with none fails" "$(run_slice)" "fail"
assert_match "slice schema: the error names the suggestion" \
  "$( (cd "$W" && ARGUMENTS=9 bash -c "$SLICE_CHECK") 2>&1)" "S2 needs exactly one Proof, has 0"

PA="$W/.stenswf/9/review/prd-review.xml"
prd_art() { # <class-of-F2> <severity-of-F2> <proofs: 2 | 1 | blank | f1two>
  { printf '<prd-review for="#9" reviewed-at="abc" base="def">\n<summary>s</summary>\n<axis name="alignment">\n'
    printf '<finding id="F1" severity="high" class="behaviour">\n<what>w</what><why>y</why><evidence>e</evidence>\n<proof>p</proof>\n'
    [ "$3" = f1two ] && printf '<proof>p again</proof>\n'
    printf '</finding>\n<finding id="F2" severity="%s" class="%s">\n<what>w</what><why>y</why><evidence>e</evidence>\n' "$2" "$1"
    [ "$3" = 2 ] && printf '<proof>p</proof>\n'
    [ "$3" = blank ] && printf '<proof>  \n </proof>\n'
    printf '</finding>\n</axis>\n<unverified needs="a broker">Unverified (environment): x — needs a broker</unverified>\n'
    printf '<counts>critical: 0 | high: 1 | medium: %s | low: %s</counts>\n</prd-review>\n' \
      "$([ "$2" = medium ] && echo 1 || echo 0)" "$([ "$2" = low ] && echo 1 || echo 0)"
  } > "$PA"
}
run_prd() { (cd "$W" && ARGUMENTS=9 bash -c "$PRD_CHECK") >/dev/null 2>&1 && echo pass || echo fail; }
prd_art docs low 2
assert_eq "PRD schema: a docs finding may be low, an unverified claim is uncounted" "$(run_prd)" "pass"
prd_art spec low 2
assert_eq "PRD schema: a low that is not docs fails" "$(run_prd)" "fail"
prd_art spec medium 1
assert_eq "PRD schema: a finding without a proof fails" "$(run_prd)" "fail"
prd_art spec medium blank
assert_eq "PRD schema: an empty <proof> fails" "$(run_prd)" "fail"
assert_match "PRD schema: the error names the finding" \
  "$( (cd "$W" && ARGUMENTS=9 bash -c "$PRD_CHECK") 2>&1)" "F2 has a blank <proof>"
prd_art spec medium f1two
assert_eq "PRD schema: F1 with two proofs and F2 with none fails" "$(run_prd)" "fail"
assert_match "PRD schema: the error names the proofless finding" \
  "$( (cd "$W" && ARGUMENTS=9 bash -c "$PRD_CHECK") 2>&1)" "F1 needs exactly one <proof>, has 2"
prd_art spec medium 2
sed -i.bak 's/medium: 1/medium: 0/' "$PA"
assert_eq "PRD schema: <counts> must match the findings" "$(run_prd)" "fail"

# --- 4. Subagents raise no low ----------------------------------------------
for f in thermo-subagent deepening-subagent; do
  T=$(read_file "$ROOT/references/$f.md")
  assert_match "$f: findings are high or medium" "$T" "  severity: high | medium
"
  assert_match "$f: low is dropped" "$T" "There is NO low severity"
  assert_nomatch "$f: no low in its summary line" "$T" "<L> low"
done

# --- 5. The implementer's side: reachable, and never runs a proof ------------
has "validation" "$VAL" "\`rejected — not user-reachable\`" "\`confirmed — below severity floor\`" \
  "(review-proof.md#reachability-bar--real-actor-real-boundary)" "(review-proof.md#severity-floor)" \
  "(review-proof.md#when-the-environment-blocks-a-proof)"
has "apply-loop" "$SK/apply-loop/SKILL.md" "\`rejected — not user-reachable\`" "\`below severity floor\`" \
  'list_unverified "$PR"'
for f in apply/slice.md apply/prd.md; do
  has "$f" "$SK/$f" "below-severity-floor"
done
has "apply" "$SK/apply/SKILL.md" "**Needs a human first.**" "## Unverified (environment, not counted)" "<unverified>"
# No implementer-side sentence that mentions a proof may tell you to run,
# re-run, execute or adopt it, unless it forbids that.
IMPL="$VAL $SK/apply/SKILL.md $SK/apply/slice.md $SK/apply/prd.md $SK/apply-loop/SKILL.md"
bad=""
for f in $IMPL; do
  hit=$(flat "$(read_file "$f")" | sed 's/\([.;:]\) /\1\n/g' | grep -i 'proof' \
        | grep -iE '\b(re-?run|run|execute|adopt|adapt)\b' | grep -viE '\b(never|not|no)\b' || true)
  [ -z "$hit" ] || bad="$bad ${f#"$ROOT/"}: $hit"
done
assert_eq "no implementer-side file tells you to run the reviewer's proof" "$bad" ""

# --- 6. review-loop: reproductions, not proof files; approval withheld -------
RL="$SK/review-loop/SKILL.md"
has "review-loop" "$RL" "Proof: <actor> → <entry point>" \
  'note_unverified "$PR" "$fp"' 'clear_unverified "$PR" "$fp"' \
  'OUT=$(converge_or_hold "$PR" "$HEAD_SHA"); RC=$?' 'needs_a_human "$PR"' \
  ".stenswf/<issue>/pr-<pr>/proofs/"
assert_nomatch "review-loop: no claims read piped into a write" "$(read_file "$RL")" 'list_unverified "$PR" |'
has "loop contract" "$LOOPREF" "### Needs a human" "signal_convergence --no-approve" \
  "<!-- stenswf-unverified: <fp> -->" "<!-- stenswf-unverified-cleared: <fp> -->"
for t in "$RL" "$LOOPREF" "$REF" "$VAL"; do
  assert_nomatch "${t#"$ROOT/"}: no proof_details" "$(read_file "$t")" "proof_details"
done
. "$ROOT/scripts/pr-threads.sh" 2>/dev/null
for fn in note_unverified clear_unverified list_unverified needs_a_human converge_or_hold; do
  assert_eq "pr-threads.sh defines $fn" "$(type -t "$fn")" "function"
done
assert_eq "pr-threads.sh no longer defines proof_details" "$(type -t proof_details)" ""

# --- 7. Stored proof and evidence files end in .txt (#96) ---------------------
# .stenswf/ sits in the work tree, where repo-wide linters and commit hooks
# look. A documented proof or evidence filename must end in .txt, whatever
# its language; a directory mention (ending in /) is fine.
# bad_names <text>: each documented proofs/ or evidence/ filename under
# .stenswf/ that does not end in .txt.
bad_names() { grep -oE '\.stenswf/[^[:space:]`"]*/(proofs|evidence)/[^[:space:]`"]*' | sed -E 's/[).,;:]+$//' \
  | grep -vE '(\.txt|/)$' || true; }
hits=$(cd "$ROOT" && grep -rnE '\.stenswf/[^[:space:]`"]*/(proofs|evidence)/' skills references README.md \
  | while IFS= read -r l; do b=$(printf '%s\n' "$l" | bad_names); [ -z "$b" ] || printf '%s\n' "$l"; done)
assert_eq "every documented proof or evidence file under .stenswf/ ends in .txt" "$hits" ""
names() { [ "$(printf '%s\n' "$1" | bad_names | wc -l | tr -d ' ')" = "$2" ] && ok "guard ($2 bad): $1" || fail "guard ($2 bad): $1"; }
names 'write it to `.stenswf/7/review/proofs/S1.py`' 1
names 'write it to `.stenswf/7/review/proofs/S1.py.txt`' 0
names 'write it to `.stenswf/$ARGUMENTS/review/proofs/S<n>.<ext>`.' 1
names '<proof>.stenswf/7/review/proofs/F1.sh — bash F1.sh</proof>' 1
names 'save it as `.stenswf/7/evidence/check.py`' 1
names 'goes in `.stenswf/$ARGUMENTS/evidence/<name>.<ext>.txt`' 0
names 'the proof files under `.stenswf/<issue>/pr-<pr>/proofs/`, and one' 0

# --- 8. One review rubric (#109) ---------------------------------------------
# One section holds the questions; review and review-loop link it and never
# restate it; the answers land on the severity floor; review-loop asks on a
# full pass only, like thermo and deepening.
assert_eq "review-proof.md has one rubric section" "$(grep -c '^## Review rubric$' "$REF")" "1"
RUB=$(between '^## Review rubric$' "$REF" '^## ')
has "rubric" <(printf '%s' "$RUB") \
  "Are the analysis and root cause right and sufficient?" \
  "Is the solution sound, and the best one for the architecture and the business rules?" \
  "Is it strategic or tactical programming?" \
  "Is each ADR worth having, or better documented elsewhere, or not at all?" \
  "a **Low** \`docs\` finding" "a **Medium** or **High** finding" "a note, not a finding" \
  "(#severity-floor)" "(plan-review.md)"
for q in "analysis and root cause right and sufficient" "Is each ADR worth having"; do
  assert_eq "only review-proof.md asks: $q" "$(grep -rlF "$q" --include='*.md' "$ROOT" | grep -vxF "$REF")" ""
done
for f in review/SKILL.md review/slice.md review/prd.md review-loop/SKILL.md; do
  assert_match "$f links the rubric" "$(read_file "$SK/$f")" "../../references/review-proof.md#review-rubric"
done
has "review-loop rubric" "$RL" "\`Review rubric: skipped (run on a full pass only).\`"
has "slice rubric notes" "$SK/review/slice.md" "## Rubric notes (not counted)"
has "prd rubric notes" "$SK/review/prd.md" "<rubric>" "</rubric>"
# The schema checks accept the rubric's shapes: a Low docs finding on an ADR,
# a Medium tactical shortcut, and "sound" as an uncounted note.
slice_art docs low "docs/adr/0007-paging.md:1 records the page size, which orders.py:3 already documents"
cat >> "$SA" <<'EOF'

## Rubric notes (not counted)
- Sound: the paging fix sits at the one entry point that parses limits.
EOF
assert_eq "slice schema: an ADR finding and a sound note pass" "$(run_slice)" "pass"
slice_art maintainability medium "orders.py:12 special-cases page 1 instead of fixing the offset"
assert_eq "slice schema: a Medium tactical shortcut passes" "$(run_slice)" "pass"
prd_art docs low 2
sed -i.bak 's|<summary>s</summary>|<summary>s</summary>\n<rubric>Sound: one limit parser serves every route.</rubric>|' "$PA"
assert_eq "PRD schema: a Low docs ADR finding and a <rubric> note pass" "$(run_prd)" "pass"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
