#!/usr/bin/env bash
# Structural guards for coordinated runs (PRD #53). They pin machine-readable
# contracts only: envelope tokens, config keys, paths, links and forbidden
# patterns. Text is compared with whitespace collapsed, so rewrapping a line
# never fails a guard. A green run says it is wired, not that a run behaves.
#
# Run: bash plugins/stenswf/tests/coordination.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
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
  "agent: <agent type>" "read_only: true | false" "role: <id>" "tier: <class>/<effort>" "<name>.failed" \
  "NEXT_STEP: /stenswf:<skill> <args>" ".stenswf/_runs/<run>/state.md" \
  "stenswf_config publishIssueComment" "stenswf_config baseRef" "Human (via coordinator):" "## Decided by coordinator" "run_effect <run> <type> <key> <arg>..." \
  'REF=$(prd_read_ref <N>) && READ_SHA=$(base_ref "$RUN" "$REF")' "read the PR head they fetch, not \`base_ref\`" \
  "is the line before exactly one final line" "\`ROUTE_HEAVY\`, \`PARKED\`, \`CI_BLOCKER\` and \`BLOCKED: <reason>\` end the turn without one"
assert_eq "only coordination.md defines the envelope tokens" "$(grep -rlE --include='*.md' "$ROOT" \
  -e 'decision \| confirm \| approval|coordinator \| human|NEXT_STEP: /stenswf:<skill>|read_only: true \| false' \
  -e 'DECISION_NEEDED <run>/C<n>|^(SUBAGENT_REQUEST$|Kind: |Tier: +(coordinator|human))' | grep -vxF "$COORD")" ""
# tiers in requests and briefs (#52)
assert_nomatch "a request item carries no model hint" "$(between '^SUBAGENT_REQUEST$' "$COORD" '^```$')" "model:"
has "coordinate brief" "$(between '^## Brief' "$SK/coordinate/SKILL.md" '^## ')" "Model policy: <owner entries>"
assert_eq "no Coordinator policy line anywhere" "$(grep -rl 'Coordinator policy' --include='*.md' "$ROOT")" ""
assert_nomatch "interview-lenses no longer says Do not override the model" \
  "$(flat "$(read_file "$ROOT/references/interview-lenses.md")")" "Do not override the model"

# --- every checkpoint site carries the coordinated line and its envelope (#56):
# a [Coordinated](…coordination.md) link plus the site's Kind/Tier tokens
# Fields: label|file|start|stop|token...
# (ship-light's heavy-decision site is its intake block, which links the core.)
site_link='([[]Coordinated[]][(]|Coordinated:[*][*] [^(]*[(])([.][.]/)*(references/)?coordination[.]md[)]'
while IFS='|' read -r label f start stop rest; do
  body=$(flat "$(between "$start" "$ROOT/$f" "$stop")"); IFS='|' read -ra toks <<<"$rest"
  [[ "$body" =~ $site_link ]] && ok "$label links the coordination core" \
    || fail "$label links the coordination core"
  has "$label" "$body" "${toks[@]}"
