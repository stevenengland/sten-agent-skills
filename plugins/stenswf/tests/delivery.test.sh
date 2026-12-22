#!/usr/bin/env bash
# Behavior tests for the shipping scripts.
#
# 1. scripts/branch-slug.sh, the slug of impl/<n>-<slug>. It was
#    `tr | cut -c1-40`, which cut words in half and kept every dash:
#    `impl/8-35-archive-stale-folders-with---archive-` (#86 K32).
# 2. scripts/archive-closed.sh, the archive sweep. The archive waited for a
#    merge that only heavy ship watches, so in PRD scope with lite later
#    slices no run archived anything (#86 K3).
#    A sweep may archive a tree while its run waits for the merge (#123):
#    apply's wrap-up then reads the archived apply-state.json, and the
#    merge-wait block survives the missing tree.
# 3. A replay of K3 against the final code: the plan trees stay live after
#    the PRD's final merge until another shipper starts and sweeps.
# 4. scripts/clean-tree-gate.sh, the delivery checkpoint's final gate (#104).
#    In #46 item 8 a provenance e2e failed because the build stamped a dirty
#    checkout: the suite must start clean, on the committed candidate. What
#    the run writes is saved before anything is overwritten, then restored
#    and named, so nothing is lost and the next run starts clean too.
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
  assert_match "$f names the branch with branch-slug.sh" "$body" "bash \"{plugin}/scripts/branch-slug.sh\""
  assert_nomatch "$f has no inline slug cut" "$body" "cut -c1-40"
done

