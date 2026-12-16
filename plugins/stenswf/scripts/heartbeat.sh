#!/usr/bin/env bash
# Per-run, per-role progress signal. Source it, or run `heartbeat.sh <args>`.
# Contract: plugins/stenswf/references/coordination.md#heartbeat.
#
#   heartbeat <N> <role> <run> <skill> <phase> [pid]
#
# Replaces .stenswf/<N>/heartbeat/<role> at the repo root with one line:
# `<iso8601-utc> <run> <skill> <phase> <pid|->`. Writes nothing when <run> is
# empty or `-`: only coordinated runs beat.
#
#   heartbeat_overdue <issue> <role> <run> <cap-min>
#
# Prints `<phase> <age-min>` when <role>'s beat on <issue> names <run> and is
# older than <cap-min> minutes, and nothing otherwise: another role's beat, or
# an earlier run's, never counts (coordination-monitor.md).

HB_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

heartbeat() {
  [ $# -ge 5 ] || { echo "usage: heartbeat <N> <role> <run> <skill> <phase> [pid]" >&2; return 1; }
  local dir
  case "$3" in ""|-) return 0 ;; esac
  dir=$(bash "$HB_HOME/ensure-stenswf-dir.sh" "$1/heartbeat") || return 1
  printf '%s %s %s %s %s\n' "$(date -u +%FT%TZ)" "$3" "$4" "$5" "${6:--}" > "$dir/$2.tmp" \
    && mv "$dir/$2.tmp" "$dir/$2"
}

heartbeat_overdue() {
  [ $# -eq 4 ] || { echo "usage: heartbeat_overdue <issue> <role> <run> <cap-min>" >&2; return 1; }
  local f ts run phase t age
  f=$( . "$HB_HOME/repo-root.sh" && printf '%s\n' "$STENSWF_TOP/.stenswf/$1/heartbeat/$2") || return 1
  [ -f "$f" ] && read -r ts run _ phase _ < "$f" && [ "$run" = "$3" ] || return 0
  t=$(date -u -d "$ts" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$ts" +%s 2>/dev/null) || return 0
  age=$(( ($(date -u +%s) - t) / 60 ))
  [ "$age" -le "$4" ] || printf '%s %s\n' "$phase" "$age"
}

[ "${BASH_SOURCE[0]}" != "$0" ] || case ${1:-} in
  heartbeat_overdue) "$@" ;;
  *) heartbeat "$@" ;;
esac
