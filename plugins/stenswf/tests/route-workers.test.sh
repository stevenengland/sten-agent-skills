#!/usr/bin/env bash
# The driver's route (scripts/route.sh) on what workers really print: the lite workers
# end a tool or environment failure `BLOCKED: <reason>`, never `ROUTE_HEAVY`, so the
# route can tell a failure from a re-plan. Their bash blocks are extracted and executed.
#
# Run: bash plugins/stenswf/tests/route-workers.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/route-fixture.sh"

# --- the lite workers end tool failures BLOCKED, never ROUTE_HEAVY -----------------
# Each block runs as the skill runs it, from the repo root, with the scripts
# path made absolute and /tmp moved into the work directory.
SL="$ROOT/skills/ship-light/SKILL.md"; PL="$ROOT/skills/plan-light/SKILL.md"
# The indented bash block of the list item starting with $1.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
run_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}   # /tmp first: $ROOT may be under /tmp
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1) | awk 'NF { l = $0 } END { print l }'; }
SHIP="$WORK/ship"
git init -q -b master "$SHIP" && git -C "$SHIP" commit -q --allow-empty -m init
git clone -q --bare "$SHIP" "$WORK/origin.git" && git -C "$SHIP" remote add origin "$WORK/origin.git"
BRANCH_BLOCK=$(item_bash "- Branch off default" "$SL")
set_issue 108 '.title = "Route test"'
assert_match "ship-light's branch block is found" "$BRANCH_BLOCK" 'git checkout -b "$BR"'
: > "$WORK/default-branch"
assert_eq "ship-light: an unresolved default branch ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: could not resolve default branch"
echo master > "$WORK/default-branch"; git -C "$SHIP" branch impl/108-route-test
assert_match "ship-light: a failed branch creation ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: branch creation failed"
GATE_BLOCK=$(given "$(fenced_bash "## Phase 1 exit gate — HARD INVARIANT" "$SL")" BR)
# replay <issue> <skill> <output>: a worker's output through route_next, as the driver passes it.
replay() { printf '%s\n' "$3" > "$WORK/replay.txt"; route_next "$1" "$WORK/replay.txt" "$2"; }
# The whole output of a block, run as run_block runs it.
out_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}; b=${b//@SPACED@/$WORK/plug in}
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1); }
assert_eq "ship-light: a failed phase-1 gate, replayed, hands back blocked (its hint comes first)" \
  "$(replay 108 ship-light "$(out_block "$GATE_BLOCK" BR=impl/108-route-test ARGUMENTS=108)")" \
  "HANDBACK blocked $U/108 — phase 1 gate failed (on=master, ahead=0) — recover with the command above"
PUSH_BLOCK=$(given "$(fenced_bash 'When `$PR_URL` is still empty:' "$ROOT/references/pr-ci-merge.md")" RUN PR_TITLE PR_BODY_FILE)
assert_match "the shared push block is found" "$PUSH_BLOCK" 'bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" push "$BR"'
git -C "$SHIP" checkout -q -b impl/108-route-test-2
git -C "$SHIP" remote set-url origin "$WORK/no-such-remote.git"
assert_eq "the shared push block, remote unavailable, replayed: blocked, not re-planned" \
  "$(replay 108 ship-light "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — git push failed (network or branch protection rejected)"
