#!/usr/bin/env bash
# Structural smoke check for the interview lens pass (PRD #40, slice #41,
# issue #44): the shared reference exists and holds its dispatch templates, the
# result and summary tokens the caller parses are present, plan and
# prd-from-grill-me are wired to it and no longer confirm settled decisions
# unconditionally, decision-weighting carries the business-logic question, the
# files the PRD keeps out of scope stay off the lens pass, and
# decision-escalation carries its PRD-stage reading. Since #76 it also pins the
# gate that decides settled questions before dispatch, the angle-to-lens
# routing table, depth as a ceiling, and the Explore briefs' settling evidence.
# Since #86 it runs scripts/lens-prompt.sh, which assembles a lens prompt.
# Since #122 it pins the one business-intent definition in decision-escalation
# and the links to it from the lens pass and plan-light.
#
# It anchors on structural tokens — headings, slots, field names, table rows,
# link targets, ordering — plus a few load-bearing phrases taken from the
# acceptance criteria (for example "rejected without asking"); rewording one of
# those fails the suite on purpose. Negative checks guard against removed or
# unwanted text coming back. A passing run says nothing about whether a lens
# judges well, whether fewer questions reach the user, or whether escalation
# behaves as before. Those limits are accepted in
# docs/stenswf/decisions/2026-10-16-interview-lenses.md.
#
# Run: bash plugins/stenswf/tests/interview-lenses.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
SKILLS="$ROOT/skills"
REFS="$ROOT/references"

