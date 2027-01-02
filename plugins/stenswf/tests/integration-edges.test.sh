#!/usr/bin/env bash
# A PRD's feature branch (#165), the cases at its edges: bodies saved with CRLF, a
# branch abandoned while empty, a check only the default branch requires, and a
# slice reopened while its tree is kept. One small scene each, on a real git
# origin and the harness's fake GitHub, as in every integration*.test.sh.
#
# Run: bash plugins/stenswf/tests/integration-edges.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"

# --- bodies saved with CRLF throughout --------------------------------------------------
raw 9; prd 10 "request_ref: 9"; slice 11 10; slice 12 10 11
BASE=$(git rev-parse origin/master)
setst '.issues[].body |= gsub("\n"; "\r\n")'
assert_eq "the PRD: type, base and request, each without the CR" "$(delivery_state 10 | jq -c '.parent | [.type, .prd_base_sha, .request]')" "[\"prd\",\"$BASE\",9]"
assert_eq "its feature branch is found" "$(ig feature_start 10 | cut -d' ' -f1):$(slice_base 11)" "prd/10-integration:prd/10-integration"
P11=$(ship 11)
assert_eq "a slice PR names its slice and its PRD" "$(pr_context "${P11##*/}" | jq -c '[.mode, .target, .parent]')" '["slice",11,10]'
merge_api "$P11"
assert_eq "a blocker of the same PRD is met once merged there" "$(blocker_met "$(forge issue_json 11)" 10; echo $?)" "0"
assert_eq "the slice is closed" "$(ig feature_close 11 "$P11"):$(istate 11)" "closed #11: integrated by $P11:closed:completed"
P12=$(ship 12); merge_api "$P12"; ig feature_close 12 "$P12" >/dev/null
FINAL=$(ig feature_final 10 | cut -d' ' -f1)
assert_eq "the final PR is about the PRD; its request is no slice of it" "$(pr_context "${FINAL##*/}" | jq -c '[.mode, .target, .parent]')" '["prd",10,10]'
merged "$FINAL"; issue_closed 10; redone 11
assert_eq "merged into a delivered one: archived" "$(feature_state 10 | jq -r .state):$(sweep 11 | cut -d' ' -f1,2)" "delivered:archived #11"

# --- abandoned while empty, then deleted ------------------------------------------------
prd 20; slice 21 20; slice 22 20
assert_eq "no branch, no merge and no record: none, so it starts" "$(feature_state 20 | jq -r .state):$(go 20)" "none:START_FEATURE 20"
ig feature_start 20 >/dev/null
assert_match "abandoned with nothing merged" "$(ig feature_abandon 20 "one PR each")" "abandoned prd/20-integration"
git push -q origin :refs/heads/prd/20-integration
assert_eq "deleted after that: still abandoned, never started again" "$(feature_state 20 | jq -r .state):$(go 20)" "abandoned:DISPATCH plan-light 21 & plan-light 22"
assert_eq "…also when asked for by name" "$(ig feature_start 20):$(slice_base 21)" "BLOCKED: prd/20-integration is abandoned:master"
setst '.fail_rules = [{argv_regex: "issues/20/comments", stderr: "gh: Bad Gateway (HTTP 502)"}]'
assert_eq "a record that cannot be read is not 'none'" "$(go 20)" "HANDBACK blocked $W/issues/20 — cannot read the comments of #20"
setst '.fail_rules = []'

# --- a check the default branch requires, which the feature branch does not ---------------------
prd 60; slice 61 60; slice 62 60; ig feature_start 60 >/dev/null; P61=$(ship 61); H61=$(head_of "$P61")
# gate [<check>...]: the verdict with those checks, while the default branch requires `security`.
gate() { checks "$P61" "$@"; ( forge() { if [ "$1" = required_checks ]; then echo '[{"name": "security", "app": null}]'; else bash "$ROOT/scripts/forge.sh" "$@"; fi; }; _route_gate "$P61" "$H61" ready master ); }
assert_eq "it succeeded: ready" "$(gate test:SUCCESS security:SUCCESS)" "ready"
assert_eq "skipped: not ready" "$(gate test:SUCCESS security:SKIPPED)" "blocked — CI unconfirmed at $H61: security: skipped"
assert_eq "neutral: not ready" "$(gate test:SUCCESS security:NEUTRAL)" "blocked — CI unconfirmed at $H61: security: neutral"
assert_eq "another check may be skipped" "$(gate test:SKIPPED security:SUCCESS)" "ready"
assert_match "not reported: not ready" "$(gate test:SUCCESS)" "blocked — CI incomplete at $H61, though PRs into master get security"

# --- a slice reopened while its tree is kept ---------------------------------------------------------
export STENSWF_OWNER_REVIEW=slice
prd 280; slice 281 280; slice 282 280 281; planned 281; echo '{"branch": "impl/281-old"}' > .stenswf/281/manifest.json; rm .stenswf/281/plan-light.md
U=$(opened impl/281-old 281); merged "$U"; forge issue_close 281 completed; sweep 281 >/dev/null
assert_eq "closed and kept: the files are there, the plan counts as none" "$(ls .stenswf/281 | paste -sd, -):$(delivery_state 280 | jq -r '.slices[0].plans')" "manifest.json,spent:none"
forge issue_reopen 281
assert_eq "reopened: planned anew, never the old plan again" "$(go 280)" "DISPATCH plan-light 281"
assert_eq "…nor on its old branch by its record" "$(delivery_recorded_branch 281)" ""
unset STENSWF_OWNER_REVIEW
# abandoned: its plan was written for that branch, so it goes at once, the PRD open or not.
prd 290; slice 291 290; slice 292 290; ig feature_start 290 >/dev/null; planned 291; P291=$(ship 291); merge_api "$P291"; ig feature_close 291 "$P291" >/dev/null; sweep 291 >/dev/null
assert_match "kept while the PRD is under way" "$(ls .stenswf/291 | paste -sd, -)" "plan-light.md,spent"
ig feature_abandon 290 "one PR each" >/dev/null 2>&1
assert_eq "abandoned: archived at once" "$([ -e .stenswf/291 ] && echo live):$(ls .stenswf/.archive | grep -c '^291-')" ":1"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
