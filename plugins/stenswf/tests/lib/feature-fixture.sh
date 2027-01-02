# A repository with a real origin and the harness's stateful fake GitHub
# (harness/bin/gh), for the suites that follow a PRD's feature branch. Source it
# after HERE, ROOT, WORK and assert.sh; it changes into the clone and sources
# scripts/integration.sh, the code under test.
#
# The helpers play the people and workers around the code under test: `prd` and
# `slice` create issues, `ship` is a shipper, `converge` the loop pair, `owner`
# runs a command as the repository's owner.
GHB="$HERE/harness/bin"; PATH="$GHB:$PATH"
. "$HERE/harness/lib.sh"
export GH_FAKE_STATE="$WORK/gh-state" GH_FAKE_LOG="$WORK/gh.log" GH_FAKE_ORIGIN="$WORK/origin.git" GH_FAKE_CLONE="$WORK/repo"
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = t\n\temail = t@test.invalid\n[init]\n\tdefaultBranch = master\n[advice]\n\tdetachedHead = false\n' > "$GIT_CONFIG_GLOBAL"
export STENSWF_MERGEABLE_WAIT=0 STENSWF_CHECKS_WAIT=0 STENSWF_CHECKS_INTERVAL=0
mkdir -p "$GH_FAKE_STATE"; S="$GH_FAKE_STATE/state.json"; : > "$GH_FAKE_LOG"
git init -q --bare "$WORK/origin.git"; it_post_receive "$WORK/origin.git" "$GHB/gh"
git init -q "$WORK/repo"; cd "$WORK/repo" || exit 1
git remote add origin "$WORK/origin.git"; echo .stenswf/ >> .git/info/exclude
mkdir src; echo base > src/base; git add -A; git commit -qm init; git push -q -u origin master 2>/dev/null; git remote set-head origin master
jq -n '{repo: {owner: "test-owner", name: "stenswf-it", default_branch: "master", review_required: false}, viewer: "test-owner",
  next_number: 900, next_id: 5000, checks_default: [], checks_by_sha: {}, issues: {}, pulls: {}}' > "$S"
W=https://github.com/test-owner/stenswf-it
setst() { jq "$@" "$S" > "$S.t" && mv "$S.t" "$S"; }
get() { jq -r "$1" "$S"; }
istate() { get ".issues[\"$1\"] | .state + \":\" + (.state_reason // \"\")"; }
_issue() { setst --arg n "$1" --arg t "$2" --arg b "$3" --argjson p "${4:-null}" '.issues[$n] = {number: ($n | tonumber), title: $t, body: $b, state: "open",
    state_reason: null, labels: [], assignees: [], author: "test-owner", created_at: "2026-01-01T00:00:00Z", updated_at: "2026-01-01T00:00:00Z", closed_at: null,
    comments: [], parent: $p, sub_issues: []} | if $p then .issues[$p | tostring].sub_issues += [$n | tonumber] else . end'; }
