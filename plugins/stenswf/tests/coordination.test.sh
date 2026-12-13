#!/usr/bin/env bash
# Structural guards for coordinated runs (PRD #53). They pin machine-readable
# contracts only: envelope tokens, config keys, paths, links and forbidden
# patterns. Text is compared with whitespace collapsed, so rewrapping a line
# never fails a guard. A green run says it is wired, not that a run behaves.
#
# Run: bash plugins/stenswf/tests/coordination.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/assert.sh"
SK="$ROOT/skills"; COORD="$ROOT/references/coordination.md"
flat() { printf '%s' "$1" | tr -s '[:space:]' ' '; }
# has <label> <text> <token>...: every token occurs in the text.
has() { local l=$1 x t; x=$(flat "$2"); shift 2; for t; do assert_match "$l: $t" "$x" "$(flat "$t")"; done; }
in_file() { has "${1#"$ROOT"/}" "$(read_file "$1")" "${@:2}"; }

# --- availability values and envelope tokens (#55) ----------------------------
has "availability" "$(between '^## Availability' "$ROOT/references/decision-escalation.md" '^### ')" \
  available coordinated unattended STENSWF_COORDINATED
in_file "$COORD" "DECISION_NEEDED <run>/C<n>" "Kind: decision | confirm | approval" "Tier: coordinator | human" \
  "Side effects:" "SUBAGENT_REQUEST" "prompt: <dir>/<name>.prompt.md" "output: <dir>/<name>.out.md" \
  "agent: <agent type>" "read_only: true | false" "model: <hint>" "<name>.failed" \
  "NEXT_STEP: /stenswf:<skill> <args>" ".stenswf/_runs/<run>/state.md" \
  "stenswf_config publishIssueComment" "stenswf_config baseRef"
assert_eq "only coordination.md defines the envelope tokens" "$(grep -rlE --include='*.md' "$ROOT" \
  -e 'decision \| confirm \| approval|coordinator \| human|NEXT_STEP: /stenswf:<skill>|read_only: true \| false' \
  -e 'DECISION_NEEDED <run>/C<n>|^(SUBAGENT_REQUEST$|Kind: |Tier: +(coordinator|human))' | grep -vxF "$COORD")" ""
assert_nomatch "interview-lenses no longer says Do not override the model" \
  "$(flat "$(read_file "$ROOT/references/interview-lenses.md")")" "Do not override the model"

# --- every checkpoint site carries the coordinated line and its envelope (#56).
# Fields: label|file|start|stop|token...
while IFS='|' read -r label f start stop rest; do
  body=$(flat "$(between "$start" "$ROOT/$f" "$stop")"); IFS='|' read -ra toks <<<"$rest"
  assert_match "$label carries the coordinated line" "$body" "(per [coordination]("
  has "$label" "$body" "${toks[@]}"
