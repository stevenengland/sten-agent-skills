#!/usr/bin/env bash
# Coordinated run record. Source it, or run `run-record.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination.md#run-record-and-resume.
#
#   run_start <skill>                    print a new run ID, create its record
#   run_phase <run> [<phase> [<issue>]]  print the phase, or record it (and the issue)
#   checkpoint_open <run>                print the next <run>/C<n>, recorded pending
#   checkpoint_answer <id> [<answer>]    mark a pending ID answered; otherwise
#                                        report it ignored, change nothing, exit 1
#   run_dispatch <run> [<dir>|-]         print, record or clear the dispatch directory
#
# The record is .stenswf/_runs/<run>/state.md at the repo root of the working
# directory: `phase:`, `issue:`, one `pending: <id>` or
# `answered: <id> <answer>` line per checkpoint, and `dispatch: <dir>` while set.

RR_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

_rr_root() {
  git rev-parse --show-toplevel 2>/dev/null || {
    echo "run-record: not inside a git repository; run from the target repo" >&2
    return 1
  }
}

_rr_file() {
  local root f
  root=$(_rr_root) || return 1
  f="$root/.stenswf/_runs/$1/state.md"
  [ -f "$f" ] || { echo "run-record: unknown run '$1'" >&2; return 1; }
  printf '%s\n' "$f"
}

# Rewrite the record through awk, atomically. Values reach awk through the
# environment (V1, V2), verbatim, with each newline folded to a literal \n.
_rr_edit() {
  V1=${3//$'\n'/\\n} V2=${4//$'\n'/\\n} awk "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

run_start() {
  local skill=${1:?usage: run_start <skill>} base run
  _rr_root >/dev/null || return 1
  base=$(bash "$RR_HOME/ensure-stenswf-dir.sh" _runs) || return 1
  # mkdir is atomic: a second run in the same second waits for the next one.
  until run="$skill-$(date -u +%Y%m%dT%H%M%SZ)"; mkdir "$base/$run" 2>/dev/null; do
    [ -e "$base/$run" ] || { echo "run-record: cannot create $base/$run" >&2; return 1; }
    sleep 1
  done
  printf '# Run %s\n\nphase: intake\nissue: -\n' "$run" > "$base/$run/state.md"
  printf '%s\n' "$run"
}

run_phase() {
  local f
  f=$(_rr_file "${1:?usage: run_phase <run> [<phase> [<issue>]]}") || return 1
  if [ $# -eq 1 ]; then sed -n 's/^phase: //p' "$f"; return; fi
  _rr_edit "$f" '/^phase: / { $0 = "phase: " ENVIRON["V1"] }
    ENVIRON["V2"] != "" && /^issue: / { $0 = "issue: " ENVIRON["V2"] } { print }' "$2" "${3:-}"
}

checkpoint_open() {
  local f n
  f=$(_rr_file "${1:?usage: checkpoint_open <run>}") || return 1
  n=$(( $(grep -cE '^(pending|answered): ' "$f") + 1 ))
  printf 'pending: %s/C%s\n' "$1" "$n" >> "$f"
  printf '%s/C%s\n' "$1" "$n"
}

checkpoint_answer() {
  local id=${1:?usage: checkpoint_answer <id> [<answer>]} f
  f=$(_rr_file "${id%/C*}") || return 1
  if grep -qxF "pending: $id" "$f"; then
    _rr_edit "$f" '$0 == "pending: " ENVIRON["V1"] {
      $0 = "answered: " ENVIRON["V1"] (ENVIRON["V2"] == "" ? "" : " " ENVIRON["V2"]) } { print }' "$id" "${2:-}"
    echo "applied: $id"
  elif grep -qE "^answered: $id( |\$)" "$f"; then
    echo "ignored: $id already answered" >&2; return 1
  else
    echo "ignored: $id unknown" >&2; return 1
  fi
}

run_dispatch() {
  local f
  f=$(_rr_file "${1:?usage: run_dispatch <run> [<dir>|-]}") || return 1
  if [ $# -eq 1 ]; then sed -n 's/^dispatch: //p' "$f"; return; fi
  _rr_edit "$f" '!/^dispatch: / { print } END { if (ENVIRON["V1"] != "-") print "dispatch: " ENVIRON["V1"] }' "$2" ""
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    run_start|run_phase|checkpoint_open|checkpoint_answer|run_dispatch) "$@" ;;
    *) echo "usage: run-record.sh run_start|run_phase|checkpoint_open|checkpoint_answer|run_dispatch <args>" >&2; exit 2 ;;
  esac
fi