# The same with a plugin root that holds a space: the quoted path keeps it
# one word, so the failure is still the push's own.
ln -s "$ROOT" "$WORK/plug in"
SPACED=${PUSH_BLOCK//\{plugin\}/@SPACED@}
assert_eq "the shared push block, plugin root with a space, replayed: still the push's own failure" \
  "$(replay 108 ship-light "$(out_block "$SPACED" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — git push failed (network or branch protection rejected)"
git -C "$SHIP" remote set-url origin "$WORK/origin.git"
assert_eq "the shared push block, PR creation failing, replayed: blocked, not re-planned" \
  "$(replay 108 ship-light "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — creating the PR failed"
for loop in review-loop apply-loop; do
  LOOP_BLOCK=$(fenced_bash "## Phase 0 — Resolve target + mode" "$ROOT/skills/$loop/SKILL.md")
  assert_eq "$loop without a PR, replayed: blocked, not re-planned" \
    "$(replay 108 review-loop+apply-loop "$(out_block "$LOOP_BLOCK" ARGUMENTS=)")" "HANDBACK blocked $U/108 — no PR for arg/current branch"
done
for f in "$PL" "$SL"; do
  LINE=$(tr -s '[:space:]' ' ' < "$f" | grep -oE '`[A-Z_]+: untagged AC[^`]*`' | tr -d '`')
  assert_eq "${f#"$ROOT"/}: an untagged AC, its documented line replayed: blocked, not re-planned" \
    "$(replay 108 "$(basename "${f%/*}")" "$LINE")" "HANDBACK blocked $U/108 — untagged AC — re-run prd-to-issues / triage-issue"
done
assert_eq "no ROUTE_HEAVY line left in the shipping, loop and PR scripts" "$(grep -nE 'ROUTE_HEAVY: [^<]' \
  "$ROOT/references/pr-ci-merge.md" "$ROOT/skills/review-loop/SKILL.md" "$ROOT/skills/apply-loop/SKILL.md" "$ROOT/scripts/pr-threads.sh")" ""
HITL_BLOCK=$(fenced_bash "Gate:" "$PL")
assert_match "plan-light's type block is found" "$HITL_BLOCK" "hitl_status"
printf '<!-- stenswf:v1\ntype: slice — AFK\ndisqualifier: hitl-cat3\n-->\n' > "$WORK/slice-108.md"
assert_eq "plan-light: invalid HITL front-matter ends BLOCKED" \
  "$(run_block "source \"{plugin}/scripts/extractors.sh\"; TYPE='slice — AFK'; $HITL_BLOCK" ARGUMENTS=108)" \
  "BLOCKED: invalid HITL front-matter — see log"
assert_match "plan-light: a failed artifact write ends BLOCKED" \
  "$(tr -s '[:space:]' ' ' < "$PL")" \
  'end with `BLOCKED: plan-light artifact write failed — <which files>`, never `READY`'

# --- a heavy re-route reaches review without a merge wait ---------------------------
# ROUTE_HEAVY → plan → ship, each step's documented coordinated end replayed;
# ship's merge-wait block runs coordinated (a run ID set) and standalone.
WAIT_BLOCK=$(given "$(fenced_bash '## Merge wait (`WAIT_FOR_MERGE=yes` only)' "$ROOT/references/pr-ci-merge.md")" RUN T | grep -v '^source ')
assert_match "the merge-wait block is found" "$WAIT_BLOCK" "no merge wait"
# The PR reads as merged at once; the manifest write is not under test.
mw() { (prd_waits() { return 0; }; bash() { echo MERGED; }; jq() { :; }; mv() { :; }
  ARGUMENTS=108 T='{"prd":107}' RUN=$1; eval "$WAIT_BLOCK"; echo waited); }
assert_eq "coordinated ship skips the merge wait, also for the slice that closes the PRD" "$(mw ship-20261216T000000Z)" "no merge wait"
assert_eq "standalone ship still waits for the slice that closes the PRD" "$(mw "")" waited
step=$(route_next 108 "$(env_file "ROUTE_HEAVY: scope >6 tasks — needs heavy plan")" plan-light)
assert_eq "re-route step 1: ROUTE_HEAVY dispatches plan" "$step" "DISPATCH plan 108"
END=$(tr -s '[:space:]' ' ' < "$ROOT/skills/plan/SKILL.md" | grep -oE '`NEXT_STEP: /stenswf:ship [$]ARGUMENTS`' | tr -d '`')
step=$(replay 108 plan "${END//\$ARGUMENTS/108}")
assert_eq "re-route step 2: plan's coordinated end dispatches ship" "$step" "DISPATCH ship 108 @master"
SHIPEND=$(awk '/^[*][*]Coordinated:[*][*]/ { on = 1 } on && /^$/ { exit } on' "$ROOT/skills/ship/SKILL.md" | tr -s '[:space:]' ' ')
assert_match "ship's coordinated end is PR_OPENED, then review" "$SHIPEND" 'ends `PR_OPENED <pr-url>`, then `NEXT_STEP: /stenswf:review-loop <pr-url>`'
step=$(replay 108 ship "$(printf 'PR_OPENED %s\nNEXT_STEP: /stenswf:review-loop %s' "$PR" "$PR")")
assert_eq "re-route step 3: ship's end reaches the review pair, no MERGED" "$step" "DISPATCH review-loop+apply-loop $PR @impl/130-x"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
