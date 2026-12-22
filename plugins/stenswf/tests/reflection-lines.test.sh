#!/usr/bin/env bash
# Structural check for the reflection evidence lines (issue #132): each of the
# seven reflection steps ends with one required line, whose template lives only
# in its own skill or reference; references/reasoning-effects.md holds the rule
# and indexes the prefixes in its Inlined-by table.
#
# It proves: each prefix has exactly one line template, in its own file, and
# the Inlined-by prefix column names the same seven; in each file the
# reflection comes first, then the line, then the step it is printed before;
# plan and plan-light print the line before a PARK and end it with the
# ponytail text, which only ponytail-pass.md writes; triage's panel and ship's
# all-done resume run the reflection first; route.sh's evidence table owes each
# skill run its prefixes, every one indexed, at an edge of the route; and the
# decision record gives seven verdicts, all "line". Prose is pinned by
# prefix, anchor or link, not by whole sentences.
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
join() { tr '\n' ' ' | tr -s ' '; }

RE="$REFS/reasoning-effects.md"
CO="$SKILLS/coordinate/SKILL.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-20-reflection-lines.md"
PFX='(Reflection [a-z0-9-]+|Seams|Pre-mortem):'

# --- 1. One template per prefix, in its own file --------------------------------
# The Inlined-by table's Evidence line column as "file<TAB>prefix" (`—` rows out).
INDEX=$(between '^## Inlined-by' "$RE" '^## ' | grep '^| `' \
  | awk -F'|' '{ f = $2; p = $4; gsub(/[ `]/, "", f); sub(/^plugins\/stenswf\//, "", f)
      gsub(/`/, "", p); gsub(/^ +| +$/, "", p); if (p != "—") print f "\t" p }' | sort)
assert_eq "the Inlined-by table names seven evidence-line prefixes" "$(printf '%s\n' "$INDEX" | grep -c .)" "7"
assert_eq "each prefix is named once in Inlined-by" \
  "$(printf '%s\n' "$INDEX" | cut -f2 | sort | uniq -d)" ""
# Every line template (a prefix, then a <placeholder>) in skills/ and
# references/ as "file<TAB>template", duplicates kept.
FOUND=$(cd "$ROOT" && grep -rnoE "\`$PFX [^\`]*<[^\`]*\`" skills references \
  | awk -F: '{ f = $1; sub(/^[^:]*:[^:]*:/, ""); gsub(/`/, ""); print f "\t" $0 }' | sort)
assert_eq "every template sits once in the file Inlined-by names for its prefix (seven, no more)" \
  "$(printf '%s\n' "$FOUND" | sed -E "s/\t$PFX.*/\t\1:/" | sort)" "$INDEX"

# --- 2. Order: reflection, then the line, then the next step -------------------
tpl() { printf '%s\n' "$FOUND" | awk -F'\t' -v f="$1" '$1 == f { print $2 }'; }
o() { local f=$1; shift; assert_eq "$f: the reflection, then its line, then the step it precedes" "$(in_order "$ROOT/$f" "$@")" "in order"; }
o skills/prd-from-grill-me/SKILL.md '^4a[.] ' '^4b[.] [*][*]Step back' "F:$(tpl skills/prd-from-grill-me/SKILL.md)" '^5[.] Write the PRD'
o skills/prd-to-issues/SKILL.md '^### 5b[.] ' "F:$(tpl skills/prd-to-issues/SKILL.md)" '^[*][*]Plan review[.][*][*]' '^### 6[.] '
o skills/plan/SKILL.md '^## Self-review' '^- [*][*]Ponytail' "F:$(tpl skills/plan/SKILL.md)" '^[*][*]Plan review[.][*][*]' 'Then run the boundary ping'
o skills/plan-light/SKILL.md '^[*][*]Pre-finalize reflection' '^- [*][*]Ponytail' "F:$(tpl skills/plan-light/SKILL.md)" '^[*][*]Plan review[.][*][*]' '^Only then print the final line'
o skills/triage-issue/SKILL.md '^## Pre-finalize reflection [(]before Phase 4 user prompt[)]$' "F:$(tpl skills/triage-issue/SKILL.md)" '^## Feedback'
o skills/ship/SKILL.md '^[*][*]Cross-task seam reflection' "F:$(tpl skills/ship/SKILL.md)" '^---$' '^## Feedback'
o references/interview-lenses.md '^## 4[.] Verify' 'Run a [*][*]pre-mortem[*][*]' "F:$(tpl references/interview-lenses.md)" '^## 5[.] '
assert_match "the Pre-mortem line prints with the §6 digest" \
  "$(between '^## 4[.] Verify' "$REFS/interview-lenses.md" '^## 5[.] ' | join)" "with the digest (§6)"

