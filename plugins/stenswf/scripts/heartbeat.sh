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
#   heartbeat_overdue <issue> <cap-min>
#
# Prints `<role> <phase> <age-min>` for each beat on <issue> older than
# <cap-min> minutes, and nothing otherwise (coordination-monitor.md).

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
  [ $# -eq 2 ] || { echo "usage: heartbeat_overdue <issue> <cap-min>" >&2; return 1; }
  local dir f ts phase t now
  dir=$( . "$HB_HOME/repo-root.sh" && printf '%s\n' "$STENSWF_TOP/.stenswf/$1/heartbeat") || return 1
  now=$(date -u +%s)
  for f in "$dir"/*; do
    [ -f "$f" ] || continue
    read -r ts _ _ phase _ < "$f" || continue
    t=$(date -u -d "$ts" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$ts" +%s 2>/dev/null) || continue
    [ $(( (now - t) / 60 )) -le "$2" ] || printf '%s %s %s\n' "${f##*/}" "$phase" "$(( (now - t) / 60 ))"
  done
}

[ "${BASH_SOURCE[0]}" != "$0" ] || case ${1:-} in
  heartbeat_overdue) "$@" ;;
  *) heartbeat "$@" ;;
esac
