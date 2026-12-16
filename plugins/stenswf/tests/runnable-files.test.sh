#!/usr/bin/env bash
# Runnable files live outside the work tree (#96).
#
# `.stenswf/` is git-excluded, but it sits in the work tree, so repo-wide
# linters and the commit hooks that run them still scan it. A planner's
# evidence script and a review proof written there broke flake8 and blocked
# every commit. Runnable files now go to a per-clone directory inside git's
# own directory, which every linked worktree shares and linters skip.
#
# 1. `scripts/ensure-stenswf-dir.sh --runnable <sub>`, the one resolver:
#    from the root, a subdirectory and a linked worktree, and outside git.
# 2. The archive sweep removes a closed issue's runnable files.
# 3. Guard: no skill, reference or README names a code file under `.stenswf/`.
# 4. Wiring: every proof site resolves its directory with the helper.
#
# Run: bash plugins/stenswf/tests/runnable-files.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
ENSURE="$ROOT/scripts/ensure-stenswf-dir.sh"
SWEEP="$ROOT/scripts/archive-closed.sh"

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
WORK=$(CDPATH= cd -- "$WORK" && pwd -P)
export GIT_CEILING_DIRECTORIES="$WORK"
R="$WORK/repo"; git init -q "$R"; mkdir -p "$R/src/deep" "$WORK/nogit"
git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$R" worktree add -q "$WORK/wt" 2>/dev/null
COMMON="$R/.git"

# --- 1. the resolver ---------------------------------------------------------------
OUT=$(cd "$R" && bash "$ENSURE" --runnable 7/review/proofs); RC=$?
assert_eq "resolves to git's directory, not the work tree" "$RC:$OUT" "0:$COMMON/stenswf/7/review/proofs"
[ -d "$COMMON/stenswf/7/review/proofs" ] && ok "and creates it" || fail "and creates it"
assert_eq "the same path from a subdirectory" \
  "$(cd "$R/src/deep" && bash "$ENSURE" --runnable 7/review/proofs)" "$COMMON/stenswf/7/review/proofs"
assert_eq "the same path from a linked worktree, whose .git is a file" \
  "$(cd "$WORK/wt" && bash "$ENSURE" --runnable 7/review/proofs)" "$COMMON/stenswf/7/review/proofs"
OUT=$(cd "$WORK/wt" && bash "$ENSURE" --runnable 8/pr-12/proofs)
assert_eq "a worktree's new directory lands in the shared one" "$OUT" "$COMMON/stenswf/8/pr-12/proofs"
echo 'import os' > "$OUT/f1.py"
assert_eq "a file there is invisible to git status" "$(git -C "$R" status --porcelain --ignored)" ""
assert_eq "and leaves the worktree clean" "$(git -C "$WORK/wt" status --porcelain --ignored)" ""
ERR=$(cd "$WORK/nogit" && bash "$ENSURE" --runnable 7/review/proofs 2>&1); RC=$?
assert_eq "outside git it fails" "$RC" "1"
assert_match "and says why" "$ERR" "not inside a git repository"
assert_eq "and writes nothing" "$(ls -A "$WORK/nogit")" ""
for bad in "--runnable" "--runnable ''" "--runnable /abs" "--runnable a/../../x"; do
  (cd "$R" && eval bash "$ENSURE" "$bad") >/dev/null 2>&1; RC=$?
  assert_eq "usage error: $bad" "$RC" "2"
done
assert_eq "plain mode still writes .stenswf/" "$(cd "$R" && bash "$ENSURE" 7)" "$R/.stenswf/7"

