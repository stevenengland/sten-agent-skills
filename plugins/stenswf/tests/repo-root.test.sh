#!/usr/bin/env bash
# Behavior tests for the path rule's script half (`scripts/repo-root.sh`).
#
# A coordinated worker calls a script by its absolute plugin path from
# anywhere inside the target repo. Each script that touches repo state must
# then act on that repo's top level, and outside a git repository it must
# fail with a clear message instead of writing under the working directory.
#
# Run: bash plugins/stenswf/tests/repo-root.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
S=$(CDPATH= cd -- "$HERE/../scripts" && pwd)
SELF_REVIEW="$HERE/../skills/plan/scripts/plan-self-review.sh"
PR_BODY="$HERE/../skills/visual-pr/scripts/pr-body.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
REPO="$WORK/repo"; SUB="$REPO/src/deep"; NOGIT="$WORK/nogit"
git init -q "$REPO"; mkdir -p "$SUB" "$NOGIT"
export GIT_CEILING_DIRECTORIES="$WORK"
mkdir -p "$REPO/.stenswf/1"
printf '# Decisions — #1\n\n### D1 — Keep it\n\n- **Category:** decision\n- **Source:** ship-light\n- **Rationale:** Simple.\n- **Refs:** src/a.sh\n' \
  > "$REPO/.stenswf/1/decisions.md"

# --- executed scripts act on the repo top level -------------------------------
( cd "$SUB" && bash "$S/log-issue.sh" tool_failure "from a subdirectory" ) 2>/dev/null
assert_eq "log-issue writes the repo's feedback log" "$(ls "$REPO/.stenswf/_feedback" 2>/dev/null | wc -l | tr -d ' ')" "1"
( cd "$SUB" && bash "$S/inherit-decisions.sh" 1 2 )
assert_file "inherit-decisions seeds the repo's slice anchor" "$REPO/.stenswf/2/decisions.md"
assert_match "publish-decisions renders the repo's anchor" "$( cd "$SUB" && bash "$S/publish-decisions.sh" render 1 )" "Keep it"
ln -s "$S" "$REPO/src/plug"   # a relative path that only resolves from src/
assert_match "publish-decisions finds its home when called by a relative path" \
  "$( cd "$REPO/src" && bash plug/publish-decisions.sh render 1 )" "Keep it"
assert_eq "plan-self-review checks the repo's plan tree" \
  "$( cd "$SUB" && bash "$SELF_REVIEW" 1 2>&1 )" "$( cd "$REPO" && bash "$SELF_REVIEW" 1 2>&1 )"
printf 'body\n' > "$REPO/.stenswf/1/body.md"; printf 'region\n' > "$REPO/.stenswf/1/region.md"
assert_match "pr-body resolves path arguments against the caller's directory" \
  "$( cd "$SUB" && bash "$PR_BODY" file ../../.stenswf/1/body.md ../../.stenswf/1/region.md 2>&1 )" "region"
assert_eq "no state lands under the subdirectory" "$(ls -A "$SUB")" ""

# --- sourced libraries ----------------------------------------------------------
for lib in deliberation pr-threads wayfinder; do
  assert_eq "sourcing $lib.sh leaves the caller's directory" "$( cd "$SUB" && . "$S/$lib.sh" && pwd )" "$SUB"
done

# --- outside a git repository ----------------------------------------------------
for cmd in "log-issue.sh tool_failure x" "inherit-decisions.sh 1 2" "publish-decisions.sh render 1"; do
  ERR=$( cd "$NOGIT" && bash "$S"/$cmd 2>&1 ); RC=$?
  assert_eq "${cmd%% *} fails outside a git repository" "$RC" "1"
  assert_match "${cmd%% *} says why" "$ERR" "not inside a git repository"
done
for f in "$SELF_REVIEW 1" "$PR_BODY file a b"; do
  ERR=$( cd "$NOGIT" && bash $f 2>&1 ); RC=$?
  n=$(basename "${f%% *}")
  assert_eq "$n fails outside a git repository" "$RC" "1"
  assert_match "$n says why" "$ERR" "not inside a git repository"
done
for lib in deliberation pr-threads wayfinder; do
  ERR=$( cd "$NOGIT" && . "$S/$lib.sh" 2>&1 ); RC=$?
  assert_eq "$lib.sh fails to source outside a git repository" "$RC" "1"
  assert_match "$lib.sh says why" "$ERR" "not inside a git repository"
done
assert_eq "nothing is written outside a git repository" "$(ls -A "$NOGIT")" ""

# --- inside the plugin root (#127) ------------------------------------------------
# An agent that cds into a skill to repair a relative path must not write state
# into the plugin copy: every state-writing script refuses there, also when the
# plugin sits inside a git checkout (a marketplace clone), where a git top
# level exists. Three copies: one in a clone, one installed outside git, and the
# clone's reached through a symlink.
MARKET="$WORK/market"; CACHE="$WORK/cache/stenswf"
git init -q "$MARKET"; mkdir -p "$MARKET/plugins/stenswf" "$CACHE"
for d in scripts skills; do
  cp -R "$HERE/../$d" "$MARKET/plugins/stenswf/"; cp -R "$HERE/../$d" "$CACHE/"
