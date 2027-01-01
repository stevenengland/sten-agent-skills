#!/usr/bin/env bash
# A PRD's feature branch (#165): found on origin (scripts/feature.sh), used as
# the slices' target, and driven to one pull request (scripts/integration.sh,
# scripts/route.sh), on a real git origin and the harness's fake GitHub.
#
# Run: bash plugins/stenswf/tests/integration.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
. "$HERE/lib/feature-fixture.sh"
source "$ROOT/scripts/integration.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
go() { STENSWF_ROUTE_ENTRY=${E:-$1} route_next "$@"; }
fstate() { feature_state "$1" 2>&1 | jq -r .state 2>/dev/null; }

# --- the branch: started once, known on origin, never guessed -----------------------
prd 10; slice 11 10; slice 12 10 11; slice 13 10 12
assert_eq "no branch: a slice's PR goes into the default branch" "$(slice_base 11)" "master"
assert_eq "ownerReview=slice: a new PRD ships as before" "$(STENSWF_OWNER_REVIEW=slice go 10)" "DISPATCH plan-light 11"
assert_eq "capstone: a new PRD of several slices starts its branch before anything is planned" "$(go 10)" "START_FEATURE 10"
assert_eq "a bad setting is named, not guessed" "$(STENSWF_OWNER_REVIEW=both go 10)" \
  "HANDBACK blocked $W/issues/10 — stenswf_config: invalid ownerReview 'both'; allowed values: capstone slice"
assert_eq "started on one slice, the driver starts no branch" "$(go 11)" "DISPATCH plan-light 11"
prd 20; slice 21 20
assert_eq "nor for a PRD of one slice" "$(go 20)" "DISPATCH plan-light 21"
slice 22 20; setst '.issues["22"] |= (.state = "closed" | .state_reason = "not_planned")'
assert_eq "a slice closed as not planned does not count" "$(go 20)" "DISPATCH plan-light 21"
_issue 30 Bug "$(printf '<!-- stenswf:v1\ntype: bug-brief\n-->\n')"; slice 31 30; slice 32 30
assert_eq "nor for a bug brief" "$(go 30)" "DISPATCH plan-light 31 & plan-light 32"
assert_eq "nor in PRD scope" "$(STENSWF_PR_SCOPE=prd go 10)" "DISPATCH plan-light 11"

# The starting commit: an explicit baseRef, for planner and shipper alike (#164 C1).
git checkout -q -b groundwork; echo g > src/ground; git add -A; git commit -qm groundwork; git push -q origin groundwork 2>/dev/null; GROUND=$(git rev-parse HEAD); git checkout -q master
assert_eq "feature_start cuts it from stenswf.baseRef" "$(STENSWF_BASE_REF=origin/groundwork ig feature_start 10)" "prd/10-integration $GROUND"
TIP=$(git rev-parse origin/prd/10-integration)
assert_eq "its code is that commit's" "$(git rev-parse "$TIP^{tree}")" "$(git rev-parse "$GROUND^{tree}")"
assert_eq "the checkout is left alone" "$(git branch --show-current):$(git status --porcelain)" "master:"
assert_eq "started again: the same branch, nothing new" "$(ig feature_start 10):$(git rev-parse origin/prd/10-integration)" "prd/10-integration $TIP:$TIP"
source "$ROOT/scripts/base-ref.sh"
assert_eq "the planner reads it" "$(prd_read_ref 11)" "origin/prd/10-integration"
assert_eq "…though baseRef is set: the code it ships onto" "$(STENSWF_BASE_REF=origin/groundwork base_ref "" "$(prd_read_ref 11)")" "$TIP"
assert_eq "the slice's PR goes into it" "$(slice_base 11)" "prd/10-integration"
assert_eq "also when ownerReview is slice by now: the setting decides only how a PRD starts" "$(STENSWF_OWNER_REVIEW=slice slice_base 11)" "prd/10-integration"
assert_eq "its planner comes next" "$(go 10)" "DISPATCH plan-light 11"
planned 11
assert_eq "and its shipper starts there" "$(go 10)" "DISPATCH ship-light 11 @prd/10-integration"
git clone -q "$WORK/origin.git" "$WORK/clone2" 2>/dev/null
assert_eq "another clone finds the same branch" "$(cd "$WORK/clone2" && bash "$ROOT/scripts/feature.sh" slice_base 11)" "prd/10-integration"
assert_eq "PRD scope refuses a PRD that has one" "$(STENSWF_PR_SCOPE=prd go 10)" \
  "HANDBACK stopped $W/issues/10 — #10 ships into prd/10-integration: finish it with prScope=slice"
