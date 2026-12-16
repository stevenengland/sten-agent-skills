#!/usr/bin/env bash
# Clean-tree gate: run the delivery checks once, on the committed candidate,
# in a disposable checkout. Rules: ../references/pr-ci-merge.md#clean-tree-gate.
#
# Usage:
#   clean-tree-gate.sh [--in-place] <phase> [<phase>...]
#
# Each phase is one shell command, run in order at the checkout's top level:
# read-only checks first, the suite last. It never moves, restores or deletes
# a file of the user's tree.
#
# - Refuses, running nothing, unless the tree is clean (`gate: dirty <entry>`).
# - Runs the phases in `git worktree add --detach` of HEAD, outside the tree.
#   Without --in-place, a checkout that cannot be made is refused.
# - After each phase, names each change against HEAD: `gate: staged <S> <path>`
#   and `gate: unstaged <S> <path>` (no rename folding), `gate: untracked
#   <path>`. A change before the last phase fails the gate: later checks would
#   see other bytes. Changes of the last phase are kept, outside the tree, as
#   <dir>/index/<path> and <dir>/worktree/<path> (`gate: kept <dir>`); then
#   the checkout is removed.
# - --in-place runs in the user's tree instead; any change stops the gate and
#   stays where it is.
# - A git error, a moved HEAD or a failed removal fails the gate and leaves
#   the checkout (`gate: checkout left at <dir>`).
# The last line is `gate: pass <sha>`, `gate: fail <reason>` or
# `gate: refused <reason>`; the exit code is a failed phase's, or 1.
set -u

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1

say() { echo "gate: $*"; }
IN_PLACE=
[ "${1:-}" = "--in-place" ] && { IN_PLACE=1; shift; }
[ $# -gt 0 ] || { say "refused no command"; exit 1; }
SHA=$(git rev-parse --verify -q HEAD) || { say "refused no commit"; exit 1; }
SCRATCH=$(mktemp -d 2>/dev/null) || SCRATCH=

# inspect: record each change of the checkout against $SHA, index and worktree
# apart, renames unfolded; 1 on a git error. named: print them, one per line.
inspect() {
  git -C "$CO" diff --cached --no-renames --name-status -z "$SHA" >"$SCRATCH/i" &&
    git -C "$CO" diff --no-renames --name-status -z >"$SCRATCH/w" &&
    git -C "$CO" ls-files --others --exclude-standard -z >"$SCRATCH/u"
}
named() {
  local st p
  while IFS= read -r -d '' st && IFS= read -r -d '' p; do say "staged $st $p"; done <"$SCRATCH/i"
  while IFS= read -r -d '' st && IFS= read -r -d '' p; do say "unstaged $st $p"; done <"$SCRATCH/w"
  while IFS= read -r -d '' p; do say "untracked $p"; done <"$SCRATCH/u"
}
# keep: copy every output out of the checkout before it goes.
keep() {
  local st p
  while IFS= read -r -d '' st && IFS= read -r -d '' p; do
    [ "$st" = D ] && continue
    mkdir -p "$(dirname -- "$KEEP/index/$p")" && git -C "$CO" cat-file blob ":$p" >"$KEEP/index/$p" || return 1
  done <"$SCRATCH/i"
  while IFS= read -r -d '' st && IFS= read -r -d '' p; do
    [ "$st" = D ] && continue
    mkdir -p "$(dirname -- "$KEEP/worktree/$p")" && cp -P -- "$CO/$p" "$KEEP/worktree/$p" || return 1
  done <"$SCRATCH/w"
  while IFS= read -r -d '' p; do
    mkdir -p "$(dirname -- "$KEEP/worktree/$p")" && cp -P -- "$CO/$p" "$KEEP/worktree/$p" || return 1
  done <"$SCRATCH/u"
}

DIRTY=$(git status --porcelain --no-renames) || { say "fail git status"; exit 1; }
if [ -n "$DIRTY" ]; then
  while IFS= read -r line; do say "dirty $line"; done <<<"$DIRTY"
  say "refused dirty tree"; exit 1
fi

if [ -n "$IN_PLACE" ]; then
  [ -n "$SCRATCH" ] || { say "refused no scratch directory"; exit 1; }
  CO=$STENSWF_TOP
else
  if [ -z "$SCRATCH" ] || ! ERR=$(git worktree add -q --detach "$SCRATCH/checkout" "$SHA" 2>&1); then
    say "no disposable checkout: ${ERR:-no temporary directory}"
    say "make one possible, or rerun with --in-place"
    [ -z "$SCRATCH" ] || rm -rf "$SCRATCH"
    say "refused no isolation"; exit 1
  fi
  CO=$SCRATCH/checkout
  say "checkout $CO at $SHA"
fi

leave() {
  if [ -n "$IN_PLACE" ]; then rm -rf "$SCRATCH"; else say "checkout left at $CO"; fi
  say "fail $1"; exit 1
}

RC=0 N=0 REASON=
for phase in "$@"; do
  N=$((N + 1))
  say "phase $N: $phase"
  (cd "$CO" && bash -c "$phase")
  RC=$?
  HEAD_NOW=$(git -C "$CO" rev-parse HEAD 2>&1) || leave "git: $HEAD_NOW"
  [ "$HEAD_NOW" = "$SHA" ] || leave "head moved"
  inspect || leave "git could not inspect the checkout"
  CHANGED=$(named)
  [ -z "$CHANGED" ] || echo "$CHANGED"
  if [ -n "$CHANGED" ] && [ -n "$IN_PLACE" ]; then
    rm -rf "$SCRATCH"; say "fail tree changed, left in place"; exit 1
  fi
  [ "$RC" -eq 0 ] || { REASON=$RC; break; }
  if [ -n "$CHANGED" ] && [ "$N" -lt $# ]; then
    RC=1 REASON="phase $N changed the checkout"; break
  fi
done

if [ -z "$IN_PLACE" ]; then
  KEEP=$SCRATCH/outputs
  keep || leave "could not keep the outputs"
  ERR=$(git worktree remove --force "$CO" 2>&1) || { say "dispose: $ERR"; leave "dispose"; }
  [ ! -e "$CO" ] || leave "dispose: $CO still exists"
  rm -f "$SCRATCH/i" "$SCRATCH/w" "$SCRATCH/u"
fi
if [ -d "${KEEP:-}" ]; then say "kept $KEEP"; else rm -rf "$SCRATCH"; fi
[ -z "$REASON" ] && { say "pass $SHA"; exit 0; }
say "fail $REASON"; exit "$RC"
