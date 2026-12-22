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
# The driver's run ID is the trace. Workers export it as STENSWF_TRACE, the
# logger records it, and `--trace` selects one run's entries, issue or not.
SCRIPTS="$HERE/../scripts"
CO="$HERE/../skills/coordinate/SKILL.md"
ROUTE="$HERE/../references/coordination-route.md"
FL="$HERE/../references/feedback-log.md"
TODAY="$FB/$(date -u +%F).jsonl"
trlog() { STENSWF_TRACE="$1" STENSWF_SKILL="$2" STENSWF_ISSUE="$3" bash "$LOG" "$4" "$5" "${6:-}"; }
last() { tail -n 1 "$TODAY"; }
trlog 'r"1' ship 5 tool_failure "quoted trace"
assert_eq "a set STENSWF_TRACE is recorded as the trace field" "$(last | jq -r .trace)" 'r"1'
env -u STENSWF_TRACE STENSWF_SKILL=ship STENSWF_ISSUE=5 bash "$LOG" tool_failure "no trace"
assert_eq "without STENSWF_TRACE the entry has no trace field" "$(last | jq 'has("trace")')" "false"
STENSWF_TRACE= STENSWF_SKILL=ship STENSWF_ISSUE=5 bash "$LOG" tool_failure "empty trace"
assert_eq "an empty STENSWF_TRACE counts as unset" "$(last | jq 'has("trace")')" "false"

# Any text comes back intact through --trace: an ANSI colour, other control
# characters, quotes, backslashes, tabs and newlines.
WILD=$'\e[31mred\e[0m \x01\x7f "q" \\back\\ \ttab\nline two\r'
trlog wild "$WILD" 9 tool_failure "$WILD" "$WILD"
assert_eq "--trace returns the summary, evidence and skill as logged" \
  "$(bash "$LOG" --trace wild | jq -c '[.summary, .evidence, .skill, .issue]')" \
  "$(jq -cn --arg w "$WILD" '[$w, $w, $w, 9]')"

# Workers log in parallel: every record lands whole, once, under its trace.
# Long evidence makes a record that is written in pieces easy to split.
EV=$(printf 'e%.0s' $(seq 1 3000))
for i in $(seq 1 25); do
  trlog par-a ship 7 tool_failure "a$i" "$EV" &
  trlog par-b plan "" missing_artifact "b$i" "$EV" &
done
wait
for t in a b; do
  assert_eq "parallel writers: each par-$t summary survives exactly once, under its own trace" \
    "$(bash "$LOG" --trace "par-$t" | jq -r .summary | sort)" "$(seq 1 25 | sed "s/^/$t/" | sort)"
done
assert_eq "parallel writers: every record is one whole line" \
  "$(grep -c '"trace":"par-' "$TODAY"):$(grep '"trace":"par-' "$TODAY" | jq -R 'fromjson? | .summary' | wc -l | tr -d ' ')" "50:50"

# A whole coordinated run, replayed: the driver's run, its re-entry, its
# workers (one without an issue), a peer session without a trace, another run.
RUN=$(bash "$SCRIPTS/run-record.sh" run_start coordinate)
bash "$SCRIPTS/run-record.sh" run_issues "$RUN" 40 >/dev/null
assert_eq "re-entry finds the driver's run, so its trace survives" \
  "$(bash "$SCRIPTS/run-record.sh" run_find coordinate 40)" "$RUN"
printf '{"ts":"2000-01-02T00:00:00Z","skill":"triage-issue","phase":"","issue":null,"category":"missing_artifact","summary":"yesterday, same run","evidence":"","trace":"%s"}\n' "$RUN" \
  > "$FB/2000-01-02.jsonl"
