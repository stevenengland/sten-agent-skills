#!/usr/bin/env bash
# The checks the driver expects before it merges a slice PR into the PRD's feature
# branch (#165): none anywhere, those PRs into the default branch get, one that only
# starts, a required one, and those it cannot read.
#
# Run: bash plugins/stenswf/tests/integration-ci.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

ready_pr

# --- the five CI cases ---------------------------------------------------------------
assert_eq "1. no CI anywhere, none reported: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
assert_eq "started on that slice alone, its merge is the owner's" "$(go 11)" "HANDBACK merge $P11 — no checks reported at $H11"
# Three PRs into the default branch, each with a check `test`; `docs` only on two.
for i in 1 2 3; do
  if [ "$i" = 2 ]; then old_pr 2 test:SUCCESS; else old_pr "$i" test:SUCCESS docs:SUCCESS; fi
  [ "$i" != 2 ] || held_two=$(_route_ci_expected master)
  OLD="${OLD:-} $O"
done
assert_eq "two PRs are no habit yet" "$held_two" '{"each":[],"any":[]}'
assert_eq "what each of the last three had is" "$(_route_ci_expected master)" '{"each":[],"any":[{"name":"test","app":"github-actions"}]}'
held "2. CI runs for PRs into the default branch only" "no checks reported at $H11, though PRs into master get test"
# 3. Delayed: the check appears while the gap is looked into.
late() { ci_snapshot() { [ -f "$WORK/late" ] && { echo '{"req": [], "all": [{"name": "test", "state": "QUEUED"}]}'; return 0; }; : > "$WORK/late"; echo '{"req": [], "all": []}'; }; _route_gate "$P11" "$H11" "ready — no checks reported at $H11" master; }
assert_eq "3. a check that was only starting: wait for it" "$(late)" "wait"
checks "$P11" test:IN_PROGRESS
assert_eq "…as for any pending one" "$(go 10)" "WAIT checks $P11"
assert_eq "…and feature_merge says to route again" "$(ig feature_merge "$P11" "$H11" "$FB"; echo $?)" "RETRY: $P11 is not ready any more (wait)"$'\n3'
checks "$P11" test:SKIPPED:req
held "4. a required check that did not succeed" "CI unconfirmed at $H11"
checks "$P11" test:FAILURE
held "a red check" "CI red at $H11: test"
checks "$P11"
setst '.fail_rules = [{argv_regex: "rules/branches/master", stderr: "gh: Bad Gateway (HTTP 502)"}]'
held "5. the expected checks cannot be read" "no checks reported at $H11, and cannot read which ones"
setst --arg h "$H11" '.fail_rules = [{argv_regex: ("commits/" + $h + "/check-runs"), stderr: "gh: Bad Gateway (HTTP 502)"}]'
held "…nor the PR's own" "CI unknown at $H11"
setst '.fail_rules = []'
# A review bot reports everywhere; its status is no CI.
bot() { setst --arg h "$(head_of "$1")" '.checks_by_sha[$h] += [{name: "CodeRabbit", state: "SUCCESS", status: true}]'; }
for O in $OLD; do bot "$O"; done; bot "$P11"
assert_eq "a commit status beside Actions runs is no CI to expect" "$(_route_ci_expected master)" '{"each":[],"any":[{"name":"test","app":"github-actions"}]}'
held "a review bot's status alone" "CI incomplete at $H11, though PRs into master get test"
checks "$P11" lint:SUCCESS; held "a check PRs into the default branch do not have" "CI incomplete at $H11, though PRs into master get test"
checks "$P11" test:SUCCESS
assert_eq "its CI ran, the bot did not: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
for O in $OLD; do checks "$O" test:SUCCESS lint:SUCCESS; done
assert_eq "one habitual check of two, as a path filter leaves it: merge" "$(go 10)" "MERGE_SLICE $P11 $H11 $FB"
for O in $OLD; do checks "$O"; bot "$O"; done; checks "$P11"
held "habits of commit statuses only, which may be CI: each is wanted" "no checks reported at $H11, though PRs into master get CodeRabbit"
for O in $OLD; do checks "$O" test:SUCCESS; done
required() { ( forge() { if [ "$1" = required_checks ]; then echo '[{"name": "security", "app": null}]'; else bash "$ROOT/scripts/forge.sh" "$@"; fi; }; _route_gate "$P11" "$H11" ready master ); }
checks "$P11" test:SUCCESS
assert_match "a check the default branch requires is wanted beside the habitual one" "$(required)" "blocked — CI incomplete at $H11, though PRs into master get security"
checks "$P11" test:SUCCESS security:SUCCESS; assert_eq "…and both there: ready" "$(required)" "ready"
checks "$P11" test:SUCCESS

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
