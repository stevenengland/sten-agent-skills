#!/usr/bin/env bash
# Behavior tests for delivery discovery (scripts/delivery.sh): which slices a
# PRD or bug brief has, where each one stands, and which PR delivers it, read
# once from GitHub (a fake `gh`) and .stenswf/. One definition of each: the
# router, the capstone gates and the driver all read it here (#126 review,
# finding 6). A read that fails fails the whole call: never a partial view.
#
# Run: bash plugins/stenswf/tests/delivery-state.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
DL="$ROOT/scripts/delivery.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/fake-gh.sh"
dl() { bash "$DL" "$@"; }
# st <issue> <jq>: one value of delivery_state <issue>.
st() { dl delivery_state "$1" | jq -c "$2"; }

# PRD 10: 11 (lite, planned), 12 (heavy, blocked by 11 and by 90 of another
# PRD), 13 only in the manifest (triage's one slice is no sub-issue).
prd 10; issue 11 "slice — AFK" true 10; issue 12 "slice — AFK" false 10 "blocked_by: 11 90"
issue 13 "slice — HITL" true 10; issue 90 "slice — AFK" true 80
set_issue 10 '.sub_issues = [12, 11]'
mkdir -p .stenswf/10 .stenswf/11 && echo '{"slices": [13]}' > .stenswf/10/manifest.json && echo plan > .stenswf/11/plan-light.md

# --- membership --------------------------------------------------------------------
assert_eq "members: the sub-issues and the manifest's slices, in issue order" "$(dl delivery_members 10 | paste -sd' ' -)" "11 12 13"
set_issue 11 '.state = "closed" | .state_reason = "completed"'
assert_eq "members open: only the open ones" "$(dl delivery_members 10 open | paste -sd' ' -)" "12 13"
assert_eq "members closed: only the closed ones" "$(dl delivery_members 10 closed | paste -sd' ' -)" "11"
set_issue 11 '.state = "open" | .state_reason = null'
: > "$WORK/sub-issues-fail-once"
assert_eq "members: a sub-issue read that fails fails, naming the parent" "$(dl delivery_members 10 2>&1; echo "rc=$?")" \
  "delivery: cannot read the slices of #10"$'\n'"rc=1"
echo '{"slices": [13' > .stenswf/10/manifest.json
assert_eq "members: a manifest that cannot be read fails, naming it, never only the sub-issues" \
  "$(dl delivery_members 10 2>&1; echo "rc=$?")" "delivery: cannot read the manifest of #10"$'\n'"rc=1"
echo '{"slices": [13]}' > .stenswf/10/manifest.json
prd 20
assert_eq "members: a parent with no slices prints nothing" "$(dl delivery_members 20; echo "rc=$?")" "rc=0"

# --- one observation -----------------------------------------------------------------
assert_eq "the parent: number, type, state" "$(st 10 '.parent | [.number, .type, .state, .state_reason]')" '[10,"prd","open",null]'
assert_eq "each member slice, in issue order" "$(st 10 '[.slices[] | .number]')" '[11,12,13]'
assert_eq "a slice's blockers, plans and eligibility" "$(st 10 '.slices[1] | [.blocked_by, .plans, .lite_eligible]')" '[[11,90],"none",false]'
assert_eq "a planned slice's plans" "$(st 10 '.slices[0].plans')" '"lite"'
assert_eq "an unresolved HITL slice" "$(st 10 '.slices[2].hitl')" '"open"'
assert_eq "a blocker of another PRD is read too, its state only" "$(st 10 '.others')" '[{"number":90,"state":"open","state_reason":null}]'
assert_eq "no PR yet: none" "$(st 10 '[.slices[].pr, .parent.prd_scope_pr, .parent.cleanup_pr]')" '[null,null,null,null,null]'
assert_eq "the default branch" "$(st 10 '.default_branch')" '"master"'