# prd <n> [<extra front-matter line>]; raw <n>; slice <n> <prd> [<blocked_by>]
prd() { _issue "$1" "Dark mode" "$(printf '<!-- stenswf:v1\ntype: PRD\nclass: capability\nprd_base_sha: %s\n%s-->\n\n## Problem Statement\n' "$(git rev-parse origin/master)" "${2:+$2$'\n'}")"; }
raw() { _issue "$1" "A request" "please"; }
slice() { _issue "$1" "Slice $1" "$(printf '<!-- stenswf:v1\ntype: slice — AFK\nlite_eligible: true\nprd_ref: %s\nblocked_by: %s\n-->\n\n## Acceptance criteria\n\n- [ ] (behavior) it works.\n' "$2" "${3:-}")" "$2"; }
planned() { local n; for n; do mkdir -p ".stenswf/$n"; echo plan > ".stenswf/$n/plan-light.md"; done; }
# ship <slice> [<file> [<text>]]: what a shipper does, from the branch the
# contract names to an open PR; prints the PR's URL.
ship() {
  local n=$1 base
  base=$(slice_base "$n") || return 1
  git fetch -q origin && git checkout -q -b "impl/$n-x" "origin/$base" && echo "${3:-slice $n}" > "src/${2:-s$n}" && git add -A \
    && git commit -qm "feat: slice $n" && git push -q origin "impl/$n-x" 2>/dev/null \
    && printf 'Closes #%s\n' "$n" | forge pr_create "impl/$n-x" "$base" "Slice $n" -
  git checkout -q master
}
head_of() { forge pr_get headRefOid "$1"; }
converge() { signal_convergence --no-approve "${1##*/}" "reviewer loop: nothing more to say" "$(head_of "$1")" >/dev/null; }
owner() { GH_FAKE_USER=test-owner "$@"; }
# checks <pr-url> [<name>:<STATE>[:req]...]: what CI reports at the PR's head.
checks() {
  local sha c; sha=$(head_of "$1"); shift
  c=$(for x in "$@"; do IFS=: read -r n s r <<<"$x"; jq -nc --arg n "$n" --arg s "$s" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -sc .)
  setst --arg h "$sha" --argjson c "$c" '.checks_by_sha[$h] = $c'
}
# thread <pr-url> <text> [<reply>...]: a review thread on the PR, with replies.
thread() {
  local pr=${1##*/} id r; id=$(get .next_id)
  setst --arg n "$pr" --argjson id "$id" --arg b "$2" '.next_id += 10 | .pulls[$n].threads += [{id: "PRRT_\($id)", path: "src/base", line: 1, review_id: 1,
    commit_id: "x", is_resolved: false, resolved_by: null, comments: [{id: $id, author: "test-owner", body: $b, created_at: "2026-01-02T00:00:00Z"}]}]'
  shift 2; for r; do add_reply "$id" "$r" >/dev/null; done
}
resolve_all() { setst --arg n "${1##*/}" '.pulls[$n].threads |= ((. // []) | map(.is_resolved = true))'; }
# The owner merges: only this reaches the default branch.
owner_merges() {
  local o; o=$(mktemp -d)
  cp "$HERE/harness/merge.sh" "$HERE/harness/lib.sh" "$o/"; mkdir "$o/bin"; ln -s "$GHB/gh" "$o/bin/gh"
  git -C "$GH_FAKE_ORIGIN" config user.name t; git -C "$GH_FAKE_ORIGIN" config user.email t@t
  bash "$o/merge.sh" "${1##*/}" >/dev/null; local rc=$?; rm -rf "$o"; return "$rc"
}
# land <file> [<text>]: somebody else's commit on the default branch.
land() {
  git fetch -q origin; git checkout -q --detach origin/master && echo "${2:-other}" > "src/$1" && git add -A && git commit -qm "chore: $1" \
    && git push -q origin HEAD:master 2>/dev/null; git checkout -q master
}

# --- the code under test, and what several suites do with it ---------------------------
source "$ROOT/scripts/integration.sh"
RR="$ROOT/scripts/run-record.sh"
ig() { bash "$ROOT/scripts/integration.sh" "$@"; }
# go <issue> [...]: the route's next action, its report in $WORK/report; E names another entry.
go() { STENSWF_ROUTE_ENTRY=${E:-$1} STENSWF_ROUTE_REPORT="$WORK/report" route_next "$@"; }
merge_api() { gh api -X PUT "repos/{owner}/{repo}/pulls/${1##*/}/merge" -f sha="$(head_of "$1")" >/dev/null; }
# integrated <slice>...: each ships, merges into the feature branch and is closed there.
integrated() { local s p; for s; do p=$(ship "$s"); merge_api "$p"; ig feature_close "$s" "$p" >/dev/null; done; git fetch -q origin; }
# opened <branch> <issue>: an open PR into the default branch that closes it.
opened() { git checkout -q -b "$1" origin/master; git commit -q --allow-empty -m x; git push -q origin "$1" 2>/dev/null; git checkout -q master
  echo "Closes #$2" | forge pr_create "$1" master "T" -; }
