#!/usr/bin/env bash
# Snapshot a run into results/<run-name>/, outside the repo, where reset.sh
# never reaches. Re-running with the same name replaces the snapshot.
#   capture.sh <run-name>
# Contents: state.json, gh.log, stenswf/ (repo/.stenswf/, whole tree),
# origin-log.txt (git log --all --graph of origin.git), repo-status.txt
# (status, branches, HEAD of repo/), frozen-sha (plugin/.frozen-sha).
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
[ $# -eq 1 ] || { echo "usage: capture.sh <run-name>" >&2; exit 2; }
run=$1
case $run in .|..|gh.log|''|*[!A-Za-z0-9._-]*) echo "capture: bad run name: $run" >&2; exit 2 ;; esac
D="$IT/results/$run"
exec 9>"$IT/gh-state/.lock"
flock 9                                  # a consistent state.json and log
rm -rf "$D.tmp"; mkdir -p "$D.tmp"
cp "$IT/gh-state/state.json" "$D.tmp/state.json"
cp "$IT/results/gh.log" "$D.tmp/gh.log" 2>/dev/null || : > "$D.tmp/gh.log"
if [ -d "$IT/repo/.stenswf" ]; then cp -a "$IT/repo/.stenswf" "$D.tmp/stenswf"; else mkdir "$D.tmp/stenswf"; fi
git --git-dir="$IT/origin.git" log --all --graph --oneline --decorate > "$D.tmp/origin-log.txt"
{ echo "## git status"; git -C "$IT/repo" status
  echo; echo "## git branch -vv"; git -C "$IT/repo" branch -vv
  echo; echo "## HEAD"; git -C "$IT/repo" rev-parse HEAD; } > "$D.tmp/repo-status.txt" 2>&1
cp "$IT/plugin/.frozen-sha" "$D.tmp/frozen-sha"
date -u +%Y-%m-%dT%H:%M:%SZ > "$D.tmp/captured-at"
rm -rf "$D"; mv "$D.tmp" "$D"
echo "captured $D"