# --- 2. archive-closed.sh ----------------------------------------------------------
SWEEP="$HERE/../scripts/archive-closed.sh"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
# gh issue view <n> --json state -q .state, from "<n> <STATE>" lines in $GH_STATES;
# gh pr list --state merged --search <n>: every PR in $GH_MERGED (the caller
# filters), failing for the <n> in $GH_MERGED_FAIL; gh repo view --json
# defaultBranchRef: GitHub's default branch, named in $GH_DEFAULT, failing when
# that file is missing. Calls go to $GH_LOG.
echo "$*" >> "$GH_LOG"
case "$1 $2" in
  "issue view")
    s=$(awk -v n="$3" '$1 == n { print $2 }' "$GH_STATES")
    [ -n "$s" ] || { echo "could not resolve issue $3" >&2; exit 1; }
    echo "$s" ;;
  "pr list")
    p=""; for a in "$@"; do [ "$p" != --search ] || q=$a; p=$a; done
    [ "${q:-}" != "$(cat "$GH_MERGED_FAIL" 2>/dev/null)" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
    cat "$GH_MERGED" 2>/dev/null || echo '[]' ;;
  "pr view") echo MERGED ;;
  "repo view")
    [ -f "$GH_DEFAULT" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
    p=""; q=.; for a in "$@"; do [ "$p" != -q ] || q=$a; p=$a; done
    jq -nr --arg d "$(cat "$GH_DEFAULT")" "{defaultBranchRef: {name: \$d}} | $q" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 64 ;;
esac
GH
chmod +x "$WORK/bin/gh"
export GH_STATES="$WORK/states" GH_MERGED="$WORK/merged.json" GH_MERGED_FAIL="$WORK/merged-fail" \
  GH_DEFAULT="$WORK/default" GH_LOG="$WORK/gh.log"
echo master > "$GH_DEFAULT"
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
assert_file "a closed issue under review stays while no merged PR closes it" "$R/.stenswf/3/manifest.json"
assert_match "and the sweep says why and when it goes" "$(cat "$WORK/err")" \
  "kept #3: holds review/ and no merged PR closes it; a later sweep takes it once its PR merges"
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

# Named mode, archive-closed.sh <n>: the caller archives its own tree (#123).
named() { (cd "$R/sub" && PATH="$WORK/bin:$PATH" bash "$SWEEP" "$@" 2>"$WORK/err"); }
OUT=$(named 5); RC=$?
assert_eq "named mode moves a tree whose state cannot be read: it reads none" "$RC" "0"
assert_file "and the tree is in the dated archive" "$R/.stenswf/.archive/5-$DATE/manifest.json"
assert_match "and the move is reported like the sweep's" "$OUT" "archived #5 → .stenswf/.archive/5-$DATE"
OUT=$(named 3); RC=$?
assert_eq "named mode moves its own tree holding review/" "$RC" "0"
assert_file "and the tree is in the dated archive" "$R/.stenswf/.archive/3-$DATE/manifest.json"
[ -d "$R/.stenswf/.archive/3-$DATE/review" ] && ok "the review/ folder moved with it" || fail "the review/ folder moved with it"
OUT=$(named 6); RC=$?
assert_eq "named mode with a taken archive name exits 3" "$RC" "3"
assert_file "and keeps the source" "$R/.stenswf/6/manifest.json"
[ ! -e "$R/.stenswf/.archive/6-$DATE/6" ] && ok "and never nests it in the taken folder" || fail "and never nests it in the taken folder"
assert_match "stderr names both paths" "$(cat "$WORK/err")" "kept #6 at .stenswf/6: .stenswf/.archive/6-$DATE exists"
OUT=$(named 7); RC=$?
assert_eq "named mode with no live tree is a no-op" "$RC" "0"
[ ! -e "$R/.stenswf/.archive/7-$DATE" ] && ok "and creates nothing" || fail "and creates nothing"
assert_match "and says so" "$(cat "$WORK/err")" "#7 has no live tree"
named x >/dev/null; assert_eq "a non-numeric argument is a usage error" "$?" "2"
named 007 >/dev/null; assert_eq "a zero-padded number is a usage error" "$?" "2"
named 6 7 >/dev/null; assert_eq "an extra argument is a usage error" "$?" "2"
assert_file "a usage error moves nothing" "$R/.stenswf/6/manifest.json"

# Every own-tree archive goes through the named mode, never an inline mv that
# nests into a taken name (.archive/N-DATE/N hides its decisions.md, #123).
assert_eq "no skill or reference moves a tree into .archive itself" \
  "$(cd "$HERE/.." && grep -rnE 'mv [^|]*\.stenswf/\.archive' skills references)" ""
for f in skills/apply/prd.md skills/ship/post-dispatch.md; do
  assert_match "$f archives its own tree by name" "$(cat "$HERE/../$f")" 'archive-closed.sh" "$ARGUMENTS"'
done

# Every shipper sweeps, so a tree whose merge no run waited for is archived.
for f in skills/ship/SKILL.md skills/ship/post-dispatch.md skills/ship-light/SKILL.md; do
  assert_match "$f runs the archive sweep" "$(cat "$HERE/../$f")" "bash \"{plugin}/scripts/archive-closed.sh\""
done
assert_nomatch "no slice defers its archive to a slice that may never wait" \
  "$(cat "$HERE/../references/pr-ci-merge.md")" "the slice that waits"

# Reviewed trees (#123): the sweep takes a tree holding review/ once its issue
# is closed and a merged PR into the default branch closes it; on any doubt it
# keeps the tree and says why on stderr.
R="$WORK/rev"; git init -q "$R"
git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
git -C "$R" commit -q --allow-empty -m init
# A stale origin/HEAD: GitHub's default is master, this clone still says dev.
git -C "$R" update-ref refs/remotes/origin/dev HEAD
git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/dev
MAT=2026-06-01T00:00:00Z   # when each PR merged; reviews are dated around it
merged() {   # merged <pr> <issue> [<base>] [<merged-at>|null]: a merged PR that closes <issue>
  jq --argjson n "$1" --argjson i "$2" --arg b "${3:-master}" --arg t "${4:-$MAT}" '. + [{number: $n,
    url: "https://github.com/o/r/pull/\($n)", mergeCommit: {oid: "5e0000000000000000000000000000000000000e"},
    baseRefName: $b, mergedAt: (if $t == "null" then null else $t end),
    closingIssuesReferences: [{number: $i}]}]' "$GH_MERGED" > "$GH_MERGED.t" && mv "$GH_MERGED.t" "$GH_MERGED"
}
tree() {     # tree <n> [review]: a plan tree, holding review/ when asked
  mkdir -p "$R/.stenswf/$1"; echo "$1" > "$R/.stenswf/$1/manifest.json"
  [ -z "${2:-}" ] || mkdir -p "$R/.stenswf/$1/review"
}
when() { case $1 in before) echo 202601010000 ;; after) echo 202612010000 ;; esac; }
# slice_review <n> before|after: suggestions 1 and 2 (S1, S2), written then.
slice_review() {
  printf '# Review plan for issue %s\n\n## Suggestions\n1. **What:** a\n   **Priority:** high\n2. **What:** b\n\nSummary: 2 high\n\n## Follow-ups (not counted)\n1. **What:** not a suggestion\n\n<!-- reviewed-at: 0 diff-sha256: 0 -->\n' \
    "$1" > "$R/.stenswf/$1/review/slice.md"; touch -t "$(when "$2")" "$R/.stenswf/$1/review/slice.md"
}
# prd_review <n> before|after <id>...: findings with those IDs, written then.
prd_review() {
  local n=$1 t=$2 f=$R/.stenswf/$1/review/prd-review.xml; shift 2
  { printf '<prd-review for="#%s" reviewed-at="0" base="0">\n' "$n"
    for i in "$@"; do printf '<finding id="%s" severity="high" class="behaviour"></finding>\n' "$i"; done
    echo '</prd-review>'; } > "$f"; touch -t "$(when "$t")" "$f"
}
# apply_state <n> <id>=<status>...: apply-state.json with those entries.
apply_state() {
  local n=$1 e; shift
  e=$(printf '%s\n' "$@" | jq -Rn '[inputs | split("=") | {key: .[0], value: {status: .[1]}}] | from_entries')
  jq -n --argjson e "$e" '{mode: "slice", entries: $e}' > "$R/.stenswf/$n/apply-state.json"
}
echo '[]' > "$GH_MERGED"
printf '%s CLOSED\n' 11 12 13 15 16 17 18 19 20 25 26 > "$GH_STATES"; echo '14 OPEN' >> "$GH_STATES"
tree 11 review; merged 101 11; slice_review 11 before                         # reviewed before its merge
tree 12 review; merged 102 12 dev                                             # merged into another branch only
tree 13 review; echo 13 > "$GH_MERGED_FAIL"                                   # the lookup fails
tree 14 review; merged 104 14                                                 # open
tree 15                                                                       # no review/
tree 16 review; merged 106 16; slice_review 16 before; mkdir -p "$R/.stenswf/.archive/16-$DATE" # name taken
tree 17 review; merged 107 17; slice_review 17 after; apply_state 17 S1=applied S2=pending # squash-merged bug-brief child
tree 18 review; merged 108 18; prd_review 18 after F1 F2; apply_state 18 F1=applied F2=skipped # applied after merge
tree 19 review; merged 109 19; slice_review 19 after                          # no apply yet
tree 20 review; merged 110 20 master null; slice_review 20 after              # mergedAt unreadable
tree 25 review; merged 125 25; prd_review 25 after F1 F2; apply_state 25 F1=applied # F2 has no entry
tree 26 review; merged 126 26; slice_review 26 before; apply_state 26 S1=pending   # before its merge, apply unfinished
: > "$GH_LOG"
OUT=$(cd "$R" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>"$WORK/err"); RC=$?
ERR=$(cat "$WORK/err")
assert_eq "the sweep over reviewed trees succeeds" "$RC" "0"
assert_file "closed, merged, reviewed before the merge: archived" "$R/.stenswf/.archive/11-$DATE/manifest.json"
[ -d "$R/.stenswf/.archive/11-$DATE/review" ] && ok "with its review/" || fail "with its review/"
assert_match "and the move is reported" "$OUT" "archived #11 → .stenswf/.archive/11-$DATE"
assert_file "a PR merged into another branch does not count, whatever origin/HEAD says: kept" "$R/.stenswf/12/manifest.json"
assert_match "and the sweep says why" "$ERR" "kept #12: holds review/ and no merged PR closes it; a later sweep takes it once its PR merges"
assert_match "the default branch is GitHub's, read authoritatively" "$(cat "$GH_LOG")" "repo view --json defaultBranchRef"
assert_file "a merged-PR lookup that fails: kept" "$R/.stenswf/13/manifest.json"
assert_match "and the sweep names the failure" "$ERR" "kept #13: holds review/ and its merged PR cannot be read"
assert_match "and the fix" "$ERR" "cannot be read; archive it with archive-closed.sh 13"
assert_match "and relays the lookup's reason" "$ERR" "cannot read the merged PRs of #13"
assert_file "an open issue's reviewed tree stays" "$R/.stenswf/14/manifest.json"
assert_nomatch "silently" "$ERR" "#14"
assert_file "a closed tree without review/ is archived as before" "$R/.stenswf/.archive/15-$DATE/manifest.json"
assert_file "a taken archive name keeps the reviewed tree" "$R/.stenswf/16/manifest.json"
[ ! -e "$R/.stenswf/.archive/16-$DATE/16" ] && ok "and never nests it" || fail "and never nests it"
assert_match "and names both paths" "$ERR" "kept #16 at .stenswf/16: .stenswf/.archive/16-$DATE exists"
assert_file "a squash-merged child reviewed after the merge, apply unfinished: kept" "$R/.stenswf/17/manifest.json"
assert_match "and the sweep says why" "$ERR" "kept #17: reviewed after its merge and its apply is unfinished; a later sweep takes it once apply finishes"
assert_file "reviewed after its merge with every finding applied or skipped: archived" "$R/.stenswf/.archive/18-$DATE/manifest.json"
assert_file "reviewed after its merge and not applied yet: kept" "$R/.stenswf/19/manifest.json"
assert_match "and the sweep says why" "$ERR" "kept #19: reviewed after its merge and its apply is unfinished"
assert_file "a merge time that cannot be read is a doubt: kept" "$R/.stenswf/20/manifest.json"
assert_match "and the sweep says why" "$ERR" "kept #20: cannot tell whether its review came after its merge; archive it with archive-closed.sh 20 only once its apply is finished or its review predates the merge"
assert_file "a finding with no apply entry is unfinished: kept" "$R/.stenswf/25/manifest.json"
assert_match "and the sweep says why" "$ERR" "kept #25: reviewed after its merge and its apply is unfinished"
assert_file "reviewed before its merge, apply unfinished: archived" "$R/.stenswf/.archive/26-$DATE/manifest.json"
assert_eq "the default branch is read once per sweep" "$(grep -c '^repo view' "$GH_LOG")" "1"