# --- the request a PRD came from ---------------------------------------------------------
# req <front-matter line> [<text after it>]: what PRD 25 says it came from.
req() { prd 25; set_issue 25 ".body = $(printf '<!-- stenswf:v1\ntype: PRD\n%s\n-->\n\n%s\n' "$1" "${2:-}" | jq -Rs .)"; st 25 .parent.request; }
assert_eq "request_ref in the front-matter" "$(req 'request_ref: 4')" "4"
assert_eq "…saved with CRLF" "$(req $'request_ref: 4\r')" "4"
assert_eq "a fenced example is not read" "$(req 'class: capability' $'```\nrequest_ref: 4\n```'):$(req 'class: capability' $'```\n<!-- stenswf:v1\nrequest_ref: 4\n-->\n```')" "null:null"
assert_eq "only a whole, positive issue number" "$(req 'request_ref: 4abc'):$(req 'request_ref: 0'):$(req 'request_ref: 4 5')" "null:null:null"

# --- PR identity -----------------------------------------------------------------------
# A slice PR: the open PR into the default branch that closes the slice.
H=5a11aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
slicepr 111 11 "$H"
assert_eq "a slice's own PR: number, url, branch, head, base" "$(st 10 '.slices[0].pr | [.number, .url, .branch, .head, .base]')" \
  "[111,\"https://github.com/o/r/pull/111\",\"impl/11-x\",\"$H\",\"master\"]"
jq '.pulls["111"].baseRefName = "impl/12-x"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "a PR into another branch is no slice PR (no stacking)" "$(st 10 '.slices[0].pr')" "null"
jq '.pulls["111"].baseRefName = "master"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
slicepr 112 11 "$H"
assert_eq "several open PRs for one slice: none chosen, both named" "$(st 10 '.slices[0] | [.pr, .several_prs]')" \
  '[null,["https://github.com/o/r/pull/111","https://github.com/o/r/pull/112"]]'
dropr 112
jq '.pulls["111"].closingIssuesReferences = []' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "a PR on the slice's branch that does not close it: named, not its PR" "$(st 10 '.slices[0] | [.pr, .unlinked_pr]')" \
  '[null,"https://github.com/o/r/pull/111"]'
slicepr 111 11 "$H"
# The PRD-scope PR: prd_target's, an impl/<PRD>-* PR into the default branch
# that closes the PRD or one of its slices.
jq '.pulls["150"] = {number: 150, url: "https://github.com/o/r/pull/150", state: "OPEN", headRefName: "impl/10-dark-mode",
  baseRefName: "master", headRefOid: "5c00000000000000000000000000000000000000", closingIssuesReferences: [{number: 12}]}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "the PRD-scope PR" "$(st 10 '.parent.prd_scope_pr | [.number, .branch]')" '[150,"impl/10-dark-mode"]'
jq '.pulls["151"] = (.pulls["150"] | .number = 151 | .url = "https://github.com/o/r/pull/151" | .headRefName = "impl/10-again")' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "several PRD-scope PRs: none chosen, both named" "$(st 10 '.parent | [.prd_scope_pr, .several_prd_scope_prs]')" \
  '[null,["https://github.com/o/r/pull/150","https://github.com/o/r/pull/151"]]'
dropr 150; dropr 151
# The cleanup PR: the open prd/<N>-cleanup PR that closes the parent.
jq '.pulls["160"] = {number: 160, url: "https://github.com/o/r/pull/160", state: "OPEN", headRefName: "prd/10-cleanup",
  baseRefName: "master", headRefOid: "5d00000000000000000000000000000000000000", closingIssuesReferences: [{number: 10}]}' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "the cleanup PR" "$(st 10 '.parent.cleanup_pr | [.number, .branch]')" '[160,"prd/10-cleanup"]'
jq '.pulls["160"].headRefName = "fix/10-other"' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "another PR that closes the parent is no cleanup PR" "$(st 10 '.parent.cleanup_pr')" "null"
dropr 160
# The merged PR that closed a slice: the delivery claim needs it; closed as
# completed by hand has none.
dropr 111; mergedpr 211 11 5e11eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
assert_eq "a slice a merged PR closed: that PR, its merge commit and time" "$(st 10 '.slices[0] | [.state, .state_reason, .merged_by]')" \
  '["closed","completed",{"number":211,"url":"https://github.com/o/r/pull/211","merge_sha":"5e11eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","merged_at":"2026-06-01T00:00:00Z"}]'
