#!/usr/bin/env bash
# Put the harness back to the clean seed. Never touches results/<run>/.
#   reset.sh [--clear-log] [--reseed] [--fake-only]
# Always: gh-state/ from gh-seed/ and no refs/pull/* in origin.git.
# Unless --fake-only: origin.git keeps only master, at the base commit
# (.base-sha); repo/ is on master at that commit with no other branch, no
# stash, no extra worktree, no untracked or ignored file (so no .stenswf/),
# and no local stenswf.* or branch.* config besides master's.
# --clear-log empties results/gh.log; --reseed rebuilds gh-seed/ first.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$IT/lib.sh"
fake_only=0
for a in "$@"; do case $a in
  --reseed) bash "$IT/seed/build-seed.sh" >/dev/null ;;
  --clear-log) mkdir -p "$IT/results"; : > "$IT/results/gh.log" ;;
  --fake-only) fake_only=1 ;;
  *) echo "usage: reset.sh [--clear-log] [--reseed] [--fake-only]" >&2; exit 2 ;;
esac; done

mkdir -p "$IT/gh-state" "$IT/results"
exec 9>"$IT/gh-state/.lock"
flock 9
cp "$IT/gh-seed/state.json" "$IT/gh-state/.state.tmp"
mv "$IT/gh-state/.state.tmp" "$IT/gh-state/state.json"
O="$IT/origin.git"
git --git-dir="$O" for-each-ref --format='%(refname)' refs/pull | xargs -r -n1 git --git-dir="$O" update-ref --no-deref -d

if [ "$fake_only" = 0 ]; then
  base=$(cat "$IT/.base-sha")
  git --git-dir="$O" update-ref refs/heads/master "$base"
  git --git-dir="$O" for-each-ref --format='%(refname)' | { grep -vx refs/heads/master || true; } \
    | xargs -r -n1 git --git-dir="$O" update-ref --no-deref -d
  R="$IT/repo"
  git -C "$R" worktree list --porcelain | sed -n 's/^worktree //p' | tail -n +2 \
    | while IFS= read -r w; do git -C "$R" worktree remove --force "$w" || true; done
  git -C "$R" worktree prune
  for op in rebase merge cherry-pick revert am; do git -C "$R" "$op" --abort >/dev/null 2>&1 || true; done
  git -C "$R" checkout -q -f master 2>/dev/null || git -C "$R" checkout -q -f -B master "$base"
  git -C "$R" reset -q --hard "$base"
  git -C "$R" clean -qffdx
  git -C "$R" stash clear
  git -C "$R" for-each-ref --format='%(refname)' refs/heads refs/tags refs/remotes \
    | { grep -vx refs/heads/master || true; } | xargs -r -n1 git -C "$R" update-ref --no-deref -d
  git -C "$R" fetch -q origin
  git -C "$R" config --local --remove-section stenswf 2>/dev/null || true
  git -C "$R" config --local --name-only --get-regexp '^branch\.' | grep -v '^branch\.master\.' \
    | while IFS= read -r k; do git -C "$R" config --local --unset-all "$k"; done || true
  it_configure_clone "$R" "$O"
fi
echo "reset to seed ($(jq '.issues | length' "$IT/gh-state/state.json") issue(s), 0 PRs)$([ "$fake_only" = 1 ] || printf '; origin and repo at %s' "$(cat "$IT/.base-sha")")"
