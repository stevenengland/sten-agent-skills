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
# Since #86 it runs the prompt builder (scripts/subagent-prompt.sh since
# #127), which assembles a lens prompt into a file.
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
DISPATCH=$(between '^## 3[.] Dispatch the lenses' "$LENSES" '^## ')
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
for src in "git log" 'scripts/forge.sh" issue_search' "decisions.md" "docs/"; do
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
VERIFY=$(between '^## 4[.] Verify the verdicts' "$LENSES" '^## ')
for outcome in confirmed rejected inconclusive; do
  assert_match "verification can mark a verdict $outcome" "$VERIFY" "\`$outcome\`"
done
assert_match "verification follows review-finding validation" "$VERIFY" "(review-finding-validation.md)"
assert_match "verification checks against requirements, not only citations" "$VERIFY" "requirements"
assert_match "verification looks for counterevidence" "$VERIFY" "counterevidence"
assert_nomatch "verification is not limited to the cited evidence" "$VERIFY" "only the cited"
assert_match "existing behavior never settles a business question" "$VERIFY" "[business]"
assert_match "a question with no surviving verdict is researched narrowly, not dropped" "$VERIFY" "§7"
assert_match "surviving recommendations get a pre-mortem" "$VERIFY" "pre-mortem"
assert_match "a replaced recommendation is re-verified" "$VERIFY" "re-verify"
assert_match "the pre-mortem applies decision-weighting's business-logic question" "$VERIFY" "(decision-weighting.md)"

# --- 5. Classification, asks and the digest (AC5) ----------------------------
CLASSIFY=$(between '^## 5[.] Classify and ask' "$LENSES" '^## ')
assert_match "classification is handed to decision-escalation" "$CLASSIFY" "(decision-escalation.md)"
assert_match "lens consensus is never a tiebreaker" "$CLASSIFY" "never a tiebreaker"
assert_match "heavy questions go through AskUserQuestion" "$CLASSIFY" "AskUserQuestion"
for opt in Keep "Exempt this work" Supersede; do
  assert_match "a needed exception offers $opt" "$CLASSIFY" "\`$opt\`"
done
assert_match "Supersede uses the existing anchor field" "$CLASSIFY" "\`Supersedes:\`"
assert_match "an unchosen conflicting alternative is rejected without asking" "$CLASSIFY" "rejected without asking"
DIGEST=$(between '^## 6[.] Decided without asking' "$LENSES" '^## ')
assert_match "the digest is headed Decided without asking" "$DIGEST" "\`Decided without asking\`"
assert_match "a vetoed digest line becomes an ask" "$DIGEST" "vetoed"
CHANGED=$(between '^## 7[.] Changed premises' "$LENSES" '^## ')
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
assert_nomatch "prd-from-grill-me passes no lens depth" "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "depth"
assert_match "prd-from-grill-me leaves the lens choice to the gate" "$(between '^2a[.] ' "$PRD" '^3[.] Interview')" "its gate decides which lenses run"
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

# --- 8. No lens depth, and resume (AC6, #128) -------------------------------
WHEN=$(between '^## When to run' "$LENSES" '^## ')
assert_match "no routed question means no dispatch" "$WHEN" "dispatch nothing and still show the"
assert_match "the lens pass says what most runs dispatch" "$WHEN" "most runs dispatch zero to two lenses"
for gone in "Depth is a ceiling" "| \`abbreviated\` |" "| \`full\` |" "Lenses allowed" "every lens the depth allows" \
            "excludes the only relevant lens"; do
  assert_nomatch "the lens contract has no lens depth: $gone" "$LT" "$gone"
done
assert_match "plan --resume is covered" "$WHEN" "plan --resume"
assert_match "parked anchors are not pinned" "$WHEN" "Status: parked"
DEPTH=$(between '^- [[] []] [*][*]Interview depth' "$PLAN" '^---$')
assert_nomatch "plan's depth list passes no lens depth" "$DEPTH" "lens depth"
assert_nomatch "plan's depth list leaves lens names to the reference" "$DEPTH" "Precedent"
assert_match "plan's lens pass leaves the lens choice to the gate" \
  "$(between '^### Lens pass$' "$PLAN" '^### ')" "gate decides"
