#!/usr/bin/env bash
# Guards the live-check rules (#143): every planning skill links
# references/live-check.md by a link that resolves; the reference calls no
# script, keeps raw output out of artifacts, leaves fresh live queries with
# the owner and never recommends a guessed fact. It cannot show that an
# agent asks only as a last resort; that needs a live run.
#
# Run: bash plugins/stenswf/tests/live-check.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REF="$ROOT/references/live-check.md"

source "$HERE/lib/assert.sh"

assert_file "the live-check reference exists" "$REF"
# One line per file, so a rule wrapped across lines still matches.
FLAT=$(tr '\n' ' ' < "$REF" 2>/dev/null | tr -s ' ')

# --- Each planning skill links the reference, and the link resolves ----------
for s in grill-me prd-from-grill-me plan plan-light wayfinder triage-issue; do
  md="$ROOT/skills/$s/SKILL.md"
  link=$(grep -oE '\]\([^)]*live-check\.md\)' "$md" 2>/dev/null | head -n1 | sed -E 's/^\]\(//; s/\)$//')
  if [ -n "$link" ] && [ -f "$(dirname "$md")/$link" ]; then
    ok "$s links live-check.md"
  else
    fail "$s links live-check.md"
  fi
done

# --- Every relative link in the reference resolves ----------------------------
while IFS= read -r target; do
  path=${target%%#*}
  [ -e "$ROOT/references/$path" ] && ok "reference link resolves: $path" || fail "reference link resolves: $path"
done < <(grep -oE '\]\([^)#][^)]*\)' "$REF" | sed -E 's/^\]\(//; s/\)$//' | grep -v '^https\?:')

# --- The rules ----------------------------------------------------------------
assert_nomatch "the reference calls no plugin script" "$FLAT" "{plugin}"
grep -qiE 'never[^.]*raw output|raw output[^.]*never' <<<"$FLAT" \
  && ok "raw output never goes into artifacts" || fail "raw output never goes into artifacts"
grep -qiE 'fresh[^.]*stays with the owner[^.]*connector' <<<"$FLAT" \
  && ok "a fresh live query stays with the owner, connector or not" \
  || fail "a fresh live query stays with the owner, connector or not"
grep -qi 'best estimate' <<<"$FLAT" \
  && fail "the recommendation never guesses the fact" || ok "the recommendation never guesses the fact"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