rm -f "$GH_DEFAULT" "$GH_MERGED_FAIL"; tree 21 review; tree 22; printf '21 CLOSED\n22 CLOSED\n' >> "$GH_STATES"; merged 111 21
OUT=$(cd "$R" && PATH="$WORK/bin:$PATH" bash "$SWEEP" 2>"$WORK/err"); RC=$?
assert_eq "an unresolved default branch fails no sweep" "$RC" "0"
assert_file "but keeps every closed reviewed tree" "$R/.stenswf/21/manifest.json"
assert_match "naming why" "$(cat "$WORK/err")" "kept #21: holds review/ and the default branch cannot be read; archive it with archive-closed.sh 21"
assert_file "and still archives a tree without review/" "$R/.stenswf/.archive/22-$DATE/manifest.json"
echo master > "$GH_DEFAULT"

rm -rf "$R/.stenswf"; tree 23; tree 24 review; printf '23 CLOSED\n24 OPEN\n' > "$GH_STATES"; : > "$GH_LOG"
(cd "$R" && PATH="$WORK/bin:$PATH" bash "$SWEEP" >/dev/null 2>&1)
assert_eq "no closed reviewed tree: the default branch is not read" "$(grep -c '^repo view' "$GH_LOG")" "0"
rm -f "$GH_MERGED"

