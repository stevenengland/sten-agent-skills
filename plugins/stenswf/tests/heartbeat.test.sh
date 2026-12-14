#!/usr/bin/env bash
# Behavior tests for the per-run, per-role heartbeat (`scripts/heartbeat.sh`).
#
# A coordinator reads one line per role: a reviewer and an applier on one issue
# must never overwrite each other, and a beat must replace, never append.
#
# Run: bash plugins/stenswf/tests/heartbeat.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SCRIPT="$HERE/../scripts/heartbeat.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
git init -q "$WORK/repo"
mkdir -p "$WORK/repo/sub"

# From a subdirectory, as a skill may run it.
hb() { ( cd "$WORK/repo/sub" && bash "$SCRIPT" "$@" ); }
DIR="$WORK/repo/.stenswf/61/heartbeat"
TS='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z'

hb 61 reviewer review-loop-20261213T100000Z review-loop phase-1
assert_file "a heartbeat creates the missing directory and the role file" "$DIR/reviewer"
L=$(cat "$DIR/reviewer")
[[ "$L" =~ ^$TS\ review-loop-20261213T100000Z\ review-loop\ phase-1\ -$ ]] \
  && ok "the line is <iso8601-utc> <run> <skill> <phase> - without a pid" \
  || fail "the line is <iso8601-utc> <run> <skill> <phase> - without a pid (got '$L')"
assert_eq "the heartbeat is ignored by git" \
  "$(git -C "$WORK/repo" check-ignore -q .stenswf/61/heartbeat/reviewer && echo ignored)" "ignored"

hb 61 applier apply-loop-20261213T100500Z apply-loop phase-1
hb 61 reviewer review-loop-20261213T100000Z review-loop phase-2 4242
assert_eq "a later beat replaces the file with exactly one line" "$(wc -l < "$DIR/reviewer" | tr -d ' ')" "1"
[[ "$(cat "$DIR/reviewer")" =~ ^$TS\ review-loop-20261213T100000Z\ review-loop\ phase-2\ 4242$ ]] \
  && ok "a wait records the waited-on pid" || fail "a wait records the waited-on pid (got '$(cat "$DIR/reviewer")')"
assert_match "a beat for another role leaves this file untouched" "$(cat "$DIR/applier")" " apply-loop phase-1 -"
assert_eq "no temporary file is left behind" "$(ls -A "$DIR" | tr '\n' ' ')" "applier reviewer "

# Heartbeats are coordinated-only: no run ID means nothing to beat for.
hb 62 shipper - ship phase-1; RC1=$?
hb 62 shipper "" ship phase-1; RC2=$?
assert_eq "a beat without a run ID succeeds and writes nothing" "$RC1:$RC2:$(ls -A "$WORK/repo/.stenswf/62" 2>/dev/null)" "0:0:"

ERR=$(hb 61 reviewer 2>&1); RC=$?
assert_eq "missing arguments fail" "$RC" "1"
assert_match "missing arguments print the usage" "$ERR" "usage: heartbeat <N> <role> <run> <skill> <phase> [pid]"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
