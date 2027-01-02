# A repository with a real origin and the harness's stateful fake GitHub
# (harness/bin/gh), for the suites that follow a PRD's feature branch. Source it
# after HERE, WORK and assert.sh; it changes into the clone.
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