done <<'EOF'
PRD class confirmation|skills/prd-from-grill-me/SKILL.md|^2[.] Print a 5-line summary|^3[.] Use |`Kind: confirm`, `Tier: coordinator`
PRD business question|skills/prd-from-grill-me/SKILL.md|^3[.] Interview|^4[.] Sketch|`Tier: human`
PRD Step 4a approval|skills/prd-from-grill-me/SKILL.md|^4a[.] |^4b[.] |`Kind: approval`, `Tier: coordinator`|`Tier: human`
PRD Step 5 handover|skills/prd-from-grill-me/SKILL.md|^   [*][*]After creating the issue|^---$|NEXT_STEP: /stenswf:prd-to-issues <N>
triage class confirmation|skills/triage-issue/SKILL.md|^Action by class:|^## Phase 1|`Kind: confirm`|`Tier: coordinator`
triage decision panel|skills/triage-issue/SKILL.md|^## Phase 4|^### 4[.]2|`Kind: confirm`|`Tier: coordinator`|`Side effects:`
triage fan-out handover|skills/triage-issue/SKILL.md|^#### Fan-out path|^### 5[.]7|NEXT_STEP: /stenswf:prd-to-issues <BB_NUM>
triage planning handover|skills/triage-issue/SKILL.md|^## Phase 6|^[*][*]On the next user message|NEXT_STEP: /stenswf:plan-light <SLICE_NUM>
plan approval|skills/plan/SKILL.md|^### Interface and behavior interview|^### Design Decisions Log|`Kind: approval`|`Tier: coordinator`
plan-light handover|skills/plan-light/SKILL.md|^Then tell the user:|^---$|NEXT_STEP: /stenswf:ship-light $ARGUMENTS
plan-light HITL gate|skills/plan-light/SKILL.md|^[*][*]HITL gate|^## 
prd-to-issues HITL triage table|skills/prd-to-issues/SKILL.md|^### 3[.]|^### 4[.]|`Kind: confirm`|`Tier: coordinator`
prd-to-issues slice titles|skills/prd-to-issues/SKILL.md|^### 5[.]|^### 5b[.]|`Kind: confirm`|`Tier: coordinator`
ship-light decisions|skills/ship-light/SKILL.md|^[*][*]Decisions[.][*][*]|^## Phase 0
ship-light HITL gate|skills/ship-light/SKILL.md|^[*][*]HITL gate|^## 
ship-light ambiguity|skills/ship-light/SKILL.md|^[*][*]Ambiguity handling|^`## Notable assumptions` is NOT|`Kind: decision`
ship-light contentious cut|skills/ship-light/SKILL.md|^- [*][*]Scope drift|^- [*][*]Bad-test|`Kind: decision`
apply batch gate|skills/apply/prd.md|^Present the grouping|^## Phase 2|`Kind: approval`|`Tier: coordinator`|`Tier: human`
apply per-suggestion approval|skills/apply/slice.md|^## Phase 1|^3[.] Persist|`Kind: approval`|`Tier: coordinator`|`Tier: human`
apply final confirmation|skills/apply/slice.md|^## Phase 3|^- After confirmation|`Kind: confirm`|`Tier: coordinator`
apply decisions to persist|skills/apply/decisions-excerpt.md|^## Confirm with the user|^## Commit|`Kind: approval`|`Tier: coordinator`
apply-loop rollback|skills/apply-loop/SKILL.md|^4[.] [*][*]Rollback|^A thread is|`Kind: approval`|`Tier: human`
review drift|references/drift-check.md|^Actions:|^## Check [(]lite|`Kind: decision`|`Tier: coordinator`|`Tier: human`
alternative verification approval|references/behavior-change-signal.md|^### No meaningful automated test|^---$|`Kind: approval`|`Tier: human`
HITL escape hatch|references/hitl-escape-hatch.md|^## Resolve|^## Commit|`Kind: decision`|`Tier: human`
interview-lenses section 4|references/interview-lenses.md|^## 4[.]|^## 5[.]|`Kind: decision`
EOF

# --- read-only skills carry the single-git-writer rule (any wording; the
# behavior is checked by scenarios/coordinated-runs.md); nested passes go
# through the request.
for f in triage-issue plan plan-light prd-from-grill-me; do
  in_file "$SK/$f/SKILL.md" '(../../references/coordination.md#single-git-writer)'
done
for f in triage-issue plan plan-light prd-to-issues review prd-from-grill-me ship; do
  in_file "$SK/$f/SKILL.md" '[`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request)'
done

# Behavior: the stamps decide currency.
. "$ROOT/scripts/extractors.sh"
HW=$(mktemp -d); trap 'rm -rf "$HW"' EXIT
gh() { jq -r "$7" "$HW/issue-$3.json"; }   # gh issue view <n> --json <f> -q <expr>
echo '{"body": "Add X.", "comments": []}' > "$HW/issue-7.json"
H0=$(intake_hash 7)
F="$HW/triage-handoff.md"
printf '# Triage handoff — #7\n\nCode SHA: abc\nIntake hash: %s\n' "$H0" > "$F"
handoff_current "$F" abc "$(intake_hash 7)"; assert_eq "a handoff with both stamps matching is current" "$?" 0
handoff_current "$F" def "$(intake_hash 7)"; assert_eq "a different code SHA makes it stale" "$?" 1
echo '{"body": "Add X and Y.", "comments": []}' > "$HW/issue-7.json"
handoff_current "$F" abc "$(intake_hash 7)"; assert_eq "an edited body makes it stale" "$?" 1
echo '{"body": "Add X.", "comments": [{"author": {"login": "a"}, "body": "Also Z."}]}' > "$HW/issue-7.json"
handoff_current "$F" abc "$(intake_hash 7)"; assert_eq "a new comment makes it stale" "$?" 1
handoff_current "$HW/none.md" abc "$H0"; assert_eq "no file is not current" "$?" 1
unset -f gh

