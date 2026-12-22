#!/usr/bin/env bash
# Archive closed plan trees: .stenswf/<n>/ moves to .stenswf/.archive/<n>-<date>/.
# Rules: ../references/pr-ci-merge.md#archive.
#
# Usage:
#   archive-closed.sh       the sweep: every closed issue's tree
#   archive-closed.sh <n>   the caller's own tree, once it merged or closed <n>
#
# The sweep keeps an open issue's tree, one whose state cannot be read, and
# one whose archive name is taken. A closed tree holding review/ goes only
# once a merged PR into the default branch closes its issue
# (delivery.sh delivery_merged_by), and it stays on any doubt: no such PR,
# a lookup or the default branch that cannot be read, or a review made after
# that merge whose apply is unfinished (apply-state.json missing, or an entry
# neither applied nor skipped), or one the sweep cannot place. The default
# branch is read once, and only when such a tree exists. Each move prints one
# line; each tree kept for a fault says why on stderr and names the fix.
#
# The named mode reads no issue state and moves the tree, review/ and all.
# Exit 0 moved, or no live tree (a re-run is a no-op); 3 kept, the archive name
# taken (stderr names both paths); 2 usage; 1 any other failure.
# Neither mode nests a tree into a taken name or overwrites it.
set -eu

if [ $# -gt 1 ] || { [ $# -eq 1 ] && [[ ! $1 =~ ^[1-9][0-9]*$ ]]; }; then
  echo "usage: archive-closed.sh [<issue-number>]" >&2; exit 2
fi

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
. "$HERE/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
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

# kept <n> <why>: the sweep keeps <n>'s tree; say why and how to archive it.
kept() { echo "archive-closed: kept #$1: $2; archive it with archive-closed.sh $1" >&2; }

# The commit <n>'s review was made at, from its review file, or nothing.
reviewed_at() {
  local d=".stenswf/$1/review"
  { sed -n 's/.*<prd-review[^>]* reviewed-at="\([0-9a-f]*\)".*/\1/p' "$d/prd-review.xml"
    sed -n 's/.*reviewed-at: \([0-9a-f]*\).*/\1/p' "$d/slice.md"; } 2>/dev/null | awk NF | head -1
}

# Exit 0 when <n>'s apply is finished: every entry applied or skipped.
applied() {
  jq -e '[.entries // {} | .[] | .status] | all(. == "applied" or . == "skipped")' \
    ".stenswf/$1/apply-state.json" >/dev/null 2>&1
}

# reviewed <n>: exit 0 when closed <n>'s tree holding review/ may go; else
# say why it stays and exit 1. A review made before the merge (review-loop)
# goes; one made after it (a bug brief's children) waits for its apply.
reviewed() {
  local mb at
  [ -n "${DEF+x}" ] || DEF=$(bash "$HERE/base-ref.sh" default_branch 2>/dev/null) || DEF=""
  [ -n "$DEF" ] || { kept "$1" "holds review/ and the default branch cannot be read"; return 1; }
  mb=$(bash "$HERE/delivery.sh" delivery_merged_by "$1" "$DEF") \
    || { kept "$1" "holds review/ and its merged PR cannot be read"; return 1; }
  [ "$mb" != null ] || { kept "$1" "holds review/ and no merged PR closes it"; return 1; }
  ! applied "$1" || return 0
  at=$(reviewed_at "$1")
  if [ -n "$at" ]; then
    git merge-base --is-ancestor "$(jq -r .merge_sha <<<"$mb")" "$at" 2>/dev/null
    case $? in
      0) kept "$1" "reviewed after its merge and its apply is unfinished"; return 1 ;;
      1) return 0 ;;
    esac
  fi
  kept "$1" "cannot tell whether its review came after its merge"; return 1
}

for dir in .stenswf/[0-9]*/; do
  [ -d "$dir" ] || continue
  n=$(basename "$dir")
  case "$n" in *[!0-9]*) continue ;; esac
  state=$(gh issue view "$n" --json state -q .state 2>/dev/null) || {
    echo "archive-closed: kept #$n: its state could not be read" >&2; continue; }
  [ "$state" = CLOSED ] || continue
  [ ! -d "$dir/review" ] || reviewed "$n" || continue
  archive "$n" || [ $? -eq 3 ]
done
