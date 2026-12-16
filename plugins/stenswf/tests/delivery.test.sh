#!/usr/bin/env bash
# Behavior tests for the shipping scripts.
#
# 1. scripts/branch-slug.sh, the slug of impl/<n>-<slug>. It was
#    `tr | cut -c1-40`, which cut words in half and kept every dash:
#    `impl/8-35-archive-stale-folders-with---archive-` (#86 K32).
# 2. scripts/archive-closed.sh, the archive sweep. The archive waited for a
#    merge that only heavy ship watches, so in PRD scope with lite later
#    slices no run archived anything (#86 K3).
# 3. A replay of K3 against the final code: the plan trees stay live after
#    the PRD's final merge until another shipper starts and sweeps.
# 4. scripts/clean-tree-gate.sh, the delivery checkpoint's final gate. The
#    full suite ran on the staged candidate before the commit, with nothing
#    requiring a clean tree, and a test that rewrote a tracked file went
#    unseen into the next commit (#104).
#
# Run: bash plugins/stenswf/tests/delivery.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SLUG="$HERE/../scripts/branch-slug.sh"

# --- 1. branch-slug.sh ------------------------------------------------------------
slug() { printf '%s\n' "$1" | bash "$SLUG"; }

assert_eq "a short title is lower-cased with one dash per gap" \
  "$(slug 'Add Retry To Fetch')" "add-retry-to-fetch"
assert_eq "a run of other characters becomes one dash" \
  "$(slug '35: archive stale folders with --archive')" "35-archive-stale-folders-with-archive"
assert_eq "a long title is cut at a word boundary, not mid-word" \
  "$(slug '31: list closed .stenswf folders in a dry run report')" "31-list-closed-stenswf-folders-in-a-dry"
assert_eq "no leading or trailing dash" "$(slug '  -- Fix: the bug! --')" "fix-the-bug"
LONG=$(printf 'x%.0s' $(seq 1 50))
assert_eq "one word longer than the cap is cut at the cap" "$(slug "$LONG")" "$(printf 'x%.0s' $(seq 1 40))"
WORDS="aaaa-bbbb-cccc-dddd-eeee-ffff-gggg-hhhh-iiii"
assert_eq "a slug that ends a word at the cap keeps that word" "$(slug "${WORDS:0:39}x more")" "${WORDS:0:39}x"
for t in 'PRD: Archive the .stenswf/ folders of closed issues' "$LONG $LONG" '35: archive stale folders with --archive flag on'; do
  s=$(slug "$t")
  [ "${#s}" -le 40 ] && [[ "$s" != -* && "$s" != *- && "$s" != *--* ]] \
    && ok "well-formed slug for: $t" || fail "well-formed slug for: $t (got $s)"
done

# Every branch-naming site uses the script, not its own tr | cut pipeline.
for f in skills/ship/SKILL.md skills/ship-light/SKILL.md; do
  body=$(cat "$HERE/../$f")
  assert_match "$f names the branch with branch-slug.sh" "$body" "bash ../../scripts/branch-slug.sh"
  assert_nomatch "$f has no inline slug cut" "$body" "cut -c1-40"
done

