#!/usr/bin/env bash
# Print the reviewer-environment block for PR <pr>: the block under "## The
# block" in ../references/reviewer-environment.md, with its slots filled. The
# owner pastes it into the prompt of an extra, read-only reviewer (#141).
# <HOST> and <REPO> come from `git remote get-url origin` (https, ssh:// or
# scp-style git@host:owner/repo; credentials and a port are left out), the
# PR's <BASE_SHA> and <HEAD_SHA> from `gh pr view`, so the block pins the diff
# the reviewer reads. It writes nothing.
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
# The error never echoes the URL: it can hold credentials.
[[ -n "$host" && "$path" == */* && "$path" != "$rest" ]] \
  || die "cannot parse the origin URL: not an https, ssh:// or git@host:owner/repo form"
REPO=$path

read -r BASE_SHA HEAD_SHA < <(gh pr view "$PR" -R "$host/$REPO" --json baseRefOid,headRefOid \
  -q '.baseRefOid + " " + .headRefOid' 2>/dev/null) || true
OID='^[0-9a-f]{40}([0-9a-f]{24})?$'
[[ "${BASE_SHA:-}" =~ $OID && "${HEAD_SHA:-}" =~ $OID ]] || die "cannot read PR $PR in $host/$REPO"

# fill: one left-to-right pass, so a value that holds a slot token stays as is.
awk -v host="$host" -v repo="$REPO" -v pr="$PR" -v base="$BASE_SHA" -v sha="$HEAD_SHA" '
  function fill(s,   out, at, i, k, key) {
    for (;;) {
      at = 0
      for (k in v) { i = index(s, k); if (i && (!at || i < at)) { at = i; key = k } }
      if (!at) return out s
      out = out substr(s, 1, at - 1) v[key]; s = substr(s, at + length(key))
    }
  }
  BEGIN { v["<HOST>"] = host; v["<REPO>"] = repo; v["<PR>"] = pr; v["<BASE_SHA>"] = base; v["<HEAD_SHA>"] = sha }
  $0 == "## The block" { under = 1; next }
  under && /^```/ { if (fenced) { found = 1; exit } fenced = 1; next }
  fenced { print fill($0) }
  END { exit !found }' "$REF" || die "no block in $REF"
