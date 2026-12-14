#!/usr/bin/env bash
# The human's merge of a fake PR.
#   merge.sh [--as <login>] <pr>        (default login: test-owner)
# Refuses unless the PR is open. In origin.git, merges the PR head into its
# base branch: a fast-forward when possible, else a merge commit (merge-tree
# + commit-tree, test identity, unsigned; needs Git 2.38 or later). Refuses
# on a conflict; a git failure (too old a Git, say) is reported as a git
# failure, never as a conflict. Then marks
# the PR MERGED and closes every open issue it closes, as completed. Logs one
# line to the gh log (argv starts with "merge.sh"). Finally brings repo/ along:
# its base branch ref is fast-forwarded when that branch is not checked out,
# or merged --ff-only when it is checked out and has no local changes; the
# checked-out branch, index and working tree are never touched otherwise.
# Everything runs under the fake's state lock.
# Honours GH_FAKE_STATE, GH_FAKE_LOG, GH_FAKE_ORIGIN and GH_FAKE_CLONE.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$IT/lib.sh"
STATE_DIR=${GH_FAKE_STATE:-$IT/gh-state}
LOG=${GH_FAKE_LOG:-$IT/results/gh.log}
O=${GH_FAKE_ORIGIN:-$IT/origin.git}
CLONE=${GH_FAKE_CLONE:-$IT/repo}

ARGV=("$@")
RESULT=null
_log() {
  local rc=$?
  mkdir -p "$(dirname -- "$LOG")" 2>/dev/null
  jq -nc --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$PWD" --argjson rc "$rc" --argjson m "$RESULT" \
    '{time: $t, cwd: $cwd, argv: (["merge.sh"] + $ARGS.positional), exit: $rc}
     + (if $m == null then {} else {merge: $m} end)' --args -- "${ARGV[@]}" >> "$LOG" 2>/dev/null
  exit "$rc"
}
trap _log EXIT
die() { local rc=$1; shift; printf 'merge.sh: %s\n' "$*" >&2; exit "$rc"; }

who=test-owner
if [ "${1:-}" = --as ]; then [ $# -ge 2 ] || die 2 "--as needs a login"; who=$2; shift 2; fi
[ $# -eq 1 ] || die 2 "usage: merge.sh [--as <login>] <pr>"
n=${1#\#}
case $n in ''|*[!0-9]*) die 2 "not a PR number: $1" ;; esac

S="$STATE_DIR/state.json"
[ -f "$S" ] || die 1 "no state at $S"
exec 9>"$STATE_DIR/.lock"
flock 9

pr=$(jq -c --arg n "$n" '.pulls[$n] // empty' "$S")
[ -n "$pr" ] || die 1 "no PR #$n"
st=$(jq -r .state <<<"$pr")
[ "$st" = open ] || die 1 "PR #$n is $st, not open"
head_ref=$(jq -r .head_ref <<<"$pr"); base_ref=$(jq -r .base_ref <<<"$pr")
g() { git --git-dir="$O" "$@"; }
h=$(g rev-parse -q --verify "refs/heads/$head_ref^{commit}" || g rev-parse -q --verify "refs/pull/$n/head^{commit}") \
  || die 1 "PR #$n head $head_ref not found in $O"
b=$(g rev-parse -q --verify "refs/heads/$base_ref^{commit}") || die 1 "base branch $base_ref not found in $O"

if [ "$h" = "$b" ] || g merge-base --is-ancestor "$h" "$b"; then
  die 1 "PR #$n has nothing to merge: $head_ref is already in $base_ref"
elif g merge-base --is-ancestor "$b" "$h"; then
  m=$h method=fast-forward
else
  # Exit 1 is a conflict; any other failure is git itself (too old, say).
  tree=$(g merge-tree --write-tree --name-only "$b" "$h") || {
    r=$?
    [ "$r" = 1 ] || die 1 "PR #$n not merged: git merge-tree failed (exit $r), not a conflict. Unsupported git? $IT_GIT_NEED needs Git $IT_GIT_MIN or later; this is $(git --version)."
    die 1 "PR #$n conflicts with $base_ref; not merged. Conflicting files:$(printf '\n%s' "$tree" | sed -n '3,/^$/p')"
  }
  title=$(jq -r .title <<<"$pr")
  m=$(GIT_AUTHOR_NAME="$IT_NAME" GIT_AUTHOR_EMAIL="$IT_EMAIL" GIT_COMMITTER_NAME="$IT_NAME" GIT_COMMITTER_EMAIL="$IT_EMAIL" \
      git --git-dir="$O" -c commit.gpgsign=false commit-tree --no-gpg-sign "$tree" -p "$b" -p "$h" \
      -m "Merge pull request #$n from $IT_SLUG/$head_ref" -m "$title")
  method=merge-commit
fi
g update-ref -m "merge.sh: PR #$n" "refs/heads/$base_ref" "$m" "$b"
g update-ref "refs/pull/$n/head" "$h"

closed=$(GH_FAKE_LOCK_INHERITED=1 GH_FAKE_STATE="$STATE_DIR" GH_FAKE_ORIGIN="$O" GH_FAKE_LOG=/dev/null \
         "$IT/bin/gh" __merged "$n" "$m" "$h" "$who") || die 1 "state update failed after moving $base_ref to $m"
RESULT=$(jq -nc --argjson pr "$n" --arg base "$base_ref" --arg head "$h" --arg commit "$m" --arg method "$method" \
  --arg by "$who" --argjson closed "$closed" '{pr: $pr, base: $base, head: $head, commit: $commit, method: $method, by: $by, closed: $closed}')
echo "merged PR #$n into $base_ref ($method) at $m; closed issues: $(jq -r 'map("#\(.)") | join(", ") | if . == "" then "none" else . end' <<<"$closed")"

# Bring the working clone along, without touching its checkout.
if git -C "$CLONE" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "$CLONE" fetch -q origin || echo "note: fetch in $CLONE failed; run git fetch there" >&2
  cur=$(git -C "$CLONE" branch --show-current)
  loc=$(git -C "$CLONE" rev-parse -q --verify "refs/heads/$base_ref" || true)
  if [ -z "$loc" ]; then :
  elif ! git -C "$CLONE" merge-base --is-ancestor "$loc" "$m"; then
    echo "note: $CLONE $base_ref has commits not in origin; left as is" >&2
  elif [ "$cur" != "$base_ref" ]; then
    git -C "$CLONE" update-ref "refs/heads/$base_ref" "$m" "$loc"
    echo "$CLONE: $base_ref ref fast-forwarded (checked out: ${cur:-detached HEAD}, untouched)"
  elif git -C "$CLONE" diff --quiet && git -C "$CLONE" diff --cached --quiet; then
    git -C "$CLONE" merge -q --ff-only "$m"
    echo "$CLONE: $base_ref fast-forwarded"
  else
    echo "note: $CLONE is on $base_ref with local changes; not updated" >&2
  fi
fi
