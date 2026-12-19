#!/usr/bin/env bash
# Safe checkout before a coordinated git writer. Source it, or run
# `writer-checkout.sh <function> <args>`.
# Contract: ../references/coordination-route.md#branch-transitions.
#
#   writer_checkout <branch>
#                     establish <branch> for the next git writer and print
#                     it: refuse a dirty tree (never stash or discard),
#                     fetch origin/<default> and origin/<branch>, check
#                     <branch> out (from origin when it is only there) and
#                     fast-forward it to origin. Commits on top of origin
#                     stay (an interrupted writer's unpushed work). A
#                     diverged branch, a failed fetch or lookup of origin's
#                     branches, or a branch found nowhere prints
#                     `BLOCKED: <reason>` and exits 1, the checkout untouched
#   writer_on <branch>
#                     exit 0 when the checkout is on <branch>; else print
#                     `BLOCKED: <reason>` and exit 1 (a worker's intake
#                     check of its brief's `Branch:` line)
#   writer_fetch      fetch origin's current default branch (fetch_default;
#                     the driver's step 1)
#
# The router names the branch in each writer's DISPATCH step (`@<branch>`):
# the default branch for a new slice or the capstone's apply, the slice's
# recorded or PR branch, the PRD-scope PR's branch, or a PR's head branch
# for the loop pair. The writers keep their own guards. writer_checkout and
# writer_fetch first refuse, as BLOCKED, inside the plugin or outside a repo
# (repo-root.sh), before any git command.

WC_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$WC_HOME/base-ref.sh" || return 1 2>/dev/null || exit 1

_wc_blocked() { printf 'BLOCKED: %s\n' "$1"; return 1; }

# The path rule (repo-root.sh), before any fetch or checkout: never inside the
# plugin, even where it sits in a git checkout, and never outside a repo.
_wc_guard() {
  local e
  e=$( . "$WC_HOME/repo-root.sh" 2>&1 >/dev/null ) || _wc_blocked "${e#stenswf: }"
}

writer_fetch() {
  local e
  _wc_guard || return 1
  e=$(fetch_default 2>&1 >/dev/null) || _wc_blocked "${e#base_ref: }"
}

writer_checkout() {
  local br=${1:?usage: writer_checkout <branch>} d rc=2
  _wc_guard || return 1
  [ -z "$(git status --porcelain=v1 --untracked-files=all)" ] \
    || { _wc_blocked "the checkout has uncommitted changes; commit or remove them, then re-run the driver (nothing was stashed or discarded)"; return 1; }
  d=$(default_branch) || { _wc_blocked "cannot resolve the default branch"; return 1; }
  git fetch -q origin "$d" || { _wc_blocked "cannot fetch origin/$d"; return 1; }
  [ "$br" = "$d" ] || { git ls-remote --exit-code --heads origin "$br" >/dev/null 2>&1; rc=$?; }
  case $rc in
    0) git fetch -q origin "+refs/heads/$br:refs/remotes/origin/$br" || { _wc_blocked "cannot fetch origin/$br"; return 1; } ;;
    2) ;;   # the default branch, fetched above, or a branch origin does not have
    *) _wc_blocked "cannot read whether origin has $br"; return 1 ;;
  esac
  if git rev-parse -q --verify "refs/heads/$br" >/dev/null; then
    if git rev-parse -q --verify "refs/remotes/origin/$br" >/dev/null \
      && ! git merge-base --is-ancestor "origin/$br" "$br"; then
      git merge-base --is-ancestor "$br" "origin/$br" \
        || { _wc_blocked "$br has diverged from origin/$br; reconcile it by hand, then re-run the driver"; return 1; }
      git checkout -q "$br" && git merge -q --ff-only "origin/$br" \
        || { _wc_blocked "cannot fast-forward $br to origin/$br"; return 1; }
    else
      git checkout -q "$br" || { _wc_blocked "cannot check out $br"; return 1; }
    fi
  elif git rev-parse -q --verify "refs/remotes/origin/$br" >/dev/null; then
    git checkout -q -b "$br" --track "origin/$br" || { _wc_blocked "cannot check out $br from origin"; return 1; }
  else
    _wc_blocked "no branch $br, locally or on origin"; return 1
  fi
  printf '%s\n' "$br"
}

writer_on() {
  local cur
  cur=$(git branch --show-current)
  [ "$cur" = "${1:?usage: writer_on <branch>}" ] \
    || _wc_blocked "on ${cur:-a detached HEAD}, but the brief names Branch: $1; the driver checks it out before dispatch"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    writer_checkout|writer_on|writer_fetch) "$@" ;;
    *) echo "usage: writer-checkout.sh writer_checkout <branch>|writer_on <branch>|writer_fetch" >&2; exit 2 ;;
  esac
fi
