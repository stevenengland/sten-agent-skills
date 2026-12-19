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

# --- heartbeat_overdue <issue> <role> <run> <cap-min>: the active worker's beat alone
# One `<phase> <age-min>` when that role's beat names that run and is older
# than the cap; an earlier worker's beat, or another role's, never counts.
ago() { date -u -d "@$(( $(date -u +%s) - $1 * 60 ))" +%FT%TZ 2>/dev/null || date -u -r "$(( $(date -u +%s) - $1 * 60 ))" +%FT%TZ; }
mkdir -p "$WORK/repo/.stenswf/70/heartbeat"
beat() { printf '%s %s %s %s -\n' "$(ago "$2")" "$3" "$4" "$5" > "$WORK/repo/.stenswf/70/heartbeat/$1"; }
beat driver 50 coordinate-20261216T100000Z coordinate ship
beat shipper 45 ship-20261216T100100Z ship step-3
beat planner 31 plan-20261216T100200Z plan phase4
over() { ( cd "$WORK/repo/sub" && bash "$SCRIPT" heartbeat_overdue "$@" ); }
assert_eq "the worker's beat older than its cap: its phase and age in minutes" "$(over 70 shipper ship-20261216T100100Z 30)" "step-3 45"
assert_eq "within its cap: nothing" "$(over 70 shipper ship-20261216T100100Z 60)" ""
assert_eq "an earlier worker's beat in the role is not the active worker's" "$(over 70 shipper ship-20261216T120000Z 30)" ""
assert_eq "another role's beat never counts, the driver's included" "$(over 70 reviewer coordinate-20261216T100000Z 30)" ""
assert_eq "an issue with no beats: nothing, and success" "$(over 71 shipper ship-20261216T100100Z 30; echo "rc=$?")" "rc=0"
( cd "$WORK/repo/sub" && . "$SCRIPT" && heartbeat_overdue 70 planner plan-20261216T100200Z 30 ) > "$WORK/sourced.txt"
assert_eq "sourced, the same" "$(cat "$WORK/sourced.txt")" "phase4 31"
# The driver's beat, replayed from coordinate's Driver section: role `driver`.
DB=$(awk '/beat as `driver`/ { s = 1 } s && /^ *```bash$/ { on = 1; next } on && /^ *```$/ { exit } on' "$HERE/../skills/coordinate/SKILL.md")
assert_match "coordinate has the driver's beat" "$DB" "heartbeat.sh"
DB=${DB//\{plugin\}\/scripts/$HERE/../scripts}; DB=${DB//<issue>/72}; DB=${DB//<skill-or-checks>/ship}; DB=$(given "$DB" RUN)
( cd "$WORK/repo/sub" && RUN=coordinate-20261216T100000Z bash -c "$DB" )
assert_match "the driver beats as role driver, naming what it waits on" \
  "$(cat "$WORK/repo/.stenswf/72/heartbeat/driver" 2>/dev/null)" " coordinate-20261216T100000Z coordinate ship -"

ERR=$(over 70 shipper 30 2>&1); RC=$?
assert_eq "a missing argument fails" "$RC" "1"
assert_match "a missing argument prints the usage" "$ERR" "usage: heartbeat_overdue <issue> <role> <run> <cap-min>"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
