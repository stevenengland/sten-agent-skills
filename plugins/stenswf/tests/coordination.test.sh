#!/usr/bin/env bash
# Structural guards for coordinated runs (PRD #53). They pin the contract's
# load-bearing tokens; a green run says it is wired, not that a run behaves.
#
# Run: bash plugins/stenswf/tests/coordination.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/assert.sh"
SK="$ROOT/skills"; COORD="$ROOT/references/coordination.md"; ESC="$ROOT/references/decision-escalation.md"
LENSES="$ROOT/references/interview-lenses.md"; PRD="$SK/prd-from-grill-me/SKILL.md"
REQ='[`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request)'
# has <label> <text> <token>...: every token occurs in the text.
has() { local l=$1 x=$2 t; shift 2; for t; do assert_match "$l: $t" "$x" "$t"; done; }
in_file() { has "${1#"$ROOT"/}" "$(read_file "$1")" "${@:2}"; }

# --- decision-escalation: availability and tiers (#55) ------------------------
has "availability" "$(between '^## Availability' "$ESC" '^### ')" "- **available** —" "- **coordinated** —" \
  "- **unattended** —" "\`STENSWF_COORDINATED\` is non-empty" "OR the
dispatch prompt says it is running coordinated" "**unattended wins**"
has "tiers" "$(between '^### Checkpoint tiers [(]coordinated runs[)]$' "$ESC" '^### ')" \
  "may raise a