set_issue 13 '.state = "closed" | .state_reason = "completed"'
assert_eq "a slice closed as completed by hand: no merged PR" "$(st 10 '.slices[2].merged_by')" "null"
set_issue 13 '.state = "open" | .state_reason = null'

# --- the branch a slice ships on --------------------------------------------------------
# The branch its manifest records, else its open PR's head branch, else the
# one impl/<slice>-* branch an earlier run left; none for a new slice.
issue 17 "slice — AFK" true 10; set_issue 10 '.sub_issues = [12, 11, 17]'
git commit -q --allow-empty -m init 2>/dev/null
assert_eq "a new slice: no branch" "$(st 10 '.slices[] | select(.number == 17) | .branch')" "null"
git branch impl/17-left
assert_eq "a branch an earlier run left" "$(st 10 '.slices[] | select(.number == 17) | .branch')" '"impl/17-left"'
slicepr 117 17 "$H"
assert_eq "its open PR's head branch before a left one" "$(st 10 '.slices[] | select(.number == 17) | .branch')" '"impl/17-x"'
mkdir -p .stenswf/17 && echo '{"branch": "impl/17-recorded"}' > .stenswf/17/manifest.json
assert_eq "the branch its manifest records, first" "$(st 10 '.slices[] | select(.number == 17) | .branch')" '"impl/17-recorded"'
rm -rf .stenswf/17; dropr 117; git branch -D -q impl/17-left; set_issue 10 '.sub_issues = [12, 11]'
assert_eq "no cleanup branch yet" "$(st 10 '.parent.cleanup_branch')" "null"
git branch prd/10-cleanup
assert_eq "a cleanup branch an earlier apply left" "$(st 10 '.parent.cleanup_branch')" '"prd/10-cleanup"'
git branch -D -q prd/10-cleanup

# --- a slice's view ----------------------------------------------------------------------
issue 14 "slice — AFK" true 10
assert_eq "from a slice: its parent, every member, and the slice itself" "$(st 14 '[.parent.number, [.slices[] | [.number, .member]]]')" \
  '[10,[[11,true],[12,true],[13,true],[14,false]]]'
issue 15 "slice — AFK" true 10; set_issue 15 '.body |= sub("prd_ref: 10\n"; "") | del(.parent_issue_url)'
assert_eq "a slice with no PRD: itself alone" "$(st 15 '[.parent, [.slices[].number]]')" '[null,[15]]'
issue 16 "slice — AFK" true 10 "disqualifier: hitl-cat3"
assert_eq "invalid HITL front-matter is said so" "$(st 16 '.slices[] | select(.number == 16) | .hitl' 2>/dev/null)" '"invalid"'
STENSWF_SKILL=coordinate STENSWF_ISSUE=10 dl delivery_state 16 >/dev/null 2>&1
assert_eq "and logged on that slice, under the caller's skill" \
  "$(tail -qn1 .stenswf/_feedback/*.jsonl 2>/dev/null | jq -c '[.skill, .issue, .summary]')" \
  '["coordinate",16,"hitl contract violated on #16"]'

