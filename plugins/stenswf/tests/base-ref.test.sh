#!/usr/bin/env bash
# Behavior tests for pinned reads (`scripts/base-ref.sh`).
#
# A read-only skill must read a snapshot that the git writer cannot move:
# `base_ref` resolves the read ref to a SHA once, `base_tree` exports that SHA
# once and serves the same copy after the checkout moves, and neither writes
# git state. `integration_base` is the durable PRD baseline: always
# origin/<default>, whatever the read ref or the tracking branch.
#
# Run: bash plugins/stenswf/tests/base-ref.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SCRIPT="$HERE/../scripts/base-ref.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Isolate from the developer's own configuration.
for v in $(env | sed -n 's/^\(STENSWF_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1 TMPDIR="$WORK/tmp"
printf '[user]\n\tname = t\n\temail = t@t\n[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
mkdir "$TMPDIR"

# origin with main and an unmerged PRD branch; a clone that tracks a feature branch.
git init -q "$WORK/seed"
# export-ignore and export-subst must not change the snapshot.
( cd "$WORK/seed" && echo v1 > f && mkdir d && echo d > d/g && printf '$Format:%%H$\n' > s \
  && printf 'd/ export-ignore\ns export-subst\n' > .gitattributes && git add . && git commit -qm main1 \
  && git checkout -qb impl/53-prd && echo prd > f && git commit -qam prd \
  && git checkout -q main )
git clone -q --bare "$WORK/seed" "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/clone"
C="$WORK/clone"
MAIN=$(git -C "$C" rev-parse origin/main)
PRD=$(git -C "$C" rev-parse origin/impl/53-prd)
git -C "$C" checkout -qb feature --track origin/impl/53-prd

br() { ( cd "$C" && bash "$SCRIPT" "$@" ); }

# --- base_ref ------------------------------------------------------------------
assert_eq "base_ref defaults to origin/<default>" "$(br base_ref)" "$MAIN"
git -C "$C" config stenswf.baseRef origin/impl/53-prd
assert_eq "base_ref reads stenswf.baseRef" "$(br base_ref)" "$PRD"
assert_eq "STENSWF_BASE_REF beats stenswf.baseRef" "$(STENSWF_BASE_REF=origin/main br base_ref)" "$MAIN"
ERR=$(STENSWF_BASE_REF=origin/nope br base_ref 2>&1); RC=$?
assert_eq "a missing ref exits non-zero" "$RC" "1"
assert_match "a missing ref is named" "$ERR" "base_ref: ref 'origin/nope' does not exist"

# A run records its read SHA at intake; a resumed run reads that SHA again.
RUN=$( cd "$C" && bash "$HERE/../scripts/run-record.sh" run_start plan )
assert_eq "a run's first base_ref resolves the read ref" "$(br base_ref "$RUN")" "$PRD"
git -C "$C" config --unset stenswf.baseRef
assert_eq "a resumed run reuses its recorded read SHA" "$(br base_ref "$RUN")" "$PRD"
assert_eq "without a run base_ref resolves afresh" "$(br base_ref)" "$MAIN"
git -C "$C" config stenswf.baseRef origin/impl/53-prd

# A slice building on the PRD branch names it explicitly: it beats the
# configured ref, and a resumed run still reads the SHA it recorded.
git -C "$C" config stenswf.baseRef origin/main
assert_eq "an explicit ref beats the configured one" "$(br base_ref "" origin/impl/53-prd)" "$PRD"
RUN2=$( cd "$C" && bash "$HERE/../scripts/run-record.sh" run_start plan-light )
assert_eq "a run records the explicit ref's SHA" "$(br base_ref "$RUN2" origin/impl/53-prd):$(br base_ref "$RUN2")" "$PRD:$PRD"
# An explicit ref re-pins a run that already recorded another SHA (#86 K2).
RUN3=$( cd "$C" && bash "$HERE/../scripts/run-record.sh" run_start plan-light )
assert_eq "a run pinned to the default first" "$(br base_ref "$RUN3")" "$MAIN"
assert_eq "an explicit ref re-pins it" "$(br base_ref "$RUN3" origin/impl/53-prd):$(br base_ref "$RUN3")" "$PRD:$PRD"
git -C "$C" config stenswf.baseRef origin/impl/53-prd

# --- prd_read_ref: the PRD branch a slice reads, decided at intake ---------------
# Slice scope reads no PRD branch.
assert_eq "slice scope names no PRD branch" "$( cd "$C" && STENSWF_PR_SCOPE=slice bash "$SCRIPT" prd_read_ref 54 )" ""
# PRD scope with the PRD's PR open: its branch, fetched though the clone has
# never seen it. Without an open PR: nothing.
( cd "$WORK/seed" && git checkout -qb impl/60-next main && echo next > f && git commit -qam next \
  && git push -q "$WORK/origin.git" impl/60-next && git checkout -q main )
NEXT=$(git -C "$WORK/origin.git" rev-parse impl/60-next)
prr() { ( cd "$C" && . "$SCRIPT" && T=$1 && prd_scope() { printf '%s\n' "$T"; } && prd_read_ref "$2" ); }
assert_eq "an open PRD PR names its branch" "$(prr '{"prd":60,"branch":"impl/60-next","pr":9,"closes":[61]}' 61)" "origin/impl/60-next"
assert_eq "and fetches it, so base_ref resolves it" "$(br base_ref "" origin/impl/60-next)" "$NEXT"
assert_eq "a PRD without an open PR names nothing" "$(prr '{"prd":60,"branch":"impl/60-x","pr":null,"closes":[61]}' 61)" ""
assert_eq "a failed scope lookup fails" "$( cd "$C" && . "$SCRIPT" && prd_scope() { return 1; } && prd_read_ref 61 >/dev/null; echo $? )" "1"

# --- fresh planning snapshots (#126 review, finding 2) --------------------------
# The owner merges a blocker on GitHub and re-runs at once: the clone's
# origin/main is stale. A planner that falls through to the default branch
# fetches it before it pins, so it reads the merged code. A recorded SHA, an
# explicit ref, STENSWF_BASE_REF and stenswf.baseRef stay as they are: no
# fetch changes them.
git -C "$C" config --unset stenswf.baseRef
( cd "$WORK/seed" && echo merged > m && git add m && git commit -qm "merge A" && git push -q "$WORK/origin.git" main )
FRESH=$(git -C "$WORK/origin.git" rev-parse main)
assert_eq "before: the clone's origin/main is stale" "$(git -C "$C" rev-parse origin/main)" "$MAIN"
RUN4=$( cd "$C" && bash "$HERE/../scripts/run-record.sh" run_start plan-light )
assert_eq "a new planner run fetches the default branch, then pins it" "$(br base_ref "$RUN4")" "$FRESH"
assert_eq "and records the fresh SHA" "$( cd "$C" && bash "$HERE/../scripts/run-record.sh" run_read_sha "$RUN4" )" "$FRESH"
( cd "$WORK/seed" && echo later > l && git add l && git commit -qm later && git push -q "$WORK/origin.git" main )
assert_eq "a resumed planner keeps its recorded SHA" "$(br base_ref "$RUN4")" "$FRESH"
assert_eq "an explicit ref is not fetched over" "$(br base_ref "" origin/main)" "$FRESH"
assert_eq "STENSWF_BASE_REF is not fetched over" "$(STENSWF_BASE_REF=origin/main br base_ref)" "$FRESH"
git -C "$C" config stenswf.baseRef origin/main
assert_eq "stenswf.baseRef is not fetched over" "$(br base_ref)" "$FRESH"
git -C "$C" config --unset stenswf.baseRef
git -C "$C" remote set-url origin "$WORK/gone.git"
ERR=$(br base_ref 2>&1); RC=$?
assert_eq "a fetch that fails fails, never reads the stale ref" "$RC" "1"
assert_match "naming why" "$ERR" "base_ref: cannot"   # cannot resolve the default, or cannot fetch it
git -C "$C" remote set-url origin "$WORK/origin.git"
assert_eq "integration_base --fetch: the capstone review's head, fetched" "$(br integration_base --fetch)" \
  "$(git -C "$WORK/origin.git" rev-parse main)"
MAIN=$(git -C "$C" rev-parse origin/main)
# The owner renamed the default branch on origin and kept the old one: the
# clone's cached origin/HEAD still names main. A fetch follows origin's
# current default, so the capstone never reviews the old branch.
( cd "$WORK/seed" && git checkout -qb trunk && echo t > t && git add t && git commit -qm trunk \
  && git push -q "$WORK/origin.git" trunk && git checkout -q main )
git -C "$WORK/origin.git" symbolic-ref HEAD refs/heads/trunk
assert_eq "integration_base --fetch follows origin's current default branch" "$(br integration_base --fetch)" \
  "$(git -C "$WORK/origin.git" rev-parse trunk)"
assert_eq "and the clone's default branch is that one afterwards" "$(br default_branch)" "trunk"
git -C "$WORK/origin.git" symbolic-ref HEAD refs/heads/main; git -C "$C" remote set-head origin main
git -C "$C" config stenswf.baseRef origin/impl/53-prd

# --- integration_base ignores the read ref and the tracking branch ---------------
assert_eq "integration_base is origin/<default> on a branch tracking another upstream" \
  "$(br integration_base)" "$MAIN"
assert_eq "integration_base ignores an unmerged read ref" \
  "$(STENSWF_BASE_REF=origin/impl/53-prd br integration_base)" "$MAIN"

# --- base_tree ---------------------------------------------------------------------
state() { git -C "$C" rev-parse HEAD; git -C "$C" branch -a; git -C "$C" worktree list; git -C "$C" ls-files -s; git -C "$C" status --porcelain; }
BEFORE=$(state)
T1=$(br base_tree "$MAIN")
assert_eq "base_tree exports that SHA" "$(cat "$T1/f" 2>/dev/null)" "v1"
assert_eq "the export keeps export-ignore and export-subst files as committed" \
  "$(cat "$T1/d/g" "$T1/s" 2>/dev/null)" "$(printf 'd\n$Format:%%H$')"
assert_nomatch "the export is outside the work tree" "$T1" "$C"
assert_eq "the first export changes no git state" "$(state)" "$BEFORE"
git -C "$C" checkout -q main
git -C "$C" merge -q --ff-only origin/impl/53-prd
echo dirty > "$C/f"
BEFORE2=$(state)
T2=$(br base_tree "$MAIN")
assert_eq "a second call returns the same snapshot" "$T2" "$T1"
assert_eq "the snapshot is unchanged after the checkout moved and was edited" "$(cat "$T2/f")" "v1"
assert_eq "base_tree changes no git state" "$(state)" "$BEFORE2"
git -C "$C" checkout -q -- f
rm -rf "$TMPDIR"/stenswf-base-*
T3=$( cd "$C/d" && bash "$SCRIPT" base_tree "$MAIN" )
assert_eq "an export from a subdirectory holds the whole tree" "$(cat "$T3/f" "$T3/d/g" 2>/dev/null)" "v1
d"
assert_eq "an export accepts a short SHA and caches by the full SHA" "$(br base_tree "${MAIN:0:7}")" "$T1"
br base_tree nope >/dev/null 2>&1; assert_eq "an unknown SHA exits non-zero" "$?" "1"
assert_eq "sourcing defines base_ref" "$( cd "$C" && . "$SCRIPT" && STENSWF_BASE_REF=origin/main base_ref )" "$MAIN"

# --- fetch_default without a symref from origin ----------------------------------
# A cached origin/HEAD can name a default GitHub has since changed, so when
# ls-remote gives no symref, fetch_default asks GitHub, or stops; it never
# falls back to the cache (#131 review).
SHIM="$WORK/shim"; mkdir -p "$SHIM"; REAL_GIT=$(command -v git)
printf '#!/bin/sh\n[ "$1" = ls-remote ] && exit 0\nexec "%s" "$@"\n' "$REAL_GIT" > "$SHIM/git"
printf '#!/bin/sh\n[ -n "$FAKE_DEFAULT" ] || exit 1\necho "{\\"default_branch\\": \\"$FAKE_DEFAULT\\"}"\n' > "$SHIM/gh"
chmod +x "$SHIM/git" "$SHIM/gh"
git -C "$C" remote set-head origin impl/53-prd >/dev/null
assert_eq "fetch_default takes GitHub's default over a stale origin/HEAD" \
  "$( cd "$C" && PATH="$SHIM:$PATH" FAKE_DEFAULT=main bash "$SCRIPT" fetch_default )" "main"
git -C "$C" remote set-head origin impl/53-prd >/dev/null
ERR=$( cd "$C" && PATH="$SHIM:$PATH" FAKE_DEFAULT= bash "$SCRIPT" fetch_default 2>&1 ); RC=$?
assert_eq "and stops when GitHub cannot say either" "$RC:$ERR" \
  "1:base_ref: cannot resolve the current default branch"
git -C "$C" remote set-head origin main >/dev/null

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