checkpoint to the human, never lower it" "| Artifact approval (PRD design, plan) | coordinator |" \
  "| Confirmation of an inference (PRD or triage class, HITL triage table, slice titles) | coordinator |" \
  "| Handover (\"continue into the next skill?\") | none: a \`NEXT_STEP\` line |" \
  "| Business intent that the issue, the PRD or the recorded decisions do not settle (includes the HITL escape hatch) | human |" \
  "| Skill and coordinator disagree | one counter-argument round, then human |" \
  "**Human-tier content outranks the checkpoint's kind.**" "two-agent
agreement"
in_file "$ESC" "| Run available | Run coordinated | Run unattended |"

# --- coordination.md owns the envelope tokens (#55) ---------------------------
in_file "$COORD" "DECISION_NEEDED <run>/C<n>" "Kind:           decision | confirm | approval" \
  "Tier:           coordinator | human" "Side effects:" ".stenswf/_runs/<run>/state.md" \
  "NEXT_STEP: /stenswf:<skill> <args>" "prompt:    <dir>/<name>.prompt.md" "output:    <dir>/<name>.out.md" \
  "agent:     <agent type>" "read_only: true | false" "model:     <hint>" "\`<name>.failed\`" \
  "resumes only when every item" "Coordinator:" "stenswf_config publishIssueComment" "exactly one git writer" \
  "Script paths resolve against the directory of the SKILL.md" "beats a
skill's default tier"
assert_eq "only coordination.md defines the envelope tokens" "$(grep -rlE --include='*.md' "$ROOT" \
  -e 'decision \| confirm \| approval|coordinator \| human|NEXT_STEP: /stenswf:<skill>|read_only: true \| false' \
  -e 'DECISION_NEEDED <run>/C<n>|^(SUBAGENT_REQUEST$|Kind: |Tier: +(coordinator|human))' | grep -vxF "$COORD")" ""

# --- interview-lenses (#55, #57, #60) -----------------------------------------
LT=$(read_file "$LENSES")
assert_nomatch "interview-lenses no longer says Do not override the model" "$LT" "Do not override the model"
has "interview-lenses" "$LT" "Do not choose a
model; pass the run's policy through" "in parallel, in one message" "the message starts with the
code-root line"
has "lens coordinated runs" "$(between '^## Coordinated runs$' "$LENSES" '^## ')" "the coordinator
approves" "For coordinated runs only, this supersedes" "Human-tier content still reaches the human"
has "lens file mode" "$(between '^[*][*]File mode[.][*][*]' "$LENSES" '^## ')" "\`LENS_SUMMARY:\` line" \
  "at most five bullets" "by atomic rename" "\`<name>.failed\`
is a lens that failed"

# --- checkpoint sites (#55, #56, #59): one coordinated line each, attended and
# unattended wording kept. Fields: label|file|start|stop|token...
COORD_LINE='[*][*]Coordinated[*][*] [(]per [[]coordination[]][(]([.][.]/[.][.]/references/)?coordination[.]md[)][)]'
while IFS='|' read -r label f start stop rest; do
  body=$(between "$start" "$ROOT/$f" "$stop"); IFS='|' read -ra toks <<<"$rest"
  assert_eq "$label has exactly one coordinated line" "$(grep -cE "$COORD_LINE" <<<"$body")" "1"
  has "$label" "$body" "${toks[@]}"
done <<'EOF'
PRD class confirmation|skills/prd-from-grill-me/SKILL.md|^2[.] Print a 5-line summary|^3[.] Use |`Kind: confirm`, `Tier: coordinator`
PRD business question|skills/prd-from-grill-me/SKILL.md|^3[.] Interview|^4[.] Sketch|`[business]` question carries `Tier: human`
PRD Step 4a approval|skills/prd-from-grill-me/SKILL.md|^4a[.] |^4b[.] |`Kind: approval`, `Tier: coordinator`|`Tier: human` when approving would settle a human-tier item|Unattended, the approval parks
PRD Step 5 handover|skills/prd-from-grill-me/SKILL.md|^   [*][*]After creating the issue|^---$|NEXT_STEP: /stenswf:prd-to-issues <N>|**HARD STOP.**
triage class confirmation|skills/triage-issue/SKILL.md|^Action by class:|^## Phase 1|`Kind: confirm`|`Tier: coordinator`
triage decision panel|skills/triage-issue/SKILL.md|^## Phase 4|^### 4[.]2|`Kind: confirm`|`Tier: coordinator`|`Side effects:`
triage fan-out handover|skills/triage-issue/SKILL.md|^#### Fan-out path|^### 5[.]7|NEXT_STEP: /stenswf:prd-to-issues <BB_NUM>
triage planning handover|skills/triage-issue/SKILL.md|^## Phase 6|^[*][*]On the next user message|NEXT_STEP: /stenswf:plan-light <SLICE_NUM>|**HARD STOP.** Do not invoke any planner.
plan approval|skills/plan/SKILL.md|^### Interface and behavior interview|^### Design Decisions Log|`Kind: approval`|`Tier: coordinator`
plan-light handover|skills/plan-light/SKILL.md|^Then tell the user:|^---$|NEXT_STEP: /stenswf:ship-light $ARGUMENTS
plan-light HITL gate|skills/plan-light/SKILL.md|^[*][*]HITL gate|^## |runs the hatch
prd-to-issues HITL triage table|skills/prd-to-issues/SKILL.md|^### 3[.]|^### 4[.]|`Kind: confirm`|`Tier: coordinator`
prd-to-issues slice titles|skills/prd-to-issues/SKILL.md|^### 5[.]|^### 5b[.]|`Kind: confirm`|`Tier: coordinator`
ship-light decisions|skills/ship-light/SKILL.md|^[*][*]Decisions[.][*][*]|^## Phase 0|instead of ASK or PARK|PARK when run unattended
ship-light HITL gate|skills/ship-light/SKILL.md|^[*][*]HITL gate|^## |runs the hatch
ship-light ambiguity|skills/ship-light/SKILL.md|^[*][*]Ambiguity handling|^`## Notable assumptions` is NOT|`Kind: decision`|instead of ASK or PARK
ship-light contentious cut|skills/ship-light/SKILL.md|^- [*][*]Scope drift|^- [*][*]Bad-test|`Kind: decision`|instead of ASK or PARK
apply batch gate|skills/apply/prd.md|^Present the grouping|^## Phase 2|`Kind: approval`|`Tier: coordinator`|`Tier: human`|Proceed? (y/N)
apply per-suggestion approval|skills/apply/slice.md|^## Phase 1|^3[.] Persist|`Kind: approval`|`Tier: coordinator`|`Tier: human`
apply final confirmation|skills/apply/slice.md|^## Phase 3|^- After confirmation|`Kind: confirm`|`Tier: coordinator`
apply decisions to persist|skills/apply/decisions-excerpt.md|^## Confirm with the user|^## Commit|`Kind: approval`|`Tier: coordinator`
apply-loop rollback|skills/apply-loop/SKILL.md|^4[.] [*][*]Rollback|^A thread is|`Kind: approval`|`Tier: human`
review drift|references/drift-check.md|^Actions:|^## Check [(]lite|`Kind: decision`|`Tier: coordinator`|`Tier: human`
HITL escape hatch|references/hitl-escape-hatch.md|^## Resolve|^## Commit|`Kind: decision`|`Tier: human`|instead of `AskUserQuestion`|Ask via `AskUserQuestion`, one call per question.
interview-lenses section 4|references/interview-lenses.md|^## 4[.]|^## 5[.]|`Kind: decision`|instead of `AskUserQuestion`
ship task dispatch|skills/ship/dispatch.md|^## 1a[.] |^## Inline execution|never dispatch a task|Each dispatch pastes `stable-prefix.md` **verbatim**
ship refactor pass|skills/ship/post-dispatch.md|^## Phase 2|^## Phase 3|runs inline in this session|only once the pass ran|.report=$r|Runs in a **fresh session**
EOF
has "hitl availability" "$(between '^[*][*]Availability' "$ROOT/references/hitl-escape-hatch.md" '^---')" "Coordinated → the hatch runs"
has "ship review step" "$(between '^## Phase 3' "$SK/ship/post-dispatch.md" '^## Phase 4')" "only once the pass ran" ".report=\$r"
in_file "$ROOT/references/plan-artifact-schemas.md" "\`report\`"
has "coordinated ship" "$(between '^[*][*]Coordinated runs[*][*]' "$SK/ship/SKILL.md" '^$')" "every task inline" \
  "(dispatch.md#inline-execution)" "no per-task worker" "one git writer" "Only read-only passes go through $REQ"

# --- per-skill wiring: run record, git writer, base ref, nested dispatch -----
for f in triage-issue prd-from-grill-me plan plan-light prd-to-issues ship-light apply apply-loop review; do
  in_file "$SK/$f/SKILL.md" "**Coordinated runs**: per [coordination](../../references/coordination.md#run-record-and-resume)"
done
for f in triage-issue plan plan-light prd-from-grill-me; do
  in_file "$SK/$f/SKILL.md" "never switches branches or writes git state" \
    "Coordinated or with a base ref set, it reads code per [Base ref](../../references/coordination.md#base-ref)."
done
for f in triage-issue:Explore plan:"Explore and lens" plan-light:Explore prd-to-issues:Explore \
         review:"thermo and deepening" prd-from-grill-me:"Explore and lens"; do
  in_file "$SK/${f%%:*}/SKILL.md" "Its ${f#*:} passes go through $REQ"
done
for f in triage-issue prd-from-grill-me; do
  in_file "$SK/$f/SKILL.md" "PRD_BASE=\$(bash ../../scripts/base-ref.sh integration_base)"
  assert_nomatch "$f no longer reads @{upstream}" "$(read_file "$SK/$f/SKILL.md")" "@{upstream}"
done
has "PRD phase 0" "$(between '^## Phase 0' "$PRD" '^If [$]ARGUMENTS. is a GitHub issue')" \
  "run_start prd-from-grill-me" "source ../../scripts/run-record.sh" "RUN=<run ID from its prompt>"
in_file "$SK/triage-issue/SKILL.md" "A coordinator may dispatch it." "Dispatch ONE \`Explore\` subagent" \
  "If confirmed, exit; coordinated, write the [triage handoff](../../references/coordination.md#triage-handoff) first." \
  "| \`E-prd\` | Coordinated, write the [triage handoff](../../references/coordination.md#triage-handoff) first." \
  "a bug route
writes no handoff"
in_file "$PRD" "In a coordinated run with \`\$ORIG\` set, a current [triage handoff](../../references/coordination.md#triage-handoff) is this step's orientation: read it and dispatch no Explore."
in_file "$SK/plan/SKILL.md" "Dispatch \`Explore\` subagent (don't read files directly)"
in_file "$SK/review/slice.md" "dispatch a **read-only** thermo subagent"

# --- coordination.md sections (#57, #60, #61, #62) ----------------------------
has "SUBAGENT_REQUEST" "$(between '^## SUBAGENT_REQUEST' "$COORD" '^## ')" "source ../../scripts/dispatch.sh" \
  "DIR=\$(dispatch_dir <N>)" "dispatch_pending \"\$DIR\"" "rm -rf \"\$DIR\"" "<name>.out.md.tmp" \
  "errors, times out or returns nothing" "never under \`.stenswf/\` or the work tree" "one request for all of the site's items"
has "base ref" "$(between '^## Base ref$' "$COORD" '^## ')" "Reads are pinned in a coordinated run or when \`stenswf_config baseRef\` is
non-empty; otherwise the skill reads the working tree" 'READ_SHA=$(base_ref "$RUN") && CODE_ROOT=$(base_tree "$READ_SHA")' \
  "every Explore or lens prompt
starts: \"Code root:" "always
\`integration_base\`"
has "heartbeat" "$(between '^## Heartbeat$' "$COORD" '^## ')" "at each phase boundary" "immediately before each long wait" \
  "bash ../../scripts/heartbeat.sh <N> <role> <run> <skill> <phase> [pid]" "the pid (\`\$!\`)" \
  ".stenswf/<N>/heartbeat/<role>" "<iso8601-utc> <run> <skill> <phase> <pid|->" "progress overdue" \
  "command ended" "| Phase | Guidance cap |" "only the harness's agent status"
has "triage handoff" "$(between '^## Triage handoff$' "$COORD" '^## Decided by coordinator')" \
  "In a coordinated run, on a feature or refactor route" "after it posts any digest comment" \
  ".stenswf/<N>/triage-handoff.md" "writes nothing on a bug route" "Code SHA: <CODE_SHA>" "Intake hash: <HASH>" \
  "## Problem (verified at <CODE_SHA>)" "## Code map" "## History (with SHAs)" "## Invariants" "## Candidate designs" \
  "## Open questions (with proposed answers)" 'CODE_SHA=${READ_SHA:-$(git rev-parse HEAD)}' 'handoff_current <file> "$CODE_SHA" "$HASH"'
while IFS='|' read -r s r w; do
  in_file "$SK/$s/SKILL.md" "**Heartbeat** as \`$r\` per [coordination](../../references/coordination.md#heartbeat) (waits: $w)."
done <<'EOF'
ship|shipper|a task subagent, the suite, `gh pr checks --watch`
ship-light|shipper|the suite, `gh pr checks --watch`
apply|applier|the suite, `gh pr checks --watch`
apply-loop|applier|the suite, `gh pr checks --watch`, the reviewer's next pass
review-loop|reviewer|the review engine pass
plan|planner|Explore and lens subagents
slice-e2e|driver|each dispatched subagent
EOF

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
E2E="$SK/slice-e2e/SKILL.md"
while IFS= read -r line; do
  for s in $FLAGGED; do
    assert_nomatch "no dispatch loads the flagged $s by name: ${line#*SKILLS TO LOAD: }" ", ${line#*SKILLS TO LOAD: },"  ", $s,"
  done
done < <(grep -rh 'SKILLS TO LOAD:' --include='*.md' "$ROOT")
while IFS= read -r line; do has "slice-e2e loads" "$line" tdd brevity; done < <(grep 'SKILLS TO LOAD:' "$E2E")
in_file "$E2E" "READ AND FOLLOW: <SKILLS>/plan-light/SKILL.md" "READ AND FOLLOW: <SKILLS>/ship-light/SKILL.md" \
  "(../../references/coordination.md#path-rule)"
has "flagged workflow skills" "$FLAGGED" plan plan-light ship ship-light slice-e2e triage-issue review apply
CS="$SK/coordinate/SKILL.md"
assert_nomatch "coordinate is model-invocable" "$(sed -n '2,/^---$/p' "$CS")" "disable-model-invocation"
in_file "$CS" "name: coordinate" "You are running coordinated per references/coordination.md." \
  "Working directory: <absolute repo root>" "READ AND FOLLOW: <SKILLS>/<skill>/SKILL.md" "Tier:" "run ID" \
  "replacement worker" "one git writer" "base directory" "(../../references/coordination.md)" \
  "(../../references/coordination.md#heartbeat)" "(../../README.md#four-tracks-at-a-glance)" "#50"
in_file "$ROOT/README.md" '| Coordinated run | `/stenswf:coordinate`'

# --- PRD-mode loops scoped to the PR (#64) ------------------------------------
for loop in review-loop apply-loop; do
  in_file "$SK/$loop/SKILL.md" 'CTX=$(pr_context "$PR") || exit 1' 'STATE=".stenswf/$ISSUE/pr-$PR/loop-state.' \
    'MODE=$(jq -r .mode <<<"$CTX")' '`MODE == bug-brief` → slice mode on each child the PR closes'
  assert_nomatch "$loop no longer resolves a single issue" "$(read_file "$SK/$loop/SKILL.md")" 'resolve_issue "$PR"'
done
in_file "$SK/review-loop/SKILL.md" "[../review/prd.md](../review/prd.md#pr-scope-review-loop)" \
  'pr_merge_base "$(jq -r .base <<<"$CTX")" "$HEAD_SHA"'
in_file "$SK/apply-loop/SKILL.md" "[../apply/prd.md](../apply/prd.md#in-apply-loop)" 'delib_pr_peer_ready "$ISSUE" "$PR"'
has "review PR scope" "$(between '^## PR scope [(]review-loop[)]$' "$SK/review/prd.md" '^## Step 0')" \
  "never \`prd_base_sha..HEAD\`" '"not in this PR"' "is not a finding" "Abandoned slices leave the review" \
  ".parent as \$p | .in_scope | index(\$p)" 'select(.status == "not-in-pr")' "**High**" \
  'select(.status == "delivered" or .status == "proposed")' "parent PRD body" '"slices unknown"'
has "apply in a loop" "$(between '^## In apply-loop$' "$SK/apply/prd.md" '^## Step 0')" "on the PR branch" \
  "no \`prd/<N>-cleanup\` branch or PR" "Skip Step 0" "Phase 3"
in_file "$SK/review/SKILL.md" "(prd.md#pr-scope-review-loop)"
in_file "$ROOT/references/pr-conversation-loop.md" ".stenswf/<issue>/pr-<pr>/loop-state.<role>.json" \
  "Both loops dispatch on \`mode\`"

# --- PRD-scope shipping (#65) -------------------------------------------------
in_file "$ROOT/references/pr-ci-merge.md" 'S=$(stenswf_config prScope) || exit 1' 'T=$(prd_target "$ARGUMENTS")' \
  'prd_pr_close "$PR"' "gh pr create --base \"\$DEFAULT\""
for f in ship/SKILL.md ship-light/SKILL.md ship/post-dispatch.md; do
  in_file "$SK/$f" "(../../references/pr-ci-merge.md#prd-scope)"
done
in_file "$SK/ship/SKILL.md" 'BR="impl/$ARGUMENTS-$SLUG"'
in_file "$SK/ship-light/SKILL.md" 'BR="impl/$ARGUMENTS-$SLUG"' 'UP="origin/$BR"'

# --- decision record and links ------------------------------------------------
ADR="$REPO/docs/stenswf/decisions/2026-12-13-coordinated-runs.md"
in_file "$ADR" "unilateral"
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
