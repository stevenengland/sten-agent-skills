#!/usr/bin/env bash
# Clean-tree gate: run the full suite and checks on the commit that ships,
# then put back what the run wrote. Rules:
# ../references/pr-ci-merge.md#clean-tree-gate.
#
# Usage:
#   clean-tree-gate.sh <command> [<arg>...]
#
# Refuses, running nothing, unless `git status --porcelain` is empty. Runs the
# command at the repo's top level. Afterwards it restores every tracked file
# the run rewrote, deleted or staged to HEAD (`gate: restored <path>`), and
# leaves every untracked file the run created in place (`gate: created
# <path>`): it cannot tell the run's own files from anyone else's. A file the
# run staged that HEAD lacks is unstaged and counts as created. The last line
# is `gate: pass`, `gate: fail <rc>`, `gate: fail head moved` (nothing
# restored) or `gate: refused <reason>`; the exit code is the run's, or 1.
set -u

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1

[ $# -gt 0 ] || { echo "gate: refused no command"; exit 1; }

DIRTY=$(git status --porcelain)
if [ -n "$DIRTY" ]; then
  while IFS= read -r line; do echo "gate: dirty $line"; done <<<"$DIRTY"
  echo "gate: refused dirty tree"
  exit 1
fi

HEAD=$(git rev-parse HEAD) || { echo "gate: refused no commit"; exit 1; }
"$@"
RC=$?

if [ "$(git rev-parse HEAD)" != "$HEAD" ]; then
  echo "gate: head moved $HEAD $(git rev-parse HEAD)"
  echo "gate: fail head moved"
  exit 1
fi

while IFS= read -r -d '' path; do
  if git cat-file -e "HEAD:$path" 2>/dev/null; then
    git restore --source=HEAD --staged --worktree -- ":(literal)$path"
    echo "gate: restored $path"
  else
    git restore --staged -- ":(literal)$path"
  fi
done < <(git diff --name-only -z HEAD)

while IFS= read -r -d '' path; do
  echo "gate: created $path"
done < <(git ls-files --others --exclude-standard -z)

if [ "$RC" -eq 0 ]; then echo "gate: pass"; else echo "gate: fail $RC"; fi
exit "$RC"
