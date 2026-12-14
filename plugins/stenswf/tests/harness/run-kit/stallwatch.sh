#!/usr/bin/env bash
# Watch a harness for inactivity, for one bounded stretch. Prints one line and
# exits 0:
#   STALL: ...    nothing changed for <quiet-s> seconds (default 1200)
#   REARM: ...    <max-s> seconds passed without a stall (default 6600, under
#                 the host's 2 h background limit); start a new watcher
#   stallwatch stopped   its sentinel was removed
#   stallwatch.sh <harness-dir> [<quiet-s> [<max-s>]]
# Progress = the newest mtime under results/, repo/ (with .git and .stenswf),
# origin.git/ and gh-state/. The sentinel is <harness-dir>/.stallwatch.<pid>;
# remove it (or stop the task) to end the watcher early. STALLWATCH_POLL sets
# the poll interval in seconds (default 60).
set -u
[ $# -ge 1 ] && [ -d "$1" ] || { echo "usage: stallwatch.sh <harness-dir> [<quiet-s> [<max-s>]]" >&2; exit 2; }
IT=$1 QUIET=${2:-1200} MAX=${3:-6600} POLL=${STALLWATCH_POLL:-60}
SENT="$IT/.stallwatch.$$"
touch "$SENT"
trap 'rm -f "$SENT"' EXIT
start=$(date +%s)
newest() {
  local t
  t=$(find "$IT/results" "$IT/repo" "$IT/origin.git" "$IT/gh-state" -printf '%T@\n' 2>/dev/null | sort -n | tail -1)
  echo "${t%.*}"
}
while [ -e "$SENT" ]; do
  now=$(date +%s) last=$(newest)
  age=$(( now - ${last:-$start} ))
  if [ "$age" -ge "$QUIET" ]; then echo "STALL: no harness progress for ${age}s at $(date -u +%H:%M:%SZ)"; exit 0; fi
  if [ $(( now - start )) -ge "$MAX" ]; then echo "REARM: no stall in ${MAX}s (bound reached at $(date -u +%H:%M:%SZ)); start a new watcher"; exit 0; fi
  sleep "$POLL"
done
echo "stallwatch stopped"
