#!/usr/bin/env bash
# Structural check for the reflection evidence lines (issue #132): each of the
# seven reflection steps ends with one required line, defined once in
# references/reasoning-effects.md (## Evidence line) and stated by its own
# skill or reference.
#
# It proves: every row of the reasoning-effects table appears verbatim in the
# file it names, and every line template in skills/ and references/ is a row
# (seven, no more, no fewer); in each file the reflection comes first, then the
# line, then the step the line is printed before; triage's panel and ship's
# all-done resume path run the reflection first; the ponytail text is written
# only in ponytail-pass.md; coordination.md#next_step tells a worker to repeat
# the line; the driver checks each skill run for its lines (coordinate's
# table) and logs a missing one as Coordinator friction; and the decision
# record gives a verdict for each of the seven steps.
#
# It cannot prove that an agent prints the line, that it prints it at the
# right moment, or that the counts and named items are honest. Those limits
# are accepted in docs/stenswf/decisions/2026-12-20-reflection-lines.md.
#
# Run: bash plugins/stenswf/tests/reflection-lines.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
SKILLS="$ROOT/skills"
REFS="$ROOT/references"

source "$HERE/lib/assert.sh"
# "in order" when each pattern after $1 matches file $1 on a later line than
# the one before it matched. A pattern is a regex, or a fixed string after "F:".
in_order() { local f=$1; shift; local IFS=$'\t'; awk -v pats="$*" '
  BEGIN { n = split(pats, p, "\t"); i = 1 }
  i <= n { hit = (substr(p[i], 1, 2) == "F:") ? index($0, substr(p[i], 3)) > 0 : $0 ~ p[i]
           if (hit) i++ }
  END { print (i > n) ? "in order" : "out of order" }' "$f" 2>/dev/null; }

RE="$REFS/reasoning-effects.md"
CO="$SKILLS/coordinate/SKILL.md"
FL="$REFS/feedback-log.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-20-reflection-lines.md"

# --- 1. The table is the single list of lines ----------------------------------
# Rows of the Evidence-line table as "file<TAB>line", `\|` read as `|`.
TABLE=$(between '^## Evidence line$' "$RE" '^## ' | grep '^| ' | tail -n +2 | sed 's/\\|/\x01/g' \
  | awk -F'|' '{ f = $3; l = $4
      sub(/^[^`]*`/, "", f); sub(/`.*/, "", f)
      sub(/^[^`]*`/, "", l); sub(/`[^`]*$/, "", l)
      gsub(/\x01/, "|", l); print f "\t" l }' | sort)
assert_eq "the Evidence-line table has seven rows" "$(printf '%s\n' "$TABLE" | grep -c .)" "7"
while IFS=$'\t' read -r f l; do
  [ -n "$f" ] || continue
  assert_eq "$f carries its line verbatim: ${l%%:*}:" "$(grep -cF -- "$l" "$ROOT/$f")" "1"
  assert_match "$f links the evidence-line rule" "$(read_file "$ROOT/$f")" "reasoning-effects.md#evidence-line"
  assert_match "$f tells a coordinated worker to repeat it" "$(read_file "$ROOT/$f")" "coordination.md#next_step)"
done <<<"$TABLE"
# Every line template (a prefix, then a <placeholder>) in skills/ and
# references/ is a table row in the file it sits in.
FOUND=$(cd "$ROOT" && grep -rnoE '`(Reflection [a-z0-9-]+|Seams|Pre-mortem): [^`]*<[^`]*`' skills references \
  | grep -v '^references/reasoning-effects.md:' | awk -F: '{ f = $1; sub(/^[^:]*:[^:]*:/, ""); gsub(/`/, ""); print f "\t" $0 }' | sort -u)
assert_eq "every line template in skills/ and references/ is a table row, and in its row's file" "$FOUND" "$TABLE"
assert_match "the table names the plan-light rule: never the final line" \
  "$(grep -F 'skills/plan-light/SKILL.md' "$RE" | grep -F 'Reflection plan-light:')" "never itself the final line"
INL=$(between '^## Inlined-by' "$RE" '^## ')
for f in skills/triage-issue/SKILL.md references/interview-lenses.md; do
  assert_match "Inlined-by lists $f" "$INL" "plugins/stenswf/$f"
done

# --- 2. Order: reflection, then the line, then the next step -------------------
tpl() { printf '%s\n' "$TABLE" | awk -F'\t' -v f="$1" '$1 == f { print $2 }'; }
o() { local f=$1; shift; assert_eq "$f: the reflection, then its line, then the step it precedes" "$(in_order "$ROOT/$f" "$@")" "in order"; }
o skills/prd-from-grill-me/SKILL.md '^4a[.] ' '^4b[.] [*][*]Step back' "F:$(tpl skills/prd-from-grill-me/SKILL.md)" '^5[.] Write the PRD'
o skills/prd-to-issues/SKILL.md '^### 5b[.] ' "F:$(tpl skills/prd-to-issues/SKILL.md)" '^[*][*]Plan review[.][*][*]' '^### 6[.] '
o skills/plan/SKILL.md '^## Self-review' '^- [*][*]Ponytail' "F:$(tpl skills/plan/SKILL.md)" '^[*][*]Plan review[.][*][*]' 'Then run the boundary ping'
o skills/plan-light/SKILL.md '^[*][*]Pre-finalize reflection' '^- [*][*]Ponytail' "F:$(tpl skills/plan-light/SKILL.md)" '^[*][*]Plan review[.][*][*]' '^Only then print the final line'
o skills/triage-issue/SKILL.md '^## Pre-finalize reflection [(]before Phase 4 user prompt[)]$' "F:$(tpl skills/triage-issue/SKILL.md)" '^## Feedback'
o skills/ship/SKILL.md '^[*][*]Cross-task seam reflection' "F:$(tpl skills/ship/SKILL.md)" '^---$' '^## Feedback'
o references/interview-lenses.md '^## 4[.] Verify' 'Run a [*][*]pre-mortem[*][*]' "F:$(tpl references/interview-lenses.md)" '^## 5[.] '
# The plan-time ponytail text ends the plan and plan-light lines.
for f in skills/plan/SKILL.md skills/plan-light/SKILL.md; do
  assert_match "$f: the line ends with the ponytail text" "$(tpl "$f")" "; ponytail: …"
  assert_match "$f links ponytail-pass Visibility" "$(read_file "$ROOT/$f")" "ponytail-pass.md#visibility)"
done
# The ship line is the last thing before the seam reflection's closing rule.
SEAM=$(between '^[*][*]Cross-task seam reflection' "$SKILLS/ship/SKILL.md" '^---$')
assert_match "ship: the Seams line sits inside the seam reflection" "$SEAM" "$(tpl skills/ship/SKILL.md)"

# --- 3. Triage's panel and ship's resume path run the reflection first --------
P41=$(between '^### 4[.]1 Present the decision panel' "$SKILLS/triage-issue/SKILL.md" '^```')
assert_match "triage 4.1 runs the reflection first" "$P41" "(#pre-finalize-reflection-before-phase-4-user-prompt)"
assert_match "triage 4.1 prints the Reflection triage: line outside the fence" "$P41" "\`Reflection triage:\` line, outside the fence"
RES=$(between '^- \[ \] [*][*]Resume detection' "$SKILLS/ship/SKILL.md" '^---$')
assert_eq "ship's all-done resume runs the seam reflection, prints Seams:, then post-dispatch" \
  "$(printf '%s\n' "$RES" | awk '/All done/ { on = 1 } on' | tr '\n' ' ' \
     | grep -cE 'All done → run the cross-task seam reflection .*`Seams:` line, then go straight to \[post-dispatch[.]md\]')" "1"

# --- 4. The ponytail text has one source --------------------------------------
writers=$(cd "$ROOT" && grep -rlF 'lean already' skills references README.md | sort)
assert_eq "only ponytail-pass.md writes the 'lean already' text" "$writers" "references/ponytail-pass.md"
VIS=$(between '^## Visibility' "$REFS/ponytail-pass.md" '^---$')
assert_match "ponytail Visibility has the plan-time form" "$VIS" "**At plan time**"
assert_match "the plan-time form ends the evidence line" "$VIS" "evidence line](reasoning-effects.md#evidence-line)"

# --- 5. The worker repeats the line; the driver checks it ----------------------
NS=$(between '^## NEXT_STEP$' "$REFS/coordination.md" '^## ')
assert_eq "coordination.md#next_step: a worker repeats each line above the envelope, never between it and the final line" \
  "$(printf '%s\n' "$NS" | tr '\n' ' ' | grep -cF 'A worker repeats each [evidence line](reasoning-effects.md#evidence-line) its run printed above the result envelope, or above the final line when there is none, never between the envelope and the final line.')" "1"
FR=$(between '^## Coordinator friction' "$FL" '^## ' | grep '^| ' | grep -F 'evidence line')
assert_eq "Coordinator friction has one evidence-line row" "$(printf '%s\n' "$FR" | grep -c .)" "1"
assert_match "the row is driver only" "$FR" "(driver only"
assert_match "the row links the driver's check" "$FR" "coordinate/SKILL.md#evidence-lines)"
assert_match "the row logs contract_violation" "$FR" "| \`contract_violation\` |"
assert_match "the row's evidence is the skill and the missing prefix" "$FR" "the skill and the missing line's prefix"
EL=$(between '^## Evidence lines$' "$CO" '^## ')
assert_match "coordinate checks each skill run when it ends" "$(read_file "$CO")" "check it per [Evidence lines](#evidence-lines)"
assert_match "coordinate logs a missing line as Coordinator friction" "$EL" "feedback-log.md#coordinator-friction)"
assert_match "coordinate skips a run with a replacement worker" "$EL" "\`Run ID:\`"
ROWS=$(printf '%s\n' "$EL" | grep '^| `')
assert_eq "coordinate's table has six skills" "$(printf '%s\n' "$ROWS" | grep -c .)" "6"
for m in 'triage-issue|`Reflection triage:`' 'prd-from-grill-me|`Pre-mortem:`, `Reflection 4b:`' \
  'prd-to-issues|`Reflection 5b:`' 'plan|`Pre-mortem:`, `Reflection plan:`' \
  'plan-light|`Reflection plan-light:`' 'ship|`Seams:`'; do
  s=${m%%|*}
  got=$(printf '%s\n' "$ROWS" | awk -F'|' -v s="\`$s\`" '{ a = $2; gsub(/ /, "", a) } a == s { l = $4; sub(/^ */, "", l); sub(/ *$/, "", l); print l }')
  assert_eq "coordinate: $s owes ${m#*|}" "$got" "${m#*|}"
done
# Every table prefix is owed by some skill run.
for p in $(printf '%s\n' "$TABLE" | cut -f2 | sed -E 's/^((Reflection [a-z0-9-]+|Seams|Pre-mortem):).*/\1/' | tr ' ' '_'); do
  assert_match "coordinate's table owes ${p//_/ }" "$ROWS" "\`${p//_/ }\`"
done

# --- 6. The decision record ----------------------------------------------------
assert_file "the decision record exists" "$ADR"
AT=$(read_file "$ADR")
for h in "## Decision" "### Verdict per step" "### Former decisions weighed" "## Consequences" \
  "## Rejected alternatives" "## Carved invariants"; do
  assert_eq "the decision record has '$h'" "$(grep -cx -- "$h" "$ADR")" "1"
done
assert_match "the record is adopted" "$AT" "Status: **adopted**."
assert_match "the record cites #132" "$AT" "Source: issue #132."
VER=$(between '^### Verdict per step' "$ADR" '^##' | grep -E '^\| [0-9]+ \|')
assert_eq "the record gives seven verdicts" "$(printf '%s\n' "$VER" | grep -c .)" "7"
assert_eq "every verdict is 'line'" "$(printf '%s\n' "$VER" | awk -F'|' '{ v = $4; gsub(/ /, "", v) } v != "line"' | grep -c .)" "0"
want=$(printf '%s\n' "$TABLE" | cut -f2 | sed -E 's/^((Reflection [a-z0-9-]+|Seams|Pre-mortem):).*/\1/' | sort)
got=$(printf '%s\n' "$VER" | awk -F'|' '{ p = $5; gsub(/^ *`|` *$/, "", p); print p }' | sort)
assert_eq "the verdicts cover exactly the table's lines" "$got" "$want"

# --- 7. This suite is described and run in tests/README -------------------------
TRD=$(read_file "$HERE/README.md")
assert_match "tests/README describes this suite" "$TRD" "[\`reflection-lines.test.sh\`](reflection-lines.test.sh)"
assert_match "tests/README runs this suite" "$TRD" "bash plugins/stenswf/tests/reflection-lines.test.sh"

# --- footer (append new sections above this line) --------------------------
printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