# --- 2. archive-closed.sh ----------------------------------------------------------
SWEEP="$HERE/../scripts/archive-closed.sh"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
# gh issue view <n> --json state -q .state, from "<n> <STATE>" lines in $GH_STATES.
[ "$1 $2" = "issue view" ] || { echo "fake gh: unexpected $*" >&2; exit 64; }
s=$(awk -v n="$3" '$1 == n { print $2 }' "$GH_STATES")
[ -n "$s" ] || { echo "could not resolve issue $3" >&2; exit 1; }
echo "$s"
GH
chmod +x "$WORK/bin/gh"
export GH_STATES="$WORK/states"
printf '1 CLOSED\n2 OPEN\n3 CLOSED\n4 CLOSED\n6 CLOSED\n' > "$GH_STATES"
R="$WORK/repo"; git init -q "$R"; mkdir -p "$R/sub"
for n in 1 2 3 4 5 6; do mkdir -p "$R/.stenswf/$n"; echo "$n" > "$R/.stenswf/$n/manifest.json"; done
mkdir -p "$R/.stenswf/3/review" "$R/.stenswf/_feedback" "$R/.stenswf/_runs"
DATE=$(date +%Y-%m-%d)
mkdir -p "$R/.stenswf/.archive/6-$DATE"
OUT=$(cd "$R/sub" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>"$WORK/err"); RC=$?
assert_eq "the sweep succeeds when some issues cannot be read" "$RC" "0"
assert_file "a closed issue's tree moves to the dated archive" "$R/.stenswf/.archive/1-$DATE/manifest.json"
assert_match "and the move is reported" "$OUT" "archived #1 → .stenswf/.archive/1-$DATE"
assert_file "an open issue's tree stays" "$R/.stenswf/2/manifest.json"
assert_file "a closed issue under review stays (its review and apply own it)" "$R/.stenswf/3/manifest.json"
assert_file "another closed issue moves too" "$R/.stenswf/.archive/4-$DATE/manifest.json"
assert_file "an unreadable issue's tree stays" "$R/.stenswf/5/manifest.json"
assert_match "and the sweep says why" "$(cat "$WORK/err")" "#5"
assert_file "an existing archive is never overwritten" "$R/.stenswf/6/manifest.json"
assert_match "and the sweep says so" "$(cat "$WORK/err")" "#6"
assert_eq "state folders are left alone" "$(cd "$R/.stenswf" && ls -d _feedback _runs | tr '\n' ' ')" "_feedback _runs "
OUT=$(cd "$R" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>&1)
assert_nomatch "a second sweep moves nothing again" "$OUT" "archived"
OUT=$(cd "$WORK" && rm -rf "$WORK/empty" && git init -q "$WORK/empty" && cd "$WORK/empty" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>&1); RC=$?
assert_eq "no .stenswf/ at all: nothing to do" "$RC:$OUT" "0:"

# Every shipper sweeps, so a tree whose merge no run waited for is archived.
for f in skills/ship/SKILL.md skills/ship/post-dispatch.md skills/ship-light/SKILL.md; do
  assert_match "$f runs the archive sweep" "$(cat "$HERE/../$f")" "bash ../../scripts/archive-closed.sh"
done
assert_nomatch "no slice defers its archive to a slice that may never wait" \
  "$(cat "$HERE/../references/pr-ci-merge.md")" "the slice that waits"

# --- 3. K3 replay: a PRD's final merge with a light last slice -------------------
# Deferred cleanup, against the final code: after the merge the plan trees stay
# live until another shipper starts, and that start's sweep archives them
# (#86 K3, PR #88 review). The sweep line is taken from each SKILL.md's start
# checklist and run as written, with ../../ resolved against the skill.
start_sweep() {   # start_sweep <skill>: run that shipper's start-of-run sweep in $R
  local line
  line=$(grep -m1 -E '^ *bash \.\./\.\./scripts/archive-closed\.sh$' "$HERE/../skills/$1/SKILL.md") || return 1
  (cd "$R" && PATH="$WORK/bin:$PATH" eval "${line//..\/..\//$HERE/../skills/$1/../../}")
}
R="$WORK/k3"; git init -q "$R"
for n in 2 3 4 5 9; do mkdir -p "$R/.stenswf/$n"; echo "$n" > "$R/.stenswf/$n/manifest.json"; done
printf '2 OPEN\n3 OPEN\n4 OPEN\n5 OPEN\n9 OPEN\n' > "$GH_STATES"   # PRD #2, slices #3-#5, unrelated #9
OUT=$(start_sweep ship-light 2>&1)
assert_eq "K3 replay: the last slice's ship-light start archives nothing while the PRD is open" \
  "$OUT:$(cd "$R/.stenswf" && ls -d [0-9]* | tr '\n' ' ')" ":2 3 4 5 9 "
printf '2 CLOSED\n3 CLOSED\n4 CLOSED\n5 CLOSED\n9 OPEN\n' > "$GH_STATES"   # merge.sh closed #2-#5
assert_eq "K3 replay: after the final merge, before another shipper starts, the trees stay live" \
  "$(cd "$R/.stenswf" && ls -d [0-9]* | tr '\n' ' ')" "2 3 4 5 9 "
