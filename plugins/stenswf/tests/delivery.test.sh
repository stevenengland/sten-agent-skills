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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
