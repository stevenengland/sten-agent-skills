#!/usr/bin/env bash
# Guards for "no proof, no finding" (#87) and the review severity floor (#49).
# Reviewers raised findings nobody could hit, and implementers then wrote code
# for fictional edge cases. Every review mode now demands a proof per finding,
# raises only Critical, High and Medium (Low for docs only), routes a proof the
# environment blocks to a human, and review-loop withholds approval while such
# a claim stands. This suite fails when any of those rules disappears.
#
# The schema checks are extracted from the review sub-files and executed on
# sample artifacts, so a weakened check fails here. The rest pins wiring:
# whether a reviewer proves well is for tests/review-scenarios/.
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
  "**The reviewer proves.**" "raise nothing" \
  "| \`behaviour\`, \`security\`, \`ops\` | An **executed** proof through a user-reachable entry point" \
  "| \`spec\` |" "the AC is the proof" "| \`maintainability\` |" "| \`docs\` |" \
  "A broken code snippet inside a doc is a \`behaviour\` finding" \
  "## Reachability bar — real actor, real boundary" "**A real actor.**" "**A real boundary.**" \
  "**Faults only at external boundaries.**" "Calling internals with inputs no entry point can produce is **not** proof." \
  "## Severity floor" "Raise only **Critical**, **High** and **Medium** findings." "may be **Low**. No other class may be Low." \
  ".stenswf/<issue>/review/proofs/<id>.<ext>" ".stenswf/<issue>/pr-<pr>/proofs/<fp>.<ext>" \
  "**disposable copy**" "git worktree add --quiet --detach" "git worktree remove --force" \
  "**Targeted only.** Run the proof, never the full suite."
# The ladder: provision, fake the boundary, then a human — never a finding.
LADDER=$(between '^## When the environment blocks a proof' "$REF" '^## NEVER')
has "ladder" <(printf '%s' "$LADDER") "1. **Provision it**" "2. **Fake only the external dependency**" \
  "3. **Still blocked → not a finding.**" "Unverified (environment): <claim> — needs <X>" "\`env_blocked\`" \
  "Every claim lands at a human; none is dropped and none is fixed." \
  "ASK the user" "\`Kind: decision\`, \`Tier: human\`" "\`apply\` surfaces them before anything else" \
  "converges **without approval**"
# Every relative link in the contract resolves.
bad=""; while IFS= read -r l; do [ -e "$ROOT/references/$l" ] || bad="$bad $l"; done \
  < <(grep -oE '\]\([^)#:]+' "$REF" | sed 's/^](//' | sort -u)
assert_eq "the contract's links resolve" "$bad" ""

# --- 2. Every review mode demands a proof -------------------------------------
for f in review/SKILL.md review/slice.md review/prd.md review-loop/SKILL.md; do
  assert_match "$f links the proof contract" "$(read_file "$SK/$f")" "../../references/review-proof.md"
done
has "slice" "$SK/review/slice.md" "### Prove every finding" "**Class:**" "**Proof:**" \
  ".stenswf/\$ARGUMENTS/review/proofs/S<n>.<ext>" "## Unverified (environment, not counted)" \
  "**Low** — \`docs\` class only"
assert_nomatch "slice: no plain nit severity" "$(read_file "$SK/review/slice.md")" "**Low** — nit, style."
assert_nomatch "slice: a lite-note contradiction is not a Low finding" "$(read_file "$SK/review/slice.md")" "is Low/Info"
has "prd" "$SK/review/prd.md" "**Prove every finding.**" "<proof>" "class=\"behaviour\"" \
  ".stenswf/\$ARGUMENTS/review/proofs/F<n>.<ext>" "<unverified needs=" "### Unverified claims"
has "bug-brief" "$SK/review/bug-brief.md" "runs the full slice-mode logic" "schema validation"
has "review" "$SK/review/SKILL.md" "**No proof, no finding.**" "a disposable copy of the code" "the disposable proof copy"