assert_nomatch "plan's lens pass passes no lens depth" "$(between '^### Lens pass$' "$PLAN" '^### ')" "lens depth"
LPASS=$(between '^### Lens pass$' "$PLAN" '^### ' | tr '\n' ' ' | tr -s ' ')
for phrase in "draft every substantive open decision as a question" "write and check the gate" \
  "show its \`Gate:\` line" "dispatch only the lenses that line lists"; do
  assert_match "plan's lens pass names the run order: $phrase" "$LPASS" "$phrase"
done
assert_eq "plan's lens pass puts the gate before dispatch" \
  "$(in_order "$PLAN" '^### Lens pass$' 'write and check the gate' 'dispatch only the lenses')" "in order"
WHEN1=$(tr '\n' ' ' <<<"$WHEN" | tr -s ' ')
assert_match "the dispatch count reads as one plain sentence" "$WHEN1" \
  "After the gate, most runs dispatch zero to two lenses."
for gone in "not a measured fact" "a sign to recheck it" "validation cannot catch" "Lens verdicts never land"; do
  assert_nomatch "When to run leaves to the record or to §2: $gone" "$WHEN1" "$gone"
done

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

# --- 14. Gate and routing (#76, #128) ---------------------------------------
GATE=$(between '^## 2[.] Gate$' "$LENSES" '^## ')
assert_eq "the gate is step 2, between drafting and dispatch, in run order" \
  "$(in_order "$LENSES" '^## When to run$' '^## 1[.] Draft the questions$' '^## 2[.] Gate$' \
     '^## 3[.] Dispatch the lenses$' '^## 4[.] Verify the verdicts$' '^## 5[.] Classify and ask$' \
     '^## 6[.] Decided without asking$' '^## 7[.] Changed premises$')" "in order"
assert_match "the gate runs between drafting and dispatch" "$GATE" "after drafting (§1) and before"
assert_match "the gate checks the cited source exists" "$GATE" "the cited source exists"
assert_match "the gate checks the source governs this decision" "$GATE" "it governs this"
assert_match "the gate looks for counterevidence" "$GATE" "counterevidence defeats it"
assert_match "the gate classifies via decision-escalation" "$GATE" "[decision-escalation.md](decision-escalation.md)'s classifier"
assert_match "an easy gate question is listed via orientation" "$GATE" "\`via orientation\`"
assert_match "a heavy gate question is routed" "$GATE" "**Heavy** → route it"
assert_match "an easy gate decision gets the §4 pre-mortem before it is logged" "$GATE" \
  "run the §4 pre-mortem on it"
assert_nomatch "the gate names no third, uncertain outcome" "$GATE" "Heavy or uncertain"
assert_match "gate decisions keep the veto and changed-premise paths" "$GATE" "The veto, changed premises (§7)"
assert_match "gate decisions keep the approval and ASK/PARK paths" "$(tr '\n' ' ' <<<"$GATE" | tr -s ' ')" \
  "approval and ASK/PARK apply to gate decisions"
assert_match "the gate never decides a business question" "$GATE" "never decides a \`[business]\` question"
assert_match "a business question passes the gate as heavy" "$GATE" "passes as heavy"
assert_match "a business question is settled per §4-§5" "$GATE" "§4–§5 settle it"
assert_nomatch "the gate offers no partial technical settlement" "$GATE" "settle technical"
# The gate leaves an artifact dispatch needs, and a visible line.
assert_match "the gate writes gate.md" "$GATE" "gate.md"
assert_match "dispatch builds no prompt without the gate" "$GATE" "builds no lens prompt without a valid gate line"
assert_match "the gate is checked by the script" "$GATE" 'bash "{plugin}/scripts/subagent-prompt.sh" gate "<dir>"'
assert_match "the gate line is shown before the first dispatch" "$GATE" "verbatim before the first dispatch"
assert_match "the gate shows its summary format" "$GATE" "Gate: 14 drafted, 6 settled via orientation, 8 routed"
assert_match "an uncoordinated lens directory lives under .stenswf" "$GATE" "/lens.XXXXXX"
assert_match "a coordinated gate uses the site's dispatch directory" "$GATE" "(coordination-dispatch.md) step 1"
assert_match "lens verdicts still never land under .stenswf" "$GATE" "lens verdicts never do"
for line in "Q1 settled — convention (README.md:40)" "Q3 heavy (no-tiebreaker) → seam" \
            "Q4 heavy (business-intent) → ownership, prior-art" \
            "Q5 heavy (cross-module, uncertain: who owns retries) → boundary, module"; do
  assert_match "the gate shows the line: $line" "$GATE" "$line"
