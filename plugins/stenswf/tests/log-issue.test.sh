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

# The reference captures a start time, never a line count.
FS=$(cat "$HERE/../references/feedback-session.md")
assert_nomatch "feedback-session no longer counts log lines" "$FS" "wc -l"
assert_match "feedback-session pings via log-issue.sh --ping" "$FS" 'bash ../../scripts/log-issue.sh --ping'
assert_nomatch "feedback-log no longer restates the ping" "$(cat "$HERE/../references/feedback-log.md")" "SESSION_START_N"
assert_eq "no skill counts feedback log lines itself" \
  "$(grep -rlE 'SESSION_START_N|wc -l < "\$FB_LOG"' "$HERE/../skills" "$HERE/../references")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
