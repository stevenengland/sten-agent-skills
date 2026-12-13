#!/usr/bin/env bash
# Structural guards for coordinated runs (PRD #53): decision-escalation's
# three availability values and tier table, the coordination reference as the
# only definition of the envelope tokens, interview-lenses' coordinated
# wording, and prd-from-grill-me's coordinated checkpoints. Like the other
# structural suites it pins load-bearing tokens only; a green run says the
# contract is wired, not that a live coordinated run behaves.
#
# Run: bash plugins/stenswf/tests/coordination.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
REPO=$(CDPATH= cd -- "$ROOT/../.." && pwd)
. "$HERE/lib/assert.sh"

COORD="$ROOT/references/coordination.md"
ESC="$ROOT/references/decision-escalation.md"
LENSES="$ROOT/references/interview-lenses.md"
PRD="$ROOT/skills/prd-from-grill-me/SKILL.md"
ADR="$REPO/docs/stenswf/decisions/2026-12-13-coordinated-runs.md"
CT=$(read_file "$COORD")

# --- decision-escalation: availability and tiers ------------------------------
AVAIL=$(between '^## Availability' "$ESC" '^### ')
for v in available coordinated unattended; do
  assert_match "availability names the value $v" "$AVAIL" "- **$v** —"
done
assert_match "coordinated is signalled by STENSWF_COORDINATED" "$AVAIL" "\`STENSWF_COORDINATED\` is non-empty"
assert_match "coordinated is signalled by the dispatch prompt" "$AVAIL" "OR the
dispatch prompt says it is running coordinated"
assert_match "unattended wins over coordinated" "$AVAIL" "**unattended wins**"
TIERS=$(between '^### Checkpoint tiers [(]coordinated runs[)]$' "$ESC" '^### ')
assert_match "the coordinator may raise a tier, never lower it" "$TIERS" "may raise a
checkpoint to the human, never lower it"
for row in "| Artifact approval (PRD design, plan) | coordinator |" \
           "| Confirmation of an inference (PRD or triage class, HITL triage table, slice titles) | coordinator |" \
           "| Handover (\"continue into the next skill?\") | none: a \`NEXT_STEP\` line |" \
           "| Business intent that the issue, the PRD or the recorded decisions do not settle (includes the HITL escape hatch) | human |" \
           "| Skill and coordinator disagree | one counter-argument round, then human |"; do
  assert_match "the tier table has: $row" "$TIERS" "$row"
done
assert_match "human-tier content outranks the checkpoint kind" "$TIERS" "**Human-tier content outranks the checkpoint's kind.**"
assert_match "a coordinator answer is a two-agent agreement" "$TIERS" "two-agent
agreement"
assert_match "the outcomes table has a coordinated column" "$(read_file "$ESC")" "| Run available | Run coordinated | Run unattended |"

# --- coordination.md owns the mechanics ----------------------------------------
assert_file "the coordination reference exists" "$COORD"
for h in "## DECISION_NEEDED in a coordinated run" "## Run record and resume" "## Decided by coordinator" \
         "## NEXT_STEP" "## SUBAGENT_REQUEST" "## Path rule" "## Single git writer" "## Model precedence"; do
  assert_match "coordination.md has $h" "$CT" "$h"
done
for t in "DECISION_NEEDED <run>/C<n>" "Kind:           decision | confirm | approval" \
         "Tier:           coordinator | human" "Side effects:" ".stenswf/_runs/<run>/state.md" \
         "NEXT_STEP: /stenswf:<skill> <args>" "prompt:    <dir>/<name>.prompt.md" \
         "output:    <dir>/<name>.out.md" "agent:     <agent type>" "read_only: true | false" \
         "model:     <hint>" "\`<name>.failed\`" "resumes only when every item" \
         "Coordinator:" "stenswf_config publishIssueComment" "exactly one git writer"; do
  assert_match "coordination.md defines: $t" "$CT" "$t"
done
assert_match "the path rule resolves scripts against the SKILL.md" "$CT" "Script paths resolve against the directory of the SKILL.md"
assert_match "a run policy beats a skill's default model" "$CT" "beats a
skill's default tier"

