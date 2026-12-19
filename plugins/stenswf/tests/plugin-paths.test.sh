#!/usr/bin/env bash
# Script calls name the plugin root as {plugin} (#127,
# references/paths.md): no skill or reference calls a script by a path
# relative to the skill directory, every {plugin} path exists, and every
# SKILL.md that runs a script, itself or through a reference it links,
# opens with the one Paths header.
#
# Run: bash plugins/stenswf/tests/plugin-paths.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
PATHS="$ROOT/references/paths.md"

# Agent-facing text: skills, their references, the shared references, the
# README and the harness manual. Recorded transcripts under tests/scenarios/
# are history, never rewritten.
agent_md() {
  find "$ROOT/skills" "$ROOT/references" -name '*.md'
  printf '%s\n' "$ROOT/README.md" "$ROOT/tests/harness/MANUAL.md"
}

# Relative script calls in stdin, one "<line>: <text>" each. Markdown links
# are reads, not calls, so a link's text and target are dropped first.
relative_calls() {
  sed -E 's/\[[^]]*\]\([^)]*\)//g' | grep -nE \
    -e '(^|[^A-Za-z0-9_./}-])(\.\./)+([A-Za-z0-9_-]+/)?scripts/' \
    -e '(^|[^A-Za-z0-9_./-])(bash|source|sh|\.)[[:space:]]+scripts/'
}

# --- the detector catches each relative form, and spares links and {plugin} --
for bad in 'bash ../../scripts/config.sh prScope' 'source ../../scripts/extractors.sh' \
  'bash ../visual-pr/scripts/pr-body.sh pr 1' 'bash scripts/plan-self-review.sh 1' \
  'X=$(bash ../../scripts/config.sh ciMode)' '(`../../scripts/pr-threads.sh`)'; do
  assert_match "the detector flags: $bad" "$(printf '%s\n' "$bad" | relative_calls)" "1:"
done
for good in 'bash {plugin}/scripts/config.sh prScope' 'source {plugin}/scripts/extractors.sh' \
  'bash {plugin}/skills/visual-pr/scripts/pr-body.sh pr 1' \
  'see [scripts/park.sh](../scripts/park.sh)' '[../../scripts/pr-threads.sh](../../scripts/pr-threads.sh)'; do
  assert_eq "the detector spares: $good" "$(printf '%s\n' "$good" | relative_calls)" ""
done

# --- no relative script call -------------------------------------------------
bad=""
while IFS= read -r f; do
  hits=$(relative_calls < "$f") && bad="$bad"$'\n'"${f#"$ROOT"/}:"$'\n'"$hits"
done < <(agent_md)
assert_eq "no skill or reference calls a script by a relative path" "$bad" ""
assert_eq "CLAUDE.md's script rule names {plugin}" \
  "$(grep -c '{plugin}/scripts/' "$REPO/CLAUDE.md")" "1"
assert_nomatch "CLAUDE.md no longer resolves scripts against the skill directory" \
  "$(cat "$REPO/CLAUDE.md")" "relative to the skill's directory"

# --- every {plugin} path exists ----------------------------------------------
missing=""
while IFS=: read -r f p; do
  [ -e "$ROOT/${p#'{plugin}/'}" ] || missing="$missing ${f#"$ROOT"/}:$p"
done < <(agent_md | xargs grep -HoE '\{plugin\}/(scripts|skills|references)/[A-Za-z0-9_./-]*[A-Za-z0-9_]' 2>/dev/null \
  | grep -vE ':\{plugin\}/skills/[a-z-]+/SKILL\.md$|<|\{plugin\}/skills/$')
assert_eq "every {plugin} path names a plugin file" "$missing" ""

# --- the Paths header ----------------------------------------------------------
HEADER=$(awk '/^```text$/ { on = 1; next } on && /^```$/ { exit } on { print }' "$PATHS")
assert_match "paths.md holds the header" "$HEADER" '**Paths:** `{plugin}` in a command is the folder two levels above this SKILL.md'
assert_file "the header's link resolves from a skill directory" "$ROOT/skills/plan/../../references/paths.md"
assert_eq "the header is one line" "$(printf '%s\n' "$HEADER" | wc -l | tr -d ' ')" "1"

calls() { grep -qE '\{plugin\}/[^[:space:]`]*\.sh' "$1" 2>/dev/null; }
# Files a markdown file links directly, resolved and inside the plugin.
linked() {
  local d; d=$(dirname -- "$1")
  grep -oE '\]\([^)#[:space:]]+\.md' "$1" | sed 's/^](//' | while IFS= read -r t; do
    t=$(CDPATH= cd -- "$d/$(dirname -- "$t")" 2>/dev/null && pwd)/$(basename -- "$t")
    case $t in "$ROOT"/*) [ -f "$t" ] && printf '%s\n' "$t" ;; esac
  done
}
# The first non-blank line after the front matter.
first_line() { awk 'NR == 1 && /^---$/ { fm = 1; next } fm && /^---$/ { fm = 0; next }
  fm { next } /[^[:space:]]/ { print; exit }' "$1"; }

needing=0
for s in "$ROOT"/skills/*/SKILL.md; do
  n=${s#"$ROOT"/}; need=""
  calls "$s" && need="its own text"
  if [ -z "$need" ]; then
    while IFS= read -r t; do calls "$t" && { need=${t#"$ROOT"/}; break; }; done < <(linked "$s")
  fi
  if [ -n "$need" ]; then
    needing=$((needing + 1))
    assert_eq "$n opens with the Paths header (calls in $need)" "$(first_line "$s")" "$HEADER"
  fi
  assert_eq "$n carries any Paths line only as the identical header" \
    "$(grep '^\*\*Paths:\*\*' "$s" | grep -vxF "$HEADER")" ""
done
[ "$needing" -gt 10 ] && ok "the header check found the skills that run scripts ($needing)" \
  || fail "the header check found only $needing skills that run scripts"

# --- the path rule and coordinated briefs ------------------------------------
assert_match "coordination.md's path rule links paths.md" \
  "$(between '^## Path rule' "$ROOT/references/coordination.md" '^## Base ref')" "(paths.md)"
BRIEF=$(between '^## Brief' "$ROOT/skills/coordinate/SKILL.md" '^## ')
assert_match "the coordinate brief names files under {plugin}" "$BRIEF" "READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md"
assert_eq "no file spells the plugin root <PLUGIN>" \
  "$(grep -rl '<PLUGIN>' "$ROOT/skills" "$ROOT/references" "$ROOT/tests/harness")" ""
assert_match "paths.md records ship's pasted prefix as the exception" "$(cat "$PATHS")" "stable-prefix.md"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