done
assert_nomatch "the gate shows no line in the old lens format" "$GATE" "heavy → "
assert_nomatch "gate lines carry no [business] tag" "$GATE" "Q4 [business] heavy"
GATE1=$(tr '\n' ' ' <<<"$GATE" | tr -s ' ')
assert_match "a heavy line names its trigger and angles" "$GATE1" "a heavy line names its trigger and angles"
# The trigger table names decision-escalation's heavy triggers and links them.
assert_match "the gate has a trigger table" "$GATE" "| Trigger | decision-escalation heavy trigger |"
for row in "| \`irreversible\` | Irreversible |" "| \`no-tiebreaker\` | No tiebreaker |" \
           "| \`contract\` | Changes a public contract or observable behavior |" \
           "| \`cross-module\` | Architectural / cross-module |" \
           "| \`business-intent\` | Unsettled business intent |"; do
  assert_match "the trigger table has row: $row" "$GATE" "$row"
done
assert_match "the trigger table links decision-escalation's Heavy list" "$GATE" "(decision-escalation.md#severity--the-one-way--two-way-door-classifier)"
assert_match "the gate names the uncertainty trigger" "$GATE" "\`uncertain: <what>\`"
assert_match "the gate says the business tag lives in questions.md" "$GATE1" "the \`[business]\` tag lives in \`questions.md\`"
assert_match "lens mode prints the Gate line too" "$GATE1" "each lens mode prints the same line"
assert_nomatch "the gate leaves the refusal list to the script" "$GATE1" "It refuses a gate where"
assert_nomatch "the gate says dispatch nothing only once, in When to run" "$GATE" "dispatch nothing"
for row in "| \`naming\`, \`convention\`, \`prior-art\` | Precedent |" \
           "| \`module\`, \`interface\`, \`seam\`, \`test-surface\` | Design |" \
           "| \`one-way-door\`, \`ownership\`, \`boundary\` | Strategy |"; do
  assert_match "the routing table has row: $row" "$WHEN" "$row"
done
WHENF=$(tr '\n' ' ' <<<"$WHEN" | tr -s ' ')
assert_match "each routed lens needs its own angle" "$WHENF" "each through its own angle"
assert_nomatch "a question with no angle is no longer redrafted" "$WHENF" "redraft it"
assert_match "an owner-only question falls back to prior-art" "$WHENF" \
  "When no other angle fits — typically a \`[business]\` question only the owner can answer — route it to \`prior-art\`"
assert_match "the prior-art fallback looks for an applicable recorded decision" "$WHENF" \
  "the Precedent lens checks for an applicable recorded decision"
assert_match "the prior-art fallback verifies and classifies it" "$WHENF" "verify it under §4 and classify it under §5"
assert_match "the prior-art fallback asks or parks only unresolved intent" "$WHENF" \
  "if the intent stays unresolved, ask the owner or park the question"
assert_nomatch "the prior-art fallback does not always ask the owner" "$WHENF" "still asks the owner"
assert_match "dispatch sends only the routed lenses" "$DISPATCH" "Dispatch the routed lenses"
assert_match "dispatch sends exactly the lenses the Gate line lists" "$DISPATCH" "exactly those the \`Gate:\` line"
assert_match "dispatch skips a lens the script exits 3 for" "$DISPATCH" "exits 3"
assert_match "the topology still names When to run as the only lens map" "$LT" "only \`## When to run\` maps"
ADR128="$REPO/docs/stenswf/decisions/2026-12-19-lens-gate-artifact.md"
assert_file "the gate decision record exists" "$ADR128"
ADR128T=$(read_file "$ADR128")
for h in "## Decision" "## Consequences" "## Rejected alternatives" "## Carved invariants"; do
  assert_match "the gate record has $h" "$ADR128T" "$h"