# Token definitions live in coordination.md only.
for def in "decision | confirm | approval" "coordinator | human" "NEXT_STEP: /stenswf:<skill>" \
           "read_only: true | false" "DECISION_NEEDED <run>/C<n>"; do
  hits=$(grep -rlF --include='*.md' -- "$def" "$ROOT" | grep -v "^$COORD$" | sed "s|^$ROOT/||" | tr '\n' ' ')
  assert_eq "only coordination.md defines '$def'" "$hits" ""
done
assert_eq "no other file restates an envelope line" "$(grep -rlE --include='*.md' \
  '^(SUBAGENT_REQUEST$|Kind: |Tier: +(coordinator|human))' "$ROOT" | grep -v "^$COORD$")" ""

# --- interview-lenses ------------------------------------------------------------
LT=$(read_file "$LENSES")
assert_nomatch "interview-lenses no longer says Do not override the model" "$LT" "Do not override the model"
assert_match "interview-lenses passes the run's model policy through" "$LT" "Do not choose a
model; pass the run's policy through"
CO=$(between '^## Coordinated runs$' "$LENSES" '^## ')
assert_match "the coordinator approves in a coordinated run" "$CO" "the coordinator
approves"
assert_match "the supersession is for coordinated runs only" "$CO" "For coordinated runs only, this supersedes"
assert_match "human-tier content still reaches the human" "$CO" "Human-tier content still reaches the human"
FM=$(between '^[*][*]File mode[.][*][*]' "$LENSES" '^## ')
assert_match "a file-mode lens returns its LENS_SUMMARY line" "$FM" "\`LENS_SUMMARY:\` line"
assert_match "a file-mode lens returns at most five bullets" "$FM" "at most five bullets"

# --- prd-from-grill-me: the tracer bullet --------------------------------------
P0=$(between '^## Phase 0' "$PRD" '^If [$]ARGUMENTS. is a GitHub issue')
assert_match "the run record opens before any issue exists" "$P0" "run_start prd-from-grill-me"
assert_match "the run record sources run-record.sh" "$P0" "source ../../scripts/run-record.sh"
assert_match "a replacement worker takes the run ID from its prompt" "$P0" "RUN=<run ID from its prompt>"
CONFIRM=$(between '^2[.] Print a 5-line summary' "$PRD" '^3[.] Use ')
STEP3=$(between '^3[.] Interview' "$PRD" '^4[.] Sketch')
STEP4A=$(between '^4a[.] ' "$PRD" '^4b[.] ')
STOP=$(between '^   [*][*]After creating the issue' "$PRD" '^---$')
assert_match "the class confirmation is Kind: confirm" "$CONFIRM" "\`Kind: confirm\`, \`Tier: coordinator\`"
assert_match "a business question is Tier: human" "$STEP3" "\`[business]\` question carries \`Tier: human\`"
assert_match "the Step 4a approval is Kind: approval" "$STEP4A" "\`Kind: approval\`, \`Tier: coordinator\`"
assert_match "the Step 4a approval goes human when it settles a human-tier item" "$STEP4A" "\`Tier: human\` when approving would settle a human-tier item"
assert_match "the Step 5 handover ends with NEXT_STEP" "$STOP" "NEXT_STEP: /stenswf:prd-to-issues <N>"
for site in CONFIRM STEP3 STEP4A STOP; do
  n=$(grep -c '[*][*]Coordinated[*][*] (per \[coordination\](../../references/coordination.md))' <<<"${!site}")
  assert_eq "the $site site has exactly one coordinated line" "$n" "1"
done
assert_match "attended Step 5 still stops" "$STOP" "**HARD STOP.**"
assert_match "unattended Step 4a still parks" "$STEP4A" "Unattended, the approval parks"