done <<'EOF'
PRD class confirmation|skills/prd-from-grill-me/SKILL.md|^2[.] Print a 5-line summary|^3[.] Use |`Kind: confirm`, `Tier: coordinator`
PRD business question|skills/prd-from-grill-me/SKILL.md|^3[.] Interview|^4[.] Sketch|`Tier: human`
PRD Step 4a approval|skills/prd-from-grill-me/SKILL.md|^4a[.] |^4b[.] |`Kind: approval`, `Tier: coordinator`|`Tier: human`
PRD Step 5 handover|skills/prd-from-grill-me/SKILL.md|^   [*][*]After creating the issue|^---$|NEXT_STEP: /stenswf:prd-to-issues <N>|run_close "$RUN"
triage class confirmation|skills/triage-issue/SKILL.md|^Action by class:|^## Phase 1|`Kind: confirm`|`Tier: coordinator`
triage decision panel|skills/triage-issue/SKILL.md|^## Phase 4|^### 4[.]2|`Kind: confirm`|`Tier: coordinator`|`Side effects:`
triage fan-out handover|skills/triage-issue/SKILL.md|^#### Fan-out path|^### 5[.]7|NEXT_STEP: /stenswf:prd-to-issues <BB_NUM>|run_close "$RUN"
triage planning handover|skills/triage-issue/SKILL.md|^## Phase 6|^[*][*]On the next user message|NEXT_STEP: /stenswf:plan-light <SLICE_NUM>|run_close "$RUN"
plan approval|skills/plan/SKILL.md|^### Interface and behavior interview|^### Design Decisions Log|`Kind: approval`|`Tier: coordinator`
plan-light handover|skills/plan-light/SKILL.md|^Then tell the user:|^---$|NEXT_STEP: /stenswf:ship-light $ARGUMENTS|run_close "$RUN"
ship-light envelope|skills/ship-light/SKILL.md|^## Envelope form|^---$|PR_OPENED <pr-url>|NEXT_STEP: /stenswf:review-loop <pr-url>|run_close "$RUN"
ship envelope|references/pr-ci-merge.md|^## Envelope|^`<pr-url>` MUST|NEXT_STEP: /stenswf:review-loop <pr-url>|run_close "$RUN"
ship end line|skills/ship/SKILL.md|^[*][*]Coordinated:[*][*]|^---$|PR_OPENED <pr-url>|NEXT_STEP: /stenswf:review-loop <pr-url>|run_close "$RUN"
prd-to-issues end line|skills/prd-to-issues/SKILL.md|^### 8[.] Report|^---$|NEXT_STEP: /stenswf:plan <N>|NEXT_STEP: /stenswf:plan-light <N>|lite_eligible: false|run_close "$RUN"
plan end line|skills/plan/SKILL.md|^Then run the boundary ping|^---$|NEXT_STEP: /stenswf:ship $ARGUMENTS|run_close "$RUN"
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
interview-lenses section 5|references/interview-lenses.md|^## 5[.]|^## 6[.]|`Kind: decision`
review unverified claims|references/review-proof.md|^[*][*]Routing in .review.[.]|^[*][*]Routing in .review-loop|`Kind: decision`|`Tier: human`
EOF
# A coordinated triage exit posts the digest, then stamps the handoff (its
# intake hash), then closes the run: the comment must not stale the handoff.
# The sequence lives once in coordination-triage.md; both exits link to it.
in_order() { local label=$1 body=$2 rest; shift 2; rest=$body
  for t in "$@"; do
    [[ "$rest" == *"$t"* ]] || { fail "$label: '$t' in order"; return; }
    rest=${rest#*"$t"}
  done; ok "$label: $* in order"; }
in_order "the triage exit sequence" "$(read_file "$ROOT/references/coordination-triage.md")" \
  '(coordination.md#decided-by-coordinator)' 'Write this handoff' 'run_close "$RUN"' 'NEXT_STEP: /stenswf:prd-from-grill-me'
for row in '| `feature/refactor request` |' '| `E-prd` |'; do
  has "triage exit $row links the sequence" "$(grep -F -- "$row" "$SK/triage-issue/SKILL.md")" \
    '(../../references/coordination-triage.md#triage-handoff)'
done
has "run_close comes after the digest comment" "$(flat "$(read_file "$COORD")")" \
  'runs `run_close <run>`, after its last effect, the digest comment included'

# The PR loops end with the one terminal line pr-conversation-loop.md defines
# (#86 K10): each links it and names both lines; the definition closes the run.
TL="$ROOT/references/pr-conversation-loop.md"
has "terminal line" "$(between '^### Terminal line' "$TL" '^### ')" "LOOP_CONVERGED <pr-url> <head-sha>" \
  "LOOP_CAPPED <pr-url> <head-sha>" "No \`NEXT_STEP\` follows either line" '[coordinated](coordination.md) loop runs `run_close "$RUN"` before either'
for loop in review-loop apply-loop; do
  in_file "$SK/$loop/SKILL.md" "(../../references/pr-conversation-loop.md#terminal-line)" "LOOP_CONVERGED <pr-url>" "LOOP_CAPPED <pr-url> <head-sha>"
  assert_nomatch "$loop names no NEXT_STEP" "$(read_file "$SK/$loop/SKILL.md")" "NEXT_STEP"
done

# --- one coordinated block at intake per skill (any wording): it links the
# core, and carries the skill's exceptions by link or token. Read-only skills
# link the single-git-writer rule (behavior: scenarios/coordinated-runs.md),
# requesters the request, writers of a heartbeat name their role.
intake() { awk '/^[*][*]Coordinated:[*][*]/ { on = 1 } on && /^$/ { exit } on' "$SK/$1/SKILL.md"; }
for f in apply apply-loop plan plan-light prd-from-grill-me prd-to-issues review review-loop ship ship-light triage-issue; do
  assert_eq "$f has one coordinated block" "$(grep -c '^[*][*]Coordinated:[*][*]' "$SK/$f/SKILL.md")" "1"
  has "$f intake" "$(intake "$f")" "(../../references/coordination.md"
  assert_nomatch "$f leaves monitoring to the coordinator" "$(read_file "$SK/$f/SKILL.md")" "coordination-monitor.md"
done
for f in triage-issue plan plan-light prd-from-grill-me; do
  has "$f intake" "$(intake "$f")" '(../../references/coordination.md#single-git-writer)' '(../../references/coordination.md#base-ref)'
done
for f in triage-issue plan plan-light prd-to-issues review prd-from-grill-me ship; do
  has "$f intake" "$(intake "$f")" '[`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request)'
done
ROLES='triage-issue planner
prd-from-grill-me planner
prd-to-issues planner
plan planner
plan-light planner
review reviewer
review-loop reviewer
apply applier
apply-loop applier
ship shipper
ship-light shipper'
while read -r f role; do has "$f intake" "$(intake "$f")" "eartbeat as \`$role\`"; done <<<"$ROLES"

# --- the core and its on-demand files: each on-demand file links back to the
# core and defines no envelope (checked above); only the coordinator is sent
# to the monitor file.
for f in recovery dispatch triage monitor route; do
  in_file "$ROOT/references/coordination-$f.md" "(coordination.md"
  in_file "$COORD" "(coordination-$f.md)"
done
in_file "$SK/coordinate/SKILL.md" "(../../references/coordination-monitor.md#" \
  "READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md" "SKILLS TO LOAD: {plugin}/skills/tdd/SKILL.md" "Run ID:" "run_start"
in_file "$COORD" "[paths.md](paths.md)"
in_file "$ROOT/references/coordination-dispatch.md" "absolute SKILL.md path" '${TMPDIR:-/tmp}'
in_file "$COORD" "Working directory (repo root):"
# Issue comments, closes and creates a skill runs go through run_effect (#86 K13, K14).
assert_eq "no skill runs an issue comment, close or create outside run_effect" \
  "$(grep -rnE 'forge\.sh" (comment|issue_close|issue_create)' --include='*.md' "$SK")" ""
has "the replay policy" "$(read_file "$ROOT/references/coordination-recovery.md")" checkpoint_replay \
  push prd_pr_close publish_pr publish_issue pr_open issue_create "parked:"

# Behavior: the stamps decide currency.
. "$ROOT/scripts/extractors.sh"
HW=$(mktemp -d); trap 'rm -rf "$HW"' EXIT
gh() (   # issue <n> and its comments, from $HW/issue-<n>.json
  . "$HERE/lib/gh-api.sh"; gh_api "$@"; n=${P#issues/}
  case $P in
    */comments) jq '[.comments[] | {id: 1, user: .author, body}]' "$HW/issue-${n%/*}.json" ;;
    user) echo '{"login": "me"}' ;;
    *) jq '{number: 7, html_url: "u", body, state: "open"}' "$HW/issue-$n.json" ;;
  esac
)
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
# That every {plugin} path names a plugin file is checked in plugin-paths.test.sh.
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
in_file "$SK/review-loop/SKILL.md" 'read -r HEAD_SHA BASE_REF <<<"$(fetch_pr_head "$PR" --with-base)"'
in_file "$SK/review-loop/SKILL.md" 'review_base "$PR" "$BASE_REF" "$HEAD_SHA"'
has "review PR scope" "$(between '^## PR scope [(]review-loop[)]$' "$SK/review/prd.md" '^## Step 0')" \
  "never \`prd_base_sha..HEAD\`" '"not in this PR"' ".parent as \$p | .in_scope | index(\$p)" 'select(.status == "not-in-pr")'