# --- a read that fails fails the whole call --------------------------------------------------
fails() { local out; out=$(dl delivery_state "$1" 2>&1 >/dev/null); printf '%s rc=%s' "$out" "$?"; }
: > "$WORK/sub-issues-fail-once"
assert_eq "the slices cannot be read: fails, naming the parent" "$(fails 10)" "delivery: cannot read the slices of #10 rc=1"
echo '{"slices": [13, 999]}' > .stenswf/10/manifest.json
assert_eq "a slice cannot be read: fails, naming it" "$(fails 10)" "delivery: cannot read slice #999 rc=1"
echo '{"slices": [13]}' > .stenswf/10/manifest.json
echo 90 > "$WORK/fail-state"
assert_eq "a blocker's state cannot be read: fails" "$(fails 10)" "delivery: cannot read #90 rc=1"
rm "$WORK/fail-state"
printf '#!/usr/bin/env bash\ncase "$1 $2" in "api --paginate") case "$3" in */pulls?*) echo "HTTP 502" >&2; exit 1 ;; esac ;; esac\nexec %s "$@"\n' "$WORK/bin/gh" > "$WORK/gh-prfail"
mkdir -p "$WORK/prfail" && cp "$WORK/gh-prfail" "$WORK/prfail/gh" && chmod +x "$WORK/prfail/gh"
assert_eq "the open PRs cannot be read: fails" "$(PATH="$WORK/prfail:$PATH" fails 10)" "delivery: cannot read the open PRs rc=1"
assert_eq "an issue that cannot be read: fails" "$(fails 998)" "delivery: cannot read #998 rc=1"
# The merged-PR lookup fails on its own, after the open PRs were read.
printf '#!/usr/bin/env bash\ncase "$*" in *search/issues*) echo "HTTP 502" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$WORK/bin/gh" > "$WORK/prfail/gh"
assert_eq "the merged PRs of a closed slice cannot be read: fails, naming it" "$(PATH="$WORK/prfail:$PATH" fails 10)" \
  "delivery: cannot read the merged PRs of #11 rc=1"
# A list that may be cut short is never read as complete.
cp "$GH" "$WORK/gh.saved"
jq '.pulls += ([range(1000; 1200)] | map({key: tostring, value: {number: ., url: "https://github.com/o/r/pull/\(.)", state: "OPEN",
  headRefName: "x/\(.)", baseRefName: "master", headRefOid: "5b", closingIssuesReferences: []}}) | from_entries)' \
  "$WORK/gh.saved" > "$GH"
jq '.pulls["1199"].closingIssuesReferences = [{number: 12}]' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "more than 200 open PRs are read whole: the last one still counts" \
  "$(st 10 '.slices[] | select(.number == 12) | (.pr.number // .several_prs)' | grep -c 1199)" "1"
jq '.pulls += ([range(1000; 1100)] | map({key: tostring, value: {number: ., url: "https://github.com/o/r/pull/\(.)", state: "MERGED",
  headRefName: "x/\(.)", baseRefName: "master", headRefOid: "5b", mergeCommit: {oid: "5b"}, closingIssuesReferences: [{number: 5}]}}) | from_entries)
  | del(.pulls["211"])' "$WORK/gh.saved" > "$GH"
assert_eq "a full page of merged PRs with none closing the slice: fails, never 'no merged PR'" "$(fails 10)" \
  "delivery: cannot tell which merged PR closed #11: the search found 100 or more rc=1"
jq '.pulls["1050"].closingIssuesReferences = [{number: 11}]' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "a full page that holds the slice's PR: found" "$(st 10 '.slices[0].merged_by.number')" "1050"
cp "$WORK/gh.saved" "$GH"

# --- capstone freshness (#126 review, finding 3) --------------------------------------
# The capstone review counts only when it covers what was delivered: for this
# PRD, from its prd_base_sha, and reviewed at a commit that holds every
# merged slice PR's merge commit. Real commits stand in for the merges.
git commit -q --allow-empty -m base; BASE=$(git rev-parse HEAD)
git commit -q --allow-empty -m "merge #31"; M1=$(git rev-parse HEAD)
git commit -q --allow-empty -m later; R1=$(git rev-parse HEAD)
git commit -q --allow-empty -m "merge #32"; M2=$(git rev-parse HEAD)
git commit -q --allow-empty -m tip; R2=$(git rev-parse HEAD)
prd 30; set_issue 30 ".body |= sub(\"class: capability\"; \"class: capability\\nprd_base_sha: $BASE\")"
issue 31 "slice — AFK" true 30; issue 32 "slice — AFK" true 30; issue 33 "slice — AFK" true 30
set_issue 30 '.sub_issues = [31, 32, 33]'
mergedpr 331 31 "$M1"; mergedpr 332 32 "$M2"; set_issue 33 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "the parent's prd_base_sha is part of the observation" "$(st 30 '.parent.prd_base_sha')" "\"$BASE\""
XML="$WORK/prd-review.xml"
review() { printf '<prd-review for="#%s" reviewed-at="%s" base="%s">\n<counts>critical: 0 | high: 0 | medium: 0 | low: 0</counts>\n</prd-review>\n' "$1" "$2" "$3" > "$XML"; }
fresh() { dl capstone_fresh 30 "$XML" 2>&1; echo "rc=$?"; }
review 30 "$R2" "$BASE"
assert_eq "reviewed at a commit holding every merged slice PR: fresh" "$(fresh)" "rc=0"
assert_eq "the router's observation can be passed in, unread again" "$(dl capstone_fresh 30 "$XML" "$(dl delivery_state 30)"; echo "rc=$?")" "rc=0"
review 30 "$R1" "$BASE"
assert_eq "reviewed before a slice PR merged: stale, naming it" "$(fresh)" \
  "capstone review is stale: #32's PR #332 merged after it"$'\n'"rc=1"