OUT=$(start_sweep ship 2>&1)
for n in 2 3 4 5; do
  assert_file "K3 replay: a later ship start archives #$n" "$R/.stenswf/.archive/$n-$DATE/manifest.json"
done
assert_eq "K3 replay: and keeps the open issue's tree" "$(cd "$R/.stenswf" && ls -d [0-9]*)" "9"
assert_match "K3 replay: reporting each move" "$OUT" "archived #5 → .stenswf/.archive/5-$DATE"
rm -rf "$R/.stenswf/.archive"; for n in 2 3 4 5; do mkdir -p "$R/.stenswf/$n"; done
start_sweep ship-light >/dev/null 2>&1
assert_eq "K3 replay: a later ship-light start sweeps the same way" "$(cd "$R/.stenswf" && ls -d [0-9]*)" "9"

# The last slice of a PRD prompts its review, whichever shipper ships it (#86 K4).
for f in skills/ship/post-dispatch.md skills/ship-light/SKILL.md; do
  assert_match "$f runs the last-slice check" "$(cat "$HERE/../$f")" "pr-ci-merge.md#last-slice-of-a-prd"
done
# Its logic is last_slice_hint in scripts/pr-threads.sh, tested by behaviour in
# pr-threads.test.sh (a sibling left, all covered, failed lookups); the
# reference calls it rather than an inline search that read "unknown" as
# "none left" (PR #88 review).
LAST=$(between '^## Last slice of a PRD' "$HERE/../references/pr-ci-merge.md" '^## ')
assert_match "the last-slice check runs last_slice_hint" "$LAST" 'last_slice_hint "$PARENT" "$ARGUMENTS"'
assert_nomatch "and no inline issue search" "$LAST" "gh issue list"

# --- 4. clean-tree-gate.sh ------------------------------------------------------
GATE="$HERE/../scripts/clean-tree-gate.sh"
R="$WORK/gate"; git init -q "$R"; mkdir -p "$R/sub"
git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
printf 'a\n' > "$R/a.txt"; printf 'b\n' > "$R/b.txt"; printf 'c\n' > "$R/c d.txt"; printf 's\n' > "$R/sub/s.txt"
git -C "$R" add -A; git -C "$R" commit -qm init
gate() { OUT=$(cd "$R/sub" && bash "$GATE" "$@" 2>&1); RC=$?; }

gate sh -c 'echo suite ran in "$PWD"'
assert_eq "a clean tree and a passing run pass the gate" "$RC" "0"
assert_match "the run's output passes through" "$OUT" "suite ran in $R"
assert_eq "the gate's last line says pass" "$(tail -1 <<<"$OUT")" "gate: pass"

gate sh -c 'exit 3'
assert_eq "a failing run fails the gate with its exit code" "$RC:$(tail -1 <<<"$OUT")" "3:gate: fail 3"

printf 'x\n' > "$R/scratch.log"; printf 'edit\n' >> "$R/a.txt"
gate sh -c 'touch ran'
assert_eq "a dirty tree is refused" "$RC:$(tail -1 <<<"$OUT")" "1:gate: refused dirty tree"
assert_match "naming each entry" "$OUT" "gate: dirty ?? scratch.log"
assert_match "tracked edits included" "$OUT" "gate: dirty  M a.txt"
[ ! -e "$R/sub/ran" ] && [ ! -e "$R/ran" ] && ok "and nothing runs" || fail "and nothing runs"
assert_eq "the refusal changes nothing" "$(cat "$R/scratch.log"; tail -1 "$R/a.txt")" "$(printf 'x\nedit')"
rm "$R/scratch.log"; git -C "$R" checkout -q -- a.txt

gate sh -c 'printf "new\n" > a.txt; rm b.txt; printf "z\n" > "c d.txt"; git add "c d.txt"; printf "o\n" > out.json; mkdir -p gen; printf "g\n" > gen/g.txt; printf "n\n" > staged.txt; git add staged.txt'
assert_eq "rewrites alone do not fail a passing run" "$RC:$(tail -1 <<<"$OUT")" "0:gate: pass"
for f in a.txt b.txt "c d.txt"; do
  assert_match "a tracked file the run rewrote is named: $f" "$OUT" "gate: restored $f"
