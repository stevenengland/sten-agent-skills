#!/usr/bin/env bash
# Archive the plan tree of every closed issue: .stenswf/<n>/ moves to
# .stenswf/.archive/<n>-<date>/, and its runnable files (proofs, evidence
# scripts) under this checkout's git directory are removed. Rules:
# ../references/pr-ci-merge.md#archive, ../README.md#runnable-files.
#
# Usage:
#   archive-closed.sh
#
# Kept: an open issue's tree, one whose state cannot be read, one holding a
# review/ (its review and apply own it), and one whose archive name is taken.
# Each move or removal prints one line; each tree kept for a fault says why
# on stderr.
set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
DATE=$(date +%Y-%m-%d)
RUNNABLE="$(git rev-parse --absolute-git-dir)/stenswf"   # this checkout's only

for n in $(for d in .stenswf/[0-9]*/ "$RUNNABLE"/[0-9]*/; do
             [ -d "$d" ] && basename "$d"; done | grep -x '[0-9][0-9]*' | sort -un); do
  [ ! -d ".stenswf/$n/review" ] || continue
  state=$(gh issue view "$n" --json state -q .state 2>/dev/null) || {
    echo "archive-closed: kept #$n: its state could not be read" >&2; continue; }
  [ "$state" = CLOSED ] || continue
  if [ -d ".stenswf/$n" ]; then
    dest=".stenswf/.archive/$n-$DATE"
    [ ! -e "$dest" ] || { echo "archive-closed: kept #$n: $dest exists" >&2; continue; }
    mkdir -p .stenswf/.archive
    mv ".stenswf/$n" "$dest"
    echo "archived #$n → $dest"
  fi
  if [ -d "$RUNNABLE/$n" ]; then
    rm -rf "${RUNNABLE:?}/$n"
    echo "removed runnable files of #$n"
  fi
done