# A sweep during a merge wait (#123). apply's wrap-up copies apply-state.json
# from the live tree, else the newest archive, to /tmp. The block is taken from
# apply/prd.md and run as written, with {plugin} as the plugin root.
WRAP=$(awk '/^  STATE=\/tmp\/prd-.*apply-state.json/ { on = 1 } on && /^  ```$/ { exit } on { sub(/^  /, ""); print }' \
  "$HERE/../skills/apply/prd.md")
COPY=/tmp/prd-30-apply-state.json
wrapup() {   # run the block for PRD #30 in $R; $1 overrides PATH's head
  rm -f "$COPY"
  (cd "$R" && ARGUMENTS=30 PATH="${1:-$WORK/bin}:$PATH" bash -c "${WRAP//\{plugin\}/\$1}" _ "$HERE/..")
}
R="$WORK/wrap"; git init -q "$R"
mkdir -p "$R/.stenswf/30" "$R/.stenswf/.archive/30-2026-01-01"
echo '{"run":"old"}' > "$R/.stenswf/.archive/30-2026-01-01/apply-state.json"
echo '{"run":"this"}' > "$R/.stenswf/30/apply-state.json"
assert_match "the wrap-up block resolves apply-state.json through the one lookup" "$WRAP" \
  'publish-decisions.sh" path "$ARGUMENTS" apply-state.json'
