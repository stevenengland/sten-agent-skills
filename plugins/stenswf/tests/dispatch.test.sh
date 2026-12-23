#!/usr/bin/env bash
# Behavior tests for the coordinated dispatch helper (`scripts/dispatch.sh`).
#
# A requester resumes only when every item is terminal: a published
# `<name>.out.md` or a coordinator-written `<name>.failed`. A half-written
# temporary file must never count as a result.
#
# Also here: a coordinated ship works its tasks in batches (#111). Ship's own
# blocks run on real git with a fake `gh`, one worker after another, as the
# driver dispatches them.
#
# Run: bash plugins/stenswf/tests/dispatch.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SCRIPT="$HERE/../scripts/dispatch.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK"

# --- dispatch_dir ---------------------------------------------------------------
D1=$(bash "$SCRIPT" dispatch_dir 57)
D2=$(bash "$SCRIPT" dispatch_dir 57)
[[ "$D1" =~ ^$WORK/stenswf-57-dispatch\.[A-Za-z0-9]{6}$ ]] && [ -d "$D1" ] \
  && ok "dispatch_dir creates \$TMPDIR/stenswf-<N>-dispatch.XXXXXX" \
  || fail "dispatch_dir creates \$TMPDIR/stenswf-<N>-dispatch.XXXXXX (got '$D1')"
[ -d "$D2" ] && [ "$D1" != "$D2" ] && ok "each call creates a new directory" \
  || fail "each call creates a new directory ($D1, $D2)"

# --- dispatch_pending -------------------------------------------------------------
pending() { bash "$SCRIPT" dispatch_pending "$1"; }
for n in design precedent strategy; do : > "$D1/$n.prompt.md"; done
OUT=$(pending "$D1"); rc=$?
assert_eq "every item without a result is pending" "$OUT" "design
precedent
strategy"
assert_eq "pending exits non-zero" "$rc" "1"

printf 'Q1 Design — recommend: A\n' > "$D1/design.out.md.tmp"
assert_eq "a partially written temporary file leaves its item pending" \
  "$(pending "$D1")" "design
precedent
strategy"

mv "$D1/design.out.md.tmp" "$D1/design.out.md"
: > "$D1/strategy.failed"
OUT=$(pending "$D1"); rc=$?
assert_eq "a published result or a failure marker is terminal" "$OUT" "precedent"
assert_eq "still non-zero while one is pending" "$rc" "1"

: > "$D1/precedent.out.md"
OUT=$(pending "$D1"); rc=$?
assert_eq "nothing pending prints nothing" "$OUT" ""
assert_eq "nothing pending exits zero" "$rc" "0"

pending "$WORK/gone" 2>/dev/null; rc=$?
assert_eq "a missing directory is not clean" "$rc" "2"
pending "$D2" 2>/dev/null; rc=$?
assert_eq "a directory without prompts is not clean" "$rc" "2"

# --- dispatch_output: one item's usable result, or nothing ----------------------
# A planner's plan review (#109) blocks the handoff unless its one item gave a
# usable result: a timed-out or erroring reviewer (the coordinator writes
# <name>.failed), an empty or unpublished output, all end BLOCKED.
D3=$(bash "$SCRIPT" dispatch_dir 109)
output() { bash "$SCRIPT" dispatch_output "$D3" plan-review; }
: > "$D3/plan-review.prompt.md"
OUT=$(output); rc=$?
assert_eq "no result yet: no output" "$OUT/$rc" "/1"
printf 'what: x\n' > "$D3/plan-review.out.md.tmp"
OUT=$(output); rc=$?
assert_eq "an unpublished temporary file is no result" "$OUT/$rc" "/1"
rm "$D3/plan-review.out.md.tmp"; : > "$D3/plan-review.failed"
OUT=$(output); rc=$?
assert_eq "a timed-out reviewer (.failed) gives no output" "$OUT/$rc" "/1"
rm "$D3/plan-review.failed"; : > "$D3/plan-review.out.md"
OUT=$(output); rc=$?
assert_eq "an empty output is unusable" "$OUT/$rc" "/1"
printf 'No changes.\n' > "$D3/plan-review.out.md"
OUT=$(output); rc=$?
assert_eq "a clean review (No changes.) is a usable result" "$OUT/$rc" "$D3/plan-review.out.md/0"
printf 'what: change the root cause\n' > "$D3/plan-review.out.md"
OUT=$(output); rc=$?
assert_eq "a published, non-empty output prints its path" "$OUT/$rc" "$D3/plan-review.out.md/0"
: > "$D3/plan-review.failed"
OUT=$(output); rc=$?
assert_eq "a failure marker wins over an output" "$OUT/$rc" "/1"