done
assert_match "the gate record supersedes the depth ceiling" "$ADR128T" "Supersedes:"
ADR128F=$(tr '\n' ' ' <<<"$ADR128T" | tr -s ' ')
for phrase in "relevance over a fixed budget" "budgeted one dispatch" "up to three" \
  "include AFK and spike runs" "an expectation to check on real runs, not a measured fact"; do
  assert_match "the gate record states the ceiling trade: $phrase" "$ADR128F" "$phrase"
done
assert_nomatch "the gate record no longer calls the cap redundant" "$ADR128F" "redundant once routing is checked"
for phrase in "Q<n> heavy (<trigger>[, …]) → <angle>[, …]" "a false reason" "cannot prove good judgement" \
  "route it to \`prior-art\`" "verify it under §4 and classify it under §5" \
  "if the intent stays unresolved, ask the owner or park the question" "Lens mode also prints the \`Gate:\` line" \
  "**Lens names in heavy lines.**" "**Free-text trigger.**" "**One command that writes prompt files.**" \
  "**An explicit owner/unresolved gate outcome.**" "at most one Precedent dispatch"; do
  assert_match "the gate record states: $phrase" "$ADR128F" "$phrase"
done
assert_nomatch "the gate record drops the old heavy format" "$ADR128F" "heavy → <lens>"
assert_nomatch "the gate record no longer redrafts an unroutable question" "$ADR128F" "is redrafted"
assert_match "README links the gate record" "$RDT" "(../../docs/stenswf/decisions/2026-12-19-lens-gate-artifact.md)"
assert_match "README says a heavy gate line names its trigger and angles" "$(tr '\n' ' ' <<<"$RDT" | tr -s ' ')" \
  "heavy, naming its trigger and the angles that route it"
DIGEST=$(between '^## 6[.] Decided without asking' "$LENSES" '^## ')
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

# --- 12. Lens prompts are assembled from a checked gate (#86 K64, #128) ----
# subagent-prompt.sh reads one lens directory: questions.md from drafting,
# gate.md from the gate, plus orientation.md and pinned.md, and writes the
# lens's prompt to <name>.prompt.md there (#127). No prompt exists unless every
# drafted question has exactly one valid gate line.
LP="$ROOT/scripts/subagent-prompt.sh"
LW=$(mktemp -d)
printf 'orientation line\n' > "$LW/orientation.md"; printf 'none\n' > "$LW/pinned.md"
cat > "$LW/questions.md" <<'Q'
Q1 Name the option --dry-run or --preview?
Q2 Where does the helper live?
Q3 Should the parser be a separate module?
   It would own the grammar.
Q4 [business] a & b by default?
   Keep the literal <SUBJECT> and <PINNED> in this question.
Q
cat > "$LW/gate.md" <<'G'
Q1 settled — convention (README.md:40)
Q2 settled — analog (scripts/base-ref.sh:80)
Q3 heavy (no-tiebreaker) → seam
Q4 heavy (business-intent) → ownership, prior-art
G
LERR=$(mktemp)
GATE_OUT=$(bash "$LP" gate "$LW" 2>"$LERR"); GATE_RC=$?
assert_eq "the builder gate accepts a complete gate" "$GATE_RC" "0"
GATE_LINE="Gate: 4 drafted, 2 settled via orientation, 2 routed (design 1, strategy 1, precedent 1)"
assert_eq "the builder gate prints the summary line on stdout" "$GATE_OUT" "$GATE_LINE"
assert_eq "the builder gate prints nothing on stderr" "$(cat "$LERR")" ""
MSG_PATH=$(bash "$LP" precedent '#7' "$LW" 2>"$LERR"); MSG_RC=$?
assert_eq "the builder builds a prompt for a routed lens" "$MSG_RC" "0"
assert_eq "the builder prints the prompt file's path" "$MSG_PATH" "$LW/precedent.prompt.md"
MSG=$(cat "$LW/precedent.prompt.md" 2>/dev/null)
assert_eq "lens mode prints the Gate line on stderr" "$(cat "$LERR")" "$GATE_LINE"
PROOT=$(CDPATH= cd -P -- "$ROOT" && pwd -P)
assert_eq "the builder starts with the lens block, each skill by its absolute SKILL.md path" \
  "$(head -1 <<<"$MSG")" "SKILLS TO LOAD: $PROOT/skills/brevity/SKILL.md"