# --- checkpoint sites in the other skills (#56) -----------------------------
SK="$ROOT/skills"
COORD_LINE='[*][*]Coordinated[*][*] [(]per [[]coordination[]][(]([.][.]/[.][.]/references/)?coordination[.]md[)][)]'
# site <label> <file> <start-regex> <stop-regex> <token>... : exactly one
# coordinated line in the section, carrying every token.
site() {
  local label=$1 body n t; body=$(between "$3" "$2" "$4"); shift 4
  n=$(grep -cE "$COORD_LINE" <<<"$body")
  assert_eq "$label has exactly one coordinated line" "$n" "1"
  for t; do assert_match "$label carries $t" "$body" "$t"; done
}
T="$SK/triage-issue/SKILL.md"
site "triage class confirmation" "$T" '^Action by class:' '^## Phase 1' "\`Kind: confirm\`" "\`Tier: coordinator\`"
site "triage decision panel" "$T" '^## Phase 4' '^### 4[.]2' "\`Kind: confirm\`" "\`Tier: coordinator\`" "\`Side effects:\`"
site "triage fan-out handover" "$T" '^#### Fan-out path' '^### 5[.]7' "NEXT_STEP: /stenswf:prd-to-issues <BB_NUM>"
site "triage planning handover" "$T" '^## Phase 6' '^[*][*]On the next user message' "NEXT_STEP: /stenswf:plan-light <SLICE_NUM>"
site "plan approval" "$SK/plan/SKILL.md" '^### Interface and behavior interview' '^### Design Decisions Log' "\`Kind: approval\`" "\`Tier: coordinator\`"
PL="$SK/plan-light/SKILL.md"
site "plan-light handover" "$PL" '^Then tell the user:' '^---$' "NEXT_STEP: /stenswf:ship-light \$ARGUMENTS"
site "plan-light HITL gate" "$PL" '^[*][*]HITL gate' '^## ' "runs the hatch"
PI="$SK/prd-to-issues/SKILL.md"
site "prd-to-issues HITL triage table" "$PI" '^### 3[.]' '^### 4[.]' "\`Kind: confirm\`" "\`Tier: coordinator\`"
site "prd-to-issues slice titles" "$PI" '^### 5[.]' '^### 5b[.]' "\`Kind: confirm\`" "\`Tier: coordinator\`"
SL="$SK/ship-light/SKILL.md"
site "ship-light decisions" "$SL" '^[*][*]Decisions[.][*][*]' '^## Phase 0' "instead of ASK or PARK"
site "ship-light HITL gate" "$SL" '^[*][*]HITL gate' '^## ' "runs the hatch"
site "ship-light ambiguity" "$SL" '^[*][*]Ambiguity handling' '^`## Notable assumptions` is NOT' "\`Kind: decision\`" "instead of ASK or PARK"
site "ship-light contentious cut" "$SL" '^- [*][*]Scope drift' '^- [*][*]Bad-test' "\`Kind: decision\`" "instead of ASK or PARK"
site "apply batch gate" "$SK/apply/prd.md" '^Present the grouping' '^## Phase 2' "\`Kind: approval\`" "\`Tier: coordinator\`" "\`Tier: human\`"
site "apply per-suggestion approval" "$SK/apply/slice.md" '^## Phase 1' '^3[.] Persist' "\`Kind: approval\`" "\`Tier: coordinator\`" "\`Tier: human\`"
site "apply final confirmation" "$SK/apply/slice.md" '^## Phase 3' '^- After confirmation' "\`Kind: confirm\`" "\`Tier: coordinator\`"
site "apply decisions to persist" "$SK/apply/decisions-excerpt.md" '^## Confirm with the user' '^## Commit' "\`Kind: approval\`" "\`Tier: coordinator\`"
site "apply-loop rollback" "$SK/apply-loop/SKILL.md" '^4[.] [*][*]Rollback' '^A thread is' "\`Kind: approval\`" "\`Tier: human\`"
site "review drift" "$ROOT/references/drift-check.md" '^Actions:' '^## Check [(]lite' "\`Kind: decision\`" "\`Tier: coordinator\`" "\`Tier: human\`"
HH="$ROOT/references/hitl-escape-hatch.md"
site "HITL escape hatch" "$HH" '^## Resolve' '^## Commit' "\`Kind: decision\`" "\`Tier: human\`" "instead of \`AskUserQuestion\`"
assert_match "the HITL escape hatch runs in a coordinated run" "$(between '^[*][*]Availability' "$HH" '^---')" "Coordinated → the hatch runs"
site "interview-lenses section 4" "$LENSES" '^## 4[.]' '^## 5[.]' "\`Kind: decision\`" "instead of \`AskUserQuestion\`"

