#!/usr/bin/env bash
# Structural smoke check for owner questions (#92): the shared guide's
# sections, the links to it at each direct site, the envelope's Context line,
# and brevity reaching every other question site. It cannot show that a
# question is clear to the owner; that needs a live run.
#
# Run: bash plugins/stenswf/tests/owner-questions.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REFS="$ROOT/references"
SK="$ROOT/skills"

source "$HERE/lib/assert.sh"

GUIDE="$REFS/owner-questions.md"
ESC="$REFS/decision-escalation.md"
LINK='owner-questions.md'
GT=$(read_file "$GUIDE")

# --- 1. The guide and the headings other files link to -----------------------
assert_file "the owner-questions guide exists" "$GUIDE"
for h in "The four-part rule" "Dialogs, parked decisions and relays"; do
  assert_match "the guide has the section: $h" "$GT" $'\n'"## $h"$'\n'
done
RULE=$(between '^## The four-part rule' "$GUIDE" '^## ')
assert_eq "the four-part rule has four numbered parts" "$(grep -cE '^[1-4]\. ' <<<"$RULE")" "4"
assert_match "the guide has the short form" "$GT" $'\n'"## Short form"$'\n'
assert_match "the example has a bad question" "$GT" $'\n'"Bad:"$'\n'
assert_match "the example has a good question" "$GT" $'\n'"Good:"$'\n'
assert_match "the guide links the ASK contract" "$GT" "(decision-escalation.md#the-ask-contract)"
assert_match "the guide links PARK step 1" "$GT" \
  "(decision-escalation.md#park--heavy-decision-no-answer-obtainable)"

# --- 2. Every relative link in the guide resolves ----------------------------
while IFS= read -r target; do
  path=${target%%#*}
  [ -e "$REFS/$path" ] && ok "guide link resolves: $path" || fail "guide link resolves: $path"
done < <(grep -oE '\]\([^)#][^)]*\)' "$GUIDE" | sed -E 's/^\]\(//; s/\)$//' | grep -v '^https\?:')

# --- 3. Direct links at each site that words or relays a question ------------
assert_match "the ASK contract links the guide" \
  "$(between '^## The ASK contract' "$ESC" '^## ')" "($LINK"
PARK=$(between '^## PARK' "$ESC" '^## ')
assert_match "PARK step 1 links the guide" "$PARK" "($LINK"
assert_match "PARK step 1 folds the raw block" "$PARK" "<details><summary>"
assert_match "coordinate's Envelopes links the guide" \
  "$(between '^## Envelopes' "$SK/coordinate/SKILL.md" '^## ')" "references/$LINK"
for f in grill-me/SKILL.md brevity/SKILL.md architecture/SKILL.md visual-pr/SKILL.md ship/dispatch.md; do
  assert_match "skills/$f links the guide" "$(read_file "$SK/$f")" "../../references/$LINK"
done
assert_match "ship's PARK links PARK step 1" "$(read_file "$SK/ship/dispatch.md")" \
  "decision-escalation.md#park--heavy-decision-no-answer-obtainable"
assert_match "the lens parked block links PARK step 1" \
  "$(between '^### The parked block' "$REFS/interview-lenses.md" '^##')" \
  "decision-escalation.md#park--heavy-decision-no-answer-obtainable"

# --- 4. brevity no longer compresses questions -------------------------------
BREV="$SK/brevity/SKILL.md"
assert_nomatch "brevity's Brief scope no longer lists questions to the user" \
  "$(between '^[*][*]Brief' "$BREV" '^[*][*]Full prose')" "Questions to the user"
assert_nomatch "brevity's Activation no longer lists interview questions" \
  "$(between '^## Activation' "$BREV" '^## ')" "interview question"

# --- 5. The envelope carries Context -----------------------------------------
assert_match "the wire format has a Context line" \
  "$(between '^DECISION_NEEDED$' "$ESC" '^```$')" "Context:"
assert_match "ship's worker envelope has a Context line" \
  "$(between 'TASK_REPORT T<id> DECISION_NEEDED$' "$SK/ship/dispatch.md" '^```$')" "Context:"

# --- 6. Every other question site reaches the guide through brevity ----------
for s in plan prd-from-grill-me triage-issue prd-to-issues wayfinder improve-codebase-architecture; do
  assert_match "$s loads brevity" "$(read_file "$SK/$s/SKILL.md")" "Load and apply \`brevity\`"
done

# --- 7. A file that names the question dialog reaches the guide --------------
# By a real link to the guide or to the ASK contract (which links it), or by
# loading brevity; naming the contract without a link does not count.
while IFS= read -r f; do
  if grep -qE '\]\([^) ]*owner-questions\.md|\]\([^) ]*decision-escalation\.md#the-ask-contract\)|Load and apply `brevity`' "$f"; then
    ok "${f#"$ROOT"/} reaches the guide"
  else
    fail "${f#"$ROOT"/} reaches the guide"
  fi
done < <(grep -rl --include='*.md' 'AskUserQuestion' "$SK" "$REFS")

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
