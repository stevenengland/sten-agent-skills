#!/usr/bin/env bash
# Runnable files live outside the work tree (#96).
#
# `.stenswf/` is git-excluded, but it sits in the work tree, so repo-wide
# linters and the commit hooks that run them still scan it. A planner's
# evidence script and a review proof written there broke flake8 and blocked
# every commit. Runnable files now go to a per-checkout directory inside
# git's own directory (`git rev-parse --absolute-git-dir`), scoped like the
# checkout's `.stenswf/`, so one checkout's sweep never touches another's.
#
# 1. `scripts/ensure-stenswf-dir.sh --runnable <sub>`, the one resolver:
#    from the root, a subdirectory and a linked worktree, and outside git.
# 2. The archive sweep removes a closed issue's runnable files, and only
#    its own checkout's (the A/B regression from the PR #100 review).
# 3. Guard: no skill, reference or README sends a proof to `.stenswf/`.
# 4. A review-loop finding keeps its proof's path locally, never posted.
# 5. Wiring: the rule exists and every proof site links where proofs live.
#
# Whether a planner's improvised evidence lands there is judgment, checked
# by tests/review-scenarios/planner-evidence-location.
#
# Run: bash plugins/stenswf/tests/runnable-files.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
ENSURE="$ROOT/scripts/ensure-stenswf-dir.sh"
SWEEP="$ROOT/scripts/archive-closed.sh"
# ensure <dir> <arg>...: run the resolver in <dir>; prints its output.
ensure() { local d=$1; shift; ( cd "$d" && bash "$ENSURE" "$@" ); }

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
WORK=$(CDPATH= cd -- "$WORK" && pwd -P)
export GIT_CEILING_DIRECTORIES="$WORK"
A="$WORK/repo a"; B="$WORK/wt b"
git init -q "$A"; mkdir -p "$A/src/deep" "$WORK/nogit"
git -C "$A" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$A" worktree add -q --detach "$B" 2>/dev/null
GA="$A/.git"; GB=$(git -C "$B" rev-parse --absolute-git-dir)

# --- 1. the resolver ---------------------------------------------------------------
OUT=$(ensure "$A" --runnable 7/review/proofs); RC=$?
assert_eq "resolves to git's directory, not the work tree" "$RC:$OUT" "0:$GA/stenswf/7/review/proofs"
[ -d "$GA/stenswf/7/review/proofs" ] && ok "and creates it" || fail "and creates it"
assert_eq "the same path from a subdirectory" \
  "$(ensure "$A/src/deep" --runnable 7/review/proofs)" "$GA/stenswf/7/review/proofs"
assert_eq "a linked worktree, whose .git is a file, gets its own directory" \
  "$(ensure "$B" --runnable 7/review/proofs)" "$GB/stenswf/7/review/proofs"
echo 'import os' > "$GA/stenswf/7/review/proofs/S1.py"
echo 'import sys' > "$GB/stenswf/7/review/proofs/S1.py"
assert_eq "two checkouts' S1 never overwrite each other" \
  "$(cat "$GA/stenswf/7/review/proofs/S1.py")" "import os"
assert_eq "a file there is invisible to git status" "$(git -C "$A" status --porcelain --ignored)" ""
assert_eq "and leaves the worktree clean" "$(git -C "$B" status --porcelain --ignored)" ""
ERR=$(ensure "$WORK/nogit" --runnable 7/review/proofs 2>&1); RC=$?
assert_eq "outside git it fails" "$RC" "1"
assert_match "and says why" "$ERR" "not inside a git repository"
assert_eq "and writes nothing" "$(ls -A "$WORK/nogit")" ""
bad() { ensure "$A" "$@" >/dev/null 2>&1; assert_eq "usage error: $*" "$?" "2"; }
bad --runnable
bad --runnable ""
bad --runnable /abs
bad --runnable a/../../x
assert_eq "plain mode still writes .stenswf/" "$(ensure "$A" 7)" "$A/.stenswf/7"