# --- 2. the archive sweep removes a closed issue's runnable files ------------------
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
[ "$1 $2" = "issue view" ] || exit 64
s=$(awk -v n="$3" '$1 == n { print $2 }' "$GH_STATES"); [ -n "$s" ] || exit 1; echo "$s"
GH
chmod +x "$WORK/bin/gh"
export GH_STATES="$WORK/states"
printf '7 CLOSED\n8 CLOSED\n9 OPEN\n11 CLOSED\n' > "$GH_STATES"
mkdir -p "$COMMON/stenswf/9/review/proofs" "$COMMON/stenswf/10/review/proofs" "$COMMON/stenswf/11/review/proofs"
mkdir -p "$R/.stenswf/11/review"   # under review: its review and apply own it
rm -rf "$R/.stenswf/7"; mkdir -p "$R/.stenswf/7"; echo 7 > "$R/.stenswf/7/manifest.json"
OUT=$(cd "$R" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>"$WORK/err")
assert_match "a closed issue's tree is archived" "$OUT" "archived #7"
assert_eq "and its runnable files are removed" "$(ls -d "$COMMON/stenswf/7" 2>/dev/null)" ""
assert_eq "a closed issue with runnable files only loses them too" "$(ls -d "$COMMON/stenswf/8" 2>/dev/null)" ""
assert_match "and the removal is reported" "$OUT" "removed runnable files of #8"
[ -d "$COMMON/stenswf/9/review/proofs" ] && ok "an open issue keeps its runnable files" || fail "an open issue keeps its runnable files"
[ -d "$COMMON/stenswf/10/review/proofs" ] && ok "an unreadable issue keeps them" || fail "an unreadable issue keeps them"
[ -d "$COMMON/stenswf/11/review/proofs" ] && ok "a closed issue under review keeps them" || fail "a closed issue under review keeps them"

# --- 3. guard: no code file under .stenswf/ ------------------------------------------
# .md, .json, .jsonl, .xml and .html artifacts are fine; code and a placeholder
# extension (`.<ext>`) are not.
CODE='\.stenswf/[^ )`"]*\.(sh|bash|zsh|py|js|mjs|cjs|jsx|ts|tsx|rb|go|rs|java|kt|php|pl|lua|swift|cs|cpp|c|<ext>)\b'
hits=$(grep -rnE "$CODE" "$ROOT/skills" "$ROOT/references" "$ROOT/README.md" | sed "s|$ROOT/||")
assert_eq "no skill, reference or README names a code file under .stenswf/" "$hits" ""
SAMPLE='write it to `.stenswf/7/evidence/check.py`'
[[ $(printf '%s\n' "$SAMPLE" | grep -cE "$CODE") == 1 ]] && ok "the guard catches a code path" || fail "the guard catches a code path"
SAMPLE='`.stenswf/7/review/slice.md`, `.stenswf/7/a.json`, `.stenswf/_feedback/d.jsonl`, `.stenswf/7/review/prd-review.xml`, `.stenswf/7/show-me-x.html`'
[[ $(printf '%s\n' "$SAMPLE" | grep -cE "$CODE") == 0 ]] && ok "the guard allows state artifacts" || fail "the guard allows state artifacts"

# --- 4. wiring --------------------------------------------------------------------------
README_TXT=$(read_file "$ROOT/README.md")
assert_match "README states the rule" "$README_TXT" "### Runnable files"
for f in references/review-proof.md skills/bootstrap/SKILL.md skills/plan/SKILL.md skills/wayfinder/SKILL.md; do
  assert_match "$f links the rule" "$(read_file "$ROOT/$f")" "README.md#runnable-files"
done
REF=$(read_file "$ROOT/references/review-proof.md")
assert_match "review-proof resolves review proofs with the helper" "$REF" 'ensure-stenswf-dir.sh --runnable "<issue>/review/proofs"'
assert_match "review-proof resolves review-loop proofs with the helper" "$REF" 'ensure-stenswf-dir.sh --runnable "<issue>/pr-<pr>/proofs"'
assert_match "slice review resolves its proofs" "$(read_file "$ROOT/skills/review/slice.md")" 'ensure-stenswf-dir.sh --runnable "$ARGUMENTS/review/proofs"'
assert_match "PRD review resolves its proofs" "$(read_file "$ROOT/skills/review/prd.md")" 'ensure-stenswf-dir.sh --runnable "$ARGUMENTS/review/proofs"'
assert_match "review-loop resolves its proofs" "$(read_file "$ROOT/skills/review-loop/SKILL.md")" 'ensure-stenswf-dir.sh --runnable "$ISSUE/pr-$PR/proofs"'
for f in skills/review/slice.md skills/review/prd.md skills/review-loop/SKILL.md skills/review/SKILL.md; do
  body=$(read_file "$ROOT/$f")
  assert_match "$f writes proofs to \$PROOFS" "$body" '$PROOFS'
  assert_nomatch "$f names no proof path under .stenswf/" "$body" "/proofs/"
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
