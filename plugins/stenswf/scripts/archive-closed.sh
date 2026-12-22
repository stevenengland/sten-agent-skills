#!/usr/bin/env bash
# Archive closed plan trees: .stenswf/<n>/ moves to .stenswf/.archive/<n>-<date>/.
# Rules: ../references/pr-ci-merge.md#archive.
#
# Usage:
#   archive-closed.sh       the sweep: every closed issue's tree
#   archive-closed.sh <n>   the caller's own tree, once it merged or closed <n>
#
# The sweep keeps an open issue's tree, one whose state cannot be read, one
# whose archive name is taken, and a closed one holding review/ on any doubt
# whether it may go. Each move prints one line; each kept tree says why on
# stderr.
#
# The named mode reads no issue state and moves the tree, review/ and all.
# Exit 0 moved, or no live tree (a re-run is a no-op); 3 kept, the archive name
# taken (stderr names both paths); 2 usage; 1 any other failure.
# Neither mode nests a tree into a taken name or overwrites it.
set -eu
default_branch=""   # GitHub's, read once by reviewed(), only when a closed tree holds review/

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

# kept <n> <why> [<until>]: the sweep keeps <n>'s tree; say why, and when a
# later sweep takes it, or else how to archive it.
kept() { echo "archive-closed: kept #$1: $2; ${3:-archive it with archive-closed.sh $1}" >&2; }

# The finding IDs of <n>'s review: F<n> from prd-review.xml, S<n> from the
# numbered suggestions of slice.md.
review_ids() {
  local d=".stenswf/$1/review"
  { grep -oE '<finding[^>]*>' "$d/prd-review.xml" | sed -n 's/.* id="\([^"]*\)".*/\1/p'
    sed -n '/^## Suggestions/,/^## /s/^\([0-9][0-9]*\)\. \*\*What:\*\*.*/S\1/p' "$d/slice.md"; } 2>/dev/null
}

# Exit 0 when <n>'s apply is finished: apply-state.json has every finding of
# its review, and every entry, applied or skipped.
applied() {
  review_ids "$1" | jq -Rne --slurpfile s ".stenswf/$1/apply-state.json" '($s[0].entries // {}) as $e
    | [inputs] + ($e | keys) | all(. as $id | $e[$id].status | . == "applied" or . == "skipped")' >/dev/null 2>&1
}

# When <n>'s newest review file was written, in epoch seconds, or nothing.
review_time() {
  local f t best=""
  for f in ".stenswf/$1/review/prd-review.xml" ".stenswf/$1/review/slice.md"; do
    t=$(date -r "$f" +%s 2>/dev/null) || continue
    [ -n "$best" ] && [ "$best" -ge "$t" ] || best=$t
  done
  printf '%s' "$best"
}

# reviewed <n>: exit 0 when closed <n>'s tree holding review/ may go; else
# say why it stays and exit 1. It stays while its apply is unfinished and its
# review was written after the merge (a bug brief's children); one written
# before it (review-loop) goes.
reviewed() {
  local mb at mt
  if [ -z "$default_branch" ]; then
    default_branch=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name 2>/dev/null) \
      && [ -n "$default_branch" ] || default_branch=-
  fi
  [ "$default_branch" != - ] || { kept "$1" "holds review/ and the default branch cannot be read"; return 1; }
  mb=$(bash "$HERE/delivery.sh" delivery_merged_by "$1" "$default_branch") \
    || { kept "$1" "holds review/ and its merged PR cannot be read"; return 1; }
  [ "$mb" != null ] || { kept "$1" "holds review/ and no merged PR closes it" \
    "a later sweep takes it once its PR merges"; return 1; }
  ! applied "$1" || return 0
  at=$(review_time "$1"); mt=$(jq -r '.merged_at | fromdateiso8601' <<<"$mb" 2>/dev/null) || mt=""
  if [ -z "$at" ] || [ -z "$mt" ]; then
    kept "$1" "cannot tell whether its review came after its merge" \
      "archive it with archive-closed.sh $1 only once its apply is finished or its review predates the merge"; return 1
  fi
  [ "$at" -ge "$mt" ] || return 0
  kept "$1" "reviewed after its merge and its apply is unfinished" "a later sweep takes it once apply finishes"
  return 1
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