review 31 "$R2" "$BASE"
assert_eq "a review of another issue: stale" "$(fresh)" "capstone review is stale: it reviews #31, not #30"$'\n'"rc=1"
review 30 "$R2" "$M1"
assert_eq "a review from another base: stale" "$(fresh)" "capstone review is stale: its base is not #30's prd_base_sha"$'\n'"rc=1"
mergedpr 332 32 5f00000000000000000000000000000000000000; review 30 "$R2" "$BASE"
assert_eq "a merge commit this clone does not hold: stale, never assumed covered" "$(fresh)" \
  "capstone review is stale: #32's PR #332 merged after it"$'\n'"rc=1"
rm -f "$XML"
assert_eq "no review on disk: stale" "$(fresh)" "capstone review is stale: there is none"$'\n'"rc=1"

# --- capstone_due: who gets the capstone (#130) ----------------------------------------
# A PRD always; a bug brief by evidence, never by count: yes when a delivered
# slice's PR lacks thermo, no when every one lists it or none delivered.
due() { dl capstone_due "$@" 2>&1; echo "rc=$?"; }
assert_eq "a PRD gets the capstone" "$(due 30)" "yes"$'\n'"rc=0"
prd 45 bug-brief; issue 46 "slice — AFK" true 45; set_issue 45 '.sub_issues = [46]'
assert_eq "a bug brief with nothing delivered: none" "$(due 45)" "no"$'\n'"rc=0"
mergedpr 460 46 5e46eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
assert_eq "its one slice's PR has no marker: the capstone" "$(due 45)" "yes"$'\n'"rc=0"
marked 460 "deepening rubric thermo"
assert_eq "its one slice's PR ran thermo: none" "$(due 45)" "no"$'\n'"rc=0"
issue 47 "slice — AFK" true 45; set_issue 45 '.sub_issues = [46, 47]'
mergedpr 470 47 5e47eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee; marked 470 "thermo"
assert_eq "two slices, both PRs ran thermo: none, whatever the count" "$(due 45)" "no"$'\n'"rc=0"
marked 470 "deepening rubric"
assert_eq "one PR deferred thermo: the capstone" "$(due 45)" "yes"$'\n'"rc=0"
set_issue 47 '.state = "closed" | .state_reason = "not_planned"'
marked 460 "deepening rubric"
assert_eq "A deferred thermo while B was open, B closed as not planned: the capstone" "$(due 45)" "yes"$'\n'"rc=0"
marked 460 "deepening rubric thermo"
touch "$WORK/comments-fail"
assert_eq "a marker that cannot be read: the capstone, never a failure" "$(dl capstone_due 45 2>/dev/null; echo "rc=$?")" "yes"$'\n'"rc=0"
rm -f "$WORK/comments-fail"
assert_eq "the same from the router's observation" "$(dl capstone_due 45 "$(dl delivery_state 45)")" "no"
# capstone_started (#137 review): a bug brief that entered the capstone stays
# in it until its review is consumed, whatever its markers read now.
started() { dl capstone_started 45 "$@" 2>&1; echo "rc=$?"; }
assert_eq "capstone_started: no capstone review, run or cleanup PR: no" "$(started)" "no"$'\n'"rc=0"
mkdir -p .stenswf/45/review
printf '<prd-review for="#44" reviewed-at="%s" base="%s">\n</prd-review>\n' "$R2" "$BASE" > .stenswf/45/review/prd-review.xml
assert_eq "capstone_started: a review of another issue on its path: no" "$(started)" "no"$'\n'"rc=0"
printf 'no review tag here\n' > .stenswf/45/review/prd-review.xml
assert_eq "capstone_started: a readable review file without the tag: no" "$(started)" "no"$'\n'"rc=0"
rm .stenswf/45/review/prd-review.xml; mkdir .stenswf/45/review/prd-review.xml   # grep exits 2 for every user, root included
assert_eq "capstone_started: a capstone review that cannot be read fails, never no" "$(started)" \
  "delivery: cannot read the capstone review of #45"$'\n'"rc=1"
