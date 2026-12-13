#!/usr/bin/env bash
# Coordinated run record. Source it, or run `run-record.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination.md#run-record-and-resume.
#
#   run_start <skill>                    print a new run ID, create its record
#   run_phase <run> [<phase> [<issue>]]  print the phase, or record it (and the issue)
#   checkpoint_open <run> [<question>]   print the next <run>/C<n>, recorded pending,
#                                        and keep its question and context
#   checkpoint_question <id>             print that question and context
#   checkpoint_answer <id> [<answer>]    mark a pending ID answered (before its
#                                        effects); otherwise report it ignored,
#                                        change nothing, exit 1
#   checkpoint_applied <id>              mark an answered ID applied (after its effects)
#   checkpoint_unapplied <run>           print `<id> <answer>` per answered ID not applied
#   run_dispatch <run> [<dir>|-]         print, record or clear the dispatch directory
#   run_read_sha <run> [<sha>]           print or record the pinned read SHA
#
# The record is .stenswf/_runs/<run>/state.md at the repo root of the working
# directory: `phase:`, `issue:`, one `pending: <id>`, `answered: <id> <answer>`
# or `applied: <id> <answer>` line per checkpoint, `dispatch: <dir>` while set,
# and `read_sha: <sha>` once reads are pinned. C<n>.md beside it holds a
# checkpoint's question. Every write holds the run's lock and fails loudly.

RR_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

_rr_root() { ( . "$RR_HOME/repo-root.sh" && printf '%s\n' "$STENSWF_TOP" ); }

_rr_file() {
  local root f
  root=$(_rr_root) || return 1
  f="$root/.stenswf/_runs/$1/state.md"
  [ -f "$f" ] || { echo "run-record: unknown run '$1'" >&2; return 1; }
  printf '%s\n' "$f"
}

# Rewrite the record through awk, atomically. Values reach awk through the
# environment (V1, V2), verbatim, with each newline folded to a literal \n.
# A failed write returns non-zero and leaves the record as it was.
_rr_edit() {
  V1=${3//$'\n'/\\n} V2=${4//$'\n'/\\n} awk "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# Run a command holding the record's lock. mkdir is atomic; as with
# wayfinder's map lock, a lock older than its TTL (a minute) is a crashed
# holder's and is taken over.
_rr_locked() {
  local l="$1.lock" i=0 rc; shift
  until mkdir "$l" 2>/dev/null; do
    [ -d "$l" ] || { echo "run-record: cannot lock $l" >&2; return 1; }
    [ -z "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] || rmdir "$l" 2>/dev/null
    i=$((i + 1)); [ "$i" -lt 300 ] || { echo "run-record: $l is held" >&2; return 1; }
    sleep 0.1
  done
  "$@"; rc=$?
  rmdir "$l"; return "$rc"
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
  _rr_locked "$f" _rr_edit "$f" '/^phase: / { $0 = "phase: " ENVIRON["V1"] }
    ENVIRON["V2"] != "" && /^issue: / { $0 = "issue: " ENVIRON["V2"] } { print }' "$2" "${3:-}"
}

checkpoint_open() {
  local f
  f=$(_rr_file "${1:?usage: checkpoint_open <run> [<question>]}") || return 1
  _rr_locked "$f" _rr_open "$f" "$1" "${2:-}"
}

_rr_open() {
  local id
  id="$2/C$(( $(grep -cE '^(pending|answered|applied): ' "$1") + 1 ))"
  printf '%s\n' "$3" > "${1%/*}/${id##*/}.md" \
    && _rr_edit "$1" '{ print } END { print "pending: " ENVIRON["V1"] }' "$id" "" \
    && printf '%s\n' "$id"
}

checkpoint_question() {
  local id=${1:?usage: checkpoint_question <id>} f
  f=$(_rr_file "${id%/C*}") || return 1
  cat "${f%/*}/${id##*/}.md"
}

checkpoint_answer() {
  local id=${1:?usage: checkpoint_answer <id> [<answer>]} f
  f=$(_rr_file "${id%/C*}") || return 1
  _rr_locked "$f" _rr_answer "$f" "$id" "${2:-}"
}

_rr_answer() {
  if grep -qxF "pending: $2" "$1"; then
    _rr_edit "$1" '$0 == "pending: " ENVIRON["V1"] {
      $0 = "answered: " ENVIRON["V1"] (ENVIRON["V2"] == "" ? "" : " " ENVIRON["V2"]) } { print }' "$2" "$3" \
      && echo "answered: $2"
  elif awk -v id="$2" '($1 == "answered:" || $1 == "applied:") && $2 == id { f = 1 } END { exit !f }' "$1"; then
    echo "ignored: $2 already answered" >&2; return 1
  else
    echo "ignored: $2 unknown" >&2; return 1
  fi
}

checkpoint_applied() {
  local id=${1:?usage: checkpoint_applied <id>} f
  f=$(_rr_file "${id%/C*}") || return 1
  _rr_locked "$f" _rr_applied "$f" "$id"
}

_rr_applied() {
  if awk -v id="$2" '$1 == "answered:" && $2 == id { f = 1 } END { exit !f }' "$1"; then
    _rr_edit "$1" '$1 == "answered:" && $2 == ENVIRON["V1"] { sub(/^answered:/, "applied:") } { print }' "$2" "" \
      || return 1
  elif ! awk -v id="$2" '$1 == "applied:" && $2 == id { f = 1 } END { exit !f }' "$1"; then
    echo "ignored: $2 not answered" >&2; return 1
  fi
  echo "applied: $2"
}

checkpoint_unapplied() {
  local f
  f=$(_rr_file "${1:?usage: checkpoint_unapplied <run>}") || return 1
  sed -n 's/^answered: //p' "$f"
}

# Print the record's <key> line, or set it (`-` clears it).
_rr_kv() {
  local key=$1 f
  f=$(_rr_file "$2") || return 1
  if [ $# -eq 2 ]; then sed -n "s/^$key: //p" "$f"; return; fi
  _rr_locked "$f" _rr_edit "$f" '$0 !~ "^" ENVIRON["V2"] ": " { print }
    END { if (ENVIRON["V1"] != "-") print ENVIRON["V2"] ": " ENVIRON["V1"] }' "$3" "$key"
}

run_dispatch() { _rr_kv dispatch "${1:?usage: run_dispatch <run> [<dir>|-]}" "${@:2}"; }
run_read_sha() { _rr_kv read_sha "${1:?usage: run_read_sha <run> [<sha>]}" "${@:2}"; }

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    run_start|run_phase|checkpoint_open|checkpoint_question|checkpoint_answer|checkpoint_applied|checkpoint_unapplied|run_dispatch|run_read_sha) "$@" ;;
    *) echo "usage: run-record.sh run_start|run_phase|checkpoint_open|checkpoint_question|checkpoint_answer|checkpoint_applied|checkpoint_unapplied|run_dispatch|run_read_sha <args>" >&2; exit 2 ;;
  esac
fi
