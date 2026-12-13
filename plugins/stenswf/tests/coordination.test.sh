#!/usr/bin/env bash
# Structural guards for coordinated runs (PRD #53): decision-escalation's
# three availability values and tier table, the coordination reference as the
# only definition of the envelope tokens, interview-lenses' coordinated
# wording, and prd-from-grill-me's coordinated checkpoints. Like the other
# structural suites it pins load-bearing tokens only; a green run says the
# contract is wired, not that a live coordinated run behaves.
#
# Run: bash plugins/stenswf/tests/coordination.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/assert.sh"

COORD="$ROOT/references/coordination.md"
ESC="$ROOT/references/decision-escalation.md"
LENSES="$ROOT/references/interview-lenses.md"
PRD="$ROOT/skills/prd-from-grill-me/SKILL.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-13-coordinated-runs.md"
CT=$(read_file "$COORD")

# --- decision-escalation: availability and tiers ------------------------------
AVAIL=$(between '^## Availability' "$ESC" '^### ')
for v in available coordinated unattended; do
  assert_match "availability names the value $v" "$AVAIL" "- **$v** —"
done
assert_match "coordinated is signalled by STENSWF_COORDINATED" "$AVAIL" "\`STENSWF_COORDINATED\` is non-empty"
assert_match "coordinated is signalled by the dispatch prompt" "$AVAIL" "OR the
dispatch prompt says it is running coordinated"
assert_match "unattended wins over coordinated" "$AVAIL" "**unattended wins**"
TIERS=$(between '^### Checkpoint tiers [(]coordinated runs[)]$' "$ESC" '^### ')
assert_match "the coordinator may raise a tier, never lower it" "$TIERS" "may raise a
checkpoint to the human, never lower it"
for row in "| Artifact approval (PRD design, plan) | coordinator |" \
           "| Confirmation of an inference (PRD or triage class, HITL triage table, slice titles) | coordinator |" \
           "| Handover (\"continue into the next skill?\") | none: a \`NEXT_STEP\` line |" \
           "| Business intent that the issue, the PRD or the recorded decisions do not settle (includes the HITL escape hatch) | human |" \
           "| Skill and coordinator disagree | one counter-argument round, then human |"; do
  assert_match "the tier table has: $row" "$TIERS" "$row"
done
assert_match "human-tier content outranks the checkpoint kind" "$TIERS" "**Human-tier content outranks the checkpoint's kind.**"
assert_match "a coordinator answer is a two-agent agreement" "$TIERS" "two-agent
agreement"
assert_match "the outcomes table has a coordinated column" "$(read_file "$ESC")" "| Run available | Run coordinated | Run unattended |"

# --- coordination.md owns the mechanics ----------------------------------------
assert_file "the coordination reference exists" "$COORD"
for h in "## DECISION_NEEDED in a coordinated run" "## Run record and resume" "## Decided by coordinator" \
         "## NEXT_STEP" "## SUBAGENT_REQUEST" "## Path rule" "## Single git writer" "## Model precedence"; do
  assert_match "coordination.md has $h" "$CT" "$h"
done
for t in "DECISION_NEEDED <run>/C<n>" "Kind:           decision | confirm | approval" \
         "Tier:           coordinator | human" "Side effects:" ".stenswf/_runs/<run>/state.md" \
         "NEXT_STEP: /stenswf:<skill> <args>" "prompt:    <dir>/<name>.prompt.md" \
         "output:    <dir>/<name>.out.md" "agent:     <agent type>" "read_only: true | false" \
         "model:     <hint>" "\`<name>.failed\`" "resumes only when every item" \
         "Coordinator:" "stenswf_config publishIssueComment" "exactly one git writer"; do
  assert_match "coordination.md defines: $t" "$CT" "$t"
done
assert_match "the path rule resolves scripts against the SKILL.md" "$CT" "Script paths resolve against the directory of the SKILL.md"
assert_match "a run policy beats a skill's default model" "$CT" "beats a
skill's default tier"

# Token definitions live in coordination.md only.
for def in "decision | confirm | approval" "coordinator | human" "NEXT_STEP: /stenswf:<skill>" \
           "read_only: true | false" "DECISION_NEEDED <run>/C<n>"; do
  hits=$(grep -rlF --include='*.md' -- "$def" "$ROOT" | grep -v "^$COORD$" | sed "s|^$ROOT/||" | tr '\n' ' ')
  assert_eq "only coordination.md defines '$def'" "$hits" ""