assert_nomatch "lens mode keeps the Gate line off the prompt" "$MSG" "Gate: "
assert_match "the builder fills the subject" "$MSG" "Read-only Precedent lens for #7."
assert_match "the builder pastes the orientation" "$MSG" $'ORIENTATION (from the caller\'s Explore pass):\norientation line'
assert_match "the builder pastes a routed question verbatim" "$MSG" "Q4 [business] a & b by default?"
assert_match "the builder fills no slot inside a pasted question" "$MSG" \
  "   Keep the literal <SUBJECT> and <PINNED> in this question."
assert_nomatch "the builder leaves out a settled question" "$MSG" "Q1 Name the option"
assert_nomatch "the builder leaves out another lens's question" "$MSG" "Q3 Should the parser"
assert_match "the builder ends with the return format" "$(tail -1 <<<"$MSG")" "LENS_SUMMARY: <lens> answered=<n>"
for slot in "<SUBJECT>" "<ORIENTATION>" "<QUESTIONS>" "<PINNED>"; do
  assert_nomatch "the builder leaves no $slot slot" "$(grep -v 'Keep the literal' <<<"$MSG")" "$slot"
done
DMSG=$(bash "$LP" design s "$LW" >/dev/null 2>&1; cat "$LW/design.prompt.md" 2>/dev/null)
assert_match "the builder takes the Design block for design" "$(head -1 <<<"$DMSG")" \
  "SKILLS TO LOAD: $PROOT/skills/codebase-design/SKILL.md, $PROOT/skills/clean-code/SKILL.md, $PROOT/skills/brevity/SKILL.md"
assert_match "the builder keeps a routed question's continuation lines" "$DMSG" \
  $'Q3 Should the parser be a separate module?\n   It would own the grammar.'