trlog "$RUN" prd-to-issues "" ambiguous_instruction "no issue number"
trlog "$RUN" ship 41 tool_failure "gh flaked"
trlog "$RUN" ship 41 tool_failure "gh flaked" "ci.log:3"
trlog "$RUN" ship 41 tool_failure "gh flaked" "ci.log:9"
trlog "${RUN}x" ship 41 tool_failure "another run's"
trlog "" ship 41 tool_failure "a peer session's"
SEL=$(bash "$LOG" --trace "$RUN")
assert_eq "--trace prints exactly that trace's entries, across day logs, in order" \
  "$(printf '%s\n' "$SEL" | jq -r .summary | paste -sd '|' -)" "yesterday, same run|no issue number|gh flaked|gh flaked|gh flaked"
assert_eq "--trace prints the logged lines as they are" "$(printf '%s\n' "$SEL" | sed -n 4p)" \
  "$(grep -F '"ci.log:3"' "$TODAY")"
assert_eq "--trace of an unknown trace prints nothing" "$(bash "$LOG" --trace nobody 2>&1)" ""
OUT=$(bash "$LOG" --trace 2>&1); RC=$?
assert_eq "--trace without an ID is a usage error" "$RC" "2"

# The coordinator's logging block in feedback-log.md, replayed as written.
FBLOCK=$(given "$(fenced_bash "## Coordinator friction" "$FL")" RUN)
FBLOCK=${FBLOCK//\{plugin\}\/scripts/$SCRIPTS}
FBLOCK=${FBLOCK//<issue>/41}; FBLOCK=${FBLOCK//<category>/contract_violation}
FBLOCK=${FBLOCK//<summary>/ship ended without NEXT_STEP}; FBLOCK=${FBLOCK//<evidence>/.stenswf/_runs/$RUN/envelope.txt}
( RUN=$RUN; eval "$FBLOCK" )
assert_eq "the driver's own entry is under its trace, as coordinate on the worker's issue" \
  "$(bash "$LOG" --trace "$RUN" | tail -n 1 | jq -c '[.skill, .issue, .category]')" '["coordinate",41,"contract_violation"]'
( unset RUN; eval "$FBLOCK" )
assert_eq "without a driver run the coordinator logs with no trace" "$(last | jq -c '[.skill, has("trace")]')" '["coordinate",false]'

# The merge hand-back's report, replayed from coordination-route.md.
RBLOCK=$(given "$(fenced_bash "## Friction report" "$ROUTE")" RUN)
RBLOCK=${RBLOCK//\{plugin\}\/scripts/$SCRIPTS}
report() { ( RUN=$1; eval "$RBLOCK" ) 2>/dev/null; }
REPORT=$(report "$RUN")
for c in ambiguous_instruction:1 contract_violation:1 missing_artifact:1 tool_failure:3; do
  assert_eq "report: the count of ${c%%:*}" "$(printf '%s\n' "$REPORT" | grep -cE "^${c%%:*}\W+${c##*:}\$")" "1"
done
for s in "no issue number" "ship ended without NEXT_STEP" "yesterday, same run" "gh flaked"; do
  assert_eq "report: \"$s\" is listed once" "$(printf '%s\n' "$REPORT" | grep -cF "$s")" "1"
done
GH=$(printf '%s\n' "$REPORT" | grep -F "gh flaked")
for f in ship "#41" ci.log:3 "×3"; do assert_match "report: the repeated entry shows $f" "$GH" "$f"; done
assert_match "report: the driver's entry shows its evidence" \
  "$(printf '%s\n' "$REPORT" | grep -F "NEXT_STEP")" ".stenswf/_runs/$RUN/envelope.txt"
assert_match "report: the log path" "$REPORT" ".stenswf/_feedback/"
assert_match "report: and how to select the run" "$REPORT" "--trace $RUN"
QUIET=$(report quiet)
assert_eq "report: an empty run lists no entry" "$(printf '%s\n' "$QUIET" | grep -c '^- ')" "0"
assert_nomatch "report: an empty run is complete" "$(printf '%s' "$QUIET" | tr '[:upper:]' '[:lower:]')" "incomplete"

# A day log that cannot be read is no empty run: --trace fails and prints
# what it could read, and the report says it is incomplete. A dangling link
# fails to read whoever runs the test.
ln -s "$FB/gone" "$FB/2000-01-03.jsonl"
OUT=$(bash "$LOG" --trace "$RUN" 2>/dev/null); RC=$?
assert_eq "an unreadable day log: --trace fails" "$RC" "1"
assert_eq "and still prints the entries it could read" "$OUT" "$(cat <<<"$SEL"; bash "$LOG" --trace "$RUN" 2>/dev/null | tail -n 1)"
assert_match "and says which log" "$(bash "$LOG" --trace "$RUN" 2>&1 >/dev/null)" "2000-01-03.jsonl"
BAD=$(report "$RUN")
assert_match "an unreadable day log: the report is flagged incomplete" "$(printf '%s' "$BAD" | tr '[:upper:]' '[:lower:]')" "incomplete"
assert_match "and keeps the entries it read" "$BAD" "gh flaked"
QBAD=$(report quiet)
assert_match "an unreadable day log: an empty selection is flagged incomplete" "$(printf '%s' "$QBAD" | tr '[:upper:]' '[:lower:]')" "incomplete"
assert_nomatch "and never claims the run was quiet" "$QBAD" "$(printf '%s\n' "$QUIET" | head -n 1)"
assert_match "and names why the log could not be read" "$(printf "%s\n" "$BAD" | grep "^INCOMPLETE: the friction log could not be read (")" "2000-01-03.jsonl"
rm "$FB/2000-01-03.jsonl"
NG=$(mktemp -d); NOGIT=$(cd "$NG" && report "$RUN"); rm -rf "$NG"
assert_match "outside a git repository: the report names why" "$(printf "%s\n" "$NOGIT" | grep "^INCOMPLETE: the friction log could not be read (.*); this report is partial.$")" "not inside a git repository"
mv "$FB" "$FB.saved"
printf 'x\n' > "$FB"
OUT=$(bash "$LOG" --trace "$RUN" 2>&1); RC=$?
assert_eq "a day-log folder that is not a folder: --trace fails" "$RC" "1"
rm "$FB"
OUT=$(bash "$LOG" --trace "$RUN" 2>&1); RC=$?
assert_eq "no day logs yet: --trace prints nothing and succeeds" "$RC:$OUT" "0:"
mv "$FB.saved" "$FB"

# The wiring: the brief carries the trace, each worker exports it, the merge
# hand-back links the report.
assert_match "feedback-session's logging block exports STENSWF_TRACE" \
  "$(fenced_bash "## During the session (logging)" "$HERE/../references/feedback-session.md")" "export STENSWF_TRACE="
BRIEF=$(between '^## Brief' "$CO" '^## ')
assert_eq "coordinate's brief template has the line Trace: <run-id>" "$(printf '%s\n' "$BRIEF" | grep -cx 'Trace: <run-id>')" "1"
assert_match "the Brief rule names STENSWF_TRACE" "$BRIEF" "STENSWF_TRACE"
assert_eq "Trace: <run-id> is defined in coordinate's Brief alone" "$(grep -c 'Trace: <run-id>' "$CO" "$ROUTE" | paste -sd ' ' -)" \
  "$CO:1 $ROUTE:0"
assert_match "the driver's DISPATCH step adds Trace:" \
  "$(between '^   - `DISPATCH <skill> <args>`' "$CO" '^   - `DISPATCH review-loop')" "Trace:"
assert_match "the merge summary links the friction report" \
  "$(between '^3[.] Hand back' "$CO" '^   For any other kind')" "coordination-route.md#friction-report"
assert_eq "coordinate links the friction report once" "$(grep -c 'coordination-route.md#friction-report' "$CO")" "1"
# The report shows at the merge, capped and done hand-backs, never at the others.
FRS=$(between '^## Friction report' "$ROUTE" '^```bash')
for k in merge capped done; do assert_match "the report shows at HANDBACK $k" "$FRS" "HANDBACK $k"; done
for k in parked blocked stopped; do assert_nomatch "the report rule never shows it at $k" "$FRS" "HANDBACK $k"; done
OTHER=$(between '^   For any other kind' "$CO" '^   You never merge')
assert_match "the driver's capped summary also ends with the friction report" "$OTHER" "\`capped\`"
assert_match "and names the report" "$OTHER" "friction report"
# Each coordinator event of D12 maps to its category in one table.
ROWS=$(between '^## Coordinator friction' "$FL" '^## ' | grep '^| ' | tail -n +2)
for m in "replaced|tool_failure" ".failed|tool_failure" "cap|tool_failure" "malformed envelope|contract_violation" \
  "NEXT_STEP|contract_violation" "tier below human-tier|contract_violation" "overriding|user_override" \
  "evidence line|contract_violation"; do
  r=$(printf '%s\n' "$ROWS" | grep -F "${m%%|*}")
  assert_eq "coordinator friction: the ${m%%|*} event is one row, as ${m##*|}" \
    "$(printf '%s\n' "$r" | awk -F'|' 'NF { n++; c = $3; e = $4 } END { gsub(/[ `]/, "", c); gsub(/ /, "", e); print n ":" c ":" (e != "") }')" "1:${m##*|}:1"
done
assert_eq "coordinator friction: eight events" "$(printf '%s\n' "$ROWS" | grep -c .)" "8"

# The monitor's overdue and dead workers log through that table: one link,
# no category of its own.
MONW=$(between '^## Overdue and dead workers' "$HERE/../references/coordination-monitor.md" '^## ')
assert_eq "the overdue/dead-worker rule links Coordinator friction once" \
  "$(printf '%s\n' "$MONW" | grep -o 'feedback-log[.]md#coordinator-friction' | wc -l | tr -d ' ')" "1"
assert_eq "and names no category itself" \
  "$(printf '%s\n' "$MONW" | grep -cE 'contract_violation|ambiguous_instruction|missing_artifact|tool_failure|user_override')" "0"

# "Who must log" names every skill that logs, and only those.
loggers=$(grep -rlE 'feedback-(session|log)[.]md|log-issue[.]sh' "$HERE/../skills" | sed -E 's#.*/skills/([^/]+)/.*#\1#' | sort -u)
listed=$(between '^## Who must log' "$FL" '^Craft skills' | grep -oE '`[a-z-]+`' | tr -d '`' | sort -u)
assert_match "coordinate logs" "$loggers" "coordinate"
assert_eq "\"Who must log\" names every skill that logs" "$listed" "$loggers"

# No identity in the shell (#131): the entry is still written, as skill
# "unknown", and a warning names the missing variable so the agent notices.
SINCE=$(date -u +%FT%TZ)
ERR=$(bash "$LOG" tool_failure "no identity" 2>&1 >/dev/null)
assert_eq "an entry without an identity is still written, as unknown" \
  "$(tail -qn1 "$FB/$(date -u +%F).jsonl" | jq -c '[.skill, .issue, .summary]')" '["unknown",null,"no identity"]'
assert_match "and log-issue.sh warns that STENSWF_SKILL is unset" "$ERR" "STENSWF_SKILL is unset"
assert_match "naming where the identity goes" "$ERR" "paths.md#feedback-identity"
assert_eq "an entry with an identity writes no warning" \
  "$(STENSWF_SKILL=ship STENSWF_ISSUE=5 bash "$LOG" tool_failure "with identity" 2>&1 >/dev/null)" ""

# The reference captures a start time, never a line count.
FS=$(cat "$HERE/../references/feedback-session.md")
assert_nomatch "feedback-session no longer counts log lines" "$FS" "wc -l"
assert_match "feedback-session pings via log-issue.sh --ping" "$FS" 'bash "{plugin}/scripts/log-issue.sh" --ping'
assert_nomatch "feedback-log no longer restates the ping" "$(cat "$HERE/../references/feedback-log.md")" "SESSION_START_N"
assert_eq "no skill counts feedback log lines itself" \
  "$(grep -rlE 'SESSION_START_N|wc -l < "\$FB_LOG"' "$HERE/../skills" "$HERE/../references")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