source "$HERE/lib/assert.sh"
# "in order" when the regexes after $1 first match file $1 in ascending lines.
in_order() { local f=$1; shift; local IFS=$'\t'; awk -v pats="$*" '
  BEGIN { n = split(pats, p, "\t") }
  { for (i = 1; i <= n; i++) if (!(i in at) && $0 ~ p[i]) at[i] = NR }
  END { for (i = 1; i <= n; i++) if (!(i in at) || (i > 1 && at[i] <= at[i-1])) { print "out of order"; exit }
        print "in order" }' "$f" 2>/dev/null; }

LENSES="$REFS/interview-lenses.md"
PLAN="$SKILLS/plan/SKILL.md"
PRD="$SKILLS/prd-from-grill-me/SKILL.md"
WEIGHTING="$REFS/decision-weighting.md"
ADR="$REPO/docs/stenswf/decisions/2026-10-16-interview-lenses.md"
LT=$(read_file "$LENSES")
PT=$(read_file "$PLAN")

# --- 1. The shared reference and plan's hook (AC1) ---------------------------
assert_file "the lens-pass reference exists" "$LENSES"
assert_match "the reference delegates classification to decision-escalation" "$LT" "(decision-escalation.md)"
assert_match "plan links the lens-pass reference" "$PT" "(../../references/interview-lenses.md)"
assert_eq "plan runs the lens pass after orientation and before the interview" \
  "$(in_order "$PLAN" '^### Orientation$' '^### Lens pass$' '^### Interview$')" "in order"
DISPATCH=$(between '^## 2[.] Dispatch the lenses' "$LENSES" '^## ')
assert_match "the lenses are dispatched in parallel" "$DISPATCH" "in parallel"
assert_match "each lens is dispatched at most once per run" "$DISPATCH" "at most once per run"
TRD=$(read_file "$HERE/README.md")
assert_match "tests/README describes this suite" "$TRD" "[\`interview-lenses.test.sh\`](interview-lenses.test.sh)"
assert_match "tests/README runs this suite" "$TRD" "bash plugins/stenswf/tests/interview-lenses.test.sh"

# --- 2. The three dispatch templates (AC2) -----------------------------------
for lens in Design Strategy Precedent; do
  body=$(between "^### $lens lens\$" "$LENSES" '^###? ')
  assert_match "the $lens block starts a dispatch message" "$body" "SKILLS TO LOAD:"
  assert_match "the $lens block is read-only" "$body" "MUST NOT edit"
  assert_match "the $lens block names its subject slot" "$body" "<SUBJECT>"
done
DESIGN=$(between '^### Design lens$' "$LENSES" '^###? ')
STRATEGY=$(between '^### Strategy lens$' "$LENSES" '^###? ')
PRECEDENT=$(between '^### Precedent lens$' "$LENSES" '^###? ')
assert_match "Design loads codebase-design and clean-code" "$DESIGN" "SKILLS TO LOAD: codebase-design, clean-code, brevity"
assert_match "Strategy loads architecture" "$STRATEGY" "SKILLS TO LOAD: architecture, brevity"
assert_match "Strategy weighs options per decision-weighting" "$STRATEGY" "decision-weighting"
assert_match "Precedent loads only brevity" "$PRECEDENT" "SKILLS TO LOAD: brevity"
for src in "git log" "gh issue list --state all" "decisions.md" "docs/"; do
  assert_match "Precedent searches $src" "$PRECEDENT" "$src"
done
CONTEXT=$(between '^### Shared context block$' "$LENSES" '^###? ')
for slot in "<SUBJECT>" "<ORIENTATION>" "<QUESTIONS>" "<PINNED>"; do
  assert_match "the shared context block carries $slot" "$CONTEXT" "$slot"
done
DRAFT=$(between '^## 1[.] Draft the questions' "$LENSES" '^## ')
assert_match "drafting covers interface changes" "$DRAFT" "interface changes"
assert_match "drafting covers the behaviors to test" "$DRAFT" "behaviors to test"
assert_match "drafting leaves out anchored decisions" "$DRAFT" "decisions.md"
assert_match "drafting tags business questions" "$DRAFT" "[business]"

# --- 3. The result format (AC3) ----------------------------------------------
RETURN=$(between '^### Return format$' "$LENSES" '^###? ')
assert_match "a verdict names its recommended option" "$RETURN" "recommend: <letter>"
assert_match "options are lettered" "$RETURN" "A) <option>"
for field in evidence downsides contradicts also_solves tiebreaker reversible uncertain; do
  assert_match "the result format carries $field" "$RETURN" "$field:"
done
assert_match "tiebreaker uses decision-escalation's vocabulary" "$RETURN" "convention | anchor | analog | none"
assert_match "contradicts qualifies decisions by issue" "$RETURN" "#<issue>/D<n> | invariant: <source> | none"
assert_match "lenses add at most 3 questions" "$RETURN" "at most 3"
assert_match "each lens ends with one LENS_SUMMARY line" "$RETURN" \
  "LENS_SUMMARY: <lens> answered=<n> added=<n> tiebreakers=<n> contradictions=<n>"

# --- 4. Verification (AC4) ---------------------------------------------------
VERIFY=$(between '^## 3[.] Verify the verdicts' "$LENSES" '^## ')
for outcome in confirmed rejected inconclusive; do
  assert_match "verification can mark a verdict $outcome" "$VERIFY" "\`$outcome\`"
done
assert_match "verification follows review-finding validation" "$VERIFY" "(review-finding-validation.md)"
assert_match "verification checks against requirements, not only citations" "$VERIFY" "requirements"
assert_match "verification looks for counterevidence" "$VERIFY" "counterevidence"
assert_nomatch "verification is not limited to the cited evidence" "$VERIFY" "only the cited"
assert_match "existing behavior never settles a business question" "$VERIFY" "[business]"
assert_match "a question with no surviving verdict is researched narrowly, not dropped" "$VERIFY" "§6"
assert_match "surviving recommendations get a pre-mortem" "$VERIFY" "pre-mortem"
assert_match "a replaced recommendation is re-verified" "$VERIFY" "re-verify"
assert_match "the pre-mortem applies decision-weighting's business-logic question" "$VERIFY" "(decision-weighting.md)"

# --- 5. Classification, asks and the digest (AC5) ----------------------------
CLASSIFY=$(between '^## 4[.] Classify and ask' "$LENSES" '^## ')
assert_match "classification is handed to decision-escalation" "$CLASSIFY" "(decision-escalation.md)"
assert_match "lens consensus is never a tiebreaker" "$CLASSIFY" "never a tiebreaker"
assert_match "heavy questions go through AskUserQuestion" "$CLASSIFY" "AskUserQuestion"
for opt in Keep "Exempt this work" Supersede; do
  assert_match "a needed exception offers $opt" "$CLASSIFY" "\`$opt\`"
done
assert_match "Supersede uses the existing anchor field" "$CLASSIFY" "\`Supersedes:\`"
assert_match "an unchosen conflicting alternative is rejected without asking" "$CLASSIFY" "rejected without asking"
DIGEST=$(between '^## 5[.] Decided without asking' "$LENSES" '^## ')
assert_match "the digest is headed Decided without asking" "$DIGEST" "\`Decided without asking\`"
assert_match "a vetoed digest line becomes an ask" "$DIGEST" "vetoed"
CHANGED=$(between '^## 6[.] Changed premises' "$LENSES" '^## ')
assert_match "a changed premise reopens the affected conclusions" "$CHANGED" "reopen"
assert_match "reopened questions do not spend a second lens dispatch" "$CHANGED" "second lens dispatch"

# --- 6. plan's interface checklist (AC13) ------------------------------------
CHECKLIST=$(between '^### Interface and behavior interview$' "$PLAN" '^### ')
assert_match "the checklist routes its items through the lens pass" "$CHECKLIST" "lens pass"
assert_nomatch "the checklist no longer confirms interfaces and tests unconditionally" "$CHECKLIST" "Confirm with user"
assert_nomatch "the checklist no longer asks the interface question unconditionally" "$CHECKLIST" "What should the public interface look like?"
assert_eq "plan shows the digest before its approval checkpoint" \
  "$(in_order "$PLAN" '^- [[] []] .*Decided without asking' '^- [[] []] Get user approval on the plan')" "in order"

# --- 7. prd-from-grill-me (AC8, AC9) -----------------------------------------
RT=$(read_file "$PRD")
assert_match "prd-from-grill-me links the lens-pass reference" "$RT" "(../../references/interview-lenses.md)"
assert_eq "prd-from-grill-me runs the lens pass between Step 2 and Step 3" \
  "$(in_order "$PRD" '^2[.] Explore the repo' '^2a[.] [*][*]Lens pass' '^3[.] Interview')" "in order"
assert_match "prd-from-grill-me passes full depth" "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "\`full\` depth"
assert_nomatch "prd-from-grill-me leaves lens names to the reference" "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "three lenses"
assert_match "an inline brief's decisions are pinned" "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "inline brief"
assert_match "Step 4b routes late decisions through the changed-premises rule" \
  "$(between '^4b[.] ' "$PRD" '^5[.] Write the PRD')" "changed-premises"
STEP4=$(between '^4[.] Sketch' "$PRD" '^4a[.] ')
assert_match "Step 4 routes module and test choices through the lens pass" "$STEP4" "lens-pass questions"
assert_nomatch "Step 4 no longer confirms modules unconditionally" "$STEP4" "Check with the user that modules match"
STEP4A=$(between '^4a[.] ' "$PRD" '^4b[.] ')
assert_nomatch "Step 4a no longer asks every bikeshed" "$STEP4A" "For each, ask the user their preference"
assert_match "Step 4a lists classifier-settled bikesheds in the digest" "$STEP4A" "Decided without asking"
assert_match "Step 4a turns a vetoed line into an ask" "$STEP4A" "vetoed"

# --- 8. Depth and resume (AC6) -----------------------------------------------
WHEN=$(between '^## When to run' "$LENSES" '^## ')
assert_match "no open question means no dispatch" "$WHEN" "no dispatch"
assert_match "abbreviated depth dispatches Precedent only" "$WHEN" "| \`abbreviated\` | Precedent only |"
assert_match "full depth dispatches all three lenses" "$WHEN" "| \`full\` | Design, Strategy, Precedent |"
assert_match "plan --resume is covered" "$WHEN" "plan --resume"
assert_match "parked anchors are not pinned" "$WHEN" "Status: parked"
DEPTH=$(between '^- [[] []] [*][*]Interview depth' "$PLAN" '^---$')
assert_match "plan's depth list passes abbreviated depth" "$DEPTH" "\`abbreviated\`"
assert_match "plan's depth list passes full depth" "$DEPTH" "\`full\`"
assert_nomatch "plan's depth list leaves lens names to the reference" "$DEPTH" "Precedent"

# --- 9. Unattended runs (AC7) ------------------------------------------------
UNATTENDED=$(between '^## Unattended runs' "$LENSES" '^## ')
assert_match "unattended detection uses STENSWF_UNATTENDED" "$UNATTENDED" "STENSWF_UNATTENDED"
assert_match "the PARK carries the research in the DECISION_NEEDED envelope" "$UNATTENDED" "DECISION_NEEDED"
PARKED=$(between '^### The parked block' "$LENSES" '^###? ')
for field in Decision Context Reversible Alternatives Recommendation; do
  assert_match "the parked block maps a verdict onto the envelope's $field" "$PARKED" "\`$field\`"
done
assert_match "the parked block keeps the verdicts as research" "$PARKED" "\`Research\`"
assert_nomatch "the reference leaves park targets to the callers" "$UNATTENDED" "prd-from-grill-me"
assert_nomatch "the reference has no unreachable blank-page park" "$UNATTENDED" "blank-page"
STEP2A=$(between '^2a[.] ' "$PRD" '^3[.] Interview')
assert_match "a PRD session parks on an intake issue" "$STEP2A" "Intake: <topic>"
assert_match "an inline brief survives the intake issue" "$STEP2A" "Inline brief:"
assert_match "a parked PRD session resumes from its intake issue" "$STEP2A" "/stenswf:prd-from-grill-me <intake>"
UL='interview-lenses.md#unattended-runs'
assert_match "prd Phase 0's classification confirmation has an unattended outcome" \
  "$(between '^2[.] Print a 5-line summary' "$PRD" '^3[.] Use ')" "$UL"
P0STEP2=$(between '^2[.] Print a 5-line summary' "$PRD" '^3[.] Use ')
assert_match "an unconfirmed class parks no later than the end of Step 2a" "$P0STEP2" "end of Step 2a"
assert_nomatch "an unconfirmed class is not carried to Step 4a" "$P0STEP2" "Step 4a"
assert_match "prd Step 4a's approval has an unattended outcome" "$(between '^4a[.] ' "$PRD" '^4b[.] ')" "$UL"
assert_match "an unattended blank-page PRD run stops before research" \
  "$(between '^1[.] Ask the user' "$PRD" '^2[.] Explore')" "BLOCKED:"
assert_match "plan's approval has an unattended outcome" \
  "$(between '^- [[] []] Get user approval on the plan' "$PLAN" '^[*][*]You')" "$UL"
assert_match "plan's decisions note covers the approval" "$(between '^[*][*]Decisions[.][*][*]' "$PLAN" '^## ')" "$UL"
assert_match "prd-from-grill-me stops at a parked question instead of reaching Step 5" \
  "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "never reaches Step 5"
assert_match "Phase 0 resumes an Inline brief: intake issue as a brief" \
  "$(between '^[*][*]Inline brief[.][*][*]' "$PRD" '^## ')" "Inline brief:"
assert_nomatch "Step 5 does not write parked questions after publishing" \
  "$(between '^5[.] Write the PRD' "$PRD" '^## ')" "Write parked questions"

# --- 10. The business-logic question (AC10) ----------------------------------
Q='Which option is cleanest from a business-logic point of view?'
RULE_HEAD=$(between '^## The rule' "$WEIGHTING" '^### Strategic over tactical')
SUB=$(between '^### Strategic over tactical' "$WEIGHTING" '^---')
assert_match "## The rule asks the business-logic question before the subsection" "$RULE_HEAD" "$Q"
assert_nomatch "the question stays outside the strategic subsection" "$SUB" "$Q"
assert_eq "the question appears once, on one line" "$(grep -cF -- "$Q" "$WEIGHTING")" "1"

# --- 11. Registration, decision record and links (AC11) ----------------------
RDT=$(read_file "$ROOT/README.md")
assert_match "README links the lens-pass contract" "$RDT" "(references/interview-lenses.md)"
assert_match "README links the decision record" "$RDT" "(../../docs/stenswf/decisions/2026-10-16-interview-lenses.md)"
assert_file "the decision record exists" "$ADR"
ADRT=$(read_file "$ADR")
for h in "## Decision" "## Consequences" "## Rejected alternatives" "## Carved invariants"; do
  assert_match "the decision record has $h" "$ADRT" "$h"
done
assert_match "the record names the topology hypothesis" "$ADRT" "hypothesis"
for f in "$LENSES" "$PLAN" "$PRD" "$WEIGHTING" "$ROOT/README.md" "$ADR" \
         "$REPO/docs/stenswf/decisions/2026-12-11-prd-stage-escalation.md"; do
  d=$(dirname "$f"); bad=""
  while IFS= read -r link; do
    [ -e "$d/$link" ] || bad="$bad $link"
  done < <(grep -oE '\]\([^)#:]+\)' "$f" 2>/dev/null | sed 's/^](//; s/)$//' | sort -u)
  assert_eq "links resolve: ${f#"$REPO"/}" "$bad" ""
done

# --- 12. Out of scope stays out (AC12) ---------------------------------------
for f in "$SKILLS/plan-light/SKILL.md" "$REFS/decision-escalation.md"; do
  assert_nomatch "${f#"$ROOT"/} stays off the lens pass" "$(read_file "$f")" "interview-lenses"
done
assert_match "prd Step 3 keeps its practice-citation rule" \
  "$(between '^3[.] Interview' "$PRD" '^4[.] Sketch')" "Cite winning practices"

# --- 13. PRD-stage calibration (#44) -----------------------------------------
ESC="$REFS/decision-escalation.md"
ET=$(read_file "$ESC")
assert_eq "decision-escalation has an At PRD stage subsection" \
  "$(grep -cx '### At PRD stage' "$ESC" 2>/dev/null)" "1"
assert_match "decision-escalation counts earlier answers as pins" "$ET" "an answer the user gave earlier in this run"
assert_match "decision-escalation tests whether a decision follows from an answer" "$ET" "follows from"
assert_match "at PRD stage cross-module means a new boundary" \
  "$(between '^### At PRD stage$' "$ESC" '^---')" "new module boundary"
assert_match "the lens pass hands the classifier the caller's stage" "$CLASSIFY" "PRD stage"
assert_match "a premise-changing answer is pinned" "$CHANGED" "pinned"
assert_match "prd Step 2a points at the PRD-stage reading" "$STEP2A" "At PRD stage"
assert_match "prd Step 3 decides what follows from an answer" \
  "$(between '^3[.] Interview' "$PRD" '^4[.] Sketch')" "follows from"
ADR44="$REPO/docs/stenswf/decisions/2026-12-11-prd-stage-escalation.md"
assert_file "the PRD-stage decision record exists" "$ADR44"
ADR44T=$(read_file "$ADR44")
for h in "## Decision" "## Consequences" "## Rejected alternatives" "## Carved invariants"; do
  assert_match "the PRD-stage record has $h" "$ADR44T" "$h"
done
assert_nomatch "the lens record no longer claims decision-escalation is unchanged" "$ADRT" "is unchanged and remains"

# --- 14. Gate, routing and depth ceiling (#76) -------------------------------
GATE=$(between '^### Gate before dispatch$' "$LENSES" '^###? ')
assert_eq "the gate sits in When to run, before drafting's section" \
  "$(in_order "$LENSES" '^## When to run$' '^### Gate before dispatch$' '^## 1[.] Draft the questions')" "in order"
assert_match "the gate runs between drafting and dispatch" "$GATE" "after drafting (§1) and before"
assert_match "the gate checks the cited source exists" "$GATE" "the cited source exists"
assert_match "the gate checks the source governs this decision" "$GATE" "it governs this decision"
assert_match "the gate looks for counterevidence" "$GATE" "counterevidence defeats it"
assert_match "the gate classifies via decision-escalation" "$GATE" "[decision-escalation.md](decision-escalation.md)'s classifier"
assert_match "an easy gate question is listed via orientation" "$GATE" "\`via orientation\`"
assert_match "a heavy gate question is dispatched" "$GATE" "**Heavy** → route it"
assert_match "an easy gate decision gets the §3 pre-mortem before it is logged" "$GATE" \
  "run the §3 pre-mortem on it"
assert_nomatch "the gate names no third, uncertain outcome" "$GATE" "Heavy or uncertain"
assert_match "gate decisions keep the veto and changed-premise paths" "$GATE" "The veto, changed premises (§6)"
assert_match "gate decisions keep the approval and ASK/PARK paths" "$GATE" "approval and ASK/PARK apply to gate decisions"
assert_match "the gate never decides a business question" "$GATE" "never decides a \`[business]\` question"
assert_match "a business question passes the gate as heavy" "$GATE" "it passes as heavy"
assert_match "a business question is settled per §3-§4" "$GATE" "§3–§4 settle it"
assert_nomatch "the gate offers no partial technical settlement" "$GATE" "settle technical"
for row in "| Naming, convention, prior art | Precedent |" \
           "| Module, interface, seam, test surface | Design |" \
           "| One-way doors, ownership, cross-module boundaries | Strategy |"; do
  assert_match "the routing table has row: $row" "$WHEN" "$row"
done
assert_match "a question with several angles goes to each relevant lens" "$WHEN" "goes to each relevant lens"
assert_match "an unroutable question goes to every lens the depth allows" "$WHEN" "every lens the depth allows"
assert_match "a lens with no routed question is not dispatched" "$WHEN" "a lens with no routed question is not dispatched"
assert_match "an excluded only lens leaves the caller to research narrowly" "$WHEN" "excludes the only relevant lens"
assert_match "the excluded-lens question is researched per §6" "$WHEN" "research the question narrowly yourself, per §6"
assert_match "the excluded-lens question is carried forward" "$WHEN" "carry it forward with its remaining uncertainty"
assert_match "depth is a ceiling" "$WHEN" "Depth is a ceiling"
assert_match "gating and routing only lower the ceiling" "$WHEN" "only remove lenses or questions"
assert_match "dispatch sends only the routed lenses" "$DISPATCH" "Dispatch the routed lenses"
assert_match "the topology still names When to run as the only lens map" "$LT" "only \`## When to run\` maps"
DIGEST=$(between '^## 5[.] Decided without asking' "$LENSES" '^## ')
assert_match "the digest accepts via orientation" "$DIGEST" "\`via orientation\`"
SETTLE='analog that would settle it, as `path:line`'
assert_match "plan's Explore brief asks for settling evidence" "$(between '^### Orientation$' "$PLAN" '^### ')" "$SETTLE"
assert_match "prd's Explore brief asks for settling evidence" "$(between '^2[.] Explore the repo' "$PRD" '^2a[.] ')" "$SETTLE"
# Each pinned rule must occur in decision-escalation, or the pin can never fail.
for rule in "**Reversible** —" "A tiebreaker exists" "**Irreversible** —" "**No tiebreaker** —" \
  "Default to heavy on any uncertainty"; do
  assert_match "decision-escalation still holds the rule: $rule" "$ET" "$rule"
  assert_nomatch "the lens contract restates no classifier rule: $rule" "$LT" "$rule"
done

# --- 12. Lens prompts are assembled, verdicts survive a checkpoint (#86 K64) --
LP="$ROOT/scripts/lens-prompt.sh"
LW=$(mktemp -d)
printf 'orientation line\n' > "$LW/o"; printf 'Q1 [business] a & b?\n' > "$LW/q"; printf 'none\n' > "$LW/p"
MSG=$(bash "$LP" precedent '#7' "$LW/o" "$LW/q" "$LW/p" 2>&1)
assert_eq "lens-prompt starts with the lens block" "$(head -1 <<<"$MSG")" "SKILLS TO LOAD: brevity"
assert_match "lens-prompt fills the subject" "$MSG" "Read-only Precedent lens for #7."
assert_match "lens-prompt pastes the orientation" "$MSG" $'ORIENTATION (from the caller\'s Explore pass):\norientation line'
assert_match "lens-prompt pastes the questions verbatim" "$MSG" "Q1 [business] a & b?"
assert_match "lens-prompt ends with the return format" "$(tail -1 <<<"$MSG")" "LENS_SUMMARY: <lens> answered=<n>"
for slot in "<SUBJECT>" "<ORIENTATION>" "<QUESTIONS>" "<PINNED>"; do
  assert_nomatch "lens-prompt leaves no $slot slot" "$MSG" "$slot"
done
assert_match "lens-prompt takes the Design block for design" \
  "$(bash "$LP" design s "$LW/o" "$LW/q" "$LW/p" | head -1)" "SKILLS TO LOAD: codebase-design"
bash "$LP" nosuch s "$LW/o" "$LW/q" "$LW/p" >/dev/null 2>&1; assert_eq "lens-prompt refuses an unknown lens" "$?" "2"
bash "$LP" design s "$LW/missing" "$LW/q" "$LW/p" >/dev/null 2>&1; assert_eq "lens-prompt refuses a missing input file" "$?" "2"
rm -rf "$LW"
assert_match "the dispatch section names the helper" "$DISPATCH" "bash ../../scripts/lens-prompt.sh"
assert_nomatch "verdicts are no longer said never to persist" "$WHEN" "never persisted"
assert_match "a coordinated run keeps the lens directory until the approval is answered" \
  "$(tr '\n' ' ' <<<"$DISPATCH" | tr -s ' ')" "until the caller's approval is answered"

# --- 14. Business intent (#122) ---------------------------------------------
# An owner-facing default or kept automatic behaviour is business intent: no
# precedent settles it. One definition in decision-escalation; the rest link.
BI="(decision-escalation.md#business-intent)"
assert_eq "decision-escalation has one Business intent subsection" \
  "$(grep -cx '### Business intent' "$ESC" 2>/dev/null)" "1"
BIDEF=$(between '^### Business intent$' "$ESC" '^---')
for phrase in "without options" "what it only shows versus what it changes" \
  "the request names or the change rewires" "Keeping it is a choice too" "no tiebreaker for it"; do
  assert_match "the business-intent definition holds: $phrase" "$BIDEF" "$phrase"
done
# Checking a design: the reader names a source for each default and caller; a
# logged decision is no source for itself; unresolved ones go up together.
for phrase in "against the original request" "automatic callers" "cannot authorize itself" \
  "all of them together"; do
  assert_match "the business-intent check holds: $phrase" "$(tr -s '[:space:]' ' ' <<<"$BIDEF")" "$phrase"
done
assert_match "a Heavy trigger is unsettled business intent" \
  "$(between '^[*][*]Heavy[*][*]' "$ESC" '^[*][*]Default to heavy')" "](#business-intent)"
assert_match "the tier table's business row links the definition" \
  "$(grep '^| Business intent' "$ESC" 2>/dev/null)" "(#business-intent)"
assert_match "PRD stage keeps unsettled business intent heavy" \
  "$(between '^### At PRD stage$' "$ESC" '^### ')" "(#business-intent)"
assert_match "drafting tags business intent [business]" "$DRAFT" "$BI"
assert_nomatch "drafting no longer restates the precedent rule" "$DRAFT" "Existing behavior is evidence"
assert_match "verification links business intent" "$VERIFY" "$BI"
assert_match "plan-light rule 2 says an analog never settles business intent" \
  "$(grep '^2[.] Codebase analog exists' -A6 "$SKILLS/plan-light/SKILL.md" 2>/dev/null)" \
  "(../../references/decision-escalation.md#business-intent)"
assert_eq "the business-intent rule has one copy" \
  "$(grep -rl "Keeping it is a choice too" "$REFS" "$SKILLS" 2>/dev/null | sed "s|^$ROOT/||")" \
  "references/decision-escalation.md"
ADR122T=$(read_file "$REPO/docs/stenswf/decisions/2026-12-17-business-intent.md")
for h in "## Decision" "## Consequences" "## Rejected alternatives" "## Carved invariants"; do
  assert_match "the business-intent record has $h" "$ADR122T" "$h"
done

# --- footer (append new sections above this line) --------------------------
printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