# Attended and unattended wording stays.
assert_match "triage still hard-stops" "$(read_file "$T")" "**HARD STOP.** Do not invoke any planner."
assert_match "apply still asks Proceed? (y/N)" "$(read_file "$SK/apply/prd.md")" "Proceed? (y/N)"
assert_match "the hatch still asks via AskUserQuestion" "$(read_file "$HH")" "Ask via \`AskUserQuestion\`, one call per question."
assert_match "ship-light still parks unattended" "$(read_file "$SL")" "PARK when run unattended"

# Every coordinated skill opens the run record and returns the digest.
for f in triage-issue/SKILL.md plan/SKILL.md plan-light/SKILL.md prd-to-issues/SKILL.md ship-light/SKILL.md \
         apply/SKILL.md apply-loop/SKILL.md review/SKILL.md; do
  CR=$(between '^[*][*]Coordinated runs[*][*]' "$SK/$f" '^$')
  for t in "(../../references/coordination.md)" "run_start" "\`Tier: human\` whenever" "\`Decided by coordinator\`"; do
    assert_match "$f coordinated runs: $t" "$CR" "$t"
  done
done
for f in triage-issue plan plan-light prd-from-grill-me; do
  assert_match "$f never writes git state" "$(read_file "$SK/$f/SKILL.md")" "never switches branches or writes git state"
done
assert_match "a coordinator may dispatch triage-issue" "$(read_file "$T")" "A coordinator may dispatch it."

# --- nested dispatch through SUBAGENT_REQUEST (#57) ----------------------------
SR=$(between '^## SUBAGENT_REQUEST' "$COORD" '^## ')
for t in "source ../../scripts/dispatch.sh" "DIR=\$(dispatch_dir <N>)" "dispatch_pending \"\$DIR\"" \
         "rm -rf \"\$DIR\"" "<name>.out.md.tmp" "errors, times out or returns nothing" \
         "never under \`.stenswf/\` or the work tree" "one request for all of the site's items"; do
  assert_match "SUBAGENT_REQUEST carries: $t" "$SR" "$t"
done
REQ='[`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request)'
for f in triage-issue/SKILL.md:Explore plan/SKILL.md:"Explore and lens" plan-light/SKILL.md:Explore \
         prd-to-issues/SKILL.md:Explore review/SKILL.md:"thermo and deepening"; do
  CR=$(between '^[*][*]Coordinated runs[*][*]' "$SK/${f%%:*}" '^$')
  assert_match "${f%%:*} sends its ${f#*:} passes through SUBAGENT_REQUEST" "$CR" "Its ${f#*:} passes go through $REQ"
done
assert_match "prd-from-grill-me sends its Explore and lens passes through SUBAGENT_REQUEST" "$P0" \
  "Its Explore and lens passes go through $REQ"
FM=$(between '^[*][*]File mode[.][*][*]' "$LENSES" '^## ')
assert_match "a file-mode lens publishes by atomic rename" "$FM" "by atomic rename"
assert_match "a .failed lens is a failed lens" "$FM" "\`<name>.failed\`
is a lens that failed"
# Top-level runs dispatch inline exactly as before.
assert_match "plan still dispatches Explore inline" "$(read_file "$SK/plan/SKILL.md")" "Dispatch \`Explore\` subagent (don't read files directly)"
assert_match "triage still dispatches Explore inline" "$(read_file "$T")" "Dispatch ONE \`Explore\` subagent"
assert_match "lenses still dispatch in one message" "$LT" "in parallel, in one message"
assert_match "review still dispatches thermo inline" "$(read_file "$SK/review/slice.md")" "dispatch a **read-only** thermo subagent"