in_file "$ROOT/references/pr-ci-merge.md" 'stenswf_config prScope'

# --- the driver (#107) ----------------------------------------------------------
# Every NEXT_STEP edge a skill names is an edge of route.sh's table; a seeded
# contradiction proves the check fails.
. "$ROOT/scripts/route.sh"
# skill_edges <skills-dir>: "<from> <to>" for each `NEXT_STEP: /stenswf:<to>`
# in the files of skill <from>.
skill_edges() { grep -rHoE --include='*.md' 'NEXT_STEP: /stenswf:[a-z-]+' "$1" \
  | sed -E "s#^$1/([^/]+)/[^:]*:NEXT_STEP: /stenswf:#\\1 #" | sort -u; }
edge_contradictions() { comm -23 <(skill_edges "$1") <(route_edges | sort -u); }
assert_match "the skills' NEXT_STEP edges are read" "$(skill_edges "$SK")" "plan-light ship-light"
assert_eq "route.sh's edge table agrees with every NEXT_STEP line in the skills" "$(edge_contradictions "$SK")" ""
assert_eq "every NEXT_STEP edge of route.sh's table is named by its skill" \
  "$(comm -13 <(skill_edges "$SK") <(route_edges | sort -u))" ""
SEED=$(mktemp -d); mkdir -p "$SEED/skills/plan-light"
echo 'End with `NEXT_STEP: /stenswf:ship $ARGUMENTS`.' > "$SEED/skills/plan-light/SKILL.md"
assert_eq "a seeded contradiction fails the check" "$(edge_contradictions "$SEED/skills")" "plan-light ship"
rm -rf "$SEED"

CO="$SK/coordinate/SKILL.md"; ROUTE="$ROOT/references/coordination-route.md"
DRIVER=$(between '^## Driver' "$CO" '^## [^D]')
assert_file "the route reference exists" "$ROUTE"
has "coordinate driver" "$DRIVER" "(../../references/coordination-route.md)" "With an issue argument" \
  "Without one" "source \"{plugin}/scripts/route.sh\"" "route_next" "DISPATCH <skill> <args>" "WAIT checks <pr-url>" \
  "HANDBACK <kind> <url>" "HANDBACK <merge|parked|blocked|capped|stopped|done> <issue-or-pr-url>" \
  "run_close" "PR and head" "loop outcome" "CI" "parked" "Decided by coordinator"
# The driver's planner briefs carry the plan-review line, by link to the Brief
# paragraph that defines it (#109), never by restating its rule.
has "coordinate Brief defines the plan-review line" "$(between '^## Brief' "$CO" '^## ')" \
  "\`Plan review: required\` is optional too. Only the driver" "\`plan\`, \`plan-light\` and \`prd-to-issues\` brief"
has "the driver's DISPATCH step carries the plan-review line" "$(between '^   - `DISPATCH <skill> <args>`' "$CO" '^   - `DISPATCH review-loop')" \
  "for \`plan\`, \`plan-light\` and \`prd-to-issues\` with [\`Plan review: required\`](#brief)"
# A coordinated ship never waits for the merge: the coordinator owns the
# hand-back. The rule lives in pr-ci-merge.md; ship and post-dispatch link it.
in_file "$ROOT/references/pr-ci-merge.md" "A [coordinated](coordination.md) run never waits, in either PR scope"
in_file "$SK/ship/post-dispatch.md" "(no wait in a [coordinated](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only) run)"
has "ship's coordinated line" "$(awk '/^[*][*]Coordinated:[*][*]/ { on = 1 } on && /^$/ { exit } on' "$SK/ship/SKILL.md")" \
  "never waits for the merge" "[merge wait](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only)"
assert_eq "the driver path holds no merge command" "$(grep -nE 'gh pr merge|git merge|merge[.]sh' "$CO" "$ROUTE" "$ROOT/scripts/route.sh")" ""
# Without an argument the brief-and-answer role is as before.
has "coordinate brief" "$(between '^## Brief' "$CO" '^## ')" "You are running coordinated per {plugin}/references/coordination.md." \
  "READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md with ARGUMENTS=<args>"
has "coordinate envelopes" "$(between '^## Envelopes' "$CO" '^## ')" "**\`DECISION_NEEDED\`**" \
  "**\`SUBAGENT_REQUEST\`**" "**\`NEXT_STEP\`** — dispatch that skill next, or stop." "**Overdue or dead worker**"
