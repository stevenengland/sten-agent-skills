#!/usr/bin/env bash
# Fast-forward origin.git master and repo/ master to a commit of the source
# repo, and make it the base reset.sh returns to. Reads the source repo only.
# The frozen plugin copy is not touched: rebuild with setup.sh for that.
#   refresh.sh [<sha-or-ref-in-source>]     (default: the source's HEAD)
# Source: $STENSWF_IT_SRC, else the one recorded at setup (.src).
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${STENSWF_IT_SRC:-$(cat "$IT/.src")}
sha=$(git -C "$SRC" rev-parse --verify "${1:-HEAD}^{commit}")
O="$IT/origin.git"
exec 9>"$IT/gh-state/.lock"
flock 9
git -C "$O" fetch -q --update-shallow "$SRC" "$sha"
old=$(git -C "$O" rev-parse refs/heads/master)
if [ "$old" != "$sha" ]; then
  git -C "$O" merge-base --is-ancestor "$old" "$sha" \
    || { echo "refresh: $sha is not a fast-forward of origin master $old" >&2; exit 1; }
  git -C "$O" update-ref refs/heads/master "$sha" "$old"
fi
R="$IT/repo"
git -C "$R" fetch -q origin
if [ "$(git -C "$R" branch --show-current)" = master ]; then
  git -C "$R" merge -q --ff-only origin/master
else
  cur=$(git -C "$R" rev-parse refs/heads/master)
  git -C "$R" merge-base --is-ancestor "$cur" "$sha" \
    || { echo "refresh: repo master $cur is not an ancestor of $sha" >&2; exit 1; }
  git -C "$R" update-ref refs/heads/master "$sha" "$cur"
fi
printf '%s\n' "$sha" > "$IT/.base-sha"
echo "origin.git master and repo master at $sha (new reset base); plugin/ still frozen at $(cat "$IT/plugin/.frozen-sha")"