done
ln -s "$MARKET/plugins/stenswf" "$WORK/linked"
WRITERS=("scripts/log-issue.sh tool_failure x" "scripts/inherit-decisions.sh 1 2"
  "scripts/publish-decisions.sh render 1" "scripts/archive-closed.sh" "scripts/archive-closed.sh 1"
  "scripts/clean-tree-gate.sh true" "scripts/capstone-summary.sh render 1"
  "scripts/run-record.sh run_start plan" "scripts/heartbeat.sh 1 planner r1 plan intake"
  "scripts/ensure-stenswf-dir.sh .show-me" "skills/plan/scripts/plan-self-review.sh 1"
  "skills/visual-pr/scripts/pr-body.sh file a b")
# refused <label> <dir> <plugin> <command> <why>: exit 1, naming <dir> and why.
refused() {
  local ERR RC
  # shellcheck disable=SC2086 # the command's words hold no spaces
  ERR=$( cd "$2" && PATH="${RPATH:-$PATH}" bash "$3"/$4 2>&1 ); RC=$?
  assert_eq "$1 refuses" "$RC" "1"
  assert_match "$1 names the working directory" "$ERR" "$2"
  assert_match "$1 says why" "$ERR" "$5"
}
# Every writer once, from the plugin root inside a git checkout, where a git
# top level exists; every sourced library once, the same way.
M="$MARKET/plugins/stenswf"
for cmd in "${WRITERS[@]}"; do
  refused "$(basename "${cmd%% *}") inside the plugin in a checkout" "$M" "$M" "$cmd" "inside the plugin"
done
for lib in deliberation pr-threads wayfinder; do
  ERR=$( cd "$M" && . "$M/scripts/$lib.sh" 2>&1 ); RC=$?
  assert_eq "$lib.sh refuses to source inside the plugin" "$RC" "1"
  assert_match "$lib.sh says why" "$ERR" "inside the plugin"
done
# One writer in all six places: three copies (in a checkout, installed outside
# git, the checkout's reached through a symlink), each at its root and in a skill.
for P in "$M" "$CACHE" "$WORK/linked"; do
  case $P in "$M") where="in a git checkout" ;; "$CACHE") where="outside git" ;; *) where="through a symlink" ;; esac
  for at in "" /skills/show-me; do
    refused "log-issue.sh at the plugin root$at, $where," "$P$at" "$P" "scripts/log-issue.sh tool_failure x" "inside the plugin"
  done
done
assert_eq "nothing is written inside the plugin or its checkout" \
  "$(find "$MARKET" "$CACHE" -name .stenswf)" ""

# The effects and the writer checkout refuse before any Git or GitHub side
# effect: from a plugin inside a checkout, a push or an issue close would
# otherwise target that checkout's origin. Stubbed git and gh log every call
# but the guard's own rev-parse.
STUB="$WORK/stub"; CALLS="$WORK/calls"; mkdir -p "$STUB"; : > "$CALLS"
REAL_GIT=$(command -v git)
printf '#!/bin/sh\n[ "$1" = rev-parse ] || echo "git $*" >> "%s"\nexec "%s" "$@"\n' "$CALLS" "$REAL_GIT" > "$STUB/git"
printf '#!/bin/sh\necho "gh $*" >> "%s"\n' "$CALLS" > "$STUB/gh"
chmod +x "$STUB/git" "$STUB/gh"; printf 'body\n' > "$WORK/body.md"
EFFECTS=("scripts/run-record.sh run_effect - push impl/1-x" "scripts/run-record.sh run_effect - pr_open impl/1-x main t $WORK/body.md"
  "scripts/run-record.sh run_effect - issue_create k t $WORK/body.md" "scripts/run-record.sh run_effect - issue_comment k 42 $WORK/body.md"
  "scripts/run-record.sh run_effect - issue_close 42 completed" "scripts/writer-checkout.sh writer_checkout impl/1-x"
  "scripts/writer-checkout.sh writer_fetch")
RPATH="$STUB:$PATH"
for cmd in "${EFFECTS[@]}"; do
  refused "$(cut -d' ' -f2,4 <<<"$cmd") in the plugin" "$M" "$M" "$cmd" "inside the plugin"
done
refused "run_effect push through a symlink, in a skill," "$WORK/linked/skills/show-me" "$WORK/linked" "${EFFECTS[0]}" "inside the plugin"
refused "run_effect issue_close outside git" "$NOGIT" "$CACHE" "${EFFECTS[4]}" "not inside a git repository"
refused "writer_checkout outside git" "$NOGIT" "$CACHE" "${EFFECTS[5]}" "not inside a git repository"
unset RPATH
assert_eq "no effect or checkout ran git or gh before it refused" "$(cat "$CALLS")" ""

# The dev case: a checkout that holds the plugin is still a target repo from
# its root, or from a sibling folder whose name merely starts the same.
mkdir -p "$MARKET/plugins/stenswf2"
assert_eq "ensure-stenswf-dir works from the checkout's root" \
  "$( cd "$MARKET" && bash "$MARKET/plugins/stenswf/scripts/ensure-stenswf-dir.sh" .show-me )" "$MARKET/.stenswf/.show-me"
assert_eq "…and from a sibling folder of the plugin" \
  "$( cd "$MARKET/plugins/stenswf2" && bash "$MARKET/plugins/stenswf/scripts/ensure-stenswf-dir.sh" 9 )" "$MARKET/.stenswf/9"
( cd "$MARKET" && bash "$MARKET/plugins/stenswf/scripts/log-issue.sh" tool_failure "from the root" ) 2>/dev/null
assert_eq "log-issue writes the checkout's feedback log from its root" \
  "$(ls "$MARKET/.stenswf/_feedback" 2>/dev/null | wc -l | tr -d ' ')" "1"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
