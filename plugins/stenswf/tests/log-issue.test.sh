#!/usr/bin/env bash
# Behavior tests for the feedback boundary ping (`log-issue.sh --ping`).
#
# The ping counted new lines in the shared day log, so a session reported
# the peer loop's or an earlier skill's entries as its own (#86 K11), and its
# baseline `wc -l < "$FB_LOG"` printed an error while the log did not exist
# yet (#86 K31). The ping now counts only entries of this skill and issue
# written since the session started.
#
# Run: bash plugins/stenswf/tests/log-issue.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
LOG="$HERE/../scripts/log-issue.sh"
FB=".stenswf/_feedback"

log()  { STENSWF_SKILL="$1" STENSWF_ISSUE="$2" bash "$LOG" tool_failure "$3"; }
ping() { STENSWF_SKILL="$1" STENSWF_ISSUE="$2" bash "$LOG" --ping "$3" 2>&1; }

# No log yet: silent, no error.
assert_eq "no log yet: no ping and no error" "$(ping ship 5 2026-01-01T00:00:00Z)" ""

mkdir -p "$FB"
printf '{"ts":"2000-01-01T00:00:00Z","skill":"ship","phase":"","issue":5,"category":"tool_failure","summary":"old","evidence":""}\n' \
  > "$FB/2000-01-01.jsonl"
SINCE=$(date -u +%FT%TZ)
log ship 5 "mine one"
log ship 5 "mine two"
log review-loop 5 "the peer loop's"
log ship 6 "another issue's"
printf 'not json\n' >> "$FB/$(date -u +%F).jsonl"
printf '{"ts":"2999-01-01T00:00:00Z","skill":"ship","phase":"","issue":5,"category":"tool_failure","summary":"after midnight","evidence":""}\n' \
  > "$FB/2999-01-01.jsonl"

assert_eq "counts only this skill's and issue's entries since the start, across day logs" \
  "$(ping ship 5 "$SINCE")" "stenswf: 3 workflow issues reported this session — see .stenswf/_feedback/"
assert_eq "the peer loop sees only its own entry" \
  "$(ping review-loop 5 "$SINCE")" "stenswf: 1 workflow issues reported this session — see .stenswf/_feedback/"
assert_eq "nothing of its own: no ping" "$(ping plan 5 "$SINCE")" ""
assert_eq "a skill without an issue counts entries without one" "$(log prd-to-issues '' x; ping prd-to-issues '' "$SINCE")" \
  "stenswf: 1 workflow issues reported this session — see .stenswf/_feedback/"
OUT=$(STENSWF_SKILL=ship bash "$LOG" --ping 2>&1); RC=$?
assert_eq "--ping without a start time is a usage error" "$RC" "2"
assert_match "and says how to call it" "$OUT" "usage"

# --- the run-wide trace (#113) ----------------------------------------------
# The driver's run ID is the trace: its briefs carry `Trace: <run-id>`, each
# worker exports it as STENSWF_TRACE, and log-issue.sh records it. One
# coordinated run's friction is then selected by it, whatever the skill logged
# under, issue number or not, and other sessions' entries stay out.
SCRIPTS="$HERE/../scripts"
CO="$HERE/../skills/coordinate/SKILL.md"
ROUTE="$HERE/../references/coordination-route.md"
FL="$HERE/../references/feedback-log.md"
trlog() { STENSWF_TRACE="$1" STENSWF_SKILL="$2" STENSWF_ISSUE="$3" bash "$LOG" "$4" "$5" "${6:-}"; }
last() { tail -n 1 "$FB/$(date -u +%F).jsonl"; }
trlog 'r"1' ship 5 tool_failure "quoted trace"
assert_eq "a set STENSWF_TRACE is recorded as the trace field" "$(last | jq -r .trace)" 'r"1'
env -u STENSWF_TRACE STENSWF_SKILL=ship STENSWF_ISSUE=5 bash "$LOG" tool_failure "no trace"
assert_eq "without STENSWF_TRACE the entry has no trace field" "$(last | jq 'has("trace")')" "false"
STENSWF_TRACE= STENSWF_SKILL=ship STENSWF_ISSUE=5 bash "$LOG" tool_failure "empty trace"
assert_eq "an empty STENSWF_TRACE counts as unset" "$(last | jq 'has("trace")')" "false"