# merged <pr-url>: the owner merged it into the default branch.
merged() { setst --arg n "${1##*/}" '.pulls[$n] |= (.state = "merged" | .merged_at = "2026-06-01T00:00:00Z" | .merge_commit_sha = .head_sha)'; }
issue_closed() { setst --arg n "$1" '.issues[$n] |= (.state = "closed" | .state_reason = "completed")'; }
# front <issue> <jq>: changes the issue's body.
front() { setst --arg n "$1" ".issues[\$n].body |= ($2)"; }
# asks <issue> <skill>: that worker stopped right after it opened a question there,
# $C, in run $ASKS; answered: the owner answers $C.
asks() { ASKS=$(bash "$RR" run_start "$2"); C=$(bash "$RR" checkpoint_open "$ASKS" "Drop the clause?" "$1"); }
answered() { bash "$RR" checkpoint_answer "$C" yes >/dev/null; }
# holds <name> <entry> <pr-url> <head-branch> <asked-on> <hand-back's issue>: such a
# question, until its answer, stops the merge hand-back.
holds() {
  local m="HANDBACK merge $3 — no checks reported at $(head_of "$3")"
  assert_eq "$1: converged" "$(go "$2")" "$m"
  asks "$5" apply-loop
  assert_eq "$1: a question still open, the pair resumes there" "$(go "$2")" "DISPATCH review-loop+apply-loop $3 @$4"
  assert_eq "$1: …unattended, it holds" "$(STENSWF_UNATTENDED=1 go "$2")" "HANDBACK parked $W/issues/$6 — waiting on the owner: $C open on $W/issues/$5"
  mv ".stenswf/_runs/$ASKS/state.md" "$WORK/state.md"
  assert_match "$1: …a run record that cannot be read holds" "$(go "$2")" "HANDBACK blocked $3 — cannot read the workers' runs"
  mv "$WORK/state.md" ".stenswf/_runs/$ASKS/state.md"
  answered; assert_eq "$1: …answered, the owner's to merge" "$(go "$2")" "$m"
}
# redone <n>: a tree of <n> whose review is applied, its issue closed; sweep <n>: what
# the archive sweep says about it.
redone() { mkdir -p ".stenswf/$1/review"; echo x > ".stenswf/$1/review/slice.md"; touch -d 2026-01-01 ".stenswf/$1/review/slice.md"; echo '{"entries": [{"status": "applied"}]}' > ".stenswf/$1/apply-state.json"
  [ "$(istate "$1")" = closed:completed ] || forge issue_close "$1" completed; }
sweep() { bash "$ROOT/scripts/archive-closed.sh" 2>&1 | grep "#$1\b"; }

# ready_pr: PRD 10 with its feature branch FB; #11 has a reviewed PR, P11 at H11, that
# the driver may merge, #12 is planned and independent, #13 waits for #11.
ready_pr() {
  FB=prd/10-integration
  prd 10; slice 11 10; slice 12 10; slice 13 10 11; ig feature_start 10 >/dev/null; planned 11 12
  P11=$(ship 11); converge "$P11"; H11=$(head_of "$P11")
}
# held <name> <verdict>: #11 is not merged, #12 goes on; the function refuses too.
held() {
  assert_eq "$1: the slice is held, independent work goes on" "$(go 10)" "DISPATCH ship-light 12 @$FB"
  local out; out=$(ig feature_merge "$P11" "$H11" "$FB"); assert_match "$1: feature_merge refuses, saying why" "$out" "BLOCKED: $2"
  assert_eq "$1: nothing was merged" "$(forge pr_get state "$P11"):$(istate 11)" "OPEN:open:"
}
# old_pr <i> [<check>...]: a PR that the owner merged into the default branch, which
# did not move meanwhile; its URL is O.
old_pr() {
  local i=$1; shift
  git checkout -q -b "old/$i" origin/master; echo "$i" > "src/old$i"; git add -A; git commit -qm "old $i"; git push -q origin "old/$i" 2>/dev/null; git checkout -q master
  O=$(echo old | forge pr_create "old/$i" master "old $i" -); checks "$O" "$@"; owner_merges "$O"; git fetch -q origin
}
