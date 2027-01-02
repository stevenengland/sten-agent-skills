#!/usr/bin/env bash
# Pinned reads. Source it, or run `base-ref.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination.md#base-ref.
#
#   default_branch    print the default branch's name: origin/HEAD's, else GitHub's
#   fetch_default     fetch origin's current default branch and print its
#                     name: origin's HEAD as origin says it now, so a
#                     renamed default is followed and origin/HEAD updated;
#                     fails when the fetch fails
#   integration_base [--fetch]
#                     print the SHA of origin/<default-branch> (prd_base_sha,
#                     triage's base, the capstone review's head); --fetch
#                     fetches it first (fetch_default)
#   base_ref [<run> [<ref>]]
#                     print the read SHA: <ref>'s, else the run's recorded one,
#                     else STENSWF_BASE_REF's, else stenswf.baseRef's, else
#                     origin/<default-branch>'s, fetched first; recorded in
#                     the run, so an explicit <ref> re-pins it; exit 1 naming
#                     a missing ref or a failed fetch
#   prd_read_ref <slice>
#                     print origin/<branch> of the code the slice ships onto,
#                     fetched: the PRD's feature branch or, with prScope=prd,
#                     its open PR's; nothing without one
#   base_tree <sha>   print an export of <sha>, cached per SHA under
#                     ${TMPDIR:-/tmp}; writes no git state

BR_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$BR_HOME/forge.sh" || return 1 2>/dev/null || exit 1

_br_sha() {
  git rev-parse --verify --quiet "$1^{commit}" || {
    echo "base_ref: ref '$1' does not exist" >&2; return 1; }
}

default_branch() {
  local d
  d=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || d=""
  d=${d#origin/}
  [ -n "$d" ] || d=$(forge default_branch 2>/dev/null) || d=""
  [ -n "$d" ] || { echo "base_ref: cannot resolve the default branch" >&2; return 1; }
  printf '%s\n' "$d"
}

fetch_default() {
  local d
  d=$(git ls-remote --symref origin HEAD 2>/dev/null | sed -n 's|^ref: refs/heads/\([^[:space:]]*\)[[:space:]]*HEAD$|\1|p')
  # No cached origin/HEAD here: it can name a default GitHub has since changed.
  [ -n "$d" ] || d=$(forge default_branch 2>/dev/null) || d=""
  [ -n "$d" ] || { echo "base_ref: cannot resolve the current default branch" >&2; return 1; }
  git fetch -q origin "$d" 2>/dev/null || { echo "base_ref: cannot fetch origin/$d" >&2; return 1; }
  git remote set-head origin "$d" >/dev/null 2>&1 || :
  printf '%s\n' "$d"
}

integration_base() {
  local d
  if [ "${1:-}" = --fetch ]; then d=$(fetch_default); else d=$(default_branch); fi || return 1
  _br_sha "origin/$d"
}

base_ref() {
  local run=${1:-} ref=${2:-} sha=""
  [ -n "$ref" ] || [ -z "$run" ] || sha=$(bash "$BR_HOME/run-record.sh" run_read_sha "$run") || return 1
  [ -z "$sha" ] || { printf '%s\n' "$sha"; return; }
  [ -n "$ref" ] || ref=$(bash "$BR_HOME/config.sh" baseRef) || return 1
  if [ -n "$ref" ]; then sha=$(_br_sha "$ref"); else sha=$(integration_base --fetch); fi || return 1
  [ -z "$run" ] || bash "$BR_HOME/run-record.sh" run_read_sha "$run" "$sha" || return 1
  printf '%s\n' "$sha"
}

prd_read_ref() {
  local t br
  declare -F prd_scope >/dev/null || . "$BR_HOME/pr-threads.sh" || return 1
  t=$(prd_scope "${1:?usage: prd_read_ref <slice>}") || return 1
  br=$(jq -r 'select(.pr != null) | .branch' <<<"${t:-null}") || return 1
  [ -n "$br" ] || br=$(feature_of "$1") || return 1
  [ -n "$br" ] || return 0
  git fetch -q origin "$br" || return 1
  printf 'origin/%s\n' "$br"
}

base_tree() {
  local sha dir tmp
  sha=$(_br_sha "${1:?usage: base_tree <sha>}") || return 1
  dir="${TMPDIR:-/tmp}/stenswf-base-$sha"
  if [ ! -d "$dir" ]; then
    tmp=$(mktemp -d "$dir.XXXXXX") || return 1
    # A throwaway index, not git archive, which drops export-ignore paths.
    ( . "$BR_HOME/repo-root.sh" && cd "$STENSWF_TOP" && export GIT_INDEX_FILE="$tmp.idx" \
      && git read-tree "$sha" && git checkout-index -a --prefix="$tmp/" ) || { rm -rf "$tmp" "$tmp.idx"; return 1; }
    rm -f "$tmp.idx"
    # Publish by rename; when a concurrent export won, mv nests ours, so drop it.
    mv "$tmp" "$dir" 2>/dev/null
    rm -rf "$tmp" "$dir/${tmp##*/}"
  fi
  printf '%s\n' "$dir"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    base_ref|base_tree|default_branch|fetch_default|integration_base|prd_read_ref) "$@" ;;
    *) echo "usage: base-ref.sh base_ref|base_tree <sha>|default_branch|fetch_default|integration_base [--fetch]|prd_read_ref <slice>" >&2; exit 2 ;;
  esac
fi