in_file "$ROUTE" "(coordination.md" "route_next <issue> [<envelope-file> <skill>]" "DISPATCH review-loop+apply-loop <pr-url>" \
  "WAIT checks <pr-url>" "held in PRD scope while a slice of the PRD has not pushed" "ci_snapshot" "Kind: confirm" "Tier: coordinator"
assert_eq "one hold rule: no goal variable beside the PRD route" "$(grep -rln 'STENSWF_ROUTE_GOAL' "$ROOT" --exclude=coordination.test.sh)" ""
assert_nomatch "the hand-back line is defined once, in coordinate" "$(read_file "$ROUTE")" "<merge|parked|blocked|capped|stopped|done>"
# The capstone is routed in slice scope only (#126): review, then apply.
has "the route's capstone section" "$(between '^### Capstone' "$ROUTE" '^##')" "DISPATCH review <PRD>" "DISPATCH apply <PRD>" \
  "prd-review.xml" "HANDBACK done" "never routed"
has "NEXT_STEP section names the capstone's edges" "$(between '^## NEXT_STEP' "$COORD" '^## ')" \
  "\`NEXT_STEP: /stenswf:apply <PRD>\`" "\`DONE: <reason>\`"
has "NEXT_STEP section" "$(between '^## NEXT_STEP' "$COORD" '^## ')" \
  "\`ROUTE_HEAVY: <reason>\` only ever means \"re-plan with the full planner\"" \
  "A failing tool or environment ends \`BLOCKED: <reason>\`" "(coordination-route.md)"
# A whole PRD from any entry point, and re-entry (#110).
ENVS=$(between '^## Envelopes' "$CO" '^## ')
assert_nomatch "coordinate no longer runs a PRD's planners all in parallel" "$(flat "$ENVS")" "run their planners in parallel"
has "coordinate links the scheduling rules, never restates them" "$ENVS" \
  "(../../references/coordination-route.md#a-prds-slices)"
assert_nomatch "the scheduling rules live in coordination-route.md alone" "$(flat "$ENVS")" "just in time"
# Verification lifecycle (#126 review, finding 5): the driver regenerates a
# missing final-only verification, and closes its run only after the
# hand-back's summary is written from the route's report.
has "coordinate driver VERIFY" "$DRIVER" '`VERIFY <pr-url> <sha>`' 'final_checks_save <pr-url> <sha>'
HB3=$(between '^3[.] Hand back' "$CO" '^## ')
has "the driver closes its run after the summary" "$HB3" 'run_close "$RUN"' "after the summary"
assert_nomatch "never before it" "$(between '^   - `HANDBACK <kind> <url>`' "$CO" '^   Before each wait')" 'run_close "$RUN"` first'
has "coordinate driver run goal" "$DRIVER" 'GOAL=$(route_goal <issue>)' 'run_goal "$RUN" $GOAL' "(../../references/coordination-route.md#run-goal)"
has "coordinate driver re-entry" "$DRIVER" 'RUN=$(route_run <issue>) || exit 1' 'run_issues "$RUN" $(route_issues <issue>)' \
  "(../../references/coordination-recovery.md#re-entry)" \
  "DISPATCH <skill> <args> & <skill> <args>" "skip a step whose issue already has a worker running"
assert_nomatch "the run lookup lives in coordination-recovery.md alone" "$(flat "$DRIVER")" "run_find"
# The brief names the scope the driver resolved, never a fixed one (#126).
assert_eq "coordinate hard-codes no PR scope" "$(grep -c 'STENSWF_PR_SCOPE=prd' "$CO")" "0"
has "the brief names the resolved scope" "$(between '^## Brief' "$CO" '^## ')" \
  "Environment: STENSWF_PR_SCOPE=<scope>" "stenswf_config prScope"
in_file "$ROUTE" "## A PRD's slices" "just in time" "one at a time" "blocker order" "never routed" \
  "DISPATCH <skill> <args> & <skill> <args>" "STENSWF_PR_SCOPE" "| A wayfinder map or ticket |" "both a lite and a heavy plan"
in_file "$ROOT/references/coordination-recovery.md" "## Re-entry" "route_run <issue>" "route_issues" \
  "run_find <skill> <issue>" "\`Run ID:\`" "hands back \`blocked\` at a dispatch"
in_file "$ROUTE" "whose planner's run is still open" "own open PR"

# Unattended runs and liveness (#112). Workers stay coordinated under an
# unattended driver: the brief's first line is the signal the availability
# switch lets win over STENSWF_UNATTENDED.
AVAIL=$(between '^## Availability' "$ROOT/references/decision-escalation.md" '^### ')
has "the brief's first line signals a coordinated run" "$(between '^## Brief' "$CO" '^## ')" "You are running coordinated per"
has "a briefed worker stays coordinated with STENSWF_UNATTENDED set" "$AVAIL" \
  "a worker whose dispatch prompt says it is running coordinated stays coordinated, also with \`STENSWF_UNATTENDED\` set" \
  "its coordinator parks for it"
# One sentence parks a human-tier checkpoint under any coordinator, ad hoc or
# the driver: in the DECISION_NEEDED bullet, not in the Driver section.
has "any coordinator parks a human-tier checkpoint when unattended" "$(between '^- [*][*]`DECISION_NEEDED`' "$CO" '^- [*][*]`SUBAGENT')" \
  "(../../references/decision-escalation.md#park--heavy-decision-no-answer-obtainable)" \
  "(../../references/coordination-route.md#unattended)"
assert_nomatch "the Driver section does not restate the unattended rule" "$DRIVER" "STENSWF_UNATTENDED"

