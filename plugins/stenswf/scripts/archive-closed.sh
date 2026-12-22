#!/usr/bin/env bash
# Archive closed plan trees: .stenswf/<n>/ moves to .stenswf/.archive/<n>-<date>/.
# Rules: ../references/pr-ci-merge.md#archive.
#
# Usage:
#   archive-closed.sh       the sweep: every closed issue's tree
#   archive-closed.sh <n>   the caller's own tree, once it merged or closed <n>
#
# The sweep keeps an open issue's tree, one whose state cannot be read, one
# holding a review/ (its review and apply own it), and one whose archive name
# is taken. Each move prints one line; each tree kept for a fault says why on
# stderr.
#
# The named mode reads no issue state and moves the tree, review/ and all.
# Exit 0 moved, or no live tree (a re-run is a no-op); 3 kept, the archive name
# taken (stderr names both paths); 2 usage; 1 any other failure.
# Neither mode nests a tree into a taken name or overwrites it.
set -eu

if [ $# -gt 1 ] || { [ $# -eq 1 ] && [[ ! $1 =~ ^[1-9][0-9]*$ ]]; }; then
  echo "usage: archive-closed.sh [<issue-number>]" >&2; exit 2
fi

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
DATE=$(date +%Y-%m-%d)

# archive <n>: move .stenswf/<n> to its dated archive; 3 when the name is taken.
# Chained with &&: a caller's || turns set -e off in here.
archive() {
  local dest=".stenswf/.archive/$1-$DATE"
  [ ! -e "$dest" ] && [ ! -L "$dest" ] || { echo "archive-closed: kept #$1 at .stenswf/$1: $dest exists" >&2; return 3; }
  mkdir -p .stenswf/.archive && mv ".stenswf/$1" "$dest" && echo "archived #$1 → $dest"
}

if [ $# -eq 1 ]; then
  [ -d ".stenswf/$1" ] || { echo "archive-closed: #$1 has no live tree" >&2; exit 0; }
  archive "$1"; exit
fi

for dir in .stenswf/[0-9]*/; do
  [ -d "$dir" ] || continue
  n=$(basename "$dir")
  case "$n" in *[!0-9]*) continue ;; esac
  [ ! -d "$dir/review" ] || continue
  state=$(gh issue view "$n" --json state -q .state 2>/dev/null) || {
    echo "archive-closed: kept #$n: its state could not be read" >&2; continue; }
  [ "$state" = CLOSED ] || continue
  archive "$n" || [ $? -eq 3 ]
done