assert_eq "capstone_due: the same failure, never a mode" "$(due 45)" \
  "delivery: cannot read the capstone review of #45"$'\n'"rc=1"
rmdir .stenswf/45/review/prd-review.xml
printf '<prd-review for="#45" reviewed-at="%s" base="%s">\n</prd-review>\n' "$R2" "$BASE" > .stenswf/45/review/prd-review.xml
assert_eq "capstone_started: its capstone review on disk: yes" "$(started)" "yes"$'\n'"rc=0"
assert_eq "…and from the router's observation" "$(started "$(dl delivery_state 45)")" "yes"$'\n'"rc=0"
assert_eq "capstone_due: every marker reads thermo, but the capstone started: still the capstone" "$(due 45)" "yes"$'\n'"rc=0"
set_issue 45 '.state = "closed" | .state_reason = "completed"'
assert_eq "capstone_started: the brief closed (DONE:): consumed, no" "$(started)" "no"$'\n'"rc=0"
set_issue 45 '.state = "open" | .state_reason = null'
rm -rf .stenswf/45/review
mkdir -p .stenswf/_runs/apply-20261220T000000Z; printf '# Run x\n\nphase: phase1\nissue: 45\n' > .stenswf/_runs/apply-20261220T000000Z/state.md
assert_eq "capstone_started: an open run on it without its review: nothing to preserve, no" "$(started)" "no"$'\n'"rc=0"
rm -rf .stenswf/_runs/apply-20261220T000000Z
jq '.pulls["4599"] = {number: 4599, url: "https://github.com/o/r/pull/4599", state: "OPEN", headRefName: "prd/45-cleanup",
  baseRefName: "master", headRefOid: "5c45", closingIssuesReferences: [{number: 45}], comments: [], checks: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "capstone_started: its open cleanup PR: yes" "$(started)" "yes"$'\n'"rc=0"
jq 'del(.pulls["4599"])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "capstone_started: none of them again: no" "$(started)" "no"$'\n'"rc=0"
set_issue 46 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "every slice closed as not planned: nothing delivered, none" "$(due 45)" "no"$'\n'"rc=0"
# delivery_eligible: the one selection, which delivery_count, review-loop's
# and a slice review's thermo placement and the bug-brief skills read. A slice only the manifest lists counts like a sub-issue.
prd 40 bug-brief; issue 41 "slice — AFK" true 40; issue 42 "slice — AFK" true 40; set_issue 40 '.sub_issues = [41, 42]'
set_issue 42 '.state = "closed" | .state_reason = "completed"'
mkdir -p .stenswf/40 && echo '{"slices": [44]}' > .stenswf/40/manifest.json
issue 44 "slice — AFK" true 40
assert_eq "delivery_eligible lists the open and completed members, the manifest's included" \
  "$(dl delivery_eligible 40 | paste -sd, -)" "41 open,42 closed,44 open"
