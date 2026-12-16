#!/usr/bin/env bash
# Behavior tests for the coordinated dispatch helper (`scripts/dispatch.sh`).
#
# A requester resumes only when every item is terminal: a published
# `<name>.out.md` or a coordinator-written `<name>.failed`. A half-written
# temporary file must never count as a result.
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

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