# --- path rule and the coordinate skill (#58) ---------------------------------
# ../../scripts/X names the plugin's scripts, a bare scripts/X the skill's own.
bad=""
while IFS=: read -r f p; do
  case $p in ../../scripts/*) t="$ROOT/scripts/${p#../../scripts/}" ;;
             *) t="$(sed 's|^\(skills/[^/]*\)/.*|\1|' <<<"${f#"$ROOT"/}")"; t="$ROOT/$t/${p#* }" ;; esac
  [ -e "$t" ] || bad="$bad ${f#"$ROOT"/}:$p"
done < <(grep -rHoE '[.][.]/[.][.]/scripts/[A-Za-z0-9_.-]+' --include='*.md' "$ROOT"
         grep -rHoE '(bash|source) scripts/[A-Za-z0-9_.-]+' --include='*.md' "$SK")
assert_eq "every script a snippet names exists" "$bad" ""
assert_eq "no snippet uses STENSWF_ROOT or CLAUDE_PLUGIN_ROOT" "$(grep -rlE 'STENSWF_ROOT|CLAUDE_PLUGIN_ROOT' --include='*.md' "$ROOT")" ""

# A flagged skill is read by path, never loaded by name.
FLAGGED=$(grep -l '^disable-model-invocation: true' "$SK"/*/SKILL.md | xargs -n1 dirname | xargs -n1 basename)
while IFS= read -r line; do
  for s in $FLAGGED; do
    assert_nomatch "no dispatch loads the flagged $s by name: ${line#*SKILLS TO LOAD: }" ", ${line#*SKILLS TO LOAD: },"  ", $s,"
  done
done < <(grep -rh 'SKILLS TO LOAD:' --include='*.md' "$ROOT")
assert_file "the coordinate skill exists" "$SK/coordinate/SKILL.md"
assert_nomatch "coordinate is model-invocable" "$(sed -n '2,/^---$/p' "$SK/coordinate/SKILL.md")" "disable-model-invocation"

# --- PRD-mode loops: coverage is the PR's diff, the gate needs the parent (#64).
for loop in review-loop apply-loop; do
  in_file "$SK/$loop/SKILL.md" 'STATE=".stenswf/$ISSUE/pr-$PR/loop-state.'
done
in_file "$SK/review-loop/SKILL.md" 'pr_merge_base "$(jq -r .base <<<"$CTX")" "$HEAD_SHA"'
has "review PR scope" "$(between '^## PR scope [(]review-loop[)]$' "$SK/review/prd.md" '^## Step 0')" \
  "never \`prd_base_sha..HEAD\`" '"not in this PR"' ".parent as \$p | .in_scope | index(\$p)" 'select(.status == "not-in-pr")'
in_file "$ROOT/references/pr-ci-merge.md" 'stenswf_config prScope'

# --- links --------------------------------------------------------------------
ADR="$REPO/docs/stenswf/decisions/2026-12-13-coordinated-runs.md"
# Every relative link resolves, anchors included (GitHub heading slugs).
anchors() { awk '/^```/ { c = !c } !c && /^#+ /' "$1" | sed -E 's/^#+ +//; s/`//g; s/[[:space:]]+$//' \
  | LC_ALL=C sed -E 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/; s/[^a-z0-9 _-]//g; s/ /-/g'; }
bad=""
while IFS= read -r f; do
  while IFS= read -r link; do
    p=${link%%#*}; a=${link#"$p"}; a=${a#\#}; t=$(dirname "$f")/$p; [ -n "$p" ] || t=$f
    [ -e "$t" ] && { [ -z "$a" ] || [ -d "$t" ] || anchors "$t" | grep -qxF -- "$a"; } || bad="$bad ${f#"$REPO"/}:$link"
  done < <(grep -oE '\]\([^) :{}]*[.#][^) :{}]*\)' "$f" | sed 's/^](//; s/)$//' | sort -u)
done < <(find "$ROOT" -name '*.md'; echo "$ADR")
assert_eq "every relative link and anchor resolves" "$bad" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