OUT=$(wrapup 2>&1); RC=$?
assert_eq "the live apply-state.json wins" "$RC:$OUT:$(cat "$COPY")" "0:STATE=$COPY:{\"run\":\"this\"}"
# A sweep moves the tree between the lookup and the copy: the first cp fails
# after moving it, and the block looks up once more.
mkdir -p "$WORK/movebin"
cat > "$WORK/movebin/cp" <<EOS
#!/usr/bin/env bash
[ -e "$WORK/moved" ] && exec /bin/cp "\$@"
touch "$WORK/moved"; mv .stenswf/30 .stenswf/.archive/30-$DATE; /bin/cp "\$@"
EOS
chmod +x "$WORK/movebin/cp"
OUT=$(wrapup "$WORK/movebin:$WORK/bin" 2>&1); RC=$?
assert_eq "tree moved mid-copy: the retry copies the archived one" "$RC:${OUT##*$'\n'}:$(cat "$COPY")" "0:STATE=$COPY:{\"run\":\"this\"}"
assert_file "the first copy did fail on the moved tree" "$WORK/moved"
echo '{"run":"swept"}' > "$R/.stenswf/.archive/30-$DATE/apply-state.json"
OUT=$(wrapup 2>&1); RC=$?
assert_eq "live tree gone: the newest archive's" "$RC:$OUT:$(cat "$COPY")" "0:STATE=$COPY:{\"run\":\"swept\"}"
rm -rf "$R/.stenswf/.archive"
OUT=$(wrapup 2>&1); RC=$?
assert_eq "no apply-state.json anywhere stops the wrap-up" "$RC" "1"
assert_match "naming where it looked" "$OUT" "no apply-state.json at .stenswf/30 or in its archive"
assert_eq "and copies nothing" "$([ -e "$COPY" ] && echo yes || echo no)" "no"
rm -f "$COPY"

# The merge-wait block runs as written once the PR merged; a sweep may have
# archived the tree meanwhile.
MW=$(fenced_bash '## Merge wait (`WAIT_FOR_MERGE=yes` only)' "$HERE/../references/pr-ci-merge.md")
MW=$(given "$MW" RUN T)
mwait() { (cd "$R" && ARGUMENTS=31 PATH="$WORK/bin:$PATH" bash -c "${MW//\{plugin\}/\$1}" _ "$HERE/.." 2>&1); }
mkdir -p "$R/.stenswf/31"; echo '{"pr":{"status":"open"}}' > "$R/.stenswf/31/manifest.json"
OUT=$(mwait); RC=$?
assert_eq "the merge wait marks a live tree's manifest merged" "$RC:$(jq -r .pr.status "$R/.stenswf/31/manifest.json")" "0:merged"
rm -rf "$R/.stenswf/31"
OUT=$(mwait); RC=$?
assert_eq "the merge wait ends cleanly when a sweep archived the tree" "$RC:$OUT" "0:"
# A sweep that archives the tree between the block's check and its update.
mkdir -p "$WORK/jqbin"
cat > "$WORK/jqbin/jq" <<JQ
#!/usr/bin/env bash
case "\$*" in *pr.status*) [ ! -f "$WORK/jq-sweeps" ] || mv "$R/.stenswf/31" "$R/.stenswf/.archive-31"; exit 2 ;; esac
exec $(command -v jq) "\$@"
JQ
chmod +x "$WORK/jqbin/jq"
jmwait() { (cd "$R" && ARGUMENTS=31 PATH="$WORK/jqbin:$WORK/bin:$PATH" bash -c "${MW//\{plugin\}/\$1}" _ "$HERE/.." 2>&1); }
mkdir -p "$R/.stenswf/31"; echo '{"pr":{"status":"open"}}' > "$R/.stenswf/31/manifest.json"; touch "$WORK/jq-sweeps"
OUT=$(jmwait); RC=$?
assert_eq "a sweep archiving the tree during the manifest update fails no merge wait" "$RC:$([ -d "$R/.stenswf/31" ] || echo gone)" "0:gone"
rm -rf "$R/.stenswf/.archive-31" "$WORK/jq-sweeps"
mkdir -p "$R/.stenswf/31"; echo '{"pr":{"status":"open"}}' > "$R/.stenswf/31/manifest.json"
OUT=$(jmwait); RC=$?
assert_eq "a manifest update that fails on a live tree still fails the merge wait" "$([ "$RC" -ne 0 ] && echo failed)" "failed"
rm -rf "$R/.stenswf/31"