# --- path rule and the coordinate skill (#58) -----------------------------------
# Script paths resolve against the skill directory: ../../scripts/X names the
# plugin's scripts, a bare scripts/X the skill's own.
bad=""
while IFS=: read -r f p; do
  case $p in ../../scripts/*) t="$ROOT/scripts/${p#../../scripts/}" ;;
             *) t="$(sed 's|^\(skills/[^/]*\)/.*|\1|' <<<"${f#"$ROOT"/}")"; t="$ROOT/$t/${p#* }" ;; esac
  [ -e "$t" ] || bad="$bad ${f#"$ROOT"/}:$p"
done < <(grep -rHoE '[.][.]/[.][.]/scripts/[A-Za-z0-9_.-]+' --include='*.md' "$ROOT"
         grep -rHoE '(bash|source) scripts/[A-Za-z0-9_.-]+' --include='*.md' "$SK")
assert_eq "every script a snippet names exists" "$bad" ""
assert_eq "no snippet uses STENSWF_ROOT or CLAUDE_PLUGIN_ROOT" \
  "$(grep -rlE 'STENSWF_ROOT|CLAUDE_PLUGIN_ROOT' --include='*.md' "$ROOT" | sed "s|^$ROOT/||" | tr '\n' ' ')" ""

# A flagged skill is read by path, never loaded by name.
FLAGGED=$(grep -l '^disable-model-invocation: true' "$SK"/*/SKILL.md | xargs -n1 dirname | xargs -n1 basename)
E2E="$SK/slice-e2e/SKILL.md"
while IFS= read -r line; do
  for s in $FLAGGED; do
    assert_nomatch "no dispatch loads the flagged $s by name: ${line#*SKILLS TO LOAD: }" ", ${line#*SKILLS TO LOAD: },"  ", $s,"
  done
done < <(grep -rh 'SKILLS TO LOAD:' --include='*.md' "$ROOT")
while IFS= read -r line; do
  for s in tdd brevity; do assert_match "slice-e2e keeps $s in: $line" "$line" "$s"; done
done < <(grep 'SKILLS TO LOAD:' "$E2E")
for s in plan-light ship-light; do
  assert_match "slice-e2e has its worker read $s by absolute path" "$(read_file "$E2E")" "READ AND FOLLOW: <SKILLS>/$s/SKILL.md"
done
assert_match "slice-e2e says where <SKILLS> comes from" "$(read_file "$E2E")" "(../../references/coordination.md#path-rule)"
for s in plan plan-light ship ship-light slice-e2e triage-issue review apply; do
  assert_match "workflow skill $s keeps disable-model-invocation" "$FLAGGED" "$s"
done

# The coordinate entry skill.
CS="$SK/coordinate/SKILL.md"
assert_file "the coordinate skill exists" "$CS"
CB=$(read_file "$CS")
assert_nomatch "coordinate is model-invocable" "$(sed -n '2,/^---$/p' "$CS")" "disable-model-invocation"
for t in "name: coordinate" "You are running coordinated per references/coordination.md." \
         "Working directory: <absolute repo root>" "READ AND FOLLOW: <SKILLS>/<skill>/SKILL.md" "Tier:" "run ID" "replacement worker" \
         "one git writer" "base directory" "(../../references/coordination.md)" \
         "(../../README.md#four-tracks-at-a-glance)" "#50"; do
  assert_match "coordinate carries: $t" "$CB" "$t"
done
RM=$(read_file "$ROOT/README.md")
assert_match "README lists the coordinate skill" "$RM" "/stenswf:coordinate"
assert_match "README routes coordinated runs to coordinate" "$RM" '| Coordinated run | `/stenswf:coordinate`'

# --- coordinated ship works inline (#59) ------------------------------------------
SH="$SK/ship"
CR=$(between '^[*][*]Coordinated runs[*][*]' "$SH/SKILL.md" '^$')
for t in "(../../references/coordination.md)" "every task inline" "(dispatch.md#inline-execution)" \
         "no per-task worker" "one git writer" "Only read-only passes go through $REQ"; do
  assert_match "coordinated ship: $t" "$CR" "$t"