# A whole coordinated run, replayed: the driver's run, its re-entry, its
# workers (one without an issue), a peer session without a trace, another run.
RUN=$(bash "$SCRIPTS/run-record.sh" run_start coordinate)
bash "$SCRIPTS/run-record.sh" run_issues "$RUN" 40 >/dev/null
assert_eq "re-entry finds the driver's run, so its trace survives" \
  "$(bash "$SCRIPTS/run-record.sh" run_find coordinate 40)" "$RUN"
printf '{"ts":"2000-01-02T00:00:00Z","skill":"triage-issue","phase":"","issue":null,"category":"missing_artifact","summary":"yesterday, same run","evidence":"","trace":"%s"}\n' "$RUN" \
  > "$FB/2000-01-02.jsonl"
trlog "$RUN" prd-to-issues "" ambiguous_instruction "no issue number"
trlog "$RUN" ship 41 tool_failure "gh flaked" "ci.log:3"
trlog "$RUN" ship 41 tool_failure "gh flaked" "ci.log:9"
trlog "${RUN}x" ship 41 tool_failure "another run's"
trlog "" ship 41 tool_failure "a peer session's"
SEL=$(bash "$LOG" --trace "$RUN")
assert_eq "--trace prints exactly that trace's entries, across day logs, in order" \
  "$(printf '%s\n' "$SEL" | jq -r .summary | paste -sd '|' -)" "yesterday, same run|no issue number|gh flaked|gh flaked"
assert_eq "--trace prints the logged lines as they are" "$(printf '%s\n' "$SEL" | sed -n 3p)" \
  "$(grep -F '"ci.log:3"' "$FB/$(date -u +%F).jsonl")"
assert_eq "--trace of an unknown trace prints nothing" "$(bash "$LOG" --trace nobody 2>&1)" ""
OUT=$(bash "$LOG" --trace 2>&1); RC=$?
assert_eq "--trace without an ID is a usage error" "$RC:$OUT" "2:usage: log-issue.sh --trace <id>"

