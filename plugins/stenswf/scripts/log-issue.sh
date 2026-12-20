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
#   STENSWF_SKILL        — current skill name (e.g. ship-light). Default: "unknown",
#                          with a warning on stderr: set it in the same shell call.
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

# Each shell call is a fresh shell, so an identity exported in an earlier one
# is gone (#131). Keep the entry, but say why it reads `unknown`.
[ -n "${STENSWF_SKILL:-}" ] || echo "log-issue: STENSWF_SKILL is unset; this entry is filed as skill unknown. Export STENSWF_SKILL and STENSWF_ISSUE in the same shell call as the logging step (references/paths.md#feedback-identity)." >&2

DATE_UTC=$(date -u +%Y-%m-%d)
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
mkdir -p "$DIR"
LOG="$DIR/$DATE_UTC.jsonl"

# The whole record first, then one append under the day log's lock, so
# parallel workers never split or interleave a line. jq escapes every field.
REC=$(jq -cn --arg ts "$TS" --arg skill "${STENSWF_SKILL:-unknown}" --arg phase "${STENSWF_PHASE:-}" \
  --arg issue "${STENSWF_ISSUE:-}" --arg category "$CATEGORY" --arg summary "$SUMMARY" \
  --arg evidence "$EVIDENCE" --arg trace "${STENSWF_TRACE:-}" '
  {ts: $ts, skill: $skill, phase: $phase,
   issue: (if $issue == "" then null else ($issue | tonumber? // $issue) end),
   category: $category, summary: $summary, evidence: $evidence}
  + (if $trace == "" then {} else {trace: $trace} end)') || exit 1
append() { printf '%s\n' "$REC" >> "$LOG"; }
. "$HOME_DIR/run-record.sh"
_rr_locked "$LOG" append || { echo "log-issue: cannot append to $LOG" >&2; exit 1; }
