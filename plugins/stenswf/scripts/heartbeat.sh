#!/usr/bin/env bash
# Per-run, per-role progress signal. Source it, or run `heartbeat.sh <args>`.
# Contract: plugins/stenswf/references/coordination.md#heartbeat.
#
#   heartbeat <N> <role> <run> <skill> <phase> [pid]
#
# Replaces .stenswf/<N>/heartbeat/<role> at the repo root with one line:
# `<iso8601-utc> <run> <skill> <phase> <pid|->`. Writes nothing when <run> is
# empty or `-`: only coordinated runs beat.

HB_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

heartbeat() {
  [ $# -ge 5 ] || { echo "usage: heartbeat <N> <role> <run> <skill> <phase> [pid]" >&2; return 1; }
  local dir
  case "$3" in ""|-) return 0 ;; esac
  dir=$(bash "$HB_HOME/ensure-stenswf-dir.sh" "$1/heartbeat") || return 1
  printf '%s %s %s %s %s\n' "$(date -u +%FT%TZ)" "$3" "$4" "$5" "${6:--}" > "$dir/$2.tmp" \
    && mv "$dir/$2.tmp" "$dir/$2"
}

[ "${BASH_SOURCE[0]}" != "$0" ] || heartbeat "$@"