# The driver logs its own friction with the block coordinate's Friction
# section shows; replayed as written, with the placeholders filled in.
FBLOCK=$(fenced_bash "## Friction" "$CO")
assert_match "coordinate's Friction section shows the logging block" "$FBLOCK" "log-issue.sh"
FBLOCK=${FBLOCK//..\/..\/scripts/$SCRIPTS}
FBLOCK=${FBLOCK//<issue>/41}; FBLOCK=${FBLOCK//<category>/contract_violation}
FBLOCK=${FBLOCK//<summary>/ship ended without NEXT_STEP}; FBLOCK=${FBLOCK//<evidence>/.stenswf/_runs/$RUN/envelope.txt}
( RUN=$RUN; eval "$FBLOCK" )
assert_eq "the driver's own entry is under its trace, as coordinate on the worker's issue" \
  "$(bash "$LOG" --trace "$RUN" | tail -n 1 | jq -c '[.skill, .issue, .category]')" '["coordinate",41,"contract_violation"]'
( unset RUN; eval "$FBLOCK" )
assert_eq "without a driver run the coordinator logs with no trace" "$(last | jq -c '[.skill, has("trace")]')" '["coordinate",false]'

# The merge hand-back's report, replayed from coordination-route.md.
RBLOCK=$(fenced_bash "## Friction report" "$ROUTE")
RBLOCK=${RBLOCK//..\/..\/scripts/$SCRIPTS}
REPORT=$( RUN=$RUN; eval "$RBLOCK" )
assert_eq "the report: counts per category, deduplicated summaries with skill, issue and evidence, the log path" "$REPORT" \
"ambiguous_instruction: 1
contract_violation: 1
missing_artifact: 1
tool_failure: 2
- ambiguous_instruction — prd-to-issues: no issue number
- contract_violation — coordinate #41: ship ended without NEXT_STEP (.stenswf/_runs/$RUN/envelope.txt)
- missing_artifact — triage-issue: yesterday, same run
- tool_failure — ship #41: gh flaked (ci.log:3) ×2
Log: .stenswf/_feedback/ (log-issue.sh --trace $RUN)"
assert_eq "a run without friction says so" "$( RUN=quiet; eval "$RBLOCK" )" \
"No friction logged.
Log: .stenswf/_feedback/ (log-issue.sh --trace quiet)"

# The wiring: the brief's Trace: line is exported, and the docs name it once.
FS=$(cat "$HERE/../references/feedback-session.md")
assert_match "feedback-session exports the brief's Trace: as STENSWF_TRACE" "$FS" "export STENSWF_TRACE=<the brief's Trace: value>"
BRIEF=$(between '^## Brief' "$CO" '^## ')
assert_match "coordinate's brief template carries the trace line" "$BRIEF" "Trace: <run-id>"
assert_match "the Trace: line is never Run ID:" "$BRIEF" "never \`Run ID:\`"
assert_eq "Trace: <run-id> is defined in coordinate's Brief alone" "$(grep -c 'Trace: <run-id>' "$CO" "$ROUTE" | paste -sd ' ' -)" \
  "$CO:1 $ROUTE:0"
assert_match "the driver's DISPATCH step links the trace line" \
  "$(between '^   - `DISPATCH <skill> <args>`' "$CO" '^   - `DISPATCH review-loop' | tr -s '[:space:]' ' ')" "[\`Trace:\`](#brief)"
assert_match "the merge summary ends with the friction report" \
  "$(between '^3[.] Hand back' "$CO" '^   For any other kind' | tr -s '[:space:]' ' ')" \
  "the [friction report](../../references/coordination-route.md#friction-report)"
FR=$(between '^## Friction report' "$ROUTE" '^## ' | tr -s '[:space:]' ' ')
assert_match "only the merge hand-back shows the report" "$FR" "Only \`HANDBACK merge\` shows it"
# Each coordinator event in D12 maps to its category in one table.
CF=$(between '^## Coordinator friction' "$FL" '^## ' | tr -s '[:space:]' ' ')
for row in "A worker replaced|tool_failure" "A subagent-request item written as \`<name>.failed\`|tool_failure" \
  "A worker over its cap|tool_failure" "A malformed envelope|contract_violation" \
  "A final output without a terminal line or \`NEXT_STEP\`|contract_violation" \
  "A worker tier below human-tier content|contract_violation" \
  "The owner overriding a relayed recommendation|user_override"; do
  assert_match "coordinator friction: ${row%%|*}" "$CF" "| ${row%%|*} | \`${row##*|}\` |"
done

# "Who must log" names every skill that logs, and only those.
loggers=$(grep -rlE 'feedback-session[.]md|log-issue[.]sh' "$HERE/../skills" | sed -E 's#.*/skills/([^/]+)/.*#\1#' | sort -u)
listed=$(between '^## Who must log' "$FL" '^Craft skills' | grep -oE '`[a-z-]+`' | tr -d '`' | sort -u)
assert_match "coordinate logs" "$loggers" "coordinate"
assert_eq "\"Who must log\" names every skill that logs" "$listed" "$loggers"

# The reference captures a start time, never a line count.
FS=$(cat "$HERE/../references/feedback-session.md")
assert_nomatch "feedback-session no longer counts log lines" "$FS" "wc -l"
assert_match "feedback-session pings via log-issue.sh --ping" "$FS" 'bash ../../scripts/log-issue.sh --ping'
assert_nomatch "feedback-log no longer restates the ping" "$(cat "$HERE/../references/feedback-log.md")" "SESSION_START_N"
assert_eq "no skill counts feedback log lines itself" \
  "$(grep -rlE 'SESSION_START_N|wc -l < "\$FB_LOG"' "$HERE/../skills" "$HERE/../references")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