# --- 3. plan and plan-light: PARK and the ponytail tail ------------------------
for f in skills/plan/SKILL.md skills/plan-light/SKILL.md; do
  PT=$(between '^- [*][*]Ponytail' "$ROOT/$f" '^$' | join)
  assert_eq "$f: a PARK from the ponytail bullet prints the reflection line first" \
    "$(printf '%s\n' "$PT" | grep -cE 'PARK[^.]*prints the reflection line')" "1"
  t=$(tpl "$f")
  assert_eq "$f: the line ends with the ponytail text" "${t##*; }" "ponytail: …"
  assert_match "$f links ponytail-pass Visibility" "$(read_file "$ROOT/$f")" "ponytail-pass.md#visibility)"
done
writers=$(cd "$ROOT" && grep -rlF 'lean already' skills references README.md | sort)
assert_eq "only ponytail-pass.md writes the 'lean already' text" "$writers" "references/ponytail-pass.md"

# --- 4. Triage's panel and ship's resume path run the reflection first --------
P41=$(between '^### 4[.]1 Present the decision panel' "$SKILLS/triage-issue/SKILL.md" '^```')
assert_match "triage 4.1 runs the reflection first" "$P41" "(#pre-finalize-reflection-before-phase-4-user-prompt)"
assert_match "triage 4.1 names the reflection's line" "$P41" "\`Reflection triage:\`"
RES=$(between '^- \[ \] [*][*]Resume detection' "$SKILLS/ship/SKILL.md" '^---$' | join \
  | grep -oE 'All done →[^`]*`Seams:`[^[]*\[post-dispatch\.md\]')
assert_match "ship's all-done resume runs the seam reflection, then post-dispatch" "$RES" "seam reflection"

# --- 5. route.sh owes each skill run its prefixes (#139) ------------------------
. "$ROOT/scripts/route.sh"
EV=$(route_evidence)
assert_eq "route.sh's evidence table has nine endings" "$(printf '%s\n' "$EV" | grep -c .)" "9"
for m in 'triage-issue|Reflection triage:' 'prd-from-grill-me|Pre-mortem:; Reflection 4b:' \
  'prd-to-issues|Reflection 5b:' 'plan|Pre-mortem:; Reflection plan:' \
  'plan-light|Reflection plan-light:' 'ship|Seams:'; do
  s=${m%%|*}
  got=$(printf '%s\n' "$EV" | awk -F'|' -v s="$s" '$1 == s { for (i = 3; i <= NF; i++) print $i }' | LC_ALL=C sort -u \
    | paste -sd';' - | sed 's/;/; /g')
  assert_eq "route.sh: $s owes ${m#*|}" "$got" "${m#*|}"
done
assert_eq "every ending is an edge of the route" \
  "$(comm -23 <(printf '%s\n' "$EV" | awk -F'|' '{ sub(/^next:/, "", $2); print $1, $2 }' | sort -u) <(route_edges | sort -u))" ""
# Each owed prefix lives in the owing skill's SKILL.md, or in the reference
# Inlined-by names for it, which that skill links.
while IFS='|' read -r s _ ps; do
  IFS='|' read -r -a owed <<<"$ps"
  for p in "${owed[@]}"; do
    f=$(printf '%s\n' "$INDEX" | awk -F'\t' -v p="$p" '$2 == p { print $1 }')
    [ "$f" = "skills/$s/SKILL.md" ] || f=$(grep -oF "/${f#references/}" "$SKILLS/$s/SKILL.md" | head -1)
    assert_match "$s owes '$p': its template is in its SKILL.md or a reference it links" "$f" "."
  done
done <<<"$EV"
assert_eq "route.sh owes exactly the prefixes Inlined-by indexes" \
  "$(printf '%s\n' "$EV" | cut -d'|' -f3- | tr '|' '\n' | sort -u)" "$(printf '%s\n' "$INDEX" | cut -f2 | sort -u)"
CE=$(between '^## Evidence lines$' "$CO" '^## ' | join)
assert_nomatch "coordinate keeps no table of owed lines" "$CE" "| Lines owed |"
assert_match "coordinate links route.sh's table" "$CE" "route_evidence"

# --- 6. The decision record ----------------------------------------------------
assert_file "the decision record exists" "$ADR"
VER=$(between '^### Verdict per step' "$ADR" '^##' | grep -E '^\| [0-9]+ \|')
assert_eq "the record gives seven verdicts" "$(printf '%s\n' "$VER" | grep -c .)" "7"
assert_eq "every verdict is 'line'" "$(printf '%s\n' "$VER" | awk -F'|' '{ v = $4; gsub(/ /, "", v) } v != "line"' | grep -c .)" "0"
assert_eq "the verdicts cover exactly the indexed prefixes" \
  "$(printf '%s\n' "$VER" | awk -F'|' '{ p = $5; gsub(/^ *`|` *$/, "", p); print p }' | sort)" \
  "$(printf '%s\n' "$INDEX" | cut -f2 | sort)"

# --- 7. This suite is described and run in tests/README -------------------------
TRD=$(read_file "$HERE/README.md")
assert_match "tests/README describes this suite" "$TRD" "[\`reflection-lines.test.sh\`](reflection-lines.test.sh)"
assert_match "tests/README runs this suite" "$TRD" "bash plugins/stenswf/tests/reflection-lines.test.sh"

# --- footer (append new sections above this line) --------------------------
printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