# --- ship's batches (coordinated, #111) ---------------------------------------
# A coordinated worker reads ship by path with the issue as `$ARGUMENTS`; the
# batch size is the setting `batchSize` (scripts/config.sh). Each
# block runs in a fresh shell with `$ARGUMENTS` filled in and only the values
# the worker carries between blocks (BATCH, RUN, WORKED, D, HEAD_SHA) set.
SHIPDIR=$(CDPATH= cd -- "$HERE/../skills/ship" && pwd)
SCRIPTS=$(CDPATH= cd -- "$HERE/../scripts" && pwd)
. "$SCRIPTS/route.sh"
# item_bash <prefix> <file>: the indented bash block of the list item starting with <prefix>.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
first_bash() { awk '$0 == "```bash" { on = 1; next } $0 == "```" && on { exit } on'; }
SIZE=$(item_bash "- [ ] **Batch size**" "$SHIPDIR/SKILL.md")
BRANCH=$(item_bash "- [ ] **Establish the feature branch**" "$SHIPDIR/SKILL.md")
STEP=$(between '^## Batches' "$SHIPDIR/dispatch.md" '^## ' | first_bash)
UPDATE=$(between '^## 1c[.]' "$SHIPDIR/dispatch.md" '^## ' | first_bash)
for b in SIZE BRANCH STEP UPDATE; do [ -n "${!b}" ] && ok "ship's $b block is found" || fail "ship's $b block is found"; done

mkdir "$WORK/bin"
printf '#!/usr/bin/env bash\ncase "$1 $2" in "api repos/{owner}/{repo}") echo "{\\"default_branch\\": \\"master\\"}" ;; *) echo "fake gh: $*" >&2; exit 3 ;; esac\n' > "$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
R="$WORK/ship"
git init -q -b master "$R" && git -C "$R" commit -q --allow-empty -m init
git clone -q --bare "$R" "$WORK/origin.git" && git -C "$R" remote add origin "$WORK/origin.git"
echo .stenswf/ >> "$R/.git/info/exclude"
M="$R/.stenswf/111/manifest.json"
# manifest <n>: a fresh branch recorded in the manifest, and <n> pending tasks T10, T20, ...
manifest() { git -C "$R" checkout -q master; git -C "$R" branch -qf impl/111-batches master
  mkdir -p "$R/.stenswf/111"; echo prefix > "$R/.stenswf/111/stable-prefix.md"
  jq -n --argjson n "$1" --arg s "$(git -C "$R" rev-parse HEAD)" '{branch: "impl/111-batches", base_sha: $s,
    tasks: [range(1; $n + 1) | {id: ("T" + (. * 10 | tostring)), status: "pending"}]}' > "$M"; }
