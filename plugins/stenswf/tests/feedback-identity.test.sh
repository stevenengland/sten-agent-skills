#!/usr/bin/env bash
# Every bash block that can log carries its feedback identity in that block.
#
# log-issue.sh tags each entry with STENSWF_SKILL and STENSWF_ISSUE, and writes
# skill "unknown" and no issue when they are unset. Each bash block an agent
# runs is a fresh shell, and an export does not survive into the next one
# (#131: probed in Claude Code, Codex and Copilot CLI). Skills that set the
# identity once, early or in their closing section, therefore logged
# `skill: unknown` entries the boundary ping did not count (#87 review runs).
#
# A block can log when it calls log-issue.sh (anything but --trace),
# hitl_status or extract_acs (scripts/extractors.sh), or delivery.sh's
# delivery_members / delivery_state (they run hitl_status on each slice).
# Such a block must set STENSWF_SKILL and STENSWF_ISSUE before its first
# logging line. In a skill's own files the skill is the skill's name and the
# issue the value its ## Feedback section names; shared references use
# placeholders.
#
# Run: bash plugins/stenswf/tests/feedback-identity.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
. "$HERE/lib/assert.sh"

# "<line>\t<skill>\t<issue>" for each block of $1 that can log: the line of its
# first logging step, and the STENSWF_SKILL / STENSWF_ISSUE values set on or
# before that line inside the block (empty when not set). Comment lines are
# skipped; awk -v rewrites backslash escapes, so a literal "." is "[.]".
logging_blocks() {
  awk '
    function val(name,   s) {
      s = $0
      if (!match(s, name "=[^ ;]+")) return ""
      s = substr(s, RSTART + length(name) + 1, RLENGTH - length(name) - 1)
      gsub(/^"|"$/, "", s); return s }
    /^[[:space:]]*```bash[[:space:]]*$/ { on = 1; sk = ""; is = ""; done = 0; next }
    on && /^[[:space:]]*```[[:space:]]*$/ { on = 0; next }
    !on || done || /^[[:space:]]*#/ { next }
    { v = val("STENSWF_SKILL"); if (v != "") sk = v
      v = val("STENSWF_ISSUE"); if (v != "") is = v }
    (/log-issue[.]sh"/ && !/--trace/) || /(^|[^_[:alnum:]`])(hitl_status|extract_acs) / \
      || /delivery[.]sh" delivery_(members|state)/ {
      printf "%d\t%s\t%s\n", NR, sk, is; done = 1 }' "$1"
}

# The STENSWF_ISSUE value skill directory $1's ## Feedback section names, or
# nothing.
feedback_issue() {
  between '^## Feedback' "$1/SKILL.md" '^## ' | grep -oE 'STENSWF_ISSUE=[^`]*' \
    | head -1 | sed 's/^STENSWF_ISSUE=//'
}

# Every way file $1 logs without its identity; nothing when all is in order.
# $2 is the skill whose file it is (empty for a shared reference), $3 the
# issue value that skill's Feedback section names.
identity_errors() {
  local f=$1 skill=$2 issue=$3 n sk is rel=${1#"$ROOT"/}
  while IFS=$'\t' read -r n sk is; do
    [ -n "$n" ] || continue
    if [ -z "$sk" ]; then echo "$rel:$n logs without STENSWF_SKILL in its block"
    elif [ -n "$skill" ] && [ "$sk" != "$skill" ]; then
      echo "$rel:$n logs as STENSWF_SKILL=$sk, not $skill"
    fi
    if [ -z "$is" ]; then echo "$rel:$n logs without STENSWF_ISSUE in its block"
    elif [ -n "$issue" ] && [ "$is" != "$issue" ]; then
      echo "$rel:$n logs as STENSWF_ISSUE=$is, not the Feedback section's $issue"
    fi
  done < <(logging_blocks "$f")
}

# 1. Every block that can log carries its identity.
found=""
for f in "$ROOT"/references/*.md "$ROOT"/skills/*/*.md; do
  rel=${f#"$ROOT"/}
  [ -n "$(logging_blocks "$f")" ] || continue
  found="$found $rel"
  skill=""; issue=""
  case $rel in
    skills/*) skill=${rel#skills/}; skill=${skill%%/*}
              issue=$(feedback_issue "$ROOT/skills/$skill") ;;
  esac
  assert_eq "$rel: every block that can log sets its identity" \
    "$(identity_errors "$f" "$skill" "$issue")" ""
done

# 2. The scan finds the blocks that log, so a broken pattern cannot pass empty.
for rel in skills/triage-issue/SKILL.md skills/apply/slice.md skills/apply/prd.md \
           skills/plan-light/SKILL.md skills/ship-light/SKILL.md \
           skills/ship/post-dispatch.md skills/review/prd.md \
           references/extractors.md references/feedback-session.md; do
  assert_match "the guard covers $rel" "$found " " $rel "
done

# 3. The guard bites: ship-light without its identity lines fails it.
grep -v 'STENSWF_SKILL=\|STENSWF_ISSUE=' "$ROOT/skills/ship-light/SKILL.md" > stripped.md
assert_match "a logging block without its identity fails the guard" \
  "$(identity_errors stripped.md ship-light '$ARGUMENTS')" "logs without STENSWF_SKILL"

# 4. End to end, the #87 path in a fresh shell: plan-light's HITL block, alone,
#    on a slice whose front-matter contradicts itself. Nothing is exported
#    beforehand (the sandbox unsets every STENSWF_*). The entry carries
#    plan-light and the issue, its summary names the issue, and plan-light's
#    boundary ping counts it.
BLOCK=$(awk '/^```bash$/ { on = 1; b = ""; next }
  on && /^```$/ { on = 0; if (b ~ /hitl_status/) { printf "%s", b; exit } next }
  on { b = b $0 "\n" }' "$ROOT/skills/plan-light/SKILL.md")
BLOCK=${BLOCK//\{plugin\}/$ROOT}
BLOCK=${BLOCK//\$ARGUMENTS/87}
BLOCK=${BLOCK//\/tmp\//$PWD\/}
printf '<!-- stenswf:v1\ntype: slice — AFK\ndisqualifier: hitl-cat3\n-->\n\n## What to build\n\nx\n' \
  > slice-87.md
SINCE=$(date -u +%FT%TZ)
bash -c "$BLOCK" >/dev/null 2>&1
assert_eq "the invalid HITL front-matter is logged as plan-light on #87" \
  "$(tail -qn1 .stenswf/_feedback/*.jsonl 2>/dev/null | jq -c '[.skill, .issue, .category, .summary]')" \
  '["plan-light",87,"contract_violation","hitl contract violated on #87"]'
assert_eq "and plan-light's boundary ping counts it" \
  "$(STENSWF_SKILL=plan-light STENSWF_ISSUE=87 bash "$ROOT/scripts/log-issue.sh" --ping "$SINCE" 2>&1)" \
  "stenswf: 1 workflow issues reported this session — see .stenswf/_feedback/"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
