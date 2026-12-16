#!/usr/bin/env bash
# Create a local stenswf state directory that git ignores for this clone.
#
# Skills such as show-me and visual-pr write under `.stenswf/` outside a
# workflow run, where `bootstrap` may never have excluded it. Without the
# exclusion a later `git add -A` commits local artifacts. The exclusion goes
# to `git rev-parse --git-path info/exclude`, which also resolves in git
# worktrees (where `.git` is a file, not a directory).
#
# Runnable files (a review proof, an evidence script) never go under
# `.stenswf/`: it sits in the work tree, where repo-wide linters and commit
# hooks scan it. `--runnable` resolves their directory instead, under this
# checkout's `git rev-parse --absolute-git-dir`, which linters skip by their
# default excludes. Each linked worktree gets its own, scoped like its
# `.stenswf/`, so one checkout's sweep or review never touches another's.
# Resolve it in the checkout under review, never inside a disposable copy:
# a copy's git directory goes when the copy is removed.
# Rule: ../README.md#runnable-files.
#
# Usage:
#   ensure-stenswf-dir.sh <sub>              # <sub>: issue number, .show-me, pr-<number>
#   ensure-stenswf-dir.sh --runnable <sub>   # <sub>: <issue>/review/proofs, <issue>/pr-<pr>/proofs, …
#
# Prints the absolute directory path on stdout. Outside git the plain form
# only creates the directory under the current working directory; the
# runnable form fails, since it has no git directory to use.
set -eu

usage() { echo "usage: ensure-stenswf-dir.sh [--runnable] <sub>" >&2; exit 2; }

if [ "${1:-}" = --runnable ]; then
  [ $# -eq 2 ] && [ -n "$2" ] || usage
  case /$2/ in //*|*/../*) usage ;; esac
  GITDIR=$(git rev-parse --absolute-git-dir 2>/dev/null) || {
    echo "stenswf: not inside a git repository ($PWD); runnable files live in git's directory" >&2
    exit 1
  }
  mkdir -p "$GITDIR/stenswf/$2"
  printf '%s\n' "$GITDIR/stenswf/$2"
  exit 0
fi

[ $# -eq 1 ] && [ -n "$1" ] || usage
sub=$1

if TOP=$(git rev-parse --show-toplevel 2>/dev/null); then
  in_git=1
else
  TOP=$PWD
  in_git=0
fi

mkdir -p "$TOP/.stenswf/$sub"

if [ "$in_git" -eq 1 ] && ! git -C "$TOP" check-ignore -q -- ".stenswf/$sub"; then
  EX=$(git -C "$TOP" rev-parse --git-path info/exclude)
  case $EX in /*) ;; *) EX="$TOP/$EX" ;; esac
  mkdir -p "$(dirname -- "$EX")"
  if [ -s "$EX" ] && [ -n "$(tail -c1 "$EX")" ]; then echo >> "$EX"; fi
  echo '.stenswf/' >> "$EX"
fi

printf '%s\n' "$TOP/.stenswf/$sub"
