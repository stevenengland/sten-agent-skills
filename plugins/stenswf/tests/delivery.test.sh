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
# 4. scripts/clean-tree-gate.sh, the delivery checkpoint's final gate (#104).
#    In #46 (items 8-9) a full run rewrote tracked Playwright screenshots, a
#    provenance e2e failed because the build stamped a dirty checkout, and
#    full runs took over an hour each.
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
# The delivery checkpoint's final gate (#104). The real incident (#46 items
# 8-9): a full run rewrote tracked Playwright screenshots, a provenance e2e
# failed because the build stamped a dirty checkout, and full runs took over
# an hour. The gate runs the checks once, in a disposable checkout of the
# committed candidate, and never moves or restores the user's files. The cases
# below are the PR #106 review's: a concurrent edit, `git mv`, an index-only
# change, a held lock, a formatting-then-check chain and a binary change.
GATE="$HERE/../scripts/clean-tree-gate.sh"
R="$WORK/gate"; git init -q "$R"; mkdir -p "$R/sub" "$WORK/tmp"
git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
printf 'original\n' > "$R/a"; printf 'c\n' > "$R/c d.txt"; printf 's\n' > "$R/sub/s.txt"
printf '\211PNG\000old\377' > "$R/shot.png"; printf 'deps/\n' > "$R/.gitignore"
git -C "$R" add -A; git -C "$R" commit -qm init
mkdir -p "$R/deps"; : > "$R/deps/lib"
SHA=$(git -C "$R" rev-parse HEAD)
gate() { OUT=$(cd "$R/sub" && TMPDIR="$WORK/tmp" bash "$GATE" "$@" 2>&1); RC=$?; }
last() { tail -1 <<<"$OUT"; }
kept() { sed -n 's/^gate: kept //p' <<<"$OUT"; }
main_clean() { [ -z "$(git -C "$R" status --porcelain)" ] && [ "$(git -C "$R" worktree list | wc -l)" -eq 1 ]; }
reset_main() { git -C "$R" worktree prune; git -C "$R" reset -q --hard "$SHA"; git -C "$R" clean -qfd -e deps; rm -rf "$WORK/tmp"/*; }

gate 'echo "ran in $PWD"; git rev-parse HEAD'
assert_eq "a clean tree and a passing run pass the gate, naming the commit" "$RC:$(last)" "0:gate: pass $SHA"
assert_match "the run checks the committed candidate" "$OUT" "$SHA"
assert_nomatch "in a disposable checkout, not the user's" "$OUT" "ran in $R"$'\n'
main_clean && ok "the checkout is gone and the tree untouched" || fail "the checkout is gone and the tree untouched"
assert_eq "a run with no outputs keeps nothing" "$(ls "$WORK/tmp")" ""
gate 'test ! -e deps/lib'
assert_eq "ignored dependencies are not in the checkout; the phases set them up" "$RC" "0"

gate 'exit 3'
assert_eq "a failing run fails the gate with its exit code" "$RC:$(last)" "3:gate: fail 3"
main_clean && ok "and the checkout is still disposed of" || fail "and the checkout is still disposed of"

printf 'x\n' > "$R/scratch.log"; printf 'edit\n' >> "$R/a"
gate "touch '$WORK/ran'"
assert_eq "a dirty tree is refused" "$RC:$(last)" "1:gate: refused dirty tree"
assert_match "naming each entry" "$OUT" "gate: dirty ?? scratch.log"
assert_match "tracked edits included" "$OUT" "gate: dirty  M a"
[ ! -e "$WORK/ran" ] && ok "and nothing runs" || fail "and nothing runs"
assert_eq "the refusal moves and restores nothing" "$(cat "$R/scratch.log"; tail -1 "$R/a")" "$(printf 'x\nedit')"
reset_main

gate "printf 'theirs\n' >> '$R/a'"
assert_eq "a concurrent edit to the user's tree does not fail the gate" "$RC:$(last)" "0:gate: pass $SHA"
assert_eq "and is never erased" "$(tail -1 "$R/a")" "theirs"
reset_main
gate --in-place "printf 'theirs\n' >> '$R/a'"
assert_eq "in place, a run that leaves the tree changed stops" "$RC:$(last)" "1:gate: fail tree changed, left in place"
assert_match "naming the change" "$OUT" "gate: unstaged M a"
assert_eq "and leaves it as it is" "$(tail -1 "$R/a")" "theirs"
reset_main
gate --in-place 'true'
assert_eq "in place, a clean run passes" "$RC:$(last)" "0:gate: pass $SHA"

gate 'git mv a b'
assert_eq "an output of the last phase does not fail a passing run" "$RC:$(last)" "0:gate: pass $SHA"
assert_match "git mv is named as its deletion" "$OUT" "gate: staged D a"
assert_match "and its addition, with no rename folding" "$OUT" "gate: staged A b"
assert_eq "the new file is kept outside the tree" "$(cat "$(kept)/index/b")" "original"
main_clean && ok "and the user's tree is untouched" || fail "and the user's tree is untouched"
reset_main
gate 'git mv a b' "touch '$WORK/ran'"
assert_eq "a phase that changes the checkout stops the later checks" "$RC:$(last)" "1:gate: fail phase 1 changed the checkout"
[ ! -e "$WORK/ran" ] && ok "which never run on different bytes" || fail "which never run on different bytes"
reset_main

gate 'echo changed >a && git add a && git show HEAD:a >a' 'true'
assert_match "an index-only change is seen in the index" "$OUT" "gate: staged M a"
assert_match "and in the worktree, separately" "$OUT" "gate: unstaged M a"
assert_eq "and stops the gate" "$RC:$(last)" "1:gate: fail phase 1 changed the checkout"
reset_main
gate 'echo changed >a && git add a && git show HEAD:a >a'
assert_eq "an index-only output is kept from the index" "$(cat "$(kept)/index/a")" "changed"
reset_main

gate 'echo formatted > a' 'grep -q formatted a'
assert_eq "a formatter before a check fails the chain" "$RC:$(last)" "1:gate: fail phase 1 changed the checkout"
reset_main
gate 'grep -q original a' 'echo formatted > a'
assert_eq "read-only checks first, the writing suite last, pass" "$RC:$(last)" "0:gate: pass $SHA"
assert_eq "and the rewrite is kept and named" "$(cat "$(kept)/worktree/a")" "formatted"
reset_main

printf '\211PNG\000new\377\001' > "$WORK/new.png"
gate "cp '$WORK/new.png' shot.png; mkdir gen; echo g > gen/g.txt"
assert_eq "a binary rewrite alone does not fail a passing suite" "$RC:$(last)" "0:gate: pass $SHA"
assert_match "it is named" "$OUT" "gate: unstaged M shot.png"
cmp -s "$(kept)/worktree/shot.png" "$WORK/new.png" && ok "and kept byte for byte" || fail "and kept byte for byte"
assert_match "a created file is named" "$OUT" "gate: untracked gen/g.txt"
assert_eq "and kept" "$(cat "$(kept)/worktree/gen/g.txt")" "g"
reset_main
gate --in-place "cp '$WORK/new.png' shot.png"
assert_eq "in place, a binary rewrite stops the gate" "$RC:$(last)" "1:gate: fail tree changed, left in place"
cmp -s "$R/shot.png" "$WORK/new.png" && ok "and stays byte for byte, never restored" || fail "and stays byte for byte, never restored"
reset_main

gate 'echo x > a; git worktree lock "$PWD"'
assert_match "a disposal git refuses is reported" "$OUT" "gate: fail dispose"
assert_nomatch "and never passes" "$OUT" "gate: pass"
[ "$RC" -ne 0 ] && ok "with a failing exit code" || fail "with a failing exit code"
CO=$(sed -n 's/^gate: checkout left at //p' <<<"$OUT")
assert_eq "the checkout is left and named" "$(cat "$CO/a" 2>/dev/null)" "x"
git -C "$R" worktree unlock "$CO"; git -C "$R" worktree remove --force "$CO"; reset_main
gate --in-place 'echo x > a; touch "$(git rev-parse --git-dir)/index.lock"'
assert_eq "in place, a held index lock still stops the gate" "$RC:$(last)" "1:gate: fail tree changed, left in place"
assert_eq "and nothing is restored" "$(cat "$R/a")" "x"
rm -f "$R/.git/index.lock"; reset_main

gate 'rm .git'
assert_match "a git error while inspecting the checkout fails the gate" "$OUT" "gate: fail git"
assert_nomatch "and never passes" "$OUT" "gate: pass"
CO=$(sed -n 's/^gate: checkout left at //p' <<<"$OUT"); rm -rf "$CO"; reset_main

gate 'git -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m moved'
assert_eq "a run that moves the checkout's HEAD fails" "$RC:$(last)" "1:gate: fail head moved"
CO=$(sed -n 's/^gate: checkout left at //p' <<<"$OUT")
assert_eq "leaving the checkout with its commit" "$(git -C "$CO" log -1 --format=%s 2>/dev/null)" "moved"
git -C "$R" worktree remove --force "$CO"; reset_main

OUT=$(cd "$R" && TMPDIR="$WORK/missing" bash "$GATE" "touch '$WORK/ran'" 2>&1); RC=$?
assert_eq "no disposable checkout: refused" "$RC:$(tail -1 <<<"$OUT")" "1:gate: refused no isolation"
assert_match "pointing at --in-place" "$OUT" "--in-place"
[ ! -e "$WORK/ran" ] && ok "and nothing runs" || fail "and nothing runs"
gate
assert_eq "no command is refused" "$RC:$(last)" "1:gate: refused no command"
OUT=$(cd "$WORK" && mkdir -p nogit && cd nogit && GIT_CEILING_DIRECTORIES="$WORK" bash "$GATE" true 2>&1); RC=$?
assert_eq "outside a git repository the gate fails" "$RC" "1"
assert_match "and says why" "$OUT" "not inside a git repository"

# The rules: the timing in the checkpoint table, the mechanics in one gate
# section. Unrelated dirt stops the checkpoint; nothing sets it aside.
PCM="$HERE/../references/pr-ci-merge.md"
BCS="$HERE/../references/behavior-change-signal.md"
CHK=$(between '^## Delivery checkpoint' "$PCM" '^## PRD scope')
GATE_DOC=$(between '^### Clean-tree gate' "$PCM" '^## ')
assert_match "the gate section runs the script" "$GATE_DOC" "bash ../../scripts/clean-tree-gate.sh"
assert_nomatch "nothing sets the user's files aside" "$CHK" "aside"
assert_match "unrelated dirt stops the checkpoint" "$CHK" "stop and name"
STEPS=$(between '^1[.] Establish the base' "$PCM" '^### Clean-tree gate')
commit_at=$(grep -n -m1 '^[0-9][.] Commit' <<<"$STEPS" | cut -d: -f1)
gate_at=$(grep -n -m1 '^[0-9][.] Pass the \[clean-tree gate\]' <<<"$STEPS" | cut -d: -f1)
[ -n "$commit_at" ] && [ -n "$gate_at" ] && [ "$commit_at" -lt "$gate_at" ] \
  && ok "the checkpoint commits before the gate runs the suite" \
  || fail "the checkpoint commits before the gate runs the suite (commit=$commit_at gate=$gate_at)"
ROWS=$(between '^## Verification checkpoints' "$BCS" '^---')
assert_match "the checkpoint table says once per candidate" "$ROWS" "once per candidate"
assert_match "and how to run affected tests without file selection" "$ROWS" "no file selection"

# A trace through each ship path, with a safe ponytail cut and a full-suite
# command in the plan: every step before delivery runs affected tests, and the
# documented gate and push guard run the suite once, on a clean HEAD, and never
# push after a failed gate.
TPL=$(cat "$HERE/../references/plan-task-template.md")
assert_nomatch "a plan task never verifies with the full suite" "$TPL" '`<suite command>`'
TAIL=$(between '^## 1a[.]' "$HERE/../skills/ship/dispatch.md" '^## Inline execution')
assert_match "the dispatch tail overrides old fragments' full-suite Verify lines" "$TAIL" "TEST SCOPE:"
PONY=$(between '^## Ordering inside a pass' "$HERE/../references/ponytail-pass.md" '^## ')
assert_match "a safe cut reruns the affected tests" "$PONY" "affected tests"
assert_nomatch "not the suite" "$PONY" "Re-run the suite"
assert_match "and keeps the bad-test audit" "$PONY" "bad-test audit"
assert_nomatch "the ponytail safe rule waits on no full run" \
  "$(cat "$HERE/../references/ponytail-pass.md")" "full suite **stays green**"
CHECKLIST=$(between '^## Self-report Checklist' "$HERE/../references/plan-artifact-schemas.md" '^```')
assert_nomatch "heavy plan's checklist names no unrestricted test command" "$CHECKLIST" '`<test command>` green'
P3=$(between '^## Phase 3' "$HERE/../skills/ship/post-dispatch.md" '^## Phase 4')
assert_match "heavy ship's Phase 3 defers a full-suite item to the gate" "$P3" "clean-tree gate"
GATE_RUN=$(fenced_bash '### Clean-tree gate' "$PCM")
GUARD=$(fenced_bash '## Push and open PR' "$PCM")
assert_match "the push checks the gated SHA" "$GUARD" "gate: pass"
for path in ship ship-light; do
  case $path in
    ship) f="$HERE/../skills/ship/post-dispatch.md" ;;
    ship-light) f="$HERE/../skills/ship-light/SKILL.md" ;;
  esac
  assert_match "$path pushes through the shared checkpoint" "$(cat "$f")" "pr-ci-merge.md"
  for want in 0 1; do
    T="$WORK/trace-$path-$want"; git init -q "$T"; git init -q --bare "$T.remote"
    git -C "$T" config user.email t@example.com; git -C "$T" config user.name t
    git -C "$T" remote add origin "$T.remote"
    printf '\211PNG\000old' > "$T/shot.png"
    printf '#!/bin/sh\necho "$(git rev-parse HEAD) $(git status --porcelain | wc -l | tr -d " ")" >> "%s"\nprintf "rewritten" > shot.png\nexit %s\n' "$T.log" "$want" > "$T/suite"
    chmod +x "$T/suite"; git -C "$T" add -A; git -C "$T" commit -qm candidate
    run=${GATE_RUN//..\/..\/scripts\//$HERE/../scripts/}
    run=${run//\'<lint>\' \'<each validator>\' \'<suite>\'/true ./suite}
    run=${run//\/tmp\//$WORK/}
    guard=${GUARD//\/tmp\//$WORK/}
    (cd "$T" && ARGUMENTS="$path-$want" TMPDIR="$WORK/tmp" eval "$run" >/dev/null 2>&1)
    (cd "$T" && ARGUMENTS="$path-$want" eval "$guard" >/dev/null 2>&1 && git push -q origin HEAD:refs/heads/impl 2>/dev/null)
    HEAD_T=$(git -C "$T" rev-parse HEAD)
    if [ "$want" = 0 ]; then
      assert_eq "$path trace: exactly one full run, on a clean HEAD" "$(cat "$T.log" 2>/dev/null)" "$HEAD_T 0"
      assert_eq "$path trace: the gated commit is pushed" "$(git -C "$T.remote" rev-parse impl 2>/dev/null)" "$HEAD_T"
      assert_eq "$path trace: the user's tree stays clean" "$(git -C "$T" status --porcelain)" ""
    else
      assert_eq "$path trace: a failed gate runs the suite once" "$(wc -l < "$T.log" | tr -d ' ')" "1"
      git -C "$T.remote" rev-parse -q --verify impl >/dev/null \
        && fail "$path trace: no push after a failed gate" || ok "$path trace: no push after a failed gate"
    fi
  done
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
