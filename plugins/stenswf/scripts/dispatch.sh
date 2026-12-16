#!/usr/bin/env bash
# Coordinated dispatch directory. Source it, or run `dispatch.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination-dispatch.md#steps.
#
#   dispatch_dir <N>        create and print a new ${TMPDIR:-/tmp}/stenswf-<N>-dispatch.XXXXXX
#   dispatch_pending <dir>  print each <name>.prompt.md item with neither
#                           <name>.out.md nor <name>.failed; exit 1 while any is pending,
#                           2 when <dir> is missing or holds no prompt
#   dispatch_output <dir> <name>  print <dir>/<name>.out.md when it is published,
#                           non-empty and no <name>.failed exists; else nothing, exit 1

dispatch_dir() {
  mktemp -d "${TMPDIR:-/tmp}/stenswf-${1:?usage: dispatch_dir <N>}-dispatch.XXXXXX"
}

dispatch_pending() {
  local dir=${1:?usage: dispatch_pending <dir>} p n rc=0
  compgen -G "$dir/*.prompt.md" >/dev/null || { echo "dispatch_pending: no prompt in $dir" >&2; return 2; }
  for p in "$dir"/*.prompt.md; do
    n=${p##*/}; n=${n%.prompt.md}
    [ -e "$dir/$n.out.md" ] || [ -e "$dir/$n.failed" ] || { printf '%s\n' "$n"; rc=1; }
  done
  return "$rc"
}

dispatch_output() {
  local out=${1:?usage: dispatch_output <dir> <name>}/${2:?usage: dispatch_output <dir> <name>}
  [ ! -e "$out.failed" ] && [ -s "$out.out.md" ] || return 1
  printf '%s\n' "$out.out.md"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    dispatch_dir|dispatch_pending|dispatch_output) "$@" ;;
    *) echo "usage: dispatch.sh dispatch_dir|dispatch_pending|dispatch_output <args>" >&2; exit 2 ;;
  esac
fi
