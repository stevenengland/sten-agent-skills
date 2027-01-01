#!/usr/bin/env bash
# Archive closed plan trees: .stenswf/<n>/ moves to .stenswf/.archive/<n>-<date>/.
# Rules: ../references/pr-ci-merge.md#archive.
#
# Usage:
#   archive-closed.sh       the sweep: every closed issue's tree
#   archive-closed.sh <n>   the caller's own tree, once it merged or closed <n>
#
# The sweep prints one line per move, and says on stderr why it keeps a closed
# issue's tree or one whose state it cannot read.
#
# The tree of a closed slice stays while its parent (`prd_ref`, a PRD or a bug
# brief) is open, since a later slice may still use what lies there. Once the
# other rules would have let it go it gets a file `spent`: its plan is done with,
# so a slice that is reopened is planned anew. The route takes a spent plan for
# none (delivery.sh), and the planners and shippers archive it by name first.
#
# The named mode reads no issue state and moves the tree, review/ and all.
# Exit 0 moved, or no live tree (a re-run is a no-op); 3 kept, the archive name
# taken (stderr names both paths); 2 usage; 1 any other failure.
# Neither mode nests a tree into a taken name or overwrites it.
set -eu
default_branch=""   # GitHub's, read once by reviewed(), "-" when unreadable

if [ $# -gt 1 ] || { [ $# -eq 1 ] && [[ ! $1 =~ ^[1-9][0-9]*$ ]]; }; then
  echo "usage: archive-closed.sh [<issue-number>]" >&2; exit 2
fi

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
. "$HERE/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
. "$HERE/extractors.sh"   # and forge.sh
DATE=$(date +%Y-%m-%d)

# archive <n>: move .stenswf/<n> to its dated archive; 3 when the name is taken.
# Chained with &&: a caller's || turns set -e off in here.
archive() {
  local dest=".stenswf/.archive/$1-$DATE"
  [ ! -e "$dest" ] || { echo "archive-closed: kept #$1 at .stenswf/$1: $dest exists" >&2; return 3; }
  mkdir -p .stenswf/.archive && mv ".stenswf/$1" "$dest" && echo "archived #$1 → $dest"
}

if [ $# -eq 1 ]; then
  [ -d ".stenswf/$1" ] || { echo "archive-closed: #$1 has no live tree" >&2; exit 0; }
  archive "$1"; exit
fi

# reviewed <n>: exit 0 when closed <n>'s tree holding review/ may go; else say
# why it stays and exit 1. The review is its newest review file.
reviewed() {
  local d=".stenswf/$1" review mb at late why
  review=$(ls -t "$d/review/slice.md" "$d/review/prd-review.xml" 2>/dev/null | head -1)
  default_branch=${default_branch:-$(forge default_branch 2>/dev/null || echo -)}
  if [ "$default_branch" = - ]; then
    why="holds review/ and the default branch cannot be read; archive it with archive-closed.sh $1"
  elif ! mb=$(bash "$HERE/delivery.sh" delivery_landed_by "$1" "$default_branch"); then
    why="holds review/ and its merged PR cannot be read; archive it with archive-closed.sh $1"
  elif [ "$mb" = null ]; then
    why="holds review/ and no merged PR closes it; a later sweep takes it once its PR merges"
  elif [ "$d/apply-state.json" -nt "$review" ] && jq -e '[.entries[].status] | all(. == "applied" or . == "skipped")' \
    "$d/apply-state.json" >/dev/null 2>&1; then
    return 0
  # fromdate fails on a missing time, which find would read as a date; find fails when there is no review file.
  elif ! at=$(jq -r '.merged_at | fromdate | strftime("%Y-%m-%d %H:%M:%S UTC")' <<<"$mb" 2>/dev/null) \
    || ! late=$(find "$review" -newermt "$at" 2>/dev/null); then
    why="cannot tell whether its review came after its merge; archive it with archive-closed.sh $1 only once its apply is finished or its review predates the merge"
  elif [ -n "$late" ]; then
    why="reviewed after its merge and its apply is unfinished; a later sweep takes it once apply finishes"
  else
    return 0
  fi
  echo "archive-closed: kept #$1: $why" >&2; return 1
}

# parent_state <n>: open | closed | unreadable, in $parent; each is read once.
parents="" parent=""
parent_state() {
  case $parents in
    *" $1:"*) ;;
    *) parents+=" $1:$(forge issue_get state "$1" 2>/dev/null || echo unreadable) " ;;
  esac
  parent=${parents##* "$1:"}; parent=${parent%% *}
}

for dir in .stenswf/[0-9]*/; do
  [ -d "$dir" ] || continue
  n=$(basename "$dir")
  case "$n" in *[!0-9]*) continue ;; esac
  issue=$(forge issue_json "$n" 2>/dev/null) || {
    echo "archive-closed: kept #$n: its state could not be read" >&2; continue; }
  [ "$(jq -r .state <<<"$issue")" = closed ] || continue
  prd=$(jq -r '.body // ""' <<<"$issue" | get_fm prd_ref /dev/stdin); prd=${prd//[\"[:space:]]/}
  if [[ $prd =~ ^[1-9][0-9]*$ ]]; then
    parent_state "$prd"
    case $parent in
      closed) ;;
      open)
        echo "archive-closed: kept #$n: its PRD #$prd is still open" >&2
        [ -e "$dir/spent" ] || { [ -d "$dir/review" ] && ! reviewed "$n" 2>/dev/null; } || : > "$dir/spent"
        continue ;;
      *) echo "archive-closed: kept #$n: the state of its PRD #$prd cannot be read; archive it with archive-closed.sh $n" >&2; continue ;;
    esac
  fi
  [ ! -d "$dir/review" ] || reviewed "$n" || continue
  archive "$n" || [ $? -eq 3 ]
done
