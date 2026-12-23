#!/usr/bin/env bash
# Branch transitions between coordinated git writers (#126 review, finding 1),
# with real git, a local bare remote and a fake `gh`. Two independent heavy
# slices, end to end: ship A on impl/A-*, then the driver's checkout for
# heavy B, whose own adopt-or-create step (read from skills/ship/SKILL.md)
# must then succeed; then the loop pair's checkout of PR-A's branch from B.
# Without the checkout, B's step refuses A's branch: the failure the review
# found. The checkout refuses a dirty tree and a diverged branch, and keeps
# an interrupted writer's unpushed commits.
#
# Run: bash plugins/stenswf/tests/writer-checkout.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WC="$ROOT/scripts/writer-checkout.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@t\n[init]\n\tdefaultBranch = master\n' > "$GIT_CONFIG_GLOBAL"
. "$HERE/lib/fake-gh.sh"   # the default branch is master
for n in 11 12; do raw "$n"; set_issue "$n" '.title = "Route test"'; done

# The first ```bash block (indented or not) after the first line matching
# the regex $1 in file $2, without its fences and indent.
block() { awk -v h="$1" '!s && $0 ~ h { s = 1; next }
  s && !on && $0 ~ /^ *```bash$/ { on = 1; match($0, /^ */); ind = RLENGTH; next }
  on && $0 ~ /^ *```$/ { exit }
  on { print substr($0, ind + 1) }' "$2"; }
BRANCH_STEP=$(block 'Establish the feature branch' "$ROOT/skills/ship/SKILL.md")
BRANCH_STEP=${BRANCH_STEP//\{plugin\}\/scripts\//$ROOT/scripts/}
assert_match "ship's adopt-or-create step is found" "$BRANCH_STEP" "looks like another issue's branch"

git init -q --bare "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/me" 2>/dev/null
ME="$WORK/me"
( cd "$ME" && echo .stenswf/ >> .git/info/exclude && echo base > f && git add f && git commit -qm base && git push -q origin master )
git clone -q "$WORK/origin.git" "$WORK/other" 2>/dev/null   # the owner's clone, from the published base
in_me() { ( cd "$ME" && "$@" ); }
wc_() { in_me bash "$WC" "$@"; }
on() { git -C "$ME" branch --show-current; }
# ship <slice>: ship's own branch step for a heavy slice, as the worker runs it.
ship() { mkdir -p "$ME/.stenswf/$1" && { [ -s "$ME/.stenswf/$1/manifest.json" ] || echo '{"tasks": []}' > "$ME/.stenswf/$1/manifest.json"; }
  in_me env ARGUMENTS="$1" bash -c "$BRANCH_STEP" 2>&1; }
commit() { ( cd "$1" && echo "$2" > "$2" && git add "$2" && git commit -qm "$2" ); }

# --- slice A: the driver's checkout, then ship's branch step --------------------
assert_eq "a new slice: the driver checks out the default branch, fresh" "$(wc_ writer_checkout master)" "master"
ship 11 >/dev/null; A=$(on)
assert_eq "ship A creates its own branch" "$A" "impl/11-route-test"
assert_eq "and records it in its manifest" "$(jq -r .branch "$ME/.stenswf/11/manifest.json")" "$A"
commit "$ME" a1; in_me git push -q -u origin "$A" 2>/dev/null

# --- slice B: an independent heavy slice, after A's PR converged ------------------
# The checkout is still on A's branch. Without the driver's checkout, ship's
# own guard refuses it: the review's finding.
assert_match "without the driver's checkout, ship B refuses A's branch" "$(ship 12)" "on $A — looks like another issue's branch"
assert_eq "and stays on A's branch" "$(on)" "$A"
commit "$WORK/other" m1; git -C "$WORK/other" push -q origin master   # the owner merged something meanwhile
assert_eq "the owner's merge reached origin" "$(git -C "$WORK/origin.git" rev-parse master)" "$(git -C "$WORK/other" rev-parse HEAD)"
assert_eq "and this clone has not fetched it yet" "$(git -C "$ME" rev-parse origin/master)" "$(git -C "$WORK/other" rev-parse HEAD~1)"
assert_eq "the driver checks out the default branch for B" "$(wc_ writer_checkout master)" "master"
assert_eq "fast-forwarded to origin" "$(git -C "$ME" rev-parse master)" "$(git -C "$ME" rev-parse origin/master)"
ship 12 >/dev/null; B=$(on)
assert_eq "now ship B's adopt-or-create step succeeds, on its own branch" "$B" "impl/12-route-test"
assert_eq "branched off fresh origin" "$(git -C "$ME" merge-base "$B" origin/master)" "$(git -C "$ME" rev-parse origin/master)"
assert_eq "B's resumed branch step keeps its recorded branch" "$(ship 12 >/dev/null; on)" "$B"
commit "$ME" b1

# --- the loop pair on PR-A, after B --------------------------------------------------
( cd "$WORK/other" && git fetch -q origin && git checkout -q -b "$A" "origin/$A" ) && commit "$WORK/other" a2 \
  && git -C "$WORK/other" push -q origin "$A"
assert_eq "an interrupted writer's unpushed commit on B: kept, the checkout moves on" "$(wc_ writer_checkout "$A")" "$A"
assert_eq "PR-A's branch, fast-forwarded to what was pushed meanwhile" "$(git -C "$ME" rev-parse HEAD)" "$(git -C "$WORK/other" rev-parse HEAD)"
assert_eq "B's unpushed commit is still on B" "$(git -C "$ME" log --format=%s -1 "$B")" "b1"
assert_eq "back on B: its unpushed commit stays (ahead of origin is not diverged)" "$(wc_ writer_checkout "$B"; git -C "$ME" log --format=%s -1)" "$B"$'\n'"b1"

# --- refusals -------------------------------------------------------------------------
echo scratch > "$ME/notes.txt"
OUT=$(wc_ writer_checkout master); RC=$?
assert_eq "a dirty tree: refused" "$RC" "1"
assert_match "naming why" "$OUT" "BLOCKED: the checkout has uncommitted changes"
assert_eq "nothing moved, nothing discarded" "$(on):$(cat "$ME/notes.txt")" "$B:scratch"
rm "$ME/notes.txt"
in_me git checkout -q "$A"; commit "$ME" a3-local
commit "$WORK/other" a3-remote && git -C "$WORK/other" push -q origin "$A"
in_me git checkout -q "$B"
HEAD_A=$(git -C "$ME" rev-parse "$A")
OUT=$(wc_ writer_checkout "$A"); RC=$?
assert_eq "a branch diverged from origin: refused" "$RC" "1"
assert_match "naming it" "$OUT" "BLOCKED: $A has diverged from origin/$A"
assert_eq "the checkout and the branch are untouched" "$(on):$(git -C "$ME" rev-parse "$A")" "$B:$HEAD_A"
assert_match "a branch found nowhere: refused" "$(wc_ writer_checkout impl/99-nope)" "BLOCKED: no branch impl/99-nope"
# origin's branches cannot be read: never a stale local branch taken as current.
mkdir -p "$WORK/lsfail" && printf '#!/usr/bin/env bash\n[ "$1" != ls-remote ] || exit 128\nexec %s "$@"\n' "$(command -v git)" > "$WORK/lsfail/git" \
  && chmod +x "$WORK/lsfail/git"
OUT=$(PATH="$WORK/lsfail:$PATH" wc_ writer_checkout "$B"); RC=$?
assert_eq "origin's branches cannot be read: refused" "$RC" "1"
assert_match "naming it" "$OUT" "BLOCKED: cannot read whether origin has $B"
assert_eq "the checkout is untouched" "$(on)" "$B"
git -C "$WORK/other" push -q origin "HEAD:refs/heads/impl/13-elsewhere"
assert_eq "a branch only on origin: checked out from there" "$(wc_ writer_checkout impl/13-elsewhere; on)" "impl/13-elsewhere"$'\n'"impl/13-elsewhere"

# --- the driver's step-1 fetch ----------------------------------------------------------
git -C "$WORK/other" checkout -q master && git -C "$WORK/other" pull -q --ff-only origin master
commit "$WORK/other" m2; git -C "$WORK/other" push -q origin master
assert_eq "the owner's second merge reached origin, unfetched here" \
  "$(git -C "$WORK/origin.git" rev-parse master) $(git -C "$ME" rev-parse origin/master)" \
  "$(git -C "$WORK/other" rev-parse HEAD) $(git -C "$WORK/other" rev-parse HEAD~1)"
assert_eq "writer_fetch: origin's default branch, fetched" "$(wc_ writer_fetch; echo "rc=$?"; git -C "$ME" rev-parse origin/master)" \
  "rc=0"$'\n'"$(git -C "$WORK/origin.git" rev-parse master)"
git -C "$ME" remote set-url origin "$WORK/gone.git"
assert_eq "writer_fetch: a fetch that fails is BLOCKED, naming it" "$(wc_ writer_fetch; echo "rc=$?")" \
  "BLOCKED: cannot fetch origin/master"$'\n'"rc=1"
git -C "$ME" remote set-url origin "$WORK/origin.git"

# --- the worker's intake check of its brief's Branch: ----------------------------------
assert_eq "writer_on: on the named branch" "$(wc_ writer_on impl/13-elsewhere; echo "rc=$?")" "rc=0"
assert_match "writer_on: on another branch, blocked" "$(wc_ writer_on "$A")" "BLOCKED: on impl/13-elsewhere, but the brief names Branch: $A"
COORD=$(tr -s '[:space:]' ' ' < "$ROOT/references/coordination.md")
assert_match "coordination.md: a brief's Branch: line is checked at intake" "$COORD" 'bash "{plugin}/scripts/writer-checkout.sh" writer_on <branch>'
DRIVER=$(tr -s '[:space:]' ' ' < "$ROOT/skills/coordinate/SKILL.md")
assert_match "the driver checks out the branch before each writer" "$DRIVER" 'bash "{plugin}/scripts/writer-checkout.sh" writer_checkout <branch>'
assert_match "and names it in the brief" "$DRIVER" 'Branch: <branch>'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
