#!/usr/bin/env bash
# Print the reviewer-environment block for PR <pr>: the block under "## The
# block" in ../references/reviewer-environment.md, with its slots filled. The
# owner pastes it into the prompt of an extra, read-only reviewer (#141).
# <HOST> and <REPO> come from `git remote get-url origin` (https, ssh:// or
# scp-style git@host:owner/repo; credentials and a port are left out), <PR>,
# <HEAD_REF> and <HEAD_SHA> from `gh pr view`. It writes nothing.
#
# Usage:
#   reviewer-env.sh <pr>
# Exit 1, printing no block, when there is no origin remote, its URL has none
# of those forms, or the PR cannot be read; exit 2 on bad usage.
set -euo pipefail

die() { echo "reviewer-env: $1" >&2; exit 1; }
[ "$#" -eq 1 ] && [[ "$1" =~ ^[0-9]+$ ]] || { echo "usage: reviewer-env.sh <pr>" >&2; exit 2; }
PR=$1
REF="$(CDPATH= cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/references/reviewer-environment.md"
. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1

URL=$(git remote get-url origin 2>/dev/null) || die "no remote 'origin' in $STENSWF_TOP"
u=${URL%/}; u=${u%.git}
case "$u" in
  *://*) rest=${u#*://}; host=${rest%%/*}; path=${rest#*/} ;;
  *@*:*) rest=${u#*@}; host=${rest%%:*}; path=${rest#*:} ;;
  *) host=""; path="" ;;
esac
host=${host##*@}; host=${host%%:*}
[[ -n "$host" && "$path" == */* && "$path" != "$rest" ]] || die "cannot parse the origin URL '$URL'"
REPO=$path

read -r HEAD_REF HEAD_SHA < <(gh pr view "$PR" -R "$host/$REPO" --json headRefName,headRefOid \
  -q '.headRefName + " " + .headRefOid' 2>/dev/null) || true
[ -n "${HEAD_SHA:-}" ] || die "cannot read PR $PR in $host/$REPO"

awk -v host="$host" -v repo="$REPO" -v pr="$PR" -v ref="$HEAD_REF" -v sha="$HEAD_SHA" '
  function fill(s,   k) {
    for (k in v) { while (index(s, k)) s = substr(s, 1, index(s, k) - 1) v[k] substr(s, index(s, k) + length(k)) }
    return s
  }
  BEGIN { v["<HOST>"] = host; v["<REPO>"] = repo; v["<PR>"] = pr; v["<HEAD_REF>"] = ref; v["<HEAD_SHA>"] = sha }
  $0 == "## The block" { under = 1; next }
  under && /^```/ { if (fenced) { found = 1; exit } fenced = 1; next }
  fenced { print fill($0) }
  END { exit !found }' "$REF" || die "no block in $REF"