assert_match "so does a manual shipper in PRD scope" "$(STENSWF_PR_SCOPE=prd prd_target 11 2>&1)" "BLOCKED: PRD #10 ships into prd/10-integration"
mv "$WORK/origin.git" "$WORK/away"
assert_eq "origin unreachable: blocked, never the default branch" "$(slice_base 11 2>&1; echo $?)" $'feature: cannot read whether origin has prd/10-integration\n1'
mv "$WORK/away" "$WORK/origin.git"
git push -q origin master:refs/heads/prd/20-integration 2>/dev/null
assert_eq "a branch of that name nobody started: blocked, naming it" "$(go 20)" \
  "HANDBACK blocked $W/issues/20 — origin has a branch prd/20-integration that the driver did not start for #20: rename or delete it"
assert_eq "…for a manual shipper too" "$(slice_base 21 >/dev/null 2>&1; echo $?)" "1"
git push -q origin :refs/heads/prd/20-integration
git config remote.origin.url git@github.com:somebody/fork.git
assert_eq "origin is another repository than the PRD's: nothing is pushed" "$(_ig_same_repo 20)" \
  "BLOCKED: origin is somebody/fork, but the PRD is in test-owner/stenswf-it"
git config remote.origin.url "$WORK/origin.git"

# --- a slice is integrated, then closed ------------------------------------------------
P11=$(ship 11)
assert_eq "a slice PR into the branch is about its slice" "$(pr_context "${P11##*/}" | jq -c '[.target, .mode, .parent, .in_scope]')" '[11,"slice",10,[11]]'
assert_eq "its slice waits until it merges" "$(blockers_unmet 12 11)" "11"
assert_eq "the pair runs on it like on any slice PR" "$(go 10)" "DISPATCH review-loop+apply-loop $P11 @impl/11-x"
merge_api() { gh api -X PUT "repos/{owner}/{repo}/pulls/${1##*/}/merge" -f sha="$(head_of "$1")" >/dev/null; }
merge_api "$P11"
assert_eq "merging it closes no issue" "$(istate 11)" "open:"
assert_eq "the route has the missed close done first, and ships nothing twice" "$(go 10)" "CLOSE_SLICE 11 $P11"
assert_eq "…also when started on that slice" "$(go 11)" "CLOSE_SLICE 11 $P11"
assert_eq "a manual shipper may go on from the integrated code" "$(blockers_unmet 12 11)" ""
assert_eq "feature_close refuses another PR's claim" "$(ig feature_close 12 "$P11")" \
  "BLOCKED: $P11 is not the merged PR that closes slice #12 on prd/10-integration"
assert_eq "feature_reconcile closes what merged, that slice only" "$(ig feature_reconcile 12):$(istate 11):$(istate 12):$(istate 10)" \
  "closed #11: integrated by $P11:closed:completed:open::open:"
assert_match "naming the PR on the issue" "$(get '.issues["11"].comments[-1].body')" "Integrated into \`prd/10-integration\` by $P11"
assert_eq "run again: nothing, no second comment" "$(ig feature_reconcile 11):$(ig feature_close 11 "$P11"):$(get '.issues["11"].comments | length')" ":#11 is closed already:1"
assert_eq "the next slice is planned on the integrated code" "$(go 10):$(git show "$(prd_read_ref 12)":src/s11)" "DISPATCH plan-light 12:slice 11"
# Crash after the close, before the comment: the next call adds it.
setst '.issues["11"].comments = []'
assert_eq "interrupted between close and comment: recorded once" "$(ig feature_close 11 "$P11"):$(ig feature_close 11 "$P11"):$(get '.issues["11"].comments | length')" \
  "recorded on #11: integrated by $P11:#11 is closed already:1"
# Reopened before its PR merged, and the close fails once: no new decision of the owner.
setst '.issues["11"] |= (.state = "open" | .state_reason = "reopened" | .comments = [])'
assert_match "a failed close leaves no record" "$(forge() { [ "$1" != issue_close ] || return 1; bash "$ROOT/scripts/forge.sh" "$@"; }; feature_close 11 "$P11"):$(get '.issues["11"].comments | length')" "BLOCKED: cannot close #11:0"
assert_eq "…so the next call closes it" "$(go 10):$(ig feature_close 11 "$P11"):$(get '.issues["11"].comments | length')" "CLOSE_SLICE 11 $P11:closed #11: integrated by $P11:1"
forge issue_reopen 11
assert_match "the owner reopened it after that: held, never closed again" "$(go 10 | head -1)" "HANDBACK blocked $W/issues/10 — 1 PR blocked"
assert_match "…in the function too" "$(ig feature_close 11 "$P11")" "BLOCKED: #11 was reopened"
forge issue_close 11 completed
# A PR that still targets the default branch is not taken for the slice's.
planned 12; git fetch -q; git checkout -q -b impl/12-x origin/master; git commit -q --allow-empty -m x; git push -q origin impl/12-x 2>/dev/null; git checkout -q master
P12=$(echo "Closes #12" | forge pr_create impl/12-x master "Slice 12" -)
go 10 >/dev/null; STENSWF_ROUTE_REPORT="$WORK/report" go 10 >/dev/null
assert_match "a slice PR into the default branch beside a feature branch: held, saying what to change" "$(cat "$WORK/report")" \
  "blocked — it targets master, but the PRD ships into prd/10-integration"
setst --arg n "${P12##*/}" '.pulls[$n].state = "closed"'; git push -q origin :impl/12-x; git branch -qD impl/12-x

# --- another PRD waits for the default branch ---------------------------------------------
prd 40; slice 41 40 11; slice 42 40
assert_eq "another PRD's slice blocked by an integrated one: not met" "$(blockers_unmet 41 11)" "11"
assert_eq "the route leaves it waiting and goes on with the rest" "$(ig feature_start 40 >/dev/null; go 40)" "DISPATCH plan-light 42"

# --- in-flight and abandoned PRDs ------------------------------------------------------------
prd 50; slice 51 50; slice 52 50; P51=$(ship 51)
assert_eq "a slice PR into the default branch is open: the PRD goes on as it began" "$(go 50)" "DISPATCH review-loop+apply-loop $P51 @impl/51-x"
owner_merges "$P51"
assert_eq "…and once it merged" "$(istate 51):$(go 50)" "closed:completed:DISPATCH plan-light 52"

git fetch -q origin; KEEP=$(git rev-parse origin/prd/10-integration); git push -q origin :refs/heads/prd/10-integration
assert_match "the branch is gone though a PR merged into it: blocked, never restarted" "$(go 10)" \
  "HANDBACK blocked $W/issues/10 — prd/10-integration is gone from origin, but #"
assert_eq "…nor redirected by a manual shipper" "$(slice_base 12 2>/dev/null; echo "rc $?")" "rc 1"
git push -q origin "$KEEP":refs/heads/prd/10-integration 2>/dev/null
# The branch moved back to its first commit: the marker is there, A's code is not.
git push -qf origin "$TIP":refs/heads/prd/10-integration 2>/dev/null
LOST="prd/10-integration no longer holds #${P11##*/}, merged into it: restore the branch, or abandon it"
assert_eq "the branch was rewound past a merge: blocked, naming the PR, never shipped twice" "$(go 10)" "HANDBACK blocked $W/issues/10 — $LOST"
assert_eq "…nor sent to the default branch by a manual shipper" "$(slice_base 12 2>&1; echo "rc $?")" "feature: $LOST"$'\n'"rc 1"
assert_eq "…nor does its slice let another start" "$(blocker_met "$(forge issue_json 11)" 10 2>/dev/null; echo $?)" "2"
assert_eq "…nor is it closed, or put into a final PR" "$(ig feature_close 11 "$P11"):$(ig feature_reconcile 12):$(ig feature_final 10)" "BLOCKED: $LOST:BLOCKED: $LOST:BLOCKED: $LOST"
assert_match "the owner can still abandon it" "$(feature_state() { bash "$ROOT/scripts/feature.sh" feature_state "$@"; }; forge() { case $1 in issue_reopen|comment) return 1 ;; esac; bash "$ROOT/scripts/forge.sh" "$@"; }; feature_abandon 10 x 2>/dev/null)" "BLOCKED: cannot reopen #11"
git push -q origin "$KEEP":refs/heads/prd/10-integration 2>/dev/null; rm -rf .stenswf/.archive
slice 14 10; setst '.issues["14"] |= (.state = "closed" | .state_reason = "not_planned")'
# PR bodies are mutable: one names an unrelated issue, a slice delivered on its
# own, and one not planned.
raw 4; slice 15 10; planned 4 11 14 15
git fetch -q; git checkout -q -b impl/15-x origin/master; git commit -q --allow-empty -m x; git push -q origin impl/15-x 2>/dev/null; git checkout -q master
P15=$(echo "Closes #15" | forge pr_create impl/15-x master "Slice 15" -); owner_merges "$P15"; forge issue_close 4 completed
setst --arg n "${P11##*/}" '.pulls[$n].body += "\nCloses #4, closes #14, closes #15"'
# A failed archive stops it before the record; the next run finishes, also when
# the dated name is this slice's own.
mkdir -p .stenswf/.archive; echo x > "$WORK/file"; mv .stenswf/.archive "$WORK/arch"; cp "$WORK/file" .stenswf/.archive
assert_eq "a plan that cannot be archived: stopped, nothing recorded" "$(ig feature_abandon 10 x 2>/dev/null):$(istate 11):$(get '.issues["10"].comments | length')" \
  "BLOCKED: cannot archive the plan of #11; run it again:closed:completed:0"
rm .stenswf/.archive; mv "$WORK/arch" .stenswf/.archive; mkdir -p ".stenswf/.archive/11-$(date +%F)"
# Interrupted with #11 open again and its plan still live.
forge issue_reopen 11
assert_eq "abandoned on the owner's word: what is only there opens again, what was not planned stays closed" \
  "$(ig feature_abandon 10 "we go another way" 2>/dev/null):$(istate 11):$(istate 14)" "abandoned prd/10-integration; open again: #11:open:reopened:closed:not_planned"
assert_eq "the interrupted slice's plan is archived beside its earlier one, no other plan is touched" \
  "$(ls -d .stenswf/.archive/11-* | wc -l):$(ls -d .stenswf/{4,11,14,15} 2>/dev/null | sort -V | paste -sd' ' -)" "2:.stenswf/4 .stenswf/14 .stenswf/15"
assert_eq "nothing outside that branch is reopened" "$(istate 4):$(istate 15)" "closed:completed:closed:completed"
assert_eq "its branch is kept, out of use" "$(fstate 10):$(git ls-remote --heads origin prd/10-integration | wc -l)" "abandoned:1"
assert_eq "the slices ship to the default branch" "$(slice_base 11)" "master"
assert_eq "its old plan, written for that branch, is archived: planned afresh, on no old branch" "$(go 10)" "DISPATCH plan-light 11"
planned 11; assert_eq "…and shipped from the default branch" "$(go 10)" "DISPATCH ship-light 11 @master"
assert_eq "abandoning twice does nothing more" "$(ig feature_abandon 10 again)" "prd/10-integration is abandoned already"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
