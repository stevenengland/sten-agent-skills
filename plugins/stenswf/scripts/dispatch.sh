#!/usr/bin/env bash
# Coordinated dispatch directory. Source it, or run `dispatch.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination.md#subagent_request.
#
#   dispatch_dir <N>        create and print a new ${TMPDIR:-/tmp}/stenswf-<N>-dispatch.XXXXXX
#   dispatch_pending <dir>  print each <name>.prompt.md item with neither
#                           <name>.out.md nor <name>.failed; exit 1 while any is pending,
#                           2 when <dir> is missing or holds no prompt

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

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    dispatch_dir|dispatch_pending) "$@" ;;
    *) echo "usage: dispatch.sh dispatch_dir|dispatch_pending <args>" >&2; exit 2 ;;
  esac
fi