# --- 3. K3 replay: a PRD's final merge with a light last slice -------------------
# Deferred cleanup, against the final code: after the merge the plan trees stay
# live until another shipper starts, and that start's sweep archives them
# (#86 K3, PR #88 review). The sweep line is taken from each SKILL.md's start
# checklist and run as written, with {plugin} as $1 and the plugin root passed
# as that argument.
start_sweep() {   # start_sweep <skill>: run that shipper's start-of-run sweep in $R
  local line
  line=$(grep -m1 -E '^ *bash "\{plugin\}/scripts/archive-closed\.sh"$' "$HERE/../skills/$1/SKILL.md") || return 1
  (cd "$R" && PATH="$WORK/bin:$PATH" bash -c "${line//\{plugin\}/\$1}" _ "$HERE/..")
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
# The refactor pass runs in a fresh session with no skill loaded: the handoff
# names ship's SKILL.md by absolute path, and a failed trailer commits nothing.
PD=$(tr -s '[:space:]' ' ' < "$HERE/../skills/ship/post-dispatch.md")
assert_match "the fresh session reopens ship's SKILL.md by absolute path" "$PD" \
  'open the fresh session with: "Read `{plugin}/skills/ship/SKILL.md`'
assert_match "the refactor commit stops when the trailer fails" "$PD" \
  'trailer "$ARGUMENTS") \ || { echo "decision trailer failed for #$ARGUMENTS; nothing committed" >&2; exit 1; }'
# Its logic is last_slice_hint in scripts/pr-threads.sh, tested by behaviour in
# pr-threads.test.sh (a sibling left, all covered, failed lookups); the
# reference calls it rather than an inline search that read "unknown" as
# "none left" (PR #88 review).
LAST=$(between '^## Last slice of a PRD' "$HERE/../references/pr-ci-merge.md" '^## ')
assert_match "the last-slice check runs last_slice_hint" "$LAST" 'last_slice_hint <prd> "$ARGUMENTS"'
assert_nomatch "and no inline issue search" "$LAST" "gh issue list"

# --- 4. clean-tree-gate.sh ------------------------------------------------------
GATE="$HERE/../scripts/clean-tree-gate.sh"
R="$WORK/gate"; git init -q "$R"; mkdir -p "$R/sub"
git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
printf 'a\n' > "$R/a.txt"; printf 'b\n' > "$R/b.txt"; printf 'c\n' > "$R/c d.txt"; printf 's\n' > "$R/sub/s.txt"
printf '\211PNG\000old\377' > "$R/shot.png"
mkdir -p "$R/dir"; printf 'f\n' > "$R/dir/f.txt"; printf 't\n' > "$R/t"; printf '*.ign\n' > "$R/.gitignore"
git -C "$R" add -A; git -C "$R" commit -qm init
SHA=$(git -C "$R" rev-parse HEAD)
gate() { OUT=$(cd "$R/sub" && bash "$GATE" "$@" 2>&1); RC=$?; }
last() { tail -1 <<<"$OUT"; }
saved() { sed -n 's/^gate: saved //p' <<<"$OUT"; }
clean() { [ -z "$(git -C "$R" status --porcelain)" ]; }

gate sh -c 'echo suite ran in "$PWD"'
assert_eq "a clean tree and a passing run pass the gate" "$RC:$(last)" "0:gate: pass"
assert_match "the run starts at the repo's top level" "$OUT" "suite ran in $R"
assert_nomatch "a run that writes nothing saves nothing" "$OUT" "gate: saved"
gate sh -c 'exit 3'
assert_eq "a failing run fails the gate with its exit code" "$RC:$(last)" "3:gate: fail 3"

printf 'x\n' > "$R/scratch.log"; printf 'edit\n' >> "$R/a.txt"
gate sh -c "touch '$WORK/ran'"
assert_eq "a dirty start is refused" "$RC:$(last)" "1:gate: refused dirty tree"
assert_match "naming each entry" "$OUT" "gate: dirty ?? scratch.log"
assert_match "tracked edits included" "$OUT" "gate: dirty  M a.txt"
[ ! -e "$WORK/ran" ] && ok "and nothing runs" || fail "and nothing runs"
assert_eq "the refusal moves and restores nothing" "$(cat "$R/scratch.log"; tail -1 "$R/a.txt")" "$(printf 'x\nedit')"
rm "$R/scratch.log"; git -C "$R" checkout -q -- a.txt

printf '\211PNG\000new\377\001' > "$WORK/new.png"
gate sh -c "printf 'new\n' > a.txt; rm b.txt; printf 'z\n' > 'c d.txt'; git add 'c d.txt'; cp '$WORK/new.png' shot.png; mkdir -p gen/deep; printf 'g\n' > gen/deep/g.txt; printf 'n\n' > staged.txt; git add staged.txt"
assert_eq "rewrites alone do not fail a passing run" "$RC:$(last)" "0:gate: pass"
for e in " M a.txt" " D b.txt" 'M  "c d.txt"' " M shot.png" "A  staged.txt"; do
  assert_match "a change the run made is restored and named: $e" "$OUT" "gate: restored $e"
done
assert_match "a created directory's file is moved and named" "$OUT" "gate: moved gen/deep/g.txt"
assert_match "a staged new file is moved and named" "$OUT" "gate: moved staged.txt"
clean && ok "the tree ends clean, index included" || fail "the tree ends clean, index included"
assert_eq "restored contents match the commit" "$(cat "$R/a.txt" "$R/b.txt" "$R/c d.txt")" "$(printf 'a\nb\nc')"
S=$(saved)
case $S in "$R/.git/stenswf-gate/$SHA-"*) ok "the save folder is under the git dir, named for the commit" ;;
  *) fail "the save folder is under the git dir, named for the commit ($S)" ;; esac