done
D1A=$(between '^## 1a[.] ' "$SH/dispatch.md" '^## Inline execution')
assert_eq "dispatch 1a has exactly one coordinated line" "$(grep -cE "$COORD_LINE" <<<"$D1A")" "1"
assert_match "a coordinated task never gets a worker" "$D1A" "never dispatch a task"
P2=$(between '^## Phase 2' "$SH/post-dispatch.md" '^## Phase 3')
P3=$(between '^## Phase 3' "$SH/post-dispatch.md" '^## Phase 4')
assert_eq "the refactor pass has exactly one coordinated line" "$(grep -cE "$COORD_LINE" <<<"$P2")" "1"
assert_match "a coordinated refactor pass runs inline" "$P2" "runs inline in this session"
for p in P2 P3; do
  assert_match "$p marks its manifest entry done only once it ran" "${!p}" "only once the pass ran"
  assert_match "$p records the report when no commit holds it" "${!p}" ".report=\$r"
done
assert_match "the manifest schema documents report" "$(read_file "$ROOT/references/plan-artifact-schemas.md")" "\`report\`"
# Top-level ship still dispatches one worker per task.
assert_match "top-level ship still dispatches per task" "$D1A" "Each dispatch pastes \`stable-prefix.md\` **verbatim**"
assert_match "top-level refactor pass still runs fresh" "$P2" "Runs in a **fresh session**"
assert_match "README says coordinated ship works inline" "$(read_file "$ROOT/README.md")" "A coordinated \`ship\` works every task inline"

