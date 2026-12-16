#!/usr/bin/env bash
# stenswf feedback logger — canonical writer for .stenswf/_feedback/<date>.jsonl.
# Schema: references/feedback-log.md.
#
# Usage:
#   log-issue.sh <category> <summary> [evidence]
#   log-issue.sh --ping <since>
#   log-issue.sh --trace <id>
#
# --ping prints the boundary ping of references/feedback-session.md: the
# entries of this skill and issue logged at or after <since> (UTC,
# %Y-%m-%dT%H:%M:%SZ), in any day log; nothing when there are none.
#
# --trace prints the entries logged under that trace, as they are, from every
# day log in order: one coordinated run's friction, issue number or not. It
# exits 1, after printing what it could read, when a day log cannot be read.
#
# Env (optional, set by the caller):
#   STENSWF_SKILL        — current skill name (e.g. ship-light). Default: "unknown".
#   STENSWF_PHASE        — current phase (e.g. preflight). Default: "".
#   STENSWF_ISSUE        — current issue number. Default: "".
#   STENSWF_TRACE        — the run-wide trace (a driver's `Trace:`). Recorded as
#                          `trace` when set; no field otherwise.
#
# Fixed categories: contract_violation | ambiguous_instruction |
#                   missing_artifact  | tool_failure | user_override |
#                   behavior_change_override

set -eu

HOME_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HOME_DIR/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
DIR=".stenswf/_feedback"

# Entries of this session: same skill and issue, logged since <since>. The
# day logs are shared, so a line count would take in a peer's entries.
ping() {
  local n
  n=$(cat "$DIR"/*.jsonl 2>/dev/null | jq -R --arg since "$1" \
      --arg skill "${STENSWF_SKILL:-unknown}" --arg issue "${STENSWF_ISSUE:-}" '
    fromjson? | select(.ts >= $since and .skill == $skill
      and ((.issue // "") | tostring) == $issue) | 1' | wc -l | tr -d ' ')
  [ "${n:-0}" -eq 0 ] ||
    echo "stenswf: $n workflow issues reported this session — see $DIR/"
}

# One trace's lines, day log by day log. No log folder yet is an empty run;
# one that cannot be read is a failure, never an empty run.
trace() {
  local f lines rc=0
  [ -e "$DIR" ] || [ -L "$DIR" ] || return 0
  [ -d "$DIR" ] && [ -r "$DIR" ] && [ -x "$DIR" ] \
    || { echo "log-issue: cannot read $DIR" >&2; return 1; }
  shopt -s nullglob
  for f in "$DIR"/*.jsonl; do
    lines=$(cat -- "$f" 2>/dev/null) || { echo "log-issue: cannot read $f" >&2; rc=1; continue; }
    printf '%s\n' "$lines" \
      | jq -Rr --arg t "$1" '. as $l | fromjson? | select(type == "object" and .trace == $t) | $l' \
      || rc=1
  done
  return "$rc"
}

if [ "${1:-}" = "--trace" ]; then
  [ -n "${2:-}" ] || { echo "usage: log-issue.sh --trace <id>" >&2; exit 2; }
  trace "$2"
  exit
fi

if [ "${1:-}" = "--ping" ]; then
  [ -n "${2:-}" ] || { echo "usage: log-issue.sh --ping <since>" >&2; exit 2; }
  ping "$2"
  exit 0
fi

CATEGORY="${1:-}"
SUMMARY="${2:-}"
EVIDENCE="${3:-}"

if [ -z "$CATEGORY" ] || [ -z "$SUMMARY" ]; then
  echo "usage: log-issue.sh <category> <summary> [evidence]" >&2
  exit 2
fi

case "$CATEGORY" in
  contract_violation|ambiguous_instruction|missing_artifact|tool_failure|user_override|behavior_change_override) ;;
  *)
    echo "unknown category: $CATEGORY (see references/feedback-log.md)" >&2
    exit 2
    ;;
esac

DATE_UTC=$(date -u +%Y-%m-%d)
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
mkdir -p "$DIR"
LOG="$DIR/$DATE_UTC.jsonl"

# Portable JSON field escaper (\ -> \\, " -> \", drop control chars).
# Multi-line input is joined with a literal \n separator BETWEEN lines
# (no trailing \n on the last line).
esc() {
  printf '%s' "$1" | awk '
    BEGIN { ORS="" }
    {
      s = $0
      gsub(/\\/, "\\\\", s)
      gsub(/"/, "\\\"", s)
      gsub(/\t/, "\\t", s)
      gsub(/\r/, "", s)
      if (NR > 1) printf "\\n"
      print s
    }
  '
}

ISSUE="${STENSWF_ISSUE:-null}"
TRACE=""
[ -z "${STENSWF_TRACE:-}" ] || TRACE=",\"trace\":\"$(esc "$STENSWF_TRACE")\""

# The whole record first, then one append under the day log's lock, so
# parallel workers never split or interleave a line.
REC="{\"ts\":\"$TS\",\"skill\":\"$(esc "${STENSWF_SKILL:-unknown}")\",\"phase\":\"$(esc "${STENSWF_PHASE:-}")\",\"issue\":$ISSUE,\"category\":\"$CATEGORY\",\"summary\":\"$(esc "$SUMMARY")\",\"evidence\":\"$(esc "$EVIDENCE")\"$TRACE}"
append() { printf '%s\n' "$REC" >> "$LOG"; }
. "$HOME_DIR/run-record.sh"
_rr_locked "$LOG" append || { echo "log-issue: cannot append to $LOG" >&2; exit 1; }
