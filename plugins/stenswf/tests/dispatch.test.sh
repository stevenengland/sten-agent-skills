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

# --- ship's batches (coordinated, #111) ---------------------------------------
# Each worker runs ship's argument split, its branch block, the batch list,
# then per task a commit and the manifest update (1c), then the batch end.
# The skill loader substitutes `$ARGUMENTS` in SKILL.md textually, code blocks
# included, and each block runs in a fresh shell: SKILL.md's blocks run as
# loaded, never with ARGUMENTS in the environment. In the files read by path
# the agent fills in `$ARGUMENTS`, which SKILL.md defines as the issue number.
SHIPDIR=$(CDPATH= cd -- "$HERE/../skills/ship" && pwd)
SCRIPTS=$(CDPATH= cd -- "$HERE/../scripts" && pwd)
# item_bash <prefix> <file>: the indented bash block of the list item starting with <prefix>.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
# nth_bash <n> <text>: the <n>th ```bash block of the text.
nth_bash() { awk -v n="$1" '$0 == "```bash" { i++; on = (i == n); next } $0 == "```" { on = 0 } on' <<<"$2"; }
BATCHES=$(between '^## Batches' "$SHIPDIR/dispatch.md" '^## ')
# loaded <arguments>: ship's SKILL.md as the loader hands it over, as a file.
loaded() { local t; t=$(cat "$SHIPDIR/SKILL.md"); printf '%s\n' "${t//\$ARGUMENTS/$1}" > "$WORK/loaded.md"; echo "$WORK/loaded.md"; }
SPLIT=$(item_bash "- [ ] **Arguments.**" "$(loaded "111 --batch 2")")
LIST=$(nth_bash 1 "$BATCHES"); END=$(nth_bash 2 "$BATCHES")
UPDATE=$(between '^## 1c[.]' "$SHIPDIR/dispatch.md" '^## ' | awk '$0 == "```bash" { on = 1; next } $0 == "```" { exit } on')
assert_match "ship splits --batch off its arguments" "$SPLIT" "--batch"
assert_match "ship's batch list reads the manifest" "$LIST" "manifest.json"
assert_match "ship's batch end names BATCH_DONE" "$END" "BATCH_DONE"
assert_match "ship's manifest update is found" "$UPDATE" 'status="done"'

mkdir "$WORK/bin"
printf '#!/usr/bin/env bash\ncase "$1 $2" in "repo view") echo master ;; *) echo "fake gh: $*" >&2; exit 3 ;; esac\n' > "$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
R="$WORK/ship"
git init -q -b master "$R" && git -C "$R" commit -q --allow-empty -m init
git clone -q --bare "$R" "$WORK/origin.git" && git -C "$R" remote add origin "$WORK/origin.git"
git -C "$R" branch impl/111-batches
# manifest <n>: a recorded branch and <n> pending tasks T10, T20, ...
manifest() { mkdir -p "$R/.stenswf/111"; echo prefix > "$R/.stenswf/111/stable-prefix.md"
  jq -n --argjson n "$1" --arg s "$(git -C "$R" rev-parse HEAD)" '{branch: "impl/111-batches", base_sha: $s,
    tasks: [range(1; $n + 1) | {id: ("T" + (. * 10 | tostring)), status: "pending"}]}' > "$R/.stenswf/111/manifest.json"; }
# Every bash block of the loaded SKILL.md keeps the arguments only where it
# parses them: no path, branch or gh call gets "111 --batch 2".
assert_eq "loaded with --batch, SKILL.md's blocks name the arguments only where they parse them" \
  "$(awk '/^ *```bash$/ { on = 1; next } /^ *```$/ { on = 0 } on' "$(loaded "111 --batch 2")" \
     | grep -- '111 --batch 2' | grep -v '<<<"111 --batch 2"')" ""
# worker <arguments>: one coordinated ship worker; prints each task it works, then its batch end.
worker() {
  local script f
  f=$(loaded "$1")
  script="$(item_bash "- [ ] **Arguments.**" "$f")
$(item_bash "- [ ] Confirm the local plan tree exists" "$f")
$(item_bash "- [ ] **Establish the feature branch**" "$f")
$(fenced_bash "**Branch gate — HARD INVARIANT (before the first dispatch).** No task may be" "$f")
echo \"batch \$BATCH\"
ARGUMENTS=${1%% *}
RUN=\$(bash ../../scripts/run-record.sh run_start ship)
for TASK in \$($LIST); do
  echo \"worked \$TASK\"
  git commit -q --allow-empty -m \"task \$TASK\"; HEAD_SHA=\$(git rev-parse HEAD)
  ${UPDATE//T<id>/\$TASK}
done
$END"
  script=${script//..\/..\/scripts\//$SCRIPTS/}
  (cd "$R" && git checkout -q master && PATH="$WORK/bin:$PATH" env -u ARGUMENTS bash -c "$script" 2>&1) | grep -v "^Switched to branch"
}
manifest 5
assert_eq "a first batch of two: works T10 and T20, then hands back with the next task" "$(worker "111 --batch 2")" \
"batch 2
worked T10
worked T20
BATCH_DONE T30
NEXT_STEP: /stenswf:ship 111 --batch 2"
assert_eq "the batch ran on the recorded branch" "$(git -C "$R" branch --show-current)" "impl/111-batches"
LAST_RUN=$(ls -t "$R/.stenswf/_runs" | head -1)
assert_match "the batch's worker closed its run before its final lines" "$(read_file "$R/.stenswf/_runs/$LAST_RUN/state.md")" "phase: done"
assert_eq "a later batch starts at the first task not done" "$(worker "111 --batch 2")" \
"batch 2
worked T30
worked T40
BATCH_DONE T50
NEXT_STEP: /stenswf:ship 111 --batch 2"
assert_eq "the last batch works what is left and prints no batch end: the post-task steps follow" \
  "$(worker "111 --batch 2")" "batch 2
worked T50"
assert_eq "no task repeated or skipped: one commit per task, in order" \
  "$(git -C "$R" log --format=%s --reverse master..impl/111-batches)" "task T10
task T20
task T30
task T40
task T50"
assert_eq "the manifest marks every task done" \
  "$(jq -r '[.tasks[] | select(.status == "done")] | length' "$R/.stenswf/111/manifest.json")" "5"
manifest 12
OUT=$(worker "111")
assert_eq "without --batch the batch size is ten" "$(head -1 <<<"$OUT")" "batch 10"
assert_eq "without --batch a batch is ten tasks" "$(grep -c '^worked ' <<<"$OUT")" "10"
assert_eq "without --batch the batch end names the default batch" "$(tail -2 <<<"$OUT")" "BATCH_DONE T110
NEXT_STEP: /stenswf:ship 111 --batch 10"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
