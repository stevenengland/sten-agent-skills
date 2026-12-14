#!/usr/bin/env bash
# Archive the plan tree of every closed issue: .stenswf/<n>/ moves to
# .stenswf/.archive/<n>-<date>/. Rules: ../references/pr-ci-merge.md#archive.
#
# Usage:
#   archive-closed.sh
#
# Kept: an open issue's tree, one whose state cannot be read, one holding a
# review/ (its review and apply own it), and one whose archive name is taken.
# Each move prints one line; each tree kept for a fault says why on stderr.
set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
DATE=$(date +%Y-%m-%d)

for dir in .stenswf/[0-9]*/; do
  [ -d "$dir" ] || continue
  n=$(basename "$dir")
  case "$n" in *[!0-9]*) continue ;; esac
  [ ! -d "$dir/review" ] || continue
  state=$(gh issue view "$n" --json state -q .state 2>/dev/null) || {
    echo "archive-closed: kept #$n: its state could not be read" >&2; continue; }
  [ "$state" = CLOSED ] || continue
  dest=".stenswf/.archive/$n-$DATE"
  [ ! -e "$dest" ] || { echo "archive-closed: kept #$n: $dest exists" >&2; continue; }
  mkdir -p .stenswf/.archive
  mv ".stenswf/$n" "$dest"
  echo "archived #$n → $dest"
done