# --- 3. The schema checks are executed, not restated -------------------------
schema() { awk '/^### Schema validation/ { s = 1; next } s && /^```bash$/ { on = 1; next } on && /^```$/ { exit } on' "$1"; }
SLICE_CHECK=$(schema "$SK/review/slice.md")
PRD_CHECK=$(schema "$SK/review/prd.md")
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/.stenswf/9/review"
slice_art() { # <class-of-S2> <priority-of-S2> <proof-of-S2>
  cat > "$W/.stenswf/9/review/slice.md" <<EOF
# Review plan for issue 9

## Suggestions
1. **What:** reject a negative page size
   **Why:** GET /orders?limit=-1 returns 500
   **Class:** behaviour
   **Proof:** \`.stenswf/9/review/proofs/S1.sh\` — \`bash S1.sh\` → \`HTTP 500\`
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
slice_art nit medium "orders.py:12"
assert_eq "slice schema: a finding without a valid class fails" "$(run_slice)" "fail"

prd_art() { # <class-of-F2> <severity-of-F2> <proofs>
  { printf '<prd-review for="#9" reviewed-at="abc" base="def">\n<summary>s</summary>\n<axis name="alignment">\n'
    printf '<finding id="F1" severity="high" class="behaviour">\n<what>w</what><why>y</why><evidence>e</evidence>\n<proof>p</proof>\n</finding>\n'
    printf '<finding id="F2" severity="%s" class="%s">\n<what>w</what><why>y</why><evidence>e</evidence>\n' "$2" "$1"
    [ "$3" = 2 ] && printf '<proof>p</proof>\n'
    printf '</finding>\n</axis>\n<unverified needs="a broker">Unverified (environment): x — needs a broker</unverified>\n'
    printf '<counts>critical: 0 | high: 1 | medium: %s | low: %s</counts>\n</prd-review>\n' \
      "$([ "$2" = medium ] && echo 1 || echo 0)" "$([ "$2" = low ] && echo 1 || echo 0)"
  } > "$W/.stenswf/9/review/prd-review.xml"
}
run_prd() { (cd "$W" && ARGUMENTS=9 bash -c "$PRD_CHECK") >/dev/null 2>&1 && echo pass || echo fail; }
prd_art docs low 2
assert_eq "PRD schema: a docs finding may be low, an unverified claim is uncounted" "$(run_prd)" "pass"
prd_art spec low 2
assert_eq "PRD schema: a low that is not docs fails" "$(run_prd)" "fail"
prd_art spec medium 1
assert_eq "PRD schema: a finding without a proof fails" "$(run_prd)" "fail"
prd_art spec medium 2
sed -i.bak 's/medium: 1/medium: 0/' "$W/.stenswf/9/review/prd-review.xml"
assert_eq "PRD schema: <counts> must match the findings" "$(run_prd)" "fail"

# --- 4. Subagents raise no low ----------------------------------------------
for f in thermo-subagent deepening-subagent; do
  T=$(read_file "$ROOT/references/$f.md")
  assert_match "$f: findings are high or medium" "$T" "  severity: high | medium
"
  assert_match "$f: low is dropped" "$T" "There is NO low severity"
  assert_nomatch "$f: no low in its summary line" "$T" "<L> low"
done

# --- 5. The implementer's side: user-reachable or rejected -------------------
has "validation" "$VAL" "**User-reachable or rejected.**" "\`rejected — not user-reachable\`" \
  "(review-proof.md#reachability-bar--real-actor-real-boundary)" \
  "**The reviewer's proof is a hypothesis too.**" "re-run it yourself" "never trust its recorded output" \
  "adopt or adapt it into the test suite as the first failing test" \
  "An \`Unverified (environment)\` claim is not a finding: never fix it."
has "apply-loop" "$SK/apply-loop/SKILL.md" "\`rejected — not user-reachable\`" "re-raise it with a user-reachable proof" \
  'list_unverified "$PR"' "\`Needs a human\`"
has "apply" "$SK/apply/SKILL.md" "**Needs a human first.**" "## Unverified (environment, not counted)" "<unverified>"
has "apply slice" "$SK/apply/slice.md" "The reviewer's proof, re-run"

# --- 6. review-loop embeds the proof and withholds approval ------------------
has "review-loop" "$SK/review-loop/SKILL.md" '$(proof_details ".stenswf/$ISSUE/pr-$PR/proofs/$fp.<ext>")' \
  "The fingerprint covers the message only, never the proof" 'note_unverified "$PR" "$fp"' \
  'NEEDS=$(list_unverified "$PR" | cut -f2-)' 'signal_convergence --no-approve "$PR"' "## Needs a human" \
  "**Unverified claims withhold approval.**" "\`Kind: confirm\`, \`Tier: human\`" \
  "the proof files under \`.stenswf/<issue>/pr-<pr>/proofs/\`" "never the full suite"
has "loop contract" "$LOOPREF" "### Needs a human" "signal_convergence --no-approve" \
  "<details><summary>Proof:" "65,536-character comment limit" "The terminal line is still \`LOOP_CONVERGED\`."
. "$ROOT/scripts/pr-threads.sh" 2>/dev/null
for fn in proof_details note_unverified list_unverified; do
  assert_eq "pr-threads.sh defines $fn" "$(type -t "$fn")" "function"
done
assert_match "signal_convergence takes --no-approve" "$(declare -f signal_convergence)" '"--no-approve"'

# --- 7. env_blocked is a feedback category -----------------------------------
assert_match "feedback-log lists env_blocked" "$(read_file "$ROOT/references/feedback-log.md")" "| \`env_blocked\` |"
(cd "$W" && git init -q . && STENSWF_SKILL=review STENSWF_ISSUE=9 \
  bash "$ROOT/scripts/log-issue.sh" env_blocked "cache race unproven" "needs a replica set") >/dev/null 2>&1 \
  && ok "log-issue.sh accepts env_blocked" || fail "log-issue.sh accepts env_blocked"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
