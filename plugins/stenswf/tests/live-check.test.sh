#!/usr/bin/env bash
# Structural smoke check for live checks (#143): the shared reference holds
# its sections and the redaction rule, calls no script, and every planning
# skill links it where it asks the owner. It cannot show that an agent asks
# only as a last resort; that needs a live run.
#
# Run: bash plugins/stenswf/tests/live-check.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REFS="$ROOT/references"
SK="$ROOT/skills"

source "$HERE/lib/assert.sh"

REF="$REFS/live-check.md"
LINK='live-check.md'
RT=$(read_file "$REF")

# --- 1. The reference ---------------------------------------------------------
assert_file "the live-check reference exists" "$REF"
for h in "When" "The ask" "Recording" "Lenses never ask" "When nobody can answer"; do
  assert_match "the reference has the section: $h" "$RT" $'\n'"## $h"$'\n'
done
REC=$(between '^## Recording' "$REF" '^## ')
assert_match "recording keeps the command or place and the fact" "$REC" "the command or place and the fact"
assert_match "recording redacts secrets and personal data" "$REC" "secrets, tokens and personal data as placeholders"
assert_match "raw output never leaves the conversation" "$REC" "never the raw output"
assert_match "recording names the owner, not a person" "$REC" "never a person's name"
assert_match "the agent never uses the owner's credentials" "$RT" "Never ask for, or use,"
assert_match "the ask follows owner-questions" "$RT" "(owner-questions.md)"
assert_match "the ask is an ASK" "$RT" "(decision-escalation.md#the-ask-contract)"
assert_match "coordinated asks go to the human tier" "$RT" "\`Tier: human\`"
case "$RT" in
  *"{plugin}"*) fail "the reference calls no plugin script" ;;
  *) ok "the reference calls no plugin script" ;;
esac

# --- 2. Every relative link in the reference resolves -------------------------
while IFS= read -r target; do
  path=${target%%#*}
  [ -e "$REFS/$path" ] && ok "reference link resolves: $path" || fail "reference link resolves: $path"
done < <(grep -oE '\]\([^)#][^)]*\)' "$REF" | sed -E 's/^\]\(//; s/\)$//' | grep -v '^https\?:')

# --- 3. Each planning skill links it, and the table names it ------------------
for s in grill-me prd-from-grill-me plan plan-light wayfinder triage-issue; do
  assert_match "$s links the reference" "$(read_file "$SK/$s/SKILL.md")" "(../../references/$LINK)"
  assert_match "the reference's table names $s" "$(between '^## When nobody can answer' "$REF" '^## ')" "\`$s\`"
done

# --- 4. Pointers from the shared references -----------------------------------
assert_match "owner-questions points to the reference" "$(read_file "$REFS/owner-questions.md")" "($LINK)"
assert_match "the tier table has a live-observation row" \
  "$(between '^### Checkpoint tiers' "$REFS/decision-escalation.md" '^### ')" "($LINK)) | human |"
assert_match "the lens pass hands live facts to the parent" \
  "$(between '^## 5. Classify and ask' "$REFS/interview-lenses.md" '^## ')" "($LINK)"

# --- 5. The decision record ---------------------------------------------------
DEC="$ROOT/../../docs/stenswf/decisions/2026-12-22-live-checks.md"
assert_file "the decision record exists" "$DEC"
assert_match "the reference links its decision record" "$RT" "2026-12-22-live-checks.md"
assert_match "the record names its departure" "$(read_file "$DEC")" "2026-12-15-owner-questions.md"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