# --- base ref: pinned reads and the integration base ------------------------------
BR=$(between '^## Base ref$' "$COORD" '^## ')
assert_match "reads are pinned only when coordinated or baseRef is set" "$BR" "Reads are pinned in a coordinated run or when \`stenswf_config baseRef\` is
non-empty; otherwise the skill reads the working tree"
assert_match "the parent resolves the read SHA once and snapshots it" "$BR" 'READ_SHA=$(base_ref) && CODE_ROOT=$(base_tree "$READ_SHA")'
assert_match "every Explore or lens prompt names the code root" "$BR" "every Explore or lens prompt
starts: \"Code root:"
assert_match "the PRD base is the integration base, never the read SHA" "$BR" "always
\`integration_base\`"
for s in triage-issue prd-from-grill-me plan plan-light; do
  assert_match "$s reads code per the base ref" "$(read_file "$SK/$s/SKILL.md")" \
    "Coordinated or with a base ref set, it reads code per [Base ref](../../references/coordination.md#base-ref)."
done
for s in triage-issue prd-from-grill-me; do
  T=$(read_file "$SK/$s/SKILL.md")
  assert_match "$s records the integration base" "$T" "PRD_BASE=\$(bash ../../scripts/base-ref.sh integration_base)"
  assert_nomatch "$s no longer reads @{upstream}" "$T" "@{upstream}"
done
assert_match "lens messages start with the code-root line when pinned" "$LT" "the message starts with the
code-root line"

# --- heartbeat per run and role (#61) --------------------------------------------
HBL='[*][*]Heartbeat[*][*] [(]per [[]coordination[]][(][.][.]/[.][.]/references/coordination[.]md#heartbeat[)][)]'
for e in ship:shipper ship-light:shipper apply:applier apply-loop:applier review-loop:reviewer plan:planner slice-e2e:driver; do
  s=${e%%:*}; r=${e#*:}; HB=$(between "^$HBL" "$SK/$s/SKILL.md" '^$')
  assert_match "$s beats as $r" "$HB" "heartbeat.sh heartbeat "
  assert_match "$s names its role and skill" "$HB" " $r \"\${RUN:--}\" $s <phase>"
  for t in "at each phase boundary" "immediately before each long wait" "(\`\$!\`)"; do
    assert_match "$s heartbeat: $t" "$HB" "$t"
  done
done
for t in "gh pr checks --watch" "the suite"; do
  for s in ship ship-light apply-loop; do
    assert_match "$s beats before $t" "$(between "^$HBL" "$SK/$s/SKILL.md" '^$')" "$t"
  done
done
assert_match "plan beats while waiting on lenses" "$(between "^$HBL" "$SK/plan/SKILL.md" '^$')" "lens"

HS=$(between '^## Heartbeat$' "$COORD" '^## ')
for t in "scripts/heartbeat.sh" ".stenswf/<N>/heartbeat/<role>" "<iso8601-utc> <run> <skill> <phase> <pid|->" \
         "progress overdue" "command ended" "| Phase | Guidance cap |" "only the harness's agent status"; do
  assert_match "coordination.md heartbeat: $t" "$HS" "$t"
done
assert_match "coordinate points to the heartbeat reading" "$CB" "(../../references/coordination.md#heartbeat)"

# --- triage handoff (#62) --------------------------------------------------------
TH=$(between '^## Triage handoff$' "$COORD" '^## Decided by coordinator')
for t in "In a coordinated run, on a feature or refactor route" "after it posts any digest comment" \
         ".stenswf/<N>/triage-handoff.md" "writes nothing on a bug route" "Code SHA: <CODE_SHA>" \
         "Intake hash: <HASH>" "## Problem (verified at <CODE_SHA>)" "## Code map" "## History (with SHAs)" \
         "## Invariants" "## Candidate designs" "## Open questions (with proposed answers)" \
         'CODE_SHA=${READ_SHA:-$(git rev-parse HEAD)}' 'handoff_current <file> "$CODE_SHA" "$HASH"'; do
  assert_match "coordination.md triage handoff: $t" "$TH" "$t"
done
TB=$(read_file "$SK/triage-issue/SKILL.md")
assert_match "coordinated triage writes the handoff on the feature/refactor class" "$TB" "If confirmed, exit; coordinated, write the [triage handoff](../../references/coordination.md#triage-handoff) first."
assert_match "coordinated triage writes the handoff on E-prd" "$TB" "| \`E-prd\` | Coordinated, write the [triage handoff](../../references/coordination.md#triage-handoff) first."
assert_match "a bug route writes no handoff" "$TB" "a bug route
writes no handoff"
P2=$(between '^2[.] Explore the repo' "$PRD" '^2a[.]')
assert_match "PRD Step 2 reads the handoff only when coordinated" "$P2" "In a coordinated run with \`\$ORIG\` set"
assert_match "PRD Step 2 checks the handoff before exploring" "$P2" 'handoff_current ".stenswf/$ORIG/triage-handoff.md"'
assert_match "PRD Step 2 skips Explore only on a current handoff" "$P2" "dispatch no Explore"
assert_match "PRD Step 2 explores otherwise" "$P2" "unless the triage handoff below is current"

assert_match "README links the triage handoff" "$(read_file "$ROOT/README.md")" "(references/coordination.md#triage-handoff)"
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

# --- PRD-mode loops scoped to the PR (#64) ---------------------------------------
RL=$(read_file "$SK/review-loop/SKILL.md"); ALP=$(read_file "$SK/apply-loop/SKILL.md")
for loop in review-loop apply-loop; do
  LT=$(read_file "$SK/$loop/SKILL.md")
  assert_match "$loop resolves the PR context" "$LT" 'CTX=$(pr_context "$PR") || exit 1'
  assert_match "$loop keeps its loop state per PR" "$LT" 'STATE=".stenswf/$ISSUE/pr-$PR/loop-state.'
  assert_match "$loop takes the mode from the PR context" "$LT" 'MODE=$(jq -r .mode <<<"$CTX")'
  assert_match "$loop runs a bug-brief's closed children in slice mode" "$LT" '`MODE == bug-brief` → slice mode on each child the PR closes'
  assert_nomatch "$loop no longer resolves a single issue" "$LT" 'resolve_issue "$PR"'
done
assert_match "review-loop runs PRD mode scoped to the PR" "$RL" "[../review/prd.md](../review/prd.md#pr-scope-review-loop)"
assert_match "the first pass starts at the merge-base" "$RL" 'git merge-base "$(jq -r .base <<<"$CTX")" "$HEAD_SHA"'
assert_match "apply-loop runs apply's PRD mode on the PR branch" "$ALP" "[../apply/prd.md](../apply/prd.md#in-apply-loop)"
assert_match "apply-loop checks the reviewer of this PR" "$ALP" 'delib_pr_peer_ready "$ISSUE" "$PR"'
PS=$(between '^## PR scope [(]review-loop[)]$' "$SK/review/prd.md" '^## Step 0')
for t in "never \`prd_base_sha..HEAD\`" '"not in this PR"' "is not a finding" "Abandoned slices leave the review" \
         ".parent as \$p | .in_scope | index(\$p)" 'select(.status == "not-in-pr")' "**High**" \
         'select(.status == "delivered" or .status == "proposed")' "parent PRD body" '"slices unknown"'; do
  assert_match "review PRD mode in a loop: $t" "$PS" "$t"
done
AS=$(between '^## In apply-loop$' "$SK/apply/prd.md" '^## Step 0')
for t in "on the PR branch" "no \`prd/<N>-cleanup\` branch or PR" "Skip Step 0" "Phase 3"; do
  assert_match "apply PRD mode in a loop: $t" "$AS" "$t"
done
assert_match "review's mode detection names the loop scope" "$(read_file "$SK/review/SKILL.md")" "(prd.md#pr-scope-review-loop)"
PCL=$(read_file "$ROOT/references/pr-conversation-loop.md")
assert_match "the loop contract keys state by PR" "$PCL" ".stenswf/<issue>/pr-<pr>/loop-state.<role>.json"
assert_match "README says the loops take the mode from the PR context" "$(read_file "$ROOT/README.md")" "\`apply-loop\` instead take the mode from the"
assert_match "the loop contract dispatches on the context mode" "$PCL" "Both loops dispatch on \`mode\`"

# --- PRD-scope shipping (#65) ----------------------------------------------------
PCM=$(read_file "$ROOT/references/pr-ci-merge.md")
for t in 'S=$(stenswf_config prScope) || exit 1' 'T=$(prd_target "$ARGUMENTS")' 'prd_pr_close "$PR"' "gh pr create --base \"\$DEFAULT\""; do
  assert_match "pr-ci-merge wires $t" "$PCM" "$t"
done
for f in ship/SKILL.md ship-light/SKILL.md ship/post-dispatch.md; do
  assert_match "$f links PRD scope" "$(read_file "$SK/$f")" "(../../references/pr-ci-merge.md#prd-scope)"
done
# Slice scope (the default) keeps its branch name.
assert_match "ship still names impl/<slice>-<slug>" "$(read_file "$SK/ship/SKILL.md")" 'BR="impl/$ARGUMENTS-$SLUG"'
assert_match "ship-light still names impl/<slice>-<slug>" "$(read_file "$SK/ship-light/SKILL.md")" 'BR="impl/$ARGUMENTS-$SLUG"'
assert_match "ship-light's gate accepts earlier slices on the PRD branch" "$(read_file "$SK/ship-light/SKILL.md")" 'UP="origin/$BR"'

# --- decision record and registration --------------------------------------------
assert_file "the decision record exists" "$ADR"
AT=$(read_file "$ADR")
for h in "## Decision" "## Owner rulings" "## External review" "## Rejected alternatives"; do
  assert_match "the decision record has $h" "$AT" "$h"
done
assert_match "the record explains the two-agent reading of unilateral" "$AT" "unilateral"
TRD=$(read_file "$HERE/README.md")
for s in coordination run-record base-ref; do
  assert_match "tests/README describes $s.test.sh" "$TRD" "[\`$s.test.sh\`]($s.test.sh)"
  assert_match "tests/README runs $s.test.sh" "$TRD" "bash plugins/stenswf/tests/$s.test.sh"
done
assert_match "README links the coordination reference" "$(read_file "$ROOT/README.md")" "(references/coordination.md)"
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