assert_eq "moved files keep their content" "$(cat "$S/created/gen/deep/g.txt" "$S/created/staged.txt")" "$(printf 'g\nn')"
(cd "$R" && git apply --binary --cached "$S/staged.patch" && git apply --binary "$S/worktree.patch") \
  && ok "the saved patches re-apply" || fail "the saved patches re-apply"
cmp -s "$R/shot.png" "$WORK/new.png" && ok "a binary rewrite comes back byte for byte" || fail "a binary rewrite comes back byte for byte"
assert_eq "and the text edits too" "$(cat "$R/a.txt" "$R/c d.txt"; [ -e "$R/b.txt" ] || echo gone)" "$(printf 'new\nz\ngone')"
git -C "$R" reset -q --hard; git -C "$R" clean -qfd

gate sh -c 'git mv a.txt moved.txt'
assert_match "git mv: the deletion is restored" "$OUT" "gate: restored D  a.txt"
assert_match "and the new path moved out, with no rename folding" "$OUT" "gate: moved moved.txt"
clean && [ -f "$R/a.txt" ] && ok "git mv leaves a clean tree" || fail "git mv leaves a clean tree"

gate sh -c 'echo changed > a.txt && git add a.txt && git show HEAD:a.txt > a.txt'
assert_match "an index-only change is restored and named" "$OUT" "gate: restored MM a.txt"
clean && ok "and the index is clean" || fail "and the index is clean"
assert_match "its staged content is saved" "$(cat "$(saved)/staged.patch")" "+changed"

# Untracked bytes at or under a tracked path: saved before the checkout
# writes the commit's file there, never overwritten (PR #106 follow-up).
gate sh -c 'git rm -q --cached a.txt && echo valuable > a.txt'
assert_eq "a file the run untracked passes" "$RC:$(last)" "0:gate: pass"
assert_eq "the commit's file is back" "$(cat "$R/a.txt")" "a"
assert_match "and the replacement is recoverable from the save folder" "$(cat "$(saved)/worktree.patch")" "+valuable"
(cd "$R" && git apply --binary "$(saved)/worktree.patch") && assert_eq "by re-applying the saved patch" "$(cat "$R/a.txt")" "valuable" \
  || fail "by re-applying the saved patch"
git -C "$R" reset -q --hard
gate sh -c 'rm a.txt && mkdir a.txt && echo valuable > a.txt/x'
assert_eq "a directory where a tracked file was passes" "$RC:$(last)" "0:gate: pass"
assert_eq "the commit's file is back" "$(cat "$R/a.txt")" "a"
assert_eq "and the directory's content is kept" "$(cat "$(saved)/created/a.txt/x" 2>/dev/null)" "valuable"
gate sh -c 'rm -r dir && echo valuable > dir'
assert_eq "a file where a tracked directory was passes" "$RC:$(last)" "0:gate: pass"
assert_eq "the commit's directory is back" "$(cat "$R/dir/f.txt")" "f"
assert_eq "and the file is kept" "$(cat "$(saved)/created/dir" 2>/dev/null)" "valuable"
gate sh -c 'rm t && mkdir t && echo valuable > t/x.ign'
assert_eq "ignored content where a tracked file was stops the restore" "$RC:$(last)" "1:gate: fail restore"
assert_eq "before anything overwrites it" "$(cat "$R/t/x.ign" 2>/dev/null)" "valuable"
assert_match "naming the save folder" "$OUT" "gate: saved"
rm -rf "$R/t"; git -C "$R" reset -q --hard