done

# --- interview-lenses ------------------------------------------------------------
LT=$(read_file "$LENSES")
assert_nomatch "interview-lenses no longer says Do not override the model" "$LT" "Do not override the model"
assert_match "interview-lenses passes the run's model policy through" "$LT" "Do not choose a
model; pass the run's policy through"
CO=$(between '^## Coordinated runs$' "$LENSES" '^## ')
assert_match "the coordinator approves in a coordinated run" "$CO" "the coordinator
approves"
assert_match "the supersession is for coordinated runs only" "$CO" "For coordinated runs only, this supersedes"
assert_match "human-tier content still reaches the human" "$CO" "Human-tier content still reaches the human"
FM=$(between '^[*][*]File mode[.][*][*]' "$LENSES" '^## ')
assert_match "a file-mode lens returns its LENS_SUMMARY line" "$FM" "\`LENS_SUMMARY:\` line"
assert_match "a file-mode lens returns at most five bullets" "$FM" "at most five bullets"

# --- prd-from-grill-me: the tracer bullet --------------------------------------
P0=$(between '^## Phase 0' "$PRD" '^If [$]ARGUMENTS. is a GitHub issue')
assert_match "the run record opens before any issue exists" "$P0" "run_start prd-from-grill-me"
assert_match "the run record sources run-record.sh" "$P0" "source ../../scripts/run-record.sh"
assert_match "a replacement worker takes the run ID from its prompt" "$P0" "RUN=<run ID from its prompt>"
CONFIRM=$(between '^2[.] Print a 5-line summary' "$PRD" '^3[.] Use ')
STEP3=$(between '^3[.] Interview' "$PRD" '^4[.] Sketch')
STEP4A=$(between '^4a[.] ' "$PRD" '^4b[.] ')
STOP=$(between '^   [*][*]After creating the issue' "$PRD" '^---$')
assert_match "the class confirmation is Kind: confirm" "$CONFIRM" "\`Kind: confirm\`, \`Tier: coordinator\`"
assert_match "a business question is Tier: human" "$STEP3" "\`[business]\` question carries \`Tier: human\`"
assert_match "the Step 4a approval is Kind: approval" "$STEP4A" "\`Kind: approval\`, \`Tier: coordinator\`"
assert_match "the Step 4a approval goes human when it settles a human-tier item" "$STEP4A" "\`Tier: human\` when approving would settle a human-tier item"
assert_match "the Step 5 handover ends with NEXT_STEP" "$STOP" "NEXT_STEP: /stenswf:prd-to-issues <N>"
for site in CONFIRM STEP3 STEP4A STOP; do
  n=$(grep -c '[*][*]Coordinated[*][*] (per \[coordination\](../../references/coordination.md))' <<<"${!site}")
  assert_eq "the $site site has exactly one coordinated line" "$n" "1"
done
assert_match "attended Step 5 still stops" "$STOP" "**HARD STOP.**"
assert_match "unattended Step 4a still parks" "$STEP4A" "Unattended, the approval parks"

# --- decision record and registration --------------------------------------------
assert_file "the decision record exists" "$ADR"
AT=$(read_file "$ADR")
for h in "## Decision" "## Owner rulings" "## External review" "## Rejected alternatives"; do
  assert_match "the decision record has $h" "$AT" "$h"
done
assert_match "the record explains the two-agent reading of unilateral" "$AT" "unilateral"
TRD=$(read_file "$HERE/README.md")
for s in coordination run-record; do
  assert_match "tests/README describes $s.test.sh" "$TRD" "[\`$s.test.sh\`]($s.test.sh)"
  assert_match "tests/README runs $s.test.sh" "$TRD" "bash plugins/stenswf/tests/$s.test.sh"
done
assert_match "README links the coordination reference" "$(read_file "$ROOT/README.md")" "(references/coordination.md)"
for f in "$COORD" "$ESC" "$LENSES" "$PRD" "$ADR" "$ROOT/README.md"; do
  d=$(dirname "$f"); bad=""
  while IFS= read -r link; do
    [ -e "$d/$link" ] || bad="$bad $link"
  done < <(grep -oE '\]\([^)#:]+\)' "$f" 2>/dev/null | sed 's/^](//; s/)$//' | sort -u)
  assert_eq "links resolve: ${f#"$REPO"/}" "$bad" ""
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
