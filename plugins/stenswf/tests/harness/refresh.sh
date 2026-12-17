#!/usr/bin/env bash
# Fast-forward origin.git master and repo/ master to a commit of the source
# repo, and make it the base reset.sh returns to. Reads the source repo only.
# As in setup.sh, master gets the commit without earlier runs' evidence; when
# the current base is such a commit, the new one is a merge of it and <sha>,
# so the update stays a fast-forward. The frozen plugin copy is not touched:
# rebuild with setup.sh for that.
#   refresh.sh [<sha-or-ref-in-source>]     (default: the source's HEAD)
# Source: $STENSWF_IT_SRC, else the one recorded at setup (.src).
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$IT/lib.sh"
SRC=${STENSWF_IT_SRC:-$(cat "$IT/.src")}
sha=$(git -C "$SRC" rev-parse --verify "${1:-HEAD}^{commit}")
O="$IT/origin.git"
exec 9>"$IT/gh-state/.lock"
flock 9
git -C "$O" fetch -q --update-shallow "$SRC" "$sha"
old=$(git -C "$O" rev-parse refs/heads/master)
base=$(cat "$IT/.base-sha")
src=$(cat "$IT/.src-sha" 2>/dev/null || echo "$base")
if [ "$old" = "$base" ] && [ "$sha" = "$src" ]; then new=$old   # already there
else new=$(it_strip_evidence "$O" "$sha")
fi
if [ "$old" != "$new" ] && ! git -C "$O" merge-base --is-ancestor "$old" "$new"; then
  # The base is a stripped commit, which <sha> does not descend from.
  [ "$old" = "$base" ] && git -C "$O" merge-base --is-ancestor "$src" "$sha" \
    || { echo "refresh: $sha is not a fast-forward of origin master $old" >&2; exit 1; }
  new=$(it_strip_evidence "$O" "$sha" "$old")
fi
[ "$old" = "$new" ] || git -C "$O" update-ref refs/heads/master "$new" "$old"
R="$IT/repo"
git -C "$R" fetch -q origin
if [ "$(git -C "$R" branch --show-current)" = master ]; then
  git -C "$R" merge -q --ff-only origin/master
else
  cur=$(git -C "$R" rev-parse refs/heads/master)
  git -C "$R" merge-base --is-ancestor "$cur" "$new" \
    || { echo "refresh: repo master $cur is not an ancestor of $new" >&2; exit 1; }
  git -C "$R" update-ref refs/heads/master "$new" "$cur"
fi
printf '%s\n' "$new" > "$IT/.base-sha"
printf '%s\n' "$sha" > "$IT/.src-sha"
echo "origin.git master and repo master at $new for $sha (new reset base); plugin/ still frozen at $(cat "$IT/plugin/.frozen-sha")"