# --- 2. the archive sweep removes a closed issue's runnable files ------------------
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
[ "$1 $2" = "issue view" ] || exit 64
s=$(awk -v n="$3" '$1 == n { print $2 }' "$GH_STATES"); [ -n "$s" ] || exit 1; echo "$s"
GH
chmod +x "$WORK/bin/gh"
export GH_STATES="$WORK/states"
sweep() { ( cd "$1" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>"$WORK/err" ); }
printf '7 CLOSED\n8 CLOSED\n9 OPEN\n11 CLOSED\n' > "$GH_STATES"
for n in 8 9 10 11; do mkdir -p "$(ensure "$A" --runnable "$n/review/proofs")"; done
mkdir -p "$A/.stenswf/11/review"   # under review: its review and apply own it
echo x > "$GA/stenswf/11/review/proofs/S1.py"
echo 7 > "$A/.stenswf/7/manifest.json"
OUT=$(sweep "$B")
assert_file "a sweep in B keeps A's proof of a closed issue under review" "$GA/stenswf/11/review/proofs/S1.py"
assert_eq "and touches nothing else of A's" "$(ls "$GA/stenswf" | sort -n | tr '\n' ' ')" "7 8 9 10 11 "
assert_match "but removes B's own runnable files of a closed issue" "$OUT" "removed runnable files of #7"
assert_eq "B's own are gone" "$(ls -d "$GB/stenswf/7" 2>/dev/null)" ""
OUT=$(sweep "$A")
assert_match "a closed issue's tree is archived" "$OUT" "archived #7"
assert_eq "and its runnable files are removed" "$(ls -d "$GA/stenswf/7" 2>/dev/null)" ""
assert_eq "a closed issue with runnable files only loses them too" "$(ls -d "$GA/stenswf/8" 2>/dev/null)" ""
assert_match "and the removal is reported" "$OUT" "removed runnable files of #8"
[ -d "$GA/stenswf/9/review/proofs" ] && ok "an open issue keeps its runnable files" || fail "an open issue keeps its runnable files"
[ -d "$GA/stenswf/10/review/proofs" ] && ok "an unreadable issue keeps them" || fail "an unreadable issue keeps them"
[ -f "$GA/stenswf/11/review/proofs/S1.py" ] && ok "a closed issue under review keeps them" || fail "a closed issue under review keeps them"

# --- 3. guard: no proof is sent to .stenswf/ ------------------------------------------
# Targets the old destinations: a proofs/ path under .stenswf/, however it
# ends, and the "(proofs included)" boundary that put them in the review tree.
OLD='\.stenswf/[^[:space:]]*proofs|proofs included'
hits=$(grep -rnE "$OLD" "$ROOT/skills" "$ROOT/references" "$ROOT/README.md" | sed "s|$ROOT/||")
assert_eq "no skill, reference or README sends a proof to .stenswf/" "$hits" ""
catches() { [ "$(printf '%s\n' "$1" | grep -cE "$OLD")" = "$2" ] && ok "guard: $1" || fail "guard: $1"; }
catches 'write it to `.stenswf/7/proofs/S1.<ext>`' 1
catches '`.stenswf/$ARGUMENTS/review/proofs/S<n>.<ext>`' 1
catches 'Permitted writes: `.stenswf/<issue>/review/` (proofs included)' 1
catches 'the proof files in `$PROOFS`, `.stenswf/<issue>/review/slice.md`' 0

# --- 4. a review-loop finding keeps its proof's expanded path, unposted -------------
QA=$( cd "$A" && . "$ROOT/scripts/pr-threads.sh" && Q="$WORK/q.jsonl" && : > "$Q" \
  && queue_finding "$Q" src/a.py 3 0badf00d0001 "msg" "$GA/stenswf/7/pr-1/proofs/0badf00d0001.py" \
  && queue_finding "$Q" src/a.py 4 0badf00d0002 "no run" && cat "$Q" )
assert_eq "queue_finding records the proof file" "$(sed -n 1p <<<"$QA" | jq -r .proof)" "$GA/stenswf/7/pr-1/proofs/0badf00d0001.py"
assert_eq "and none when there is none" "$(sed -n 2p <<<"$QA" | jq -r '.proof // "none"')" "none"
assert_match "post_findings posts only path, line, side and body" \
  "$(read_file "$ROOT/scripts/pr-threads.sh")" 'threads: map({path, line, side: "RIGHT", body})'

# --- 5. wiring --------------------------------------------------------------------------
assert_match "README states the rule" "$(read_file "$ROOT/README.md")" "### Runnable files"
for f in references/review-proof.md skills/bootstrap/SKILL.md skills/plan/SKILL.md skills/wayfinder/SKILL.md; do
  assert_match "$f links the rule" "$(read_file "$ROOT/$f")" "README.md#runnable-files"
done
assert_match "review-proof calls the resolver" "$(read_file "$ROOT/references/review-proof.md")" "ensure-stenswf-dir.sh --runnable"
for f in skills/review/SKILL.md skills/review/slice.md skills/review/prd.md skills/review-loop/SKILL.md; do
  assert_match "$f links where proofs live" "$(read_file "$ROOT/$f")" "review-proof.md#where-proofs-live-and-run"
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
