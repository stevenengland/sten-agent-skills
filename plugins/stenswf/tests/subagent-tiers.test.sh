#!/usr/bin/env bash
# Structural smoke check for subagent tiers (PRD #71): the shared reference's
# rules, its vendor-free skill text, and the tier link at each dispatch point.
# It cannot show that callers pick sensible tiers or that quality holds at
# lower tiers; that needs a live run.
#
# Run: bash plugins/stenswf/tests/subagent-tiers.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
REFS="$ROOT/references"

source "$HERE/lib/assert.sh"
# Cell $2 (1-based, after the row label) of the table row on stdin whose
# label is the literal $1.
cell() { awk -F'|' -v label="$1" -v n="$2" '
  { l = $2; gsub(/^ +| +$/, "", l) }
  l == label { c = $(n + 2); gsub(/^ +| +$/, "", c); print c; exit }'; }

TIERS="$REFS/subagent-tiers.md"
flat_tiers() { tr -s '[:space:]' ' ' <<<"$1"; }
LENSES="$REFS/interview-lenses.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-11-subagent-tiers.md"
TT=$(read_file "$TIERS")
LT=$(read_file "$LENSES")
OV=$(between '^## Overrides' "$TIERS" '^## ')
OVF=$(flat_tiers "$OV")

# --- 1. Both axes (AC2) ------------------------------------------------------
assert_file "the tier reference exists" "$TIERS"
CLASS=$(between '^## Model class' "$TIERS" '^## ')
for c in fast standard strong; do
  assert_match "model class $c is defined" "$CLASS" "- \`$c\` —"
done
assert_match "class follows the severity of the decision the result feeds" "$CLASS" "heavy or uncertain decision per"
assert_match "severity is read from decision-escalation" "$CLASS" "[decision-escalation.md](decision-escalation.md)"
assert_match "class follows the cost of verifying the result" "$CLASS" "costly to verify"
assert_match "class follows whether the work takes diagnosis" "$CLASS" "diagnosis or design judgment"
assert_match "authority does not set the class" "$CLASS" "Authority does not set the class"
assert_match "cheap verification offsets the severity of the decision fed" "$CLASS" \
  "cheap verification offsets the severity of the decision it feeds"
assert_match "the offset names the lens contract's re-verification" "$CLASS" "(interview-lenses.md) §3"
assert_match "nothing offsets diagnosis or design judgment" "$CLASS" "Nothing offsets diagnosis or design judgment"
assert_match "a bounded reproduction is defined" "$CLASS" "A bounded reproduction follows a directly observable anchor"
assert_match "a tentative negative gets a strong check" "$CLASS" \
  "A tentative negative from a worker below \`strong\` gets a \`strong\` check"
EFFORT=$(between '^## Effort' "$TIERS" '^## ')
for e in low medium high; do
  assert_match "effort $e is defined" "$EFFORT" "- \`$e\` —"
done
assert_match "the axes are chosen independently" "$TT" "independently"

# --- 2. The matrix (AC2) -----------------------------------------------------
MATRIX=$(between '^## Matrix' "$TIERS" '^## ')
for c in fast standard strong; do
  for i in 1 2 3; do
    v=$(cell "\`$c\`" "$i" <<<"$MATRIX")
    [ -n "$v" ] && [ "$v" != "not allowed" ] && ok "matrix cell $c/$i has a worked example" \
      || fail "matrix cell $c/$i has a worked example"
  done
done
assert_nomatch "no tier is marked not allowed" "$TT" "not allowed"
assert_match "the matrix columns are the three efforts" "$MATRIX" "| | \`low\` | \`medium\` | \`high\` |"

# --- 3. Rails, the stop and the announce lines (AC3) -------------------------
RAILS=$(between '^## Rails' "$TIERS" '^## ')
assert_match "rail: never above the caller" "$RAILS" "Never above the caller's model or effort."
assert_nomatch "rail: no absolute strong/high ban" "$TT" "Never \`strong/high\`"
assert_nomatch "rail: no part-wise cap that bans standard/high" "$RAILS" "Never above \`strong/medium\`"
assert_nomatch "rail: no blanket inherit that breaks the caps" "$TT" \
  "Inherit the caller's settings when the harness cannot choose."
EFF=$(between '^## Effective tier' "$TIERS" '^## ')
assert_match "effective tier: resolve each axis on its own" "$EFF" "one axis at a time"
assert_match "effective tier: unset axes take the harness's defaults" "$EFF" \
  "the harness's own default or override"
assert_match "effective tier: the pair is checked before dispatch" "$EFF" \
  "meets the task minimum and stays within the rails"
assert_nomatch "effective tier: an unknown effort is not assumed medium" "$EFF" "take it as \`medium\`"
assert_match "effective tier: an unknown value stays unknown" "$EFF" "A value that stays unknown is never assumed."
assert_match "effective tier: an inherited unknown stays within the ceiling" "$EFF" \
  "stays within the ceiling even when unknown"
assert_match "effective tier: an inherited unknown meets a minimum only when known to" "$EFF" \
  "meets the task minimum only if the inherited value is known to"
assert_match "effective tier: axes follow the harness's precedence" "$EFF" "the harness's precedence"
assert_match "effective tier: no eligible pair goes over the rails" "$EFF" "no eligible pair"
OVER=$(between '^## Over the rails' "$TIERS" '^## ')
assert_match "over the rails: a judgment caller works in its own session" "$OVER" \
  "whose role includes judgment"
assert_match "over the rails: the in-session result is marked below its tier" "$OVER" "below its needed tier"
assert_match "over the rails: a caller not known to meet the minimum marks it" "$OVER" \
  "unless its own tier is known to meet the task minimum"
assert_match "over the rails: a caller at the minimum records normally" "$OVER" "records the result normally"
assert_match "over the rails: a below-tier lens answer is classified heavy" "$OVER" \
  "(interview-lenses.md) §4 classifies it heavy"
assert_match "over the rails: a caller with no judgment role stops" "$OVER" "no judgment role"
assert_nomatch "over the rails: no undefined role test" "$OVER" "when its role permits"
assert_match "over the rails: the work may be split" "$OVER" "split"
assert_match "over the rails: the exact BLOCKED outcome" "$OVER" \
  "BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>"
assert_match "over the rails: never dispatch below the need" "$OVER" "Never dispatch below the need."
ANNOUNCE=$(between '^## Announce' "$TIERS" '^## ')
assert_match "the requested announce line names role and source" "$ANNOUNCE" \
  "Tier: <class>/<effort> — <role>, <source> — <one-clause reason>"
assert_match "the fallback announce line" "$ANNOUNCE" \
  "Tier: <requested> → <effective> (harness fallback) — <reason>"

# --- 4. Per-role starting points (AC3) ---------------------------------------
# POSIX word edges: \b is a GNU extension.
B='(^|[^[:alnum:]_])' E='([^[:alnum:]_]|$)'
VENDOR="${B}(haiku|sonnet|opus)${E}"
START=$(between '^## Starting points' "$TIERS" '^## ')
while IFS='=' read -r id role tier; do
  assert_match "starting point: $id ($role) at $tier" "$START" "| \`$id\` | $role | \`$tier\` |"
done <<'ROWS'
explore=Retrieval Explore (orientation, paths, conventions, targeted follow-ups)=fast/medium
explore-lookup=Retrieval Explore, single lookup=fast/low
triage-repro=Triage reproduction, every Phase 2 attempt (unbounded and the `strong` recheck start at `strong/medium`)=standard/medium
triage-root-cause=Triage root cause (Phase 3 only)=strong/medium
friction-scan=Architecture friction scan=strong/medium
precedent-lens=Precedent lens=standard/medium
design-lens=Design lens=strong/medium
strategy-lens=Strategy lens=strong/medium
thermo-reviewer=Thermo reviewer=strong/medium
deepening-reviewer=Deepening reviewer=strong/medium
design-it-twice=Design-it-twice sub-agents=strong/medium
task-implementer=Ship per-task implementers=standard/medium
slice-e2e-worker=`slice-e2e` workers (`plan-light`, `ship-light`)=standard/medium
ROWS
# Triage role routing (#52): every Phase 2 attempt is triage-repro, so an
# override of that role decides whether the strong recheck may run.
TRIAGE_SKILL=$(cat "$ROOT/skills/triage-issue/SKILL.md")
assert_match "triage Phase 2 attempts all use triage-repro" "$TRIAGE_SKILL" \
  "Every Phase 2 attempt — bounded, unbounded and the \`strong\` recheck — is role"
assert_match "triage-root-cause is Phase 3 only" "$TRIAGE_SKILL" \
  "\`triage-repro\`, each at its own starting tier; \`triage-root-cause\` is Phase 3"
assert_match "triage Phase 3 dispatch names triage-root-cause" "$TRIAGE_SKILL" \
  "Dispatch ONE \`Explore\` subagent (thoroughness: thorough, ≤500 words) as role"
# Role ids (#52): the first cell of every row of the Starting points tables.
IDS=$(grep -oE '^[|] `[^`]+` [|]' <<<"$START" | sed 's/^| `//; s/` |$//')
assert_eq "role ids are unique" "$(sort <<<"$IDS" | uniq -d)" ""
assert_eq "role ids are kebab-case" "$(grep -vE '^[a-z][a-z0-9]*(-[a-z0-9]+)*$' <<<"$IDS")" ""
assert_nomatch "no role row names two roles" "$START" "| Design and Strategy lenses |"
assert_nomatch "no role row names two reviewers" "$START" "| Thermo and deepening reviewers |"
assert_nomatch "no role row names implementers and slice-e2e workers" "$START" \
  "| Ship per-task implementers and \`slice-e2e\` workers |"
# Worker roles: one per skill in the README routing table, at its tier there.
ROUTING=$(between '^### Recommended tier routing' "$ROOT/README.md" '^### ')
SKILLS=$(grep -oE '^[|] `/stenswf:[a-z0-9-]+`' <<<"$ROUTING" | sed 's/^| `\/stenswf://; s/`$//')
[ -n "$SKILLS" ] && ok "the README routing table lists skills" || fail "the README routing table lists skills"
for sk in review-loop apply-loop; do
  assert_eq "the coordinator-dispatched $sk has a routing row" "$(grep -cxF "$sk" <<<"$SKILLS")" "1"
done
# The README is the only worker table; each row's tier is a valid tier, or
# slice-e2e's at-or-above rule.
for sk in $SKILLS; do
  rt=$(cell "\`/stenswf:$sk\`" 1 <<<"$ROUTING")
  [[ "$rt" =~ ^\`(fast|standard|strong)/(low|medium|high)\`$ ]] \
    || { [ "$sk" = slice-e2e ] && [ "$rt" = "Cheapest at or above its workers' tier" ]; } \
    && ok "routing row $sk has a valid tier" || fail "routing row $sk has a valid tier: $rt"
done
assert_nomatch "the reference keeps no second worker table" "$START" "| \`plan\` |"
assert_match "the reference points worker roles at the README row" "$START" \
  "its tier is the skill's row in the"
for id in $IDS; do
  [ -d "$ROOT/skills/$id" ] && fail "inner role id $id is not a skill name" || ok "inner role id $id is not a skill name"
done
assert_match "the README routing table shows tiers" "$ROUTING" "| Skill | Tier | Rationale |"
assert_eq "the README routing section names no vendor model" "$(grep -ciE "$VENDOR" <<<"$ROUTING")" "0"
assert_nomatch "no single hardest-question rule for a lens" "$START" "hardest question routed to it"
assert_match "a batch takes class and effort per question" "$START" \
  "minimum class and minimum effort separately"
assert_match "a batch runs at the max of each axis" "$START" "the highest of each"
assert_match "an unpermitted batch pair routes the outlier elsewhere" "$START" "route the outlying"
assert_match "a moved starting point states why" "$START" "stated reason"
assert_nomatch "no starting point uses high effort" "$START" "/high\` |"
assert_match "high only when the task minimum needs it" "$START" \
  "\`high\` is chosen only when the task minimum needs it"

# --- 5. decision-escalation is linked, not restated (AC4) --------------------
assert_match "the reference links decision-escalation" "$TT" "(decision-escalation.md)"
# Each pinned rule must occur in decision-escalation, or the pin can never fail.
ET=$(read_file "$REFS/decision-escalation.md")
for rule in "**Reversible** —" "A tiebreaker exists" "BOTH hold" "two-way door" \
  "Default to heavy on any uncertainty"; do
  assert_match "decision-escalation still holds \"$rule\"" "$ET" "$rule"
  assert_nomatch "the reference does not restate \"$rule\"" "$TT" "$rule"
done

# --- 6. Vendor names only in the example row (AC5) ---------------------------
VLINES=$(grep -iE "$VENDOR" "$TIERS" 2>/dev/null)
assert_eq "vendor model names sit on two lines of the reference" "$(grep -c . <<<"$VLINES")" "2"
assert_eq "those lines are the example rows" \
  "$(grep -cE '^[|] (Claude Code|Copilot CLI) [|]' <<<"$VLINES")" "2"
HARNESS=$(between '^## Harness examples' "$TIERS" '^## ')
assert_match "the Copilot CLI row sets effort per agent" "$HARNESS" "\`reasoningEffort\`"
assert_match "the Copilot CLI row names its session fallback" "$HARNESS" "parent session"
assert_match "the Claude Code row uses version-free aliases" "$HARNESS" \
  "| Claude Code | \`haiku\` | \`sonnet\` | \`opus\` |"
assert_match "the Copilot CLI row names model classes, not ids" "$HARNESS" \
  "| Copilot CLI | current Haiku-class model id | current Sonnet-class model id | current Opus-class model id |"
assert_match "the exact Copilot id comes from its docs or copilot help" "$HARNESS" "\`copilot help\`"
CCROW=$(grep '^| Claude Code |' <<<"$HARNESS")
for v in CLAUDE_CODE_SUBAGENT_MODEL_FORCE CLAUDE_CODE_SUBAGENT_MODEL CLAUDE_CODE_EFFORT_LEVEL \
  CLAUDE_CODE_SUBAGENT_EFFORT "agent.spawn"; do
  assert_match "the Claude Code row names the $v override" "$CCROW" "\`$v"
done
assert_match "the Claude Code row leaves effort on another model unknown" "$CCROW" "on another model, unknown"
assert_eq "no versioned model id in the reference" "$(grep -cE '[0-9][.][0-9]' "$TIERS")" "0"
assert_eq "the lens contract names no vendor model" "$(grep -ciE "$VENDOR" "$LENSES" 2>/dev/null)" "0"

# --- 7. Dispatch points link the reference (AC1) -----------------------------
# Hand-kept: <file>|<regex of the dispatching paragraph's first line>|<starting
# tier>[|<regex that ends the paragraph; default a blank line>]. Each paragraph
# links the reference exactly once and names its starting tier; the matrix
# stays in the reference. Not dispatch points: ship-light works in its own
# session; review-loop runs the review engine's passes, pinned at the engine.
POINTS=$(cat <<'EOF'
references/interview-lenses.md|^Dispatch the routed lenses|standard/medium
references/interview-lenses.md|^The lens budget [(]at most once per run[)]|fast/medium
skills/plan/SKILL.md|^Dispatch .Explore. subagent [(]don't read files directly[)]|fast/medium
skills/plan/SKILL.md|^- Codebase questions → targeted Explore|fast/medium|^-[ ]
skills/prd-from-grill-me/SKILL.md|^2[.] Explore the repo via an Explore subagent|fast/medium
skills/prd-from-grill-me/SKILL.md|^   - Delegate codebase questions to targeted Explore|fast/medium|^   -[ ]
skills/triage-issue/SKILL.md|^Dispatch ONE .Explore. subagent [(]thoroughness: medium|standard/medium
skills/triage-issue/SKILL.md|^Dispatch ONE .Explore. subagent [(]thoroughness: thorough|strong/medium
skills/improve-codebase-architecture/SKILL.md|^Then dispatch an .Explore. subagent to walk the codebase|strong/medium
skills/plan-light/SKILL.md|^Otherwise dispatch ONE .Explore. subagent|fast/medium
skills/wayfinder/SKILL.md|^- [*][*]Research[*][*] [(]AFK[)]|fast/medium|^-[ ]
skills/prd-to-issues/SKILL.md|^Otherwise dispatch an Explore subagent|fast/medium
skills/review/SKILL.md|^.review. MAY dispatch [*][*]read-only[*][*] maintainability|strong/medium
skills/review/prd.md|^[*][*]Thermo subagent pass[.][*][*]|strong/medium
skills/review/prd.md|^[*][*]Deepening subagent pass[.][*][*]|strong/medium
skills/review/slice.md|^After the five perspectives, dispatch|strong/medium
skills/review/slice.md|^[*]Only if .DEEPEN_HIT. is set[.][*]|strong/medium
references/thermo-subagent.md|^Each review dispatches it at most once|strong/medium
references/deepening-subagent.md|^Each review dispatches it at most once|strong/medium
skills/ship/dispatch.md|^Each dispatch pastes .stable-prefix[.]md.|standard/medium
skills/codebase-design/design-it-twice.md|^Spawn 3[+] sub-agents in parallel|strong/medium
skills/slice-e2e/SKILL.md|^Dispatch the .plan-light. worker|standard/medium
skills/slice-e2e/SKILL.md|^Dispatch the .ship-light. worker|standard/medium
EOF
)
while IFS='|' read -r f start tier stop; do
  para=$(between "$start" "$ROOT/$f" "${stop:-^\$}")
  point="$f: ${start#^}"
  [ -n "$para" ] || { fail "dispatch point found: $point"; continue; }
  links=$(grep -o 'subagent-tiers[.]md)' <<<"$para" | wc -l | tr -d ' ')
  assert_eq "dispatch point links the tiers once: $point" "$links" "1"
  assert_match "dispatch point starts at $tier: $point" "$para" "\`$tier\`"
  assert_eq "dispatch point names no vendor model: $point" "$(grep -ciE "$VENDOR" <<<"$para")" "0"
done <<<"$POINTS"
assert_match "the lens dispatch starts Design and Strategy at strong/medium" \
  "$(between '^Dispatch the routed lenses' "$LENSES" '^$')" "Design and Strategy at \`strong/medium\`"
assert_match "ship's orchestrator works over the rails in-session as a judgment role" \
  "$(between '^Each dispatch pastes .stable-prefix[.]md.' "$ROOT/skills/ship/dispatch.md" '^$')" \
  "the orchestrator is a judgment role"
SHIP="$ROOT/skills/ship/dispatch.md"
INLINE=$(between '^## Inline execution' "$SHIP" '^## ')
for step in "BEHAVIOR FLAGS" "COMMIT TRAILERS" "\`TASK_REPORT\`" "1b" "1c"; do
  assert_match "inline ship execution keeps $step" "$INLINE" "$step"
done
assert_match "inline ship execution resumes inline after ASK" "$INLINE" "resumes inline"
assert_match "an answered decision resumes inline when no worker is eligible" \
  "$(between '^- [[] []] On .DECISION_NEEDED.' "$SHIP" '^- [[] []] [*][*]Behavior')" "resume inline"
TRIAGE="$ROOT/skills/triage-issue/SKILL.md"
assert_match "triage starts an unanchored reproduction at strong/medium" \
  "$(between '^Dispatch ONE .Explore. subagent [(]thoroughness: medium' "$TRIAGE" '^$')" \
  "without one, reproduction is diagnosis and starts at \`strong/medium\`"
assert_match "triage confirms cannot-locate at strong before skipping root cause" \
  "$(flat_tiers "$(between '^If .repro_status: cannot-locate.' "$TRIAGE" '^$')")" "re-dispatch it once at \`strong/medium\`"
REPRO=$(between '^Dispatch ONE .Explore. subagent [(]thoroughness: medium' "$TRIAGE" '^If .repro_status: cannot-locate.')
assert_match "triage reproduction cites file:line on a positive result" "$REPRO" \
  "evidence: <file:line on the failing path; required when confirmed or likely>"
NEG=$(between '^If .repro_status: cannot-locate.' "$TRIAGE" '^---')
assert_match "triage: an unrunnable strong retry is inconclusive" "$NEG" "\`repro_status: inconclusive\`"
assert_match "triage: an inconclusive negative stops with BLOCKED: tier" "$NEG" "BLOCKED: tier"
assert_match "triage: an inconclusive negative never defaults to needs-info" "$NEG" \
  "never falls through to REJECT(\`needs-info\`)"
assert_match "tiers: a negative whose strong check cannot run stays inconclusive" "$CLASS" \
  "When that check cannot run, the negative is inconclusive"
assert_nomatch "the lens contract no longer pins the caller's model" "$LT" "Do not override the model"
assert_match "lens consensus is one model family" \
  "$(between '^## 4[.] Classify and ask' "$LENSES" '^## ')" "one model family"

# --- 8. The slice-e2e facade follows its workers' resolved tier (AC2, #52) --
SE2E="$ROOT/skills/slice-e2e/SKILL.md"
FACADE=$(flat_tiers "$(between '^This skill is a [*][*]facade' "$SE2E" '^$')")
assert_match "the facade runs at or above its workers' tier" "$FACADE" \
  "cheapest model at or above its workers' tier"
assert_match "the facade resolves slice-e2e-worker at intake per Overrides" "$FACADE" \
  "\`slice-e2e-worker\`, resolved at intake per [Overrides](../../references/subagent-tiers.md#overrides)"
assert_match "an owner choice for the workers never stops intake" "$FACADE" \
  "When an owner source sets \`slice-e2e-worker\`, dispatch both workers at that tier and never stop."
assert_match "the facade stops with the exact BLOCKED line" "$FACADE" \
  "BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>"
assert_match "the stop needs no owner choice and a lower caller" "$FACADE" \
  "With no owner choice and the caller on a lower tier (class or effort) than the resolved one"
assert_match "the facade stops at intake, before preflight" "$FACADE" "before Phase 0"
PIPE=$(flat_tiers "$(between '^Pipeline for slice issue' "$SE2E" '^---')")
assert_match "the pipeline resolves the worker tier first" "$PIPE" \
  "0. Resolve \`slice-e2e-worker\`'s tier. No owner choice sets it and the caller runs below it: print the \`BLOCKED: tier\` line and exit."
assert_nomatch "intake no longer checks a fixed standard/medium" "$PIPE" "0. Below \`standard/medium\`"
for ph in plan-light ship-light; do
  assert_match "the $ph worker dispatches at the resolved worker tier" \
    "$(flat_tiers "$(between "^Dispatch the .$ph. worker" "$SE2E" '^$')")" \
    "at \`slice-e2e-worker\`'s resolved tier (\`standard/medium\` by default)"
done
# Scenario: the owner's *=fast/low at slice-e2e intake. Both roles resolve to
# fast/low, set by the owner, so the stop's condition (no owner choice) fails
# and intake goes on; the reference walks the same case.
EX=$(flat_tiers "$(between '^[*][*]Worked examples[.][*][*]' "$TIERS" '^## ')")
assert_match "scenario *=fast/low: the reference names the owner's wildcard" "$EX" "the owner's \`*=fast/low\`"
assert_match "scenario *=fast/low: slice-e2e and its workers resolve to fast/low" "$EX" \
  "\`slice-e2e\` and \`slice-e2e-worker\` both resolve to \`fast/low\`, set by the owner. Intake does not stop; both workers dispatch at \`fast/low\`."
assert_match "scenario *=fast/low: the wildcard is an owner source per Overrides" "$OVF" \
  "\`*\` matches every role that this source does not name"
assert_match "scenario *=fast/low: an owner choice never triggers a dispatch BLOCKED" "$OVF" \
  "never triggers [Over the rails](#over-the-rails) or a dispatch \`BLOCKED: tier\`"
assert_nomatch "the bare cheapest-model instruction is gone" \
  "$(read_file "$ROOT/skills/slice-e2e/SKILL.md")" "cheapest available model"
assert_nomatch "the README no longer routes slice-e2e to any model" \
  "$(read_file "$ROOT/README.md")" "cheapest orchestrator OK"

# --- 9. Grep pass: candidate dispatch points outside the list (AC3) ---------
# Prints, for review, lines of the *.md files under $1 that read like a
# subagent dispatch and sit outside every paragraph pinned in the list $2.
# Line-based, so phrasing wrapped across lines slips through. Never fails.
DISPATCH_RE="${B}(dispatch(es|ed|ing)?|spawn(s|ed|ing)?|delegat(e|es|ed|ing))[^[:alnum:]_](.{0,59}[^[:alnum:]_])?(sub-?agents?|explore)${E}"
# "<first> <last>" line numbers of the paragraph between() would print.
span() { awk -v start="$1" -v stop="$3" '
  !on && $0 ~ start { on = 1; s = NR; next }
  on && $0 ~ stop { e = NR - 1; exit }
  END { if (on) print s, (e ? e : NR) }' "$2" 2>/dev/null; }
candidates() {
  local root=$1 list=$2 f n text pf start stop s e pinned
  while IFS=: read -r f n text; do
    pinned=
    while IFS='|' read -r pf start _ stop; do
      [ "$root/$pf" = "$f" ] || continue
      read -r s e < <(span "$start" "$f" "${stop:-^\$}")
      [ -n "$s" ] && [ "$n" -ge "$s" ] && [ "$n" -le "$e" ] && { pinned=1; break; }
    done <<<"$list"
    [ -n "$pinned" ] || printf '%s:%s: %s\n' "${f#"$root"/}" "$n" "$text"
  done < <(grep -rnEi --include='*.md' --exclude-dir=tests "$DISPATCH_RE" "$root" 2>/dev/null | sort -t: -k1,1 -k2,2n)
}
FIX=$(mktemp -d)
trap 'rm -rf "$FIX"' EXIT
mkdir -p "$FIX/skills/a" "$FIX/skills/b"
printf 'Intro.\n\nDispatch an Explore subagent to map it.\n' >"$FIX/skills/a/SKILL.md"
printf 'Then spawn two sub-agents in parallel.\n' >"$FIX/skills/b/SKILL.md"
FOUND=$(candidates "$FIX" 'skills/a/SKILL.md|^Dispatch an Explore|fast/medium')
assert_match "the grep pass names a planted candidate" "$FOUND" "skills/b/SKILL.md:1:"
assert_nomatch "the grep pass skips a pinned paragraph" "$FOUND" "skills/a/SKILL.md"
printf '# candidate dispatch points outside the list, for review:\n'
candidates "$ROOT" "$POINTS" | sed 's/^/#   /'

# --- 10. Registration, decision record and links (AC6) ------------------------
RDT=$(read_file "$ROOT/README.md")
assert_match "the README routing section points subagents at the reference" \
  "$(between '^### Recommended tier routing' "$ROOT/README.md" '^### ')" "(references/subagent-tiers.md)"
TRD=$(read_file "$HERE/README.md")
assert_match "tests/README describes this suite" "$TRD" "[\`subagent-tiers.test.sh\`](subagent-tiers.test.sh)"
assert_match "tests/README runs this suite" "$TRD" "bash plugins/stenswf/tests/subagent-tiers.test.sh"
assert_file "the decision record exists" "$ADR"
ADRT=$(read_file "$ADR")
for h in "## Decision" "## Rejected alternatives" "## Open question"; do
  assert_match "the decision record has $h" "$ADRT" "$h"
done
assert_match "the record cites the commit that added the model line" "$ADRT" "9ea8764"
for f in "$TIERS" "$LENSES" "$ROOT/README.md" "$ADR"; do
  d=$(dirname "$f"); bad=""
  while IFS= read -r link; do
    [ -e "$d/$link" ] || bad="$bad $link"
  done < <(grep -oE '\]\([^)#:]+\)' "$f" 2>/dev/null | sed 's/^](//; s/)$//' | sort -u)
  assert_eq "links resolve: ${f#"$REPO"/}" "$bad" ""
done

# --- 11. Owner overrides (#52) ----------------------------------------------
[ -n "$OV" ] && ok "the reference has an Overrides section" || fail "the reference has an Overrides section"
assert_match "overrides: entries are role=class/effort" "$OVF" "comma-separated list of \`role=class/effort\`"
assert_match "overrides: whitespace is ignored" "$OVF" "Whitespace is ignored."
assert_match "overrides: a bad entry is reported once and skipped" "$OVF" \
  "unknown role, class or effort, or a malformed entry, is reported once and skipped"
# Source order: each label's line number rises down the list.
prev=0
for src in '1. `session`' '2. `env` — the `STENSWF_TIERS`' '3. `git local`' '4. `git global`' \
  '5. `coordinator policy`' "6. The role's starting point."; do
  n=$(grep -nF -- "$src" <<<"$OV" | head -1 | cut -d: -f1)
  [ -n "$n" ] && [ "$n" -gt "$prev" ] && ok "source order: $src" || fail "source order: $src"
  prev=${n:-$prev}
done
assert_match "overrides: plain words in the session count" "$OVF" "in plain words"
assert_match "overrides: session instructions resolve in time order" "$OVF" \
  "a later instruction replaces an earlier one for every role it covers"
assert_match "overrides: the later wildcard beats the earlier named role" "$OVF" \
  "\"thermo-reviewer at strong/high\" followed by \"everything at fast/low\" gives \`thermo-reviewer\` \`fast/low\`"
assert_match "overrides: the owner's brief line is the session source" "$OVF" \
  "as a \`Model policy: <entries>\` line in each worker brief"
assert_match "overrides: the coordinator's policy has its own line" "$OVF" \
  "separate \`Coordinator policy: <entries>\` line"
assert_match "overrides: coordinator policy fills only unset roles" "$OVF" "fills only the roles no owner source sets"
assert_match "overrides: coordinator policy obeys every rule" "$OVF" \
  "A \`coordinator policy\` entry is not an owner choice: it is a requested tier that obeys every rule"
assert_match "overrides: persisted sources come from the ordered reader" "$OVF" \
  "source ../../scripts/config.sh && stenswf_config_sources tiers"
assert_match "overrides: no collapsed read" "$OVF" "never one collapsed value"
assert_match "overrides: the single-value read refuses" "$OVF" "\`stenswf_config tiers\` refuses"
assert_match "overrides: the first source naming the role or * wins" "$OVF" \
  "the first source that has the role or a \`*\` wins"
assert_match "overrides: outside the session a named role beats *" "$OVF" \
  "Inside any source but the session, a named role beats \`*\`."
assert_match "overrides: apply to every dispatch" "$OVF" "every dispatch, attended and coordinated"
assert_match "overrides: owner choices are absolute" "$OVF" "A role an owner source sets dispatches at that tier."
for rule in "task-minimum" "\"highest of each\"" "\"never above the caller\" rail"; do
  assert_match "overrides: an owner choice is exempt from $rule" "$OVF" "$rule"
done
assert_match "overrides: effective-tier resolution still runs" "$OVF" "resolution still runs"
assert_match "overrides: other roles keep every rule" "$OVF" "Every rule for a role no owner source sets stays as written."
assert_match "overrides: an override never changes what counts as evidence" "$OVF" \
  "An override changes the tier, never what counts as evidence."
assert_match "rails: an owner choice is exempt" "$RAILS" "owner source sets is exempt"
for src in default session "run policy" env "git local" "git global" "coordinator policy"; do
  assert_match "announce: source label $src" "$ANNOUNCE" "\`$src\`"
done
assert_match "announce: an example names role and owner source" "$ANNOUNCE" \
  "Tier: strong/high — thermo-reviewer, override (git global)"
assert_match "announce: the coordinator reports only a fallback" "$(flat_tiers "$ANNOUNCE")" \
  "reports only this fallback line, and only when one happened"
assert_eq "no CLI or vendor model name in the overrides" "$(grep -ciE "$VENDOR|copilot|claude" <<<"$OV")" "0"

# Scenario: a triage negative below strong under a pinning policy (the owner's
# *=fast/low). The pass runs at fast/low; its negative is tentative; the strong
# check is pinned below strong, so the result is inconclusive, never needs-info.
TNEG=$(flat_tiers "$(between '^If .repro_status: cannot-locate. came from' "$TRIAGE" '^---')")
assert_match "triage scenario: any negative below strong is tentative, fast included" "$TNEG" \
  "came from a dispatch below \`strong\` (\`fast\` or \`standard\`), the negative is tentative"
assert_match "triage scenario: an override never changes the rule" "$TNEG" \
  "An owner override changes the tier, never this rule"
assert_match "triage scenario: a pinning owner choice takes the inconclusive path" "$TNEG" \
  "or an owner choice pins the role below \`strong\` — set \`repro_status: inconclusive\`"
assert_match "triage scenario: inconclusive never falls through to needs-info" "$TNEG" \
  "never falls through to REJECT(\`needs-info\`)"
assert_match "triage scenario: the reference walks the same case" "$EX" \
  "Its \`cannot-locate\` is tentative; the \`strong\` check resolves to \`fast/low\` too, so it cannot run at \`strong\`, and the result is \`inconclusive\`."
assert_nomatch "triage no longer limits the check to a standard negative" "$TNEG" "came from a \`standard\` dispatch"

POLICY=$(between '^## Policy configuration' "$ROOT/README.md" '^## ')
assert_match "the README registers the tiers key and its env override" "$POLICY" \
  "| \`tiers\` | \`role=class/effort\` entries ([Overrides](references/subagent-tiers.md#overrides)) | unset (starting points) | \`STENSWF_TIERS\` |"
assert_match "config.sh knows the tiers key" "$(read_file "$ROOT/scripts/config.sh")" "prScope tiers\""
assert_match "the README names the ordered reader" "$(flat_tiers "$POLICY")" "read it with \`stenswf_config_sources tiers\`"
OADR="$REPO/docs/stenswf/decisions/2026-12-15-tier-overrides.md"
assert_file "the override decision record exists" "$OADR"
assert_match "the override record cites #52" "$(read_file "$OADR")" "#52"
assert_match "the old ceiling rejection is superseded" "$ADRT" \
  "Superseded by [2026-12-15-tier-overrides.md](2026-12-15-tier-overrides.md)"
d=$(dirname "$OADR"); bad=""
while IFS= read -r link; do
  [ -e "$d/$link" ] || bad="$bad $link"
done < <(grep -oE '\]\([^)#:]+\)' "$OADR" 2>/dev/null | sed 's/^](//; s/)$//' | sort -u)
assert_eq "links resolve: ${OADR#"$REPO"/}" "$bad" ""

# --- footer (append new sections above this line) --------------------------
printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
