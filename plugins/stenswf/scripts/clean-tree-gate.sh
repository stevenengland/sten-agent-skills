#!/usr/bin/env bash
# Clean-tree gate: run the delivery checks once, from a clean tree, on the
# committed candidate, then save and restore what the run wrote. Usage:
#   clean-tree-gate.sh <command> [<arg>...]
# Output lines and rules: ../references/pr-ci-merge.md#clean-tree-gate.
set -u

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
[ $# -gt 0 ] || { echo "gate: refused no command"; exit 1; }
DIRTY=$(git status --porcelain --no-renames) || { echo "gate: refused git status failed"; exit 1; }
[ -z "$DIRTY" ] || { sed 's/^/gate: dirty /' <<<"$DIRTY"; echo "gate: refused dirty tree"; exit 1; }
HEAD=$(git rev-parse --verify -q HEAD) || { echo "gate: refused no commit"; exit 1; }
"$@"; RC=$?
[ "$(git rev-parse HEAD)" = "$HEAD" ] || { echo "gate: fail head moved"; exit 1; }
fail() { echo "gate: fail restore"; exit 1; }
LEFT=$(git status --porcelain --no-renames) || fail
if [ -n "$LEFT" ]; then
  ROOT=$(cd "$(git rev-parse --git-common-dir)" && pwd)/stenswf-gate || fail
  mkdir -p "$ROOT" && SAVE=$(mktemp -d "$ROOT/$HEAD-$(date +%s)-XXXX") || fail
  git diff --binary --cached HEAD >"$SAVE/staged.patch" &&
    git diff --binary >"$SAVE/unstaged.patch" || fail
  CHANGED=$(git status --porcelain --no-renames --untracked-files=no) || fail
  git reset -q && git checkout -q HEAD -- :/ || fail
  [ -z "$CHANGED" ] || sed 's/^/gate: restored /' <<<"$CHANGED"
  git ls-files --others --exclude-standard -z >"$SAVE/created.list" || fail
  while IFS= read -r -d '' p; do
    mkdir -p "$SAVE/created/$(dirname -- "$p")" && mv -- "$p" "$SAVE/created/$p" || fail
    echo "gate: moved $p"
  done <"$SAVE/created.list"
  rm -f "$SAVE/created.list"
  LEFT=$(git status --porcelain) && [ -z "$LEFT" ] || fail
  echo "gate: saved $SAVE"
fi
[ "$RC" -eq 0 ] && echo "gate: pass" || echo "gate: fail $RC"; exit "$RC"