# --- business intent on approvals (#122) --------------------------------------
# Before approving, the coordinator reads the listed intent values and each
# digest line for unsettled business intent, such as a default kept from code.
has "the approval check reads the digest for business intent" \
  "$(between '^- [*][*]`DECISION_NEEDED`' "$CO" '^- [*][*]`SUBAGENT')" \
  "(../../references/decision-escalation.md#business-intent)" "\`Decided without asking\`"
# The coordinator checks the design itself, not only what the worker listed:
# it reads the sketch against the request and relays the gaps together.
has "the approval check reads the design against the request" \
  "$(between '^- [*][*]`DECISION_NEEDED`' "$CO" '^- [*][*]`SUBAGENT')" \
  "module sketch" "original request" "automatic caller" "cite the source" "together"

# --- the merge hand-back's claim -------------------------------------------------
# GitHub's mergeable says only that the PR does not conflict: the hand-back
# claims no more, and leaves branch protection to the owner.
has "the merge check states what MERGEABLE proves" "$(between '^## Merge check' "$ROUTE" '^## ')" \
  "conflict-free at the reviewed SHA" "Branch protection"
has "the README states the merge hand-back's claim" "$(read_file "$ROOT/README.md")" \
  "conflict-free at the reviewed SHA" "Branch protection"
assert_nomatch "the README no longer promises a PR ready to merge" "$(flat "$(read_file "$ROOT/README.md")")" "a PR ready to merge"
assert_nomatch "coordinate no longer promises a PR ready to merge" "$(flat "$(read_file "$CO")")" "a PR ready to merge"
has "the merge summary leaves branch protection to the owner" "$(between '^3[.] Hand back' "$CO" '^## ')" \
  "conflict-free at the reviewed SHA" "Branch protection"

UNATT=$(between '^## Unattended' "$ROUTE" '^## ')
has "the route's unattended section" "$UNATT" "HANDBACK parked"   # behavior: tests/route.test.sh
has "a parked hand-back is answered by an attended re-run" "$UNATT" "re-running the same command without \`STENSWF_UNATTENDED\`"
has "the driver beats as driver" "$DRIVER" 'heartbeat.sh" <issue> driver "$RUN" coordinate'
has "heartbeat roles" "$(between '^## Heartbeat' "$COORD" '^## ')" "\`driver\` (\`coordinate\`"
MON="$ROOT/references/coordination-monitor.md"
ENVS=$(between '^## Envelopes' "$CO" '^## ')
has "the dead-worker bullet links the monitor's one rule" "$ENVS" "(../../references/coordination-monitor.md#overdue-and-dead-workers)"
for t in heartbeat_overdue RR_RESTARTS; do
  assert_eq "only the monitor reference tells the coordinator to use $t" \
    "$(grep -rl --include='*.md' "$t" "$ROOT/skills" "$ROOT/references" | grep -vxF "$MON")" ""