assert_nomatch "the design prompt holds only its routed question" "$DMSG" "Q4 [business]"
printf 'Q1 settled — convention (README.md:40)\nQ2 settled — analog (scripts/base-ref.sh:80)\nQ3 heavy (no-tiebreaker) → seam\nQ4 heavy (business-intent) → ownership\n' > "$LW/gate.md"
rm -f "$LW"/*.prompt.md
out=$(bash "$LP" precedent s "$LW" 2>"$LERR"); rc=$?
assert_eq "the builder exits 3 for a lens with no routed question" "$rc" "3"
assert_eq "an exit-3 lens prints no prompt" "$out" ""
assert_eq "an exit-3 lens writes no prompt file" "$(ls "$LW" | grep -c prompt)" "0"
assert_eq "an exit-3 lens still prints the Gate line first on stderr" "$(head -1 "$LERR")" \
  "Gate: 4 drafted, 2 settled via orientation, 2 routed (design 1, strategy 1)"
bash "$LP" nosuch s "$LW" >/dev/null 2>&1; assert_eq "the builder refuses an unknown lens" "$?" "2"
bash "$LP" gate >/dev/null 2>&1; assert_eq "the builder gate needs a directory" "$?" "2"
mv "$LW/pinned.md" "$LW/pinned.bak"
bash "$LP" design s "$LW" >/dev/null 2>&1; assert_eq "the builder refuses a missing input file" "$?" "2"
mv "$LW/pinned.bak" "$LW/pinned.md"
# A gate that fails the check builds no prompt and prints no Gate line, in
# either mode: each case replaces gate.md. An optional third argument must
# appear in the refusal.
bad_gate() { # <name> <gate.md content> [<stderr text>]
  printf '%s\n' "$2" > "$LW/gate.md"; rm -f "$LW"/*.prompt.md
  local mode out rc
  for mode in gate design; do
    if [ "$mode" = gate ]; then out=$(bash "$LP" gate "$LW" 2>"$LERR"); rc=$?
    else out=$(bash "$LP" design s "$LW" 2>"$LERR"); rc=$?; fi
    assert_eq "a gate is refused in $mode mode: $1" "$rc" "2"
    assert_eq "a refused gate prints nothing on stdout in $mode mode: $1" "$out" ""
    assert_nomatch "a refused gate prints no Gate line in $mode mode: $1" "$(cat "$LERR")" "Gate: "
    [ -z "${3:-}" ] || assert_match "the refusal names it in $mode mode: $1" "$(cat "$LERR")" "$3"
  done
  assert_eq "a refused gate writes no prompt file: $1" "$(ls "$LW" | grep -c prompt)" "0"
}
OK12=$'Q1 settled — convention (a:1)\nQ2 settled — analog (a:1)'
OK3='Q3 heavy (no-tiebreaker) → seam'
OK4='Q4 heavy (business-intent) → ownership'
bad_gate "a drafted question has no line" "$OK12"$'\n'"$OK3"
bad_gate "a question has two lines" "$OK12"$'\nQ1 heavy (no-tiebreaker) → naming\n'"$OK3"$'\n'"$OK4" "more than one line"
bad_gate "a line names an undrafted question" "$OK12"$'\n'"$OK3"$'\n'"$OK4"$'\nQ9 heavy (no-tiebreaker) → seam' "Q9 was not drafted"
bad_gate "a business question is settled" "$OK12"$'\n'"$OK3"$'\nQ4 settled — analog (a:1)'
bad_gate "a business question's heavy line lacks business-intent" "$OK12"$'\n'"$OK3"$'\nQ4 heavy (no-tiebreaker) → ownership' "business-intent"
bad_gate "business-intent on an untagged question" "$OK12"$'\nQ3 heavy (business-intent) → seam\n'"$OK4" "business-intent"
bad_gate "an unknown trigger" "$OK12"$'\nQ3 heavy (gut-feeling) → seam\n'"$OK4" "'gut-feeling'"
bad_gate "an empty uncertain:" "$OK12"$'\nQ3 heavy (no-tiebreaker, uncertain:  ) → seam\n'"$OK4" "uncertain:"
bad_gate "uncertain: is not last" "$OK12"$'\nQ3 heavy (uncertain: who owns it, no-tiebreaker) → seam\n'"$OK4" "last"
bad_gate "a heavy line names no trigger" "$OK12"$'\nQ3 heavy () → seam\n'"$OK4" "trigger"
bad_gate "a heavy line has an empty trigger" "$OK12"$'\nQ3 heavy (no-tiebreaker, ) → seam\n'"$OK4" "trigger"
bad_gate "a heavy line names no angle" "$OK12"$'\nQ3 heavy (no-tiebreaker) →\n'"$OK4" "angle"
bad_gate "a heavy line has no arrow" "$OK12"$'\nQ3 heavy (no-tiebreaker)\n'"$OK4"
bad_gate "an angle list ends in a comma" "$OK12"$'\nQ3 heavy (no-tiebreaker) → seam, \n'"$OK4" "angle"
bad_gate "an angle is not in the routing table" "$OK12"$'\nQ3 heavy (no-tiebreaker) → design\n'"$OK4" \
  "angle 'design', which is not in the routing table"
bad_gate "a gate line carries [business]" "$OK12"$'\n'"$OK3"$'\nQ4 [business] heavy (business-intent) → ownership' \
  "the [business] tag lives in questions.md"
bad_gate "a gate line carries [business] after a tab" "$OK12"$'\n'"$OK3"$'\nQ4\t[business] heavy (business-intent) → ownership' \
  "questions.md"
bad_gate "the old lens format" "$OK12"$'\nQ3 heavy → design (seam)\n'"$OK4"
bad_gate "a settled kind is not convention, anchor or analog" $'Q1 settled — consensus (a:1)\nQ2 settled — analog (a:1)\n'"$OK3"$'\n'"$OK4"
bad_gate "a settled line has tab-only evidence" $'Q1 settled — convention (\t)\nQ2 settled — analog (a:1)\n'"$OK3"$'\n'"$OK4"
bad_gate "uncertain: has tab-only text" "$OK12"$'\nQ3 heavy (no-tiebreaker, uncertain:\t) → seam\n'"$OK4" "uncertain:"
bad_gate "a settled line has no evidence" $'Q1 settled — convention ()\nQ2 settled — analog (a:1)\n'"$OK3"$'\n'"$OK4"
bad_gate "a line is neither settled nor heavy" $'Q1 settled — convention (a:1)\nQ2 maybe later\n'"$OK3"$'\n'"$OK4"
# Accepted forms: several triggers, uncertain: text with commas and its own
# parentheses, ASCII dashes and arrows, and two angles of one lens.
printf '%s\n' "Q1 settled -- convention (a:1)" "Q2 settled - analog (a:1)" \
  "Q3 heavy (cross-module, uncertain: who owns retries, and when (if ever)) -> boundary, module" \
  "Q4 heavy (business-intent, irreversible) → ownership" > "$LW/gate.md"
assert_eq "a gate with several triggers and uncertain: text is accepted" "$(bash "$LP" gate "$LW" 2>&1)" \
  "Gate: 4 drafted, 2 settled via orientation, 2 routed (design 1, strategy 2)"
printf '%s\n' "Q1 settled — convention (a:1)" "Q2 settled — analog (a:1)" \
  "Q3 heavy (contract) → seam, module, test-surface" "Q4 heavy (business-intent) → ownership" > "$LW/gate.md"
assert_eq "two Design angles count Design once" "$(bash "$LP" gate "$LW" 2>&1)" \
  "Gate: 4 drafted, 2 settled via orientation, 2 routed (design 1, strategy 1)"
assert_eq "two Design angles send the question once" \
  "$(bash "$LP" design s "$LW" >/dev/null 2>&1; grep -c '^Q3 Should the parser' "$LW/design.prompt.md")" "1"
printf 'Q1 settled — convention (a:1)\nQ2 settled — analog (a:1)\nQ3 settled — anchor (#40/D7)\nQ4 heavy (business-intent) → prior-art\n' > "$LW/gate.md"
assert_eq "a gate with one routed question names only that lens" "$(bash "$LP" gate "$LW" 2>&1)" \
  "Gate: 4 drafted, 3 settled via orientation, 1 routed (precedent 1)"
printf 'Q1 settled — convention (a:1)\nQ2 settled — analog (a:1)\nQ3 settled — anchor (#40/D7)\n' > "$LW/gate.md"
printf 'Q1 a?\nQ2 b?\nQ3 c?\n' > "$LW/questions.md"
assert_eq "a fully settled gate routes nothing" "$(bash "$LP" gate "$LW" 2>&1)" \
  "Gate: 3 drafted, 3 settled via orientation, 0 routed"
out=$(bash "$LP" design s "$LW" 2>"$LERR"); rc=$?
assert_eq "a fully settled gate exits 3 in lens mode" "$rc" "3"
assert_eq "a fully settled gate still prints its Gate line in lens mode" "$(head -1 "$LERR")" \
  "Gate: 3 drafted, 3 settled via orientation, 0 routed"
printf 'Q1 a?\nQ1 again?\n' > "$LW/questions.md"
bash "$LP" gate "$LW" >/dev/null 2>&1; assert_eq "a question drafted twice is refused" "$?" "2"
# Spaces or a tab between Q<n> and [business] in questions.md still tag it.
for sep in '  ' $'\t'; do
  name=$([ "$sep" = '  ' ] && echo "two spaces" || echo "a tab")
  printf 'Q1%s[business] x?\nQ2 y?\n' "$sep" > "$LW/questions.md"
  printf 'Q1 settled — analog (a:1)\nQ2 heavy (no-tiebreaker) → seam\n' > "$LW/gate.md"
  bash "$LP" gate "$LW" >/dev/null 2>&1; rc=$?
  assert_eq "$name before [business] still tags it: a settled line is refused" "$rc" "2"
  printf 'Q1 heavy (no-tiebreaker) → ownership\nQ2 heavy (no-tiebreaker) → seam\n' > "$LW/gate.md"
  bash "$LP" gate "$LW" >/dev/null 2>&1; rc=$?
  assert_eq "$name before [business] still tags it: a line without business-intent is refused" "$rc" "2"
  printf 'Q1 heavy (business-intent) → ownership\nQ2 heavy (no-tiebreaker) → seam\n' > "$LW/gate.md"
  bash "$LP" gate "$LW" >/dev/null 2>&1; rc=$?
  assert_eq "$name before [business] still tags it: a business-intent line is accepted" "$rc" "0"
  assert_match "$name before [business]: the question reaches its lens verbatim" \
    "$(cat "$(bash "$LP" strategy s "$LW" 2>/dev/null)")" "Q1${sep}[business] x?"
done
rm -f "$LERR"
rm -rf "$LW"
assert_match "the dispatch section names the helper" "$DISPATCH" "bash \"{plugin}/scripts/subagent-prompt.sh\""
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
