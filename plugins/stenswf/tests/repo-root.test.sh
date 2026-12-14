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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