# blk <block> [VAR=value...]: one block in a fresh shell, as the worker runs it, issue #111.
# Each VAR given fills the block's `VAR=<…>` placeholder, as the worker writes it.
blk() { local b=${1//\$ARGUMENTS/111} a; shift
  b=${b//\{plugin\}\/scripts\//$SCRIPTS/}
  for a in "$@"; do b=$(given "$b" "${a%%=*}"); done
  (cd "$R" && env -i PATH="$WORK/bin:$PATH" HOME="$WORK" GIT_CONFIG_NOSYSTEM=1 "$@" bash -c "$b" 2>&1) \
    | grep -v '^Switched to branch'; }
# commit_task <id>: the task's commit, with its Refs trailer as ship's dispatch tail writes it.
commit_task() { git -C "$R" commit -q --allow-empty -m "task $1" -m "Refs: #111 $1"; }
# worker [VAR=value...]: one coordinated ship worker on #111, its session's
# environment given (STENSWF_BATCH_SIZE). Prints each task it works, `tail`
# when it goes on to the post-task steps, or its final lines.
worker() { local out B WORKED=0 RUN id
  out=$(blk "$SIZE" "$@")
  [[ $out == "batch size "* ]] || { echo "$out"; return; }; B=${out#batch size }
  out=$(blk "$BRANCH"); [ -z "$out" ] || { echo "$out"; return; }
  RUN=$(cd "$R" && bash "$SCRIPTS/run-record.sh" run_start ship)
  while out=$(blk "$STEP" BATCH="$B" RUN="$RUN" WORKED="$WORKED"); do
    case $out in
      "TASK "*) id=${out#TASK }; echo "worked $id"; commit_task "$id"
        blk "${UPDATE//T<id>/$id}" D=.stenswf/111 TASK_SHA="$(git -C "$R" rev-parse HEAD)" ADAPTED=
        WORKED=$((WORKED + 1)) ;;
      "all tasks done") echo tail; return ;;
      *) echo "$out"; return ;;
    esac
  done; echo "the batch step failed: $out"; }
# drive: worker, router, worker, ... as the driver runs them: the route names
# the branch the next writer starts on, which the driver checks out first.
drive() { local out act
  while :; do
    out=$(worker "$@"); echo "$out"
    printf '%s\n' "$out" > "$WORK/envelope.txt"
    [[ $out == *"NEXT_STEP: "* ]] || return
    act=$(cd "$R" && . "$SCRIPTS/route.sh" && route_next 111 "$WORK/envelope.txt" ship); echo "route: $act"
    [[ $act == "DISPATCH ship 111 @"* ]] || return
    (cd "$R" && PATH="$WORK/bin:$PATH" bash "$SCRIPTS/writer-checkout.sh" writer_checkout "${act##*@}" >/dev/null) || return
  done; }

manifest 5; git -C "$R" config stenswf.batchSize 2
OUT=$(drive)
assert_eq "worker, router, worker: batches of two, then the post-task steps" "$OUT" "worked T10
worked T20
BATCH_DONE T30
NEXT_STEP: /stenswf:ship 111
route: DISPATCH ship 111 @impl/111-batches
worked T30
worked T40
BATCH_DONE T50
NEXT_STEP: /stenswf:ship 111
route: DISPATCH ship 111 @impl/111-batches
worked T50
tail"
assert_eq "the post-task steps run once" "$(grep -c '^tail$' <<<"$OUT")" "1"
assert_eq "every batch ran on the recorded branch" "$(git -C "$R" branch --show-current)" "impl/111-batches"
assert_eq "no task repeated or skipped: one commit per task, in order" \
  "$(git -C "$R" log --format=%s --reverse master..impl/111-batches)" "task T10
task T20
task T30
task T40
task T50"
assert_eq "the manifest marks every task done" "$(jq -r '[.tasks[] | select(.status == "done")] | length' "$M")" "5"
LAST_RUN=$(ls -t "$R/.stenswf/_runs" | sed -n 2p)
assert_match "a worker that hands off closed its run" "$(read_file "$R/.stenswf/_runs/$LAST_RUN/state.md")" "phase: done"

git -C "$R" config --unset stenswf.batchSize
manifest 12
OUT=$(worker)
assert_eq "with no batchSize set a worker works ten tasks" "$(grep -c '^worked ' <<<"$OUT")" "10"
assert_eq "the hand-off is a plain ship command" "$(tail -2 <<<"$OUT")" "BATCH_DONE T110
NEXT_STEP: /stenswf:ship 111"
manifest 3
assert_eq "the session override beats the repository setting" \
  "$(git -C "$R" config stenswf.batchSize 2; worker STENSWF_BATCH_SIZE=1)" "worked T10
BATCH_DONE T20
NEXT_STEP: /stenswf:ship 111"
git -C "$R" config --unset stenswf.batchSize

# Invalid sizes end BLOCKED before any work.
for b in 0 -1 abc 2x 010; do
  manifest 3
  OUT=$(worker STENSWF_BATCH_SIZE="$b")
  assert_match "batchSize '$b' ends BLOCKED" "$OUT" "BLOCKED: stenswf_config: invalid batchSize '$b'"
  assert_eq "batchSize '$b' does no work" "$(git -C "$R" log --oneline master..impl/111-batches)" ""
done

# The batch step never takes a failed read or close for the end of the work.
manifest 2; RUN=$(cd "$R" && bash "$SCRIPTS/run-record.sh" run_start ship)
echo '{"tasks": [' > "$M"
assert_match "an unreadable manifest ends BLOCKED" "$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=0)" "BLOCKED: "
rm -f "$M"
assert_match "a missing manifest ends BLOCKED" "$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=0)" "BLOCKED: "
manifest 3; (cd "$R" && bash "$SCRIPTS/run-record.sh" checkpoint_open "$RUN" "an open question" >/dev/null)
OUT=$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=2)
assert_match "a refused run_close ends BLOCKED" "$OUT" "BLOCKED: "
assert_nomatch "a refused run_close hands nothing off" "$OUT" "BATCH_DONE"