done
# A simulated wait, replaying the monitor rule's two blocks in this sandbox
# repo: an earlier planner's stale beat, a live shipper, then two confirmed
# deaths of the shipper. step <agent-status> takes the rule's steps in order.
mon_block() { awk -v n="$1" '/^## Overdue and dead workers/ { s = 1; next } s && /^## / { exit }
  s && $0 == "```bash" { k++; on = (k == n); next } on && $0 == "```" { on = 0 } on' "$MON"; }
CHECK=$(mon_block 1); RESTART=$(given "$(mon_block 2)" RUN)
assert_match "the rule's first block checks the worker's beat" "$CHECK" "heartbeat_overdue"
assert_match "the rule's second block records the replacement" "$RESTART" "run_restart"
# play <block> <key>=<value>...: the block, its scripts and placeholders filled in.
play() { local b=${1//\{plugin\}\/scripts/$ROOT/scripts} kv; shift
  for kv; do b=${b//<${kv%%=*}>/${kv#*=}}; done; bash -c "$b"; }
ago() { date -u -d "@$(( $(date -u +%s) - $1 * 60 ))" +%FT%TZ 2>/dev/null || date -u -r "$(( $(date -u +%s) - $1 * 60 ))" +%FT%TZ; }
RR="$ROOT/scripts/run-record.sh"; DRUN=$(bash "$RR" run_start coordinate); SRUN=$(bash "$RR" run_start ship)
mkdir -p .stenswf/90/heartbeat
printf '%s plan-20261201T000000Z plan phase4 -\n' "$(ago 45)" > .stenswf/90/heartbeat/planner
bash "$ROOT/scripts/heartbeat.sh" 90 shipper "$SRUN" ship step-2
step() { local over
  over=$(play "$CHECK" issue=90 role=shipper run="$SRUN" cap-min=30)
  case $1 in
    alive) if [ -n "$over" ]; then echo "report $over"; else echo wait; fi ;;
    dead)  if RUN=$DRUN play "$RESTART" run="$SRUN" >/dev/null 2>&1; then echo "dispatch Run ID: $SRUN"; else echo "HANDBACK blocked"; fi ;;
  esac; }
assert_eq "an earlier planner's stale beat does not make the live shipper overdue" "$(step alive)" wait
printf '%s %s ship step-2 -\n' "$(ago 40)" "$SRUN" > .stenswf/90/heartbeat/shipper
assert_eq "alive past its cap: reported, never replaced" "$(step alive)" "report step-2 40"
assert_eq "a first confirmed death: the replacement is recorded, then dispatched with the same run ID" \
  "$(step dead)" "dispatch Run ID: $SRUN"
assert_eq "a second confirmed death: refused, handed back, nothing dispatched" "$(step dead)" "HANDBACK blocked"
assert_eq "one replacement recorded in the driver's run" "$(grep -c "^restart: $SRUN\$" ".stenswf/_runs/$DRUN/state.md")" "1"
in_file "$ROUTE" "a re-run after \`capped\` starts a fresh pair" "never left blocked for want of evidence"
has "coordinate defines the routed issues where the summary uses them" "$DRIVER" "The routed issues are those"
# The route links a request to its PRD or bug brief by the `Triaged →` line
# the skills print: each template, its variables filled, matches its regex.
TRX=$(grep -oE "'Triaged → [^']*'" "$ROOT/scripts/route.sh" | head -1 | tr -d "'")
assert_match "route.sh's Triaged regex is found" "$TRX" "Triaged →"
for f in prd-from-grill-me prd-to-issues triage-issue; do
  t=$(grep -m1 -oE '"Triaged → [^"]*' "$SK/$f/SKILL.md" | sed -E 's/^"//; s/\$\{?[A-Za-z_]+\}?/123/g')
  assert_eq "$f's Triaged line matches the route's regex" "$(grep -cE "$TRX" <<<"${t:-none}")" "1"
done

DADR="$REPO/docs/stenswf/decisions/2026-12-16-coordinate-driver.md"
assert_file "the driver's decision record exists" "$DADR"
has "driver decision record" "$(read_file "$DADR")" "## Decision" "derived" "NEXT_STEP" "workflow engine" \
  "## Owner answers" "with no alias" "## Rejected alternatives"
SADR="$REPO/docs/stenswf/decisions/2026-12-17-slice-scope-driver.md"
assert_file "the slice-scope driver's decision record exists" "$SADR"
has "slice-scope decision record" "$(read_file "$SADR")" "## Decision" "## Owner answers" "## Rejected alternatives" \
  "Stacked branches" "worst kind wins" "\`done\`"
has "the README links it" "$(between '^## Coordinated runs' "$ROOT/README.md" '^## ')" "2026-12-17-slice-scope-driver.md"

# --- the one-shot lite runner is removed (#114, D17). The pattern is written
# so that this file does not name the skill either.
assert_eq "no file under plugins/stenswf names the removed runner" \
  "$(grep -rlE 'slice[-]e2e' "$ROOT"; find "$ROOT" -name '*slice[-]e2e*')" ""
# No caller dispatches a full skill in unattended mode any more (D17).
DE=$(flat "$(read_file "$ROOT/references/decision-escalation.md")")
assert_nomatch "no full skill dispatched in unattended mode" "$DE" "dispatched in unattended mode"
assert_nomatch "no subagent unattended by its prompt" "$DE" "whose prompt says it is unattended"
has "GAP-CHECK notes the dropped runner" "$(read_file "$HERE/harness/GAP-CHECK.md")" "removed lite runner (#114)"
# One slice, unattended: slice scope, the default, drives that slice alone;
# STENSWF_PR_SCOPE=slice overrides a git config of prd. The checks pin the
# command and the settings.
UNATTENDED_SLICE=("\`/stenswf:coordinate <slice>\`" "STENSWF_UNATTENDED" "STENSWF_PR_SCOPE=slice")
has "availability names the driver as the unattended entry" \
  "$(between '^## Availability' "$ROOT/references/decision-escalation.md" '^### ')" "${UNATTENDED_SLICE[@]}"
has "the README's unattended slice row" "$(grep -E '^[|] Unattended slice [|]' "$ROOT/README.md")" "${UNATTENDED_SLICE[@]}"
has "the README's coordinated runs section scopes one slice" \
  "$(between '^## Coordinated runs' "$ROOT/README.md" '^## ')" "${UNATTENDED_SLICE[@]}" "sibling slices"

# --- each worker writes its own envelope file (#163, #164) ---------------------
# block <text> <token>: the first ```bash block of the text holding the token.
block() { printf '%s\n' "$1" | sed 's/^ *//' | T=$2 awk '/^```bash$/ { on = 1; b = ""; next }
  on && /^```$/ { on = 0; if (index(b, ENVIRON["T"])) { printf "%s", b; exit } next } on { b = b $0 "\n" }'; }
BRIEF=$(between '^## Brief' "$CO" '^## ')
has "the brief names the worker's envelope file" "$BRIEF" "Envelope: <absolute path>" "(../../references/coordination.md#final-output)"
has "the worker's side of the envelope file" "$(between '^### Final output' "$COORD" '^## ')" \
  '`Envelope: <path>`' '`<path>.tmp`' '`DECISION_NEEDED`' '`SUBAGENT_REQUEST`' "NEXT_STEP"
has "a missing report is read from the file first" "$(read_file "$ROOT/references/coordination-monitor.md")" "## A report that does not arrive" "envelope file"
assert_nomatch "no envelope file is shared by every worker" "$(read_file "$CO")" '$RUN/envelope.txt'
ENVW=$(mktemp -d); git init -q "$ENVW/repo"; mkdir -p "$ENVW/repo/.stenswf/_runs/R1" "$ENVW/repo/sub"
ENVD="$(git -C "$ENVW/repo" rev-parse --show-toplevel)/.stenswf/_runs/R1"
env_line() { local b; b=$(block "$BRIEF" 'echo "Envelope:'); b=${b//<driver run ID>/R1}; b=${b//<skill>/$1}; b=${b//<issue>/$2}
  ( cd "$ENVW/repo/sub" && bash -c "$b" ); }
echo "NEXT_STEP: /stenswf:ship 7" > "$ENVD/envelope-plan-7.txt"; echo half > "$ENVD/envelope-plan-7.txt.tmp"
echo "the parallel planner's" > "$ENVD/envelope-plan-8.txt"
assert_eq "the brief's Envelope line is absolute, one per skill and issue" "$(env_line plan 7)" "Envelope: $ENVD/envelope-plan-7.txt"
assert_eq "an earlier worker's file is gone before the new one is briefed" "$(ls "$ENVD")" "envelope-plan-8.txt"
pair() { local b; b=$(block "$DRIVER" envelope-apply-loop-); b=${b//<driver run ID>/R1}; b=${b//<issue>/7}; ( cd "$ENVW/repo" && bash -c "$b" 2>/dev/null ); }
printf 'applied\nLOOP_CONVERGED u a' > "$ENVD/envelope-apply-loop-7.txt"   # no final newline
echo "an earlier pair's" > "$ENVD/envelope-review-loop+apply-loop-7.txt"
OUT=$(pair); RC=$?
assert_eq "one loop's file missing: it is named" "$OUT" "MISSING: review-loop"
assert_eq "…no pair envelope, and the step fails" \
  "$([ "$RC" -ne 0 ] && [ ! -e "$ENVD/envelope-review-loop+apply-loop-7.txt" ] && echo refused)" "refused"
printf 'reviewed\nLOOP_CONVERGED u b\n' > "$ENVD/envelope-review-loop-7.txt"
mkdir "$ENVD/envelope-review-loop+apply-loop-7.txt.tmp"; OUT=$(pair); RC=$?; rmdir "$ENVD/envelope-review-loop+apply-loop-7.txt.tmp"
assert_eq "a join that fails with both files there names none missing and leaves them alone" \
  "$([ "$RC" -ne 0 ] && echo failed):$OUT:$(tail -n1 "$ENVD/envelope-review-loop-7.txt")" "failed::LOOP_CONVERGED u b"
pair
assert_eq "the pair's envelope: apply-loop's output, then review-loop's" "$(grep . "$ENVD/envelope-review-loop+apply-loop-7.txt" | paste -sd'|' -)" \
  "applied|LOOP_CONVERGED u a|reviewed|LOOP_CONVERGED u b"
rm -rf "$ENVW"
has "the loop outcome is read from the PR, not from a past pass" "$HB3" 'read_convergence "$PR"' 'needs_a_human "$PR"' 'open_thread_summary "$PR"'
assert_match "a merge is handed back only when the route, asked last, says so again" \
  "$(block "$HB3" 'open_thread_summary' | tail -n1)" "route_next <issue>"
has "the resume advice names the run's scope and the unattended switch" "$(between '^## 6[.] The coordinator' "$ROOT/references/context-hygiene.md" '^## ')" \
  'STENSWF_PR_SCOPE=' 'without `STENSWF_UNATTENDED`'

# --- ship's batches (#111): the envelope, and ship-light unchanged (AC5) ------
has "NEXT_STEP section" "$(between '^## NEXT_STEP' "$COORD" '^## ')" "\`BATCH_DONE\`"
assert_nomatch "ship-light is unchanged: no BATCH_DONE" "$(read_file "$SK/ship-light/SKILL.md")" "BATCH_DONE"
# The size is the batchSize setting; no --batch flag (owner decision on #117).
assert_eq "no file under plugins/stenswf names a --batch flag" \
  "$(grep -rlF -e '--batch' "$ROOT" | grep -vxF "$HERE/coordination.test.sh")" ""

# --- live-run findings older than PR #85 -------------------------------------
# The placeholder check: usage text in code is literal, template text is not.
has "plan-light no-placeholder check" "$(between '^- [[] []] [*][*]No placeholders' "$SK/plan-light/SKILL.md" '^- [[] []] [*][*]Task count')" \
  "usage argument inside a code span or fence is literal" "\`stenswf_config <key>\`" \
  "every \`<...>\` from the [artifacts.md](artifacts.md) template stays a placeholder" "\`<type>(<scope>)\`"

# --- plan review (#109): driver runs only, gated on the brief line the driver
# adds; a failed review blocks the handoff; owner questions come before any
# edit; a reviewer-changed slice set goes back for approval.
PR_REF="$ROOT/references/plan-review.md"
assert_file "the plan-review prompt exists" "$PR_REF"
in_file "$PR_REF" "\`name: plan-review\`" "\`read_only: true\`" "\`role: plan-review\`" "\`tier: strong/medium\`" \
  "(coordination-dispatch.md)" "(../skills/coordinate/SKILL.md#brief)" "\`Plan review: required\`"
has "only the driver's brief carries the gate line" "$(between '^## Brief' "$SK/coordinate/SKILL.md" '^## ')" \
  "\`Plan review: required\`" "(../../references/plan-review.md)"
assert_eq "no other skill adds the gate line to a brief" \
  "$(grep -rlF 'Plan review: required' "$SK" | grep -vE '/(coordinate|plan|plan-light|prd-to-issues)/SKILL[.]md$')" ""
# line <file> <fixed string>: the first line number holding it, else 0.
line() { local n; n=$(grep -nF -- "$2" "$1" | head -1 | cut -d: -f1); echo "${n:-0}"; }
before() { [ "$2" -gt 0 ] && [ "$3" -gt 0 ] && [ "$2" -lt "$3" ] && ok "$1" || fail "$1 ($2 < $3)"; }
while IFS='|' read -r f handoff; do
  F="$SK/$f/SKILL.md"
  site=$(awk -v RS= 'index($0, "(../../references/plan-review.md)")' "$F")
  assert_eq "$f: one plan-review site" "$(grep -cF 'plan-review.md' "$F")" "1"
  assert_match "$f: the site is gated on the brief line" "$site" "\`Plan review: required\`"
  assert_nomatch "$f: the site is not gated on the coordinated mode" "$site" "[Coordinated]"
  before "$f: the review runs before the handoff ($handoff)" "$(line "$F" plan-review.md)" "$(line "$F" "$handoff")"
done <<'EOF'
plan|NEXT_STEP: /stenswf:ship $ARGUMENTS
plan-light|NEXT_STEP: /stenswf:ship-light $ARGUMENTS
prd-to-issues|### 6. Create the issues
EOF
P2I="$SK/prd-to-issues/SKILL.md"
before "prd-to-issues: a reviewer-changed slice set is re-quizzed" \
  "$(line "$P2I" plan-review.md)" "$(line "$P2I" "re-quiz the user")"
# A failed or unusable review ends the turn BLOCKED, with no NEXT_STEP.
FAIL_STEP=$(awk -v RS= 'index($0, "dispatch_output")' "$PR_REF")
has "a failed review blocks" "$FAIL_STEP" 'dispatch_output "<dir>" plan-review' "BLOCKED: plan review failed"
assert_nomatch "a failed review names no next step" "$FAIL_STEP" "NEXT_STEP:"
assert_nomatch "a failed review is not retried by the planner" "$(flat "$FAIL_STEP")" "retry the"
# Owner questions are asked before the one revision is applied.
before "a reversal or fork reaches the owner before any edit" "$(line "$PR_REF" "makes human-tier")" "$(line "$PR_REF" "one revision round")"
in_file "$PR_REF" "(decision-escalation.md#checkpoint-tiers-coordinated-runs)"
# A clean plan does not block: the reviewer says so, and only output that is
# neither findings nor that line fails.
has "a clean plan has its own answer" "$(between '^```$' "$PR_REF" '^```$')" "write \`No changes.\`"
has "a clean plan does not block" "$FAIL_STEP" "neither findings nor \`No changes.\`"
# The prompt allows exactly the output write; nothing consumes a count line.
PROMPT=$(between '^```$' "$PR_REF" '^```$')
assert_nomatch "the prompt does not forbid its own output write" "$PROMPT" "MUST NOT edit any file"
assert_match "the prompt allows the output write" "$PROMPT" "output file"
# A revised decision is re-published at once, with the effect the planners use (PR #115).
before "a revised decision is re-published after the revision" "$(line "$PR_REF" "one revision round")" \
  "$(line "$PR_REF" 'run_effect "${RUN:--}" publish_issue')"
assert_nomatch "no trailing finding count" "$(read_file "$PR_REF")" "PLAN_REVIEW:"
assert_match "subagent-tiers has the plan-review row" \
  "$(read_file "$ROOT/references/subagent-tiers.md")" "| \`plan-review\` | Plan reviewer | \`strong/medium\` |"

# --- links --------------------------------------------------------------------
# A close that follows a comment runs only once the comment is on the issue
# (PR #88 review 2): `bash ".../run-record.sh" run_effect … issue_comment … \`
# then `&& bash ".../run-record.sh" run_effect … issue_close`.
RUNFX='bash "\{plugin\}/scripts/run-record\.sh" run_effect [^ ]+'
assert_eq "every issue_close after an issue_comment is chained to it with &&" "$(grep -rnE -A1 --include='*.md' \
  "$RUNFX issue_comment" "$SK" | grep -E "^[^:]+-[0-9]+-[[:space:]]*$RUNFX issue_close")" ""
# A trailing comment never limits which outcomes close (PR #88 review 3): a
# close for some outcomes only is gated in code, e.g. `case "$OUTCOME" in`.
assert_eq "no issue_close is limited by a trailing comment" \
  "$(grep -rnE --include='*.md' "$RUNFX issue_close[^#]*[[:space:]]#" "$SK")" ""
# No shell state survives between blocks, so no command is held in a
# variable for a later one: every effect call is written out in full.
assert_eq "no effect command is held in a variable" \
  "$(grep -rnE --include='*.md' 'EFFECT|^[[:space:]]*[A-Za-z_]+=\(?"?bash "?\{plugin\}' "$SK" "$ROOT/references")" ""
ADR="$REPO/docs/stenswf/decisions/2026-12-13-coordinated-runs.md"
# Every relative link resolves, anchors included (GitHub heading slugs).
anchors() { awk '/^```/ { c = !c } !c && /^#+ /' "$1" | sed -E 's/^#+ +//; s/`//g; s/[[:space:]]+$//' \
  | LC_ALL=C sed -E 'y/ABCDEFGHIJKLMNOPQRSTUVWXYZ/abcdefghijklmnopqrstuvwxyz/; s/[^a-z0-9 _-]//g; s/ /-/g'; }
bad=""
while IFS= read -r f; do
  while IFS= read -r link; do
    p=${link%%#*}; a=${link#"$p"}; a=${a#\#}; t=$(dirname "$f")/$p; [ -n "$p" ] || t=$f
    [ -e "$t" ] && { [ -z "$a" ] || [ -d "$t" ] || anchors "$t" | grep -xF -- "$a" >/dev/null; } || bad="$bad ${f#"$REPO"/}:$link"
  # paths.md quotes the SKILL.md header, whose link resolves from a skill
  # directory; plugin-paths.test.sh checks it there.
  done < <(grep -v '^\*\*Paths:\*\* ' "$f" | grep -oE '\]\([^) :{}]*[.#][^) :{}]*\)' | sed 's/^](//; s/)$//' | sort -u)
done < <(find "$ROOT" -name '*.md'; echo "$ADR"; echo "$REPO/docs/stenswf/decisions/2026-12-16-coordinate-driver.md"; echo "$SADR")
assert_eq "every relative link and anchor resolves" "$bad" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