assert_eq "and the same from the router's observation" "$(dl delivery_eligible 40 "$(dl delivery_state 40)" | paste -sd, -)" "41 open,42 closed,44 open"
set_issue 44 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "a slice closed as not planned is not eligible" "$(dl delivery_eligible 40 | paste -sd, -)" "41 open,42 closed"
rm -rf .stenswf/40
# thermo_waits: the one "does thermo wait for the capstone?" rule, which
# review-loop's specialists_due and a slice review both read.
tw() { STENSWF_PR_SCOPE=$1 dl thermo_waits "${@:2}" 2>&1; }
assert_eq "thermo_waits: two slices, slice scope: it waits" "$(tw slice 40 no)" "yes"
assert_eq "thermo_waits: a review that closes the parent is the end" "$(tw slice 40 yes)" "no"
assert_eq "thermo_waits: PRD scope routes no capstone" "$(tw prd 40 no)" "no"
assert_eq "thermo_waits: no parent" "$(tw slice "" no)" "no"
# delivery_count: the one counting rule, which a slice review's thermo gate reads too.
assert_eq "delivery_count counts the open and the completed slices" "$(dl delivery_count 40)" "2"
assert_eq "and the same from the router's observation" "$(dl delivery_count 40 "$(dl delivery_state 40)")" "2"
set_issue 42 '.state = "closed" | .state_reason = "not_planned"'
assert_eq "delivery_count leaves out a slice closed as not planned" "$(dl delivery_count 40)" "1"
set_issue 42 '.state = "closed" | .state_reason = "completed"'
mkdir -p .stenswf/40 && echo '{"slices": [43]}' > .stenswf/40/manifest.json
assert_eq "a slice that cannot be read fails, naming it" "$(due 40)" "delivery: cannot read slice #43"$'\n'"rc=1"
assert_eq "delivery_count fails the same way" "$(dl delivery_count 40 2>&1; echo "rc=$?")" \
  "delivery: cannot read slice #43"$'\n'"rc=1"
rm -rf .stenswf/40
assert_eq "a slice is no parent: fails, naming it" "$(due 41)" "delivery: #41 is neither a PRD nor a bug brief"$'\n'"rc=1"

# --- wiring: every membership reader uses delivery_members ---------------------------------
for f in skills/review/prd.md skills/apply/prd.md skills/review/bug-brief.md skills/apply/bug-brief.md skills/apply/decisions-excerpt.md; do
  body=$(cat "$ROOT/$f")
  assert_nomatch "$f searches no issue bodies for its slices" "$body" 'in:body \"Parent PRD\"'
  assert_match "$f reads its slices with delivery_members" "$body" "bash \"{plugin}/scripts/delivery.sh\" delivery_members"
done
assert_match "the router reads delivery state" "$(cat "$ROOT/scripts/route.sh")" "delivery_state"
# The capstone review reads merged code, pinned: never the checkout's HEAD.
RP=$(cat "$ROOT/skills/review/prd.md")
assert_match "review PRD mode pins a freshly fetched default branch" "$RP" 'REVIEW_SHA=$(bash "{plugin}/scripts/base-ref.sh" integration_base --fetch)'
assert_match "and diffs the delivered code up to it" "$RP" 'git diff "$PRD_BASE..$REVIEW_SHA"'
assert_match "and records it as reviewed-at" "$RP" 'reviewed-at="<REVIEW_SHA>"'
assert_nomatch "never the checkout's HEAD" "$RP" 'PRD_BASE..HEAD'
assert_match "its proofs run at that SHA" "$RP" 'REVIEWED_SHA=$REVIEW_SHA'

# jq 1.6 rejects a keyword as a variable name ($def, $label); jq 1.7 accepts it, so
# no run there shows it. Every jq variable is bound by one of these forms.
KW='(def|as|if|then|else|elif|end|and|or|reduce|foreach|try|catch|label|break|import|include|module)'
assert_eq "no jq variable is named after a jq keyword" "$(grep -rnE \
  -e "--(arg|argjson|slurpfile|rawfile|argfile)[[:space:]]+[\"']?$KW\\b" \
  -e "\\b(as|label)[[:space:]]+([[{][^|]*)?\\\$$KW\\b" \
  -e "\\bdef[[:space:]]+[A-Za-z_0-9]+\\(([^)]*;)?[[:space:]]*\\\$?$KW[[:space:]]*[;)]" \
  "$ROOT")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
