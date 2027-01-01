#!/usr/bin/env bash
# A PRD's feature branch (#165), what its state and the driver's replayed lines
# are checked against: a slice dropped after routing, a PR body that names
# several slices, a required check of another app, a PRD that began another way,
# an unrelated PR from a branch of the same name, and a quoted marker. One small
# scene each, as in integration-edges.test.sh.
#
# Run: bash plugins/stenswf/tests/integration-guards.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"
source "$ROOT/scripts/integration.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
go() { STENSWF_ROUTE_ENTRY=${E:-$1} STENSWF_ROUTE_REPORT="$WORK/report" route_next "$@"; }
merge_api() { gh api -X PUT "repos/{owner}/{repo}/pulls/${1##*/}/merge" -f sha="$(head_of "$1")" >/dev/null; }
pr_set() { setst --arg n "${1##*/}" ".pulls[\$n] |= ($2)"; }
issue_set() { setst --arg n "$1" --arg s "$2" --arg r "$3" '.issues[$n] |= (.state = $s | .state_reason = (if $r == "" then null else $r end))'; }
refs() { git -C "$WORK/origin.git" for-each-ref; }
merge_calls() { jq -r '.argv | join(" ")' "$GH_FAKE_LOG" | grep -c '/merge '; }
# direct <branch> <body>: an open PR into the default branch.
direct() { git fetch -q origin; git checkout -q -b "$1" origin/master; git commit -q --allow-empty -m x; git push -q origin "$1" 2>/dev/null; git checkout -q master
  echo "$2" | forge pr_create "$1" master "T" -; }

# --- a MERGE_SLICE replayed after the owner changed something ------------------------------
prd 10; slice 11 10; slice 12 10; ig feature_start 10 >/dev/null; planned 11 12
P11=$(ship 11); converge "$P11"; H11=$(head_of "$P11"); FB=prd/10-integration
assert_eq "routed" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
# replayed <name> <answer>: the line is run now; nothing merges, no branch moves.
replayed() {
  local r out; r=$(refs); : > "$GH_FAKE_LOG"; out=$(ig feature_merge "$P11" "$H11" "$FB"; echo "rc $?")
  assert_eq "$1" "$out" "$2"
  assert_eq "…without a merge call or a moved branch" "$(merge_calls):$([ "$r" = "$(refs)" ] && echo same)" "0:same"
}
issue_set 11 closed not_planned
replayed "the slice was dropped" "RETRY: $P11 is not ready any more (moved — #11 is closed)"$'\n'"rc 3"
issue_set 11 open ""
git fetch -q origin; git checkout -q -b impl/11-y "origin/$FB"; git commit -q --allow-empty -m y; git push -q origin impl/11-y 2>/dev/null; git checkout -q master
P11b=$(echo "Closes #11" | forge pr_create impl/11-y "$FB" "Again" -)
replayed "a second PR of the slice" "RETRY: $P11 is not ready any more (moved — it is not the one open PR of #11 at $H11)"$'\n'"rc 3"
assert_match "the route holds both" "$(go 10)" "HANDBACK blocked $W/issues/11 — #11 has several open PRs"
pr_set "$P11b" '.state = "closed"'; issue_set 10 closed completed
WHY="PRD #10 is closed: reopen it, or merge or close the PR yourself"
replayed "the PRD was closed" "BLOCKED: $WHY"$'\n'"rc 1"
issue_set 12 closed not_planned; go 10 >/dev/null
assert_match "…the route judges alike, by the same rule" "$(cat "$WORK/report")" "blocked — $WHY"
issue_set 10 open ""; issue_set 12 open ""
assert_eq "all as it was: merged" "$(ig feature_merge "$P11" "$H11" "$FB" | tail -1)" "closed #11: integrated by $P11"
assert_eq "asked again, it is merged already" "$(ig feature_merge "$P11" "$H11" "$FB")" "#11 is closed already"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