# Seam reflection adds a task after the last one: a worker already at n hands it off.
manifest 2; RUN=$(cd "$R" && bash "$SCRIPTS/run-record.sh" run_start ship)
jq '.tasks |= map(.status = "done")' "$M" > "$M.t" && mv "$M.t" "$M"
assert_eq "all tasks done: the post-task steps" "$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=2)" "all tasks done"
jq '.tasks += [{id: "T25", status: "pending"}]' "$M" > "$M.t" && mv "$M.t" "$M"
assert_eq "a task the seam reflection adds, at n: handed off" "$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=2)" \
  "BATCH_DONE T25
NEXT_STEP: /stenswf:ship 111"

# A replacement after a crash between a task's commit and its manifest update.
manifest 4
git -C "$R" checkout -q impl/111-batches; commit_task T10
jq --arg s "$(git -C "$R" rev-parse HEAD)" '.tasks[0] |= (.status = "done" | .sha = $s)' "$M" > "$M.t" && mv "$M.t" "$M"
commit_task T20; T20=$(git -C "$R" rev-parse HEAD)
OUT=$(worker STENSWF_BATCH_SIZE=2)
assert_eq "the replacement takes the committed task as done, then works its own batch" "$OUT" "worked T30
worked T40
tail"
assert_eq "the committed task is not repeated" "$(git -C "$R" log --format=%s master..impl/111-batches | grep -c 'task T20')" "1"
assert_eq "the manifest records the committed task's sha" "$(jq -r '.tasks[1] | "\(.status) \(.sha)"' "$M")" "done $T20"
manifest 2
git -C "$R" checkout -q impl/111-batches; commit_task T10; commit_task T10
assert_match "two commits for one pending task: ambiguous, BLOCKED" "$(worker STENSWF_BATCH_SIZE=2)" "BLOCKED: "
assert_eq "the ambiguous task is not repeated" "$(git -C "$R" log --format=%s master..impl/111-batches | grep -c 'task T10')" "2"
# A blocked task with a commit (TASK_BLOCKER "Committed: YES") is worked again, never taken as done.
manifest 2; RUN=$(cd "$R" && bash "$SCRIPTS/run-record.sh" run_start ship)
git -C "$R" checkout -q impl/111-batches; commit_task T10
jq '.tasks[0].status = "blocked"' "$M" > "$M.t" && mv "$M.t" "$M"
assert_eq "a blocked task with a commit is worked again" "$(blk "$STEP" BATCH=2 RUN="$RUN" WORKED=0)" "TASK T10"
assert_eq "a blocked task with a commit stays blocked" "$(jq -r '.tasks[0].status' "$M")" "blocked"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