gate sh -c "printf 'theirs\n' >> '$R/a.txt'"
assert_match "a concurrent edit during the run is restored" "$OUT" "gate: restored  M a.txt"
assert_match "but saved, not lost" "$(cat "$(saved)/worktree.patch")" "+theirs"

gate sh -c 'printf "x\n" > a.txt; touch "$(git rev-parse --git-dir)/index.lock"'
assert_eq "a held index lock fails the restore" "$RC:$(last)" "1:gate: fail restore"
assert_nomatch "and never passes" "$OUT" "gate: pass"
rm -f "$R/.git/index.lock"; git -C "$R" checkout -q -- a.txt

gate sh -c 'printf "m\n" > a.txt; git -c user.email=t@example.com -c user.name=t commit -qam moved'
assert_eq "a run that moves HEAD fails and restores nothing" "$RC:$(last)" "1:gate: fail head moved"
assert_eq "the moved commit is left for the caller" "$(git -C "$R" log -1 --format=%s)" "moved"
git -C "$R" reset -q --hard HEAD~1

gate
assert_eq "no command is refused" "$RC:$(last)" "1:gate: refused no command"
OUT=$(cd "$WORK" && mkdir -p nogit && cd nogit && GIT_CEILING_DIRECTORIES="$WORK" bash "$GATE" true 2>&1); RC=$?
assert_eq "outside a git repository the gate fails" "$RC" "1"
assert_match "and says why" "$OUT" "not inside a git repository"

# The wiring: the checkpoint commits before the gate, its checks run read-only
# first, nothing sets files aside, and every earlier test step runs only the
# affected tests, so the full suite runs once per candidate commit.
PCM="$HERE/../references/pr-ci-merge.md"
CHK=$(between '^## Delivery checkpoint' "$PCM" '^## PRD scope')
GATE_DOC=$(between '^### Clean-tree gate' "$PCM" '^## ')
assert_match "the gate runs the script, the writing suite last" "$GATE_DOC" "bash \"{plugin}/scripts/clean-tree-gate.sh\" sh -c '<lint> && <each applicable check> && <suite>'"
for l in "gate: restored" "gate: moved" "gate: saved" "gate: fail restore"; do
  assert_match "the gate section documents $l" "$GATE_DOC" "$l"
done
assert_nomatch "nothing sets the user's files aside" "$CHK" "aside"
assert_match "dirt at the start stops the checkpoint" "$CHK" "PARK"
STEPS=$(between '^1[.] Establish the base' "$PCM" '^### Clean-tree gate')
commit_at=$(grep -n -m1 '^[0-9][.] Commit' <<<"$STEPS" | cut -d: -f1)
gate_at=$(grep -n -m1 '^[0-9][.] Pass the \[clean-tree gate\]' <<<"$STEPS" | cut -d: -f1)
[ -n "$commit_at" ] && [ -n "$gate_at" ] && [ "$commit_at" -lt "$gate_at" ] \
  && ok "the checkpoint commits before the gate runs the suite" \
  || fail "the checkpoint commits before the gate runs the suite (commit=$commit_at gate=$gate_at)"
assert_nomatch "a plan task never verifies with the full suite" \
  "$(cat "$HERE/../references/plan-task-template.md")" '`<suite command>`'
TAIL=$(between '^## 1a[.]' "$HERE/../skills/ship/dispatch.md" '^## Inline execution')
assert_match "the dispatch tail tells task workers to run targeted tests only" "$TAIL" "TEST SCOPE:"
PONY=$(between '^## Ordering inside a pass' "$HERE/../references/ponytail-pass.md" '^## ')
assert_match "a safe cut reruns the affected tests, not the suite" "$PONY" "Re-run the affected tests"
assert_match "and still feeds the bad-test audit" "$PONY" "bad-test audit"
assert_match "heavy ship's Phase 3 runs affected tests, even for an older checklist" \
  "$(between '^## Phase 3' "$HERE/../skills/ship/post-dispatch.md" '^## Phase 4')" \
  "even when an older checklist names the full suite"
assert_match "the gate says the documented order is the only guard" "$GATE_DOC" "this order is the only guard"
assert_match "and that save folders stay until removed by hand" "$GATE_DOC" "removes them by hand"
assert_match "heavy ship's Phase 3 checklist runs the affected tests" \
  "$(between '^## Self-report Checklist' "$HERE/../references/plan-artifact-schemas.md" '^```')" "the affected tests"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
