#!/usr/bin/env bash
# Eleven slices on a PRD's feature branch (#165), one of them started by hand, and a
# real conflict with the default branch.
#
# Run: bash plugins/stenswf/tests/integration-takeover.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

. "$HERE/lib/feature-drive.sh"

# --- eleven slices, one of them started by hand, a real conflict -----------------------------------
prd 60; for i in $(seq 61 71); do slice "$i" 60; done
ig feature_start 60 >/dev/null
# The manual start: ship-light joins, its owner merges by hand, and the driver takes over.
PM=$(ship 61); assert_eq "a manual shipper joins the feature branch" "$(forge pr_get baseRefName "$PM")" "prd/60-integration"
forge pr_merge "$PM" "$(head_of "$PM")" >/dev/null
# 62 to 70 are integrated already, as the driver leaves them.
git fetch -q origin; git checkout -q --detach origin/prd/60-integration
for i in $(seq 62 70); do echo "slice $i" > "src/s$i"; git add -A; git commit -qm "slice $i"; done; git push -q origin HEAD:prd/60-integration 2>/dev/null
setst --arg m "$(git rev-parse HEAD)" 'reduce range(62; 71) as $i (.; .issues[$i | tostring] |= (.state = "closed" | .state_reason = "completed")
  | .pulls[$i + 800 | tostring] = (.pulls[.pulls | to_entries | map(select(.value.base_ref == "prd/60-integration")) | first.key]
    | .number = $i + 800 | .title = "Slice \($i)" | .body = "Closes #\($i)" | .head_ref = "impl/\($i)-x" | .merge_commit_sha = $m | .threads = [] | .comments = []))'
git checkout -q master
file_of() { [ "$1" != 71 ] && echo "s$1" || echo clash; }
on_shipped() { [ "$1" != 71 ] || land clash theirs; }
VERIFY='test -f src/s70'
OUT=$(drive 60)
assert_eq "the driver closes what was merged by hand first" "$(head -1 "$LOG")" "CLOSE_SLICE 61 $PM"
assert_eq "a conflict with the default branch: handed back, naming the file, nothing guessed" "$OUT" \
  "BLOCKED: origin/master does not merge into prd/60-integration; in conflict: src/clash. Merge it there by hand and commit, then re-run the driver"
assert_eq "nothing half-merged is left" "$(git status --porcelain | wc -l):$(git rev-parse HEAD)" "0:$(git rev-parse origin/prd/60-integration)"
git merge -q origin/master >/dev/null 2>&1; echo both > src/clash; git add -A; git commit -qm "merge master"
VERIFY='test ! -f src/s70'
assert_match "checks that fail on the merge: not pushed" "$(drive 60)" "BLOCKED: the checks fail on prd/60-integration with master merged in"
assert_eq "…the feature branch is as it was" "$(git log -1 --format=%s origin/prd/60-integration)" "Merge pull request #$(forge pr_get number impl/71-x)"
VERIFY='test -f src/s70'
assert_match "repaired by hand: the driver goes on from there" "$(drive 60)" "HANDBACK merge $W/pull/"
F60=$(get '.pulls[] | select(.head_ref == "prd/60-integration") | .number')
assert_eq "more than ten slices: each listed, only the PRD closed by it" "$(forge pr_get body "$F60" | grep -cE '^- #(6[1-9]|7[01]): \[PR '):$(forge pr_closes "$F60")" "11:60"
setst --arg n "$F60" '.pulls[$n].state = "closed"'
assert_match "the owner closes the final PR: no new one is opened over their head" "$(go 60)" "HANDBACK blocked $W/pull/$F60 — the final PR was closed without merging"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
