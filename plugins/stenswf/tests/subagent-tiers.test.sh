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

# Stdin on one line, spaces squeezed, so a pinned sentence may wrap anywhere.
flat() { tr '\n' ' ' | tr -s ' '; }

TIERS="$REFS/subagent-tiers.md"
LENSES="$REFS/interview-lenses.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-11-subagent-tiers.md"
TT=$(read_file "$TIERS")
LT=$(read_file "$LENSES")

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
assert_match "the offset names the lens contract's re-verification" "$CLASS" "(interview-lenses.md) §4"
assert_match "nothing offsets diagnosis or design judgment" "$CLASS" "Nothing offsets diagnosis or design judgment"
assert_match "a bounded reproduction is defined" "$CLASS" "A bounded reproduction follows a directly observable anchor"
assert_match "a tentative negative gets a strong check" "$CLASS" \
  "A tentative negative from a worker below \`strong\`"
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
# At `high` these would block a `medium` caller instead of running at its effort.
assert_match "the matrix holds task minimums" "$MATRIX" "The examples show task minimums"
for x in "planned TDD task" "Precedent lens"; do
  assert_match "matrix: $x has a medium minimum" "$(cell "\`standard\`" 2 <<<"$MATRIX")" "$x"
done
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
assert_match "effective tier: the pair is checked before dispatch" "$(flat <<<"$EFF")" \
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
  "(interview-lenses.md) §5 classifies it heavy"
assert_match "over the rails: a caller with no judgment role stops" "$OVER" "no judgment role"
assert_nomatch "over the rails: no undefined role test" "$OVER" "when its role permits"
assert_match "over the rails: the work may be split" "$OVER" "split"
assert_match "over the rails: the exact BLOCKED outcome" "$OVER" \
  "BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>"
assert_match "over the rails: never dispatch below the need" "$OVER" "Never dispatch below the need."
ANNOUNCE=$(between '^## Announce' "$TIERS" '^## ')
assert_match "the requested announce line" "$ANNOUNCE" "Tier: <class>/<effort> — <role>, <source> — <one-clause reason>"
assert_match "the fallback announce line" "$ANNOUNCE" \
  "Tier: <requested> → <effective> (harness fallback) — <reason>"
assert_match "the caller-effort announce line follows the fallback one" \
  "${ANNOUNCE#*(harness fallback) — <reason>}" \
  "Tier: <requested> → <effective> (caller effort) — <reason>"
assert_match "rail: a default above the caller's effort runs at it, class kept" "$(flat <<<"$RAILS")" \
  "This rail is the cost control. A default whose effort is above the caller's runs at the caller's effort when that still meets the task minimum; its model class is never lowered this way."
assert_match "over the rails: the needed pair is the task minimum" "$(flat <<<"$OVER")" \
  "the needed pair (the task minimum, not the starting point)"

# --- 4. Per-role starting points (AC3) ---------------------------------------
# POSIX word edges: \b is a GNU extension.
B='(^|[^[:alnum:]_])' E='([^[:alnum:]_]|$)'
VENDOR="${B}(haiku|sonnet|opus)${E}"
START=$(between '^## Starting points' "$TIERS" '^## ')
IDS=$(grep -oE '^[|] `[a-z0-9-]+` [|]' <<<"$START" | sed 's/^| `//; s/` |$//')
while IFS='=' read -r id tier; do
  assert_match "role $id starts at $tier" "$(grep "^| \`$id\` |" <<<"$START")" "| \`$tier\` |"
done <<'ROWS'
explore=fast/medium
explore-lookup=fast/low
triage-repro=standard/medium
triage-root-cause=strong/medium
friction-scan=strong/medium
precedent-lens=standard/high
design-lens=strong/medium
strategy-lens=strong/medium
thermo-reviewer=strong/medium
deepening-reviewer=strong/medium
security-reviewer=strong/medium
plan-review=strong/medium
design-it-twice=strong/medium
task-implementer=standard/high
ROWS
assert_eq "role ids are unique" "$(sort <<<"$IDS" | uniq -d)" ""
assert_eq "role ids are kebab-case" "$(grep -vE '^[a-z][a-z0-9]*(-[a-z0-9]+)*$' <<<"$IDS")" ""
for id in $IDS; do
  [ -d "$ROOT/skills/$id" ] && fail "role id $id is not a skill name" || ok "role id $id is not a skill name"
done
# Worker roles live only in the README routing table, one valid tier per row.
ROUTING=$(between '^### Recommended tier routing' "$ROOT/README.md" '^### ')
PINNED=
while IFS='=' read -r sk tier; do
  assert_eq "routing row $sk is $tier" "$(cell "\`/stenswf:$sk\`" 1 <<<"$ROUTING")" "\`$tier\`"
  PINNED+="\`/stenswf:$sk\`"$'\n'
done <<'ROWS'
wayfinder=strong/high
triage-issue=strong/high
grill-me=standard/medium
prd-from-grill-me=strong/high
prd-to-issues=standard/medium
plan=strong/high
ship=standard/high
plan-light=strong/high
ship-light=standard/high
visual-pr=standard/medium
review=strong/high
review-loop=strong/high
apply=standard/high
apply-loop=standard/high
improve-codebase-architecture=strong/high
ROWS
# Every table row below the header, so an extra or repeated row fails.
LABELS=$(awk -F'|' '/^[|]/ { l = $2; gsub(/^ +| +$/, "", l)
  if (l != "Skill" && l !~ /^-+$/) print l }' <<<"$ROUTING")
assert_eq "the routing table has exactly the pinned rows" \
  "$(sort <<<"$LABELS")" "$(printf '%s' "$PINNED" | sort)"
assert_match "README: run the coordinator at strong/high" "$(flat <<<"$ROUTING")" \
  "Run the coordinator at \`strong/high\`: a lower caller effort lowers every default above it that still meets its task minimum there ([Rails](references/subagent-tiers.md#rails))."
assert_nomatch "plan-light does not assume the shipper's model class" \
  "$(flat <"$ROOT/skills/plan-light/SKILL.md")" "same model class"
assert_nomatch "the reference keeps no worker table" "$START" "| \`plan\` |"
assert_nomatch "no single hardest-question rule for a lens" "$START" "hardest question routed to it"
assert_match "a batch takes class and effort per question" "$START" \
  "minimum class and minimum effort separately"
assert_match "a batch runs at the max of each axis" "$START" "the highest of each"
assert_match "an unpermitted batch pair routes the outlier elsewhere" "$START" "route the outlying"
assert_match "a moved starting point states why" "$START" "stated reason"
assert_match "a starting point may be high; a move up to high needs the task minimum" \
  "$(flat <<<"$START")" \
  "A starting point is a preferred depth, not the task minimum, and may be \`high\`. Move a role up to \`high\` only when the task minimum needs it; the announce line gives the reason."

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
references/interview-lenses.md|^Dispatch the routed lenses|standard/high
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
skills/review/SKILL.md|^.review. MAY dispatch [*][*]read-only[*][*] specialist|strong/medium
skills/review/prd.md|^- .thermo.: dispatch a [*][*]read-only[*][*] thermo|strong/medium
skills/review/prd.md|^[*][*]Deepening subagent pass[.][*][*]|strong/medium
skills/review/prd.md|^[*][*]Security subagent pass[.][*][*]|strong/medium
skills/review/slice.md|^Otherwise, after the five perspectives, dispatch|strong/medium
skills/review/slice.md|^[*]Only if .DEEPEN_HIT. is set[*], and in|strong/medium
skills/review/slice.md|^[*]Only if .SECURE_HIT. is set[*], and in|strong/medium
references/thermo-subagent.md|^Each review dispatches it at most once|strong/medium
references/deepening-subagent.md|^Each review dispatches it at most once|strong/medium
references/security-subagent.md|^It starts at .strong/medium. per|strong/medium
skills/ship/dispatch.md|^Each dispatch pastes .stable-prefix[.]md.|standard/high
skills/codebase-design/design-it-twice.md|^Spawn 3[+] sub-agents in parallel|strong/medium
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
  "$(between '^If .repro_status: cannot-locate.' "$TRIAGE" '^$')" "re-dispatch it once at \`strong/medium\`"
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
  "$(between '^## 5[.] Classify and ask' "$LENSES" '^## ')" "one model family"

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
  "$ROUTING" "(references/subagent-tiers.md)"
TRD=$(read_file "$HERE/README.md")
assert_match "tests/README describes this suite" "$TRD" "[\`subagent-tiers.test.sh\`](subagent-tiers.test.sh)"
assert_match "tests/README runs this suite" "$TRD" "bash plugins/stenswf/tests/subagent-tiers.test.sh"
assert_file "the decision record exists" "$ADR"
OADR="$REPO/docs/stenswf/decisions/2026-12-15-tier-overrides.md"
assert_match "the override record cites #52" "$(read_file "$OADR")" "#52"
assert_match "the ceiling rejection is superseded" "$(read_file "$ADR")" "(2026-12-15-tier-overrides.md)"
ADRT=$(read_file "$ADR")
for h in "## Decision" "## Rejected alternatives" "## Open question"; do
  assert_match "the decision record has $h" "$ADRT" "$h"
done
assert_match "the record cites the commit that added the model line" "$ADRT" "9ea8764"
for f in "$TIERS" "$LENSES" "$ROOT/README.md" "$ADR" "$OADR"; do
  d=$(dirname "$f"); bad=""
  while IFS= read -r link; do
    [ -e "$d/$link" ] || bad="$bad $link"
  done < <(grep -oE '\]\([^)#:]+\)' "$f" 2>/dev/null | sed 's/^](//; s/)$//' | sort -u)
  assert_eq "links resolve: ${f#"$REPO"/}" "$bad" ""
done

# --- 11. Owner overrides (#52): stable markers ----------------------------
OV=$(between '^## Overrides' "$TIERS" '^## ')
for m in '`role=class/effort`' '`*`' '**Owner instructions**' '**Owner preferences**' '**Skill defaults**' \
  '`Model policy: <entries>`' 'stenswf_config_sources tiers' 'never a collapsed read' 'time order' \
  'An owner choice is absolute' 'never what counts as' 'no move, task minimum,'; do
  assert_match "overrides: $m" "$OV" "$m"
done
n1=$(grep -n 'Owner instructions' <<<"$OV" | cut -d: -f1); n2=$(grep -n 'Owner preferences' <<<"$OV" | cut -d: -f1)
n3=$(grep -n 'Skill defaults' <<<"$OV" | cut -d: -f1)
[ "${n1:-0}" -gt 0 ] && [ "$n1" -lt "${n2:-0}" ] && [ "$n2" -lt "${n3:-0}" ] \
  && ok "overrides: three layers in order" || fail "overrides: three layers in order"
assert_match "overrides: env, git local, git global in order" "$OV" "\`env\`, \`git local\`, \`git global\`"
assert_match "rails: an owner choice is exempt" "$RAILS" "owner choice is exempt"
assert_eq "no CLI or vendor name in the overrides" "$(grep -ciE "$VENDOR|copilot|claude" <<<"$OV")" "0"
POLICY=$(between '^## Policy configuration' "$ROOT/README.md" '^## ')
assert_match "README: the tiers key and its env override" "$POLICY" "| \`tiers\` |"
assert_match "README: STENSWF_TIERS" "$POLICY" "\`STENSWF_TIERS\`"
# Scenario: a negative below strong, its recheck pinned lower, is inconclusive.
TR=$(read_file "$ROOT/skills/triage-issue/SKILL.md")
assert_match "scenario pinned triage: every Phase 2 attempt is triage-repro" "$TR" "is role \`triage-repro\`"
assert_match "scenario pinned triage: root cause is triage-root-cause" "$TR" "as role"
assert_match "scenario pinned triage: a negative below strong is tentative" "$TR" "came from below \`strong\`"
assert_match "scenario pinned triage: a pinning owner choice goes inconclusive" "$TR" "owner choice pins the role lower"
assert_match "scenario pinned triage: the README walks it" "$POLICY" "\`cannot-locate\` turns \`inconclusive\`"

# --- footer (append new sections above this line) --------------------------
printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