done
assert_eq "and restored to the commit, index included" "$(git -C "$R" status --porcelain --untracked-files=no)" ""
assert_eq "restored contents match the commit" "$(cat "$R/a.txt" "$R/b.txt" "$R/c d.txt")" "$(printf 'a\nb\nc')"
for f in out.json gen/g.txt staged.txt; do
  assert_match "an untracked file the run created is named: $f" "$OUT" "gate: created $f"
done
assert_eq "and left in place, never deleted" "$(cat "$R/out.json" "$R/gen/g.txt" "$R/staged.txt")" "$(printf 'o\ng\nn')"
assert_nomatch "a file the run staged but the commit lacks is not restored away" "$OUT" "gate: restored staged.txt"

gate sh -c 'true'
assert_eq "files left by an earlier run block the next gate" "$RC:$(tail -1 <<<"$OUT")" "1:gate: refused dirty tree"
rm -rf "$R/out.json" "$R/gen" "$R/staged.txt"

gate sh -c 'printf "m\n" > a.txt; git -c user.email=t@example.com -c user.name=t commit -qam moved'
assert_eq "a run that moves HEAD fails and restores nothing" "$RC:$(tail -1 <<<"$OUT")" "1:gate: fail head moved"
assert_eq "the moved commit is left for the caller" "$(git -C "$R" log -1 --format=%s)" "moved"
git -C "$R" reset -q --hard HEAD~1

gate
assert_eq "no command is refused" "$RC:$(tail -1 <<<"$OUT")" "1:gate: refused no command"
OUT=$(cd "$WORK" && mkdir -p nogit && cd nogit && GIT_CEILING_DIRECTORIES="$WORK" bash "$GATE" true 2>&1); RC=$?
assert_eq "outside a git repository the gate fails" "$RC" "1"
assert_match "and says why" "$OUT" "not inside a git repository"

# The gate's rule lives once, in the delivery checkpoint; every shipper and the
# commit and completion rules link it, and task work runs targeted tests only.
PCM="$HERE/../references/pr-ci-merge.md"
CHK=$(between '^## Delivery checkpoint' "$PCM" '^## PRD scope')
GATE_DOC=$(between '^### Clean-tree gate' "$PCM" '^## ')
assert_match "the delivery checkpoint has a clean-tree gate" "$CHK" "### Clean-tree gate"
assert_match "the gate runs the script" "$GATE_DOC" "bash ../../scripts/clean-tree-gate.sh"
assert_match "the gate requires a clean tree" "$GATE_DOC" 'git status --porcelain'
assert_match "the gate never deletes a created file" "$GATE_DOC" "never deletes"
STEPS=$(between '^1[.] Establish the base' "$PCM" '^### Clean-tree gate')
commit_at=$(grep -n -m1 '^[0-9][.] Commit' <<<"$STEPS" | cut -d: -f1)
gate_at=$(grep -n -m1 '^[0-9][.] Pass the \[clean-tree gate\]' <<<"$STEPS" | cut -d: -f1)
[ -n "$commit_at" ] && [ -n "$gate_at" ] && [ "$commit_at" -lt "$gate_at" ] \
  && ok "the checkpoint commits before the gate runs the suite" \
  || fail "the checkpoint commits before the gate runs the suite (commit=$commit_at gate=$gate_at)"
assert_nomatch "no step runs the full suite on the staged candidate" "$STEPS" "Run the full suite"
for f in skills/ship/post-dispatch.md skills/ship-light/SKILL.md references/behavior-change-signal.md \
         references/plan-task-template.md skills/ship/dispatch.md; do
  assert_match "$f links the clean-tree gate" "$(cat "$HERE/../$f")" "pr-ci-merge.md#clean-tree-gate"
done
SC=$(between '^## Structural completion' "$HERE/../references/behavior-change-signal.md" '^## Coverage')
assert_match "structural completion, pasted to task workers, defers the full suite to the gate" "$SC" "#clean-tree-gate"
assert_nomatch "no plan task verifies with the full suite" \
  "$(cat "$HERE/../references/plan-task-template.md")" '`<suite command>`'
TAIL=$(between '^## 1a[.]' "$HERE/../skills/ship/dispatch.md" '^## Inline execution')
assert_match "the dispatch tail tells task workers to run targeted tests only" "$TAIL" "TEST SCOPE:"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
