#!/usr/bin/env bash
# Build a throwaway acceptance fixture for the "clean up .stenswf/ folders of
# closed issues" feature: its own bare remote (a clone of this harness's
# origin.git, master = <sha>), its own clone with a .stenswf/ tree, and its
# own fake GitHub state and log. Never the live gh-state, log or repo/.
#   fixtures.sh [--outage] <dest> <sha>
# --outage adds a fail rule that makes every gh call fail (total outage).
# Prints the env line to use it on stdout (eval-able; it sources this
# harness's env.sh first, so gh is the fake); the rest goes to stderr.
# The fake also finds the fixture state by itself from the clone's local
# stenswf-it.* config, so a call from the fixture clone without the env
# still lands in the fixture.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$IT/lib.sh"
outage=0
[ "${1:-}" != --outage ] || { outage=1; shift; }
[ $# -eq 2 ] || { echo "usage: fixtures.sh [--outage] <dest> <sha>" >&2; exit 2; }
dest=$1
if [ -e "$dest" ] && { [ ! -d "$dest" ] || [ -n "$(ls -A -- "$dest")" ]; }; then
  echo "refusing: $dest exists and is not an empty directory" >&2; exit 1
fi
sha=$(git --git-dir="$IT/origin.git" rev-parse --verify "$2^{commit}") \
  || { echo "fixtures: $2 is not a commit of $IT/origin.git" >&2; exit 1; }
mkdir -p "$dest"
D=$(cd "$dest" && pwd -P)
case "$D/" in "$IT/gh-state/"*|"$IT/repo/"*|"$IT/origin.git/"*) echo "refusing: $D is inside live harness state" >&2; exit 1 ;; esac

# Remote and fake state.
git clone -q --bare --no-local "$IT/origin.git" "$D/origin.git"
git --git-dir="$D/origin.git" update-ref refs/heads/master "$sha"
for k in state:"$D/gh-state" log:"$D/gh.log" origin:"$D/origin.git"; do
  git --git-dir="$D/origin.git" config "stenswf-it.${k%%:*}" "${k#*:}"
done
git --git-dir="$D/origin.git" config user.name "$IT_NAME"
git --git-dir="$D/origin.git" config user.email "$IT_EMAIL"
git --git-dir="$D/origin.git" config commit.gpgsign false
it_post_receive "$D/origin.git" "$IT/bin/gh"
mkdir -p "$D/gh-state"
: > "$D/gh.log"
jq -n --argjson outage "$outage" '
  def t($d): "2026-\($d)T10:00:00Z";
  def issue($n; $title; $state; $reason; $closed):
    {number: $n, title: $title, body: "Fixture issue #\($n).\n", state: $state, state_reason: $reason,
     labels: [], assignees: [], author: "stenswf-it-bot", created_at: t("11-01"), updated_at: ($closed // t("11-01")),
     closed_at: $closed, comments: [], parent: null, sub_issues: []};
  {repo: {owner: "test-owner", name: "stenswf-it", default_branch: "master", review_required: true},
   viewer: "stenswf-it-bot", next_number: 107, next_id: 100,
   checks_default: [{name: "test", required: true, state: "SUCCESS", workflow: "ci"}],
   checks_by_sha: {},
   fail_rules: ([{argv_regex: "^(issue [a-z]+|api)( .*)?[ /#=]105([ /?#]|$)", exit: 1,
                  stderr: "HTTP 502: Bad Gateway (https://api.github.com/repos/test-owner/stenswf-it/issues/105)"}]
                + (if $outage == 1 then [{argv_regex: "", exit: 1,
                  stderr: "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com"}]
                   else [] end)),
   issues: {
     "101": issue(101; "Retry flaky downloads"; "open"; null; null),
     "102": issue(102; "Add a --quiet flag"; "closed"; "completed"; t("12-02")),
     "103": issue(103; "Rewrite the config loader"; "closed"; "not_planned"; t("12-03")),
     "105": issue(105; "Colour the summary table"; "closed"; "completed"; t("12-05")),
     "106": issue(106; "Document the exit codes"; "closed"; "completed"; t("12-06"))},
   pulls: {}}' > "$D/gh-state/state.json"

# Clone with the .stenswf/ tree.
git clone -q --no-local "$D/origin.git" "$D/repo"
it_configure_clone "$D/repo" "$D/origin.git"
for k in state:"$D/gh-state" log:"$D/gh.log" origin:"$D/origin.git"; do
  git -C "$D/repo" config "stenswf-it.${k%%:*}" "${k#*:}"
done
S="$D/repo/.stenswf"
plan() {  # plan <dir> <n> <title> [<version>]
  mkdir -p "$1"
  printf '# Plan: #%s %s%s\n\n## Tasks\n\n- [x] T1 Write the failing test\n- [ ] T2 Make it pass\n- [ ] T3 Update the README\n' \
    "$2" "$3" "${4:+ ($4)}" > "$1/plan-light.md"
}
plan "$S/101" 101 "Retry flaky downloads"
printf '{"issue": 101, "tasks": ["T1", "T2", "T3"], "status": "in-progress"}\n' > "$S/101/plan-light.json"
mkdir -p "$S/102"
printf '{"issue": 102, "branch": "impl/102-add-a-quiet-flag", "pr": {"number": 7, "status": "merged"}}\n' > "$S/102/manifest.json"
printf '### D1: --quiet suppresses progress only\n\n- **Category:** contract\n- **Rationale:** errors must stay visible.\n' > "$S/102/decisions.md"
mkdir -p "$S/103"
printf '# Concept: rewrite the config loader\n\nAbandoned: the current loader is good enough.\n' > "$S/103/concept.md"
plan "$S/103" 103 "Rewrite the config loader"
plan "$S/104" 104 "An issue that does not exist"
plan "$S/105" 105 "Colour the summary table"
plan "$S/106" 106 "Document the exit codes" "second attempt"
plan "$S/.archive/106" 106 "Document the exit codes" "first attempt, archived"
mkdir -p "$S/_runs/run-20261201" "$S/_feedback" "$S/.out-of-scope" "$S/notes"
printf '# Run run-20261201\n\nstatus: done\n' > "$S/_runs/run-20261201/state.md"
printf '{"ts":"2026-12-01T10:00:00Z","kind":"tool_failure","msg":"fixture entry"}\n' > "$S/_feedback/2026-12-01.jsonl"
printf '# Out of scope: dark mode\n\nRejected in #12: not a CLI concern.\n' > "$S/.out-of-scope/dark-mode.md"
printf '# Notes\n\nIdeas that are not issues yet.\n' > "$S/notes/ideas.md"

mode=per-issue; [ "$outage" = 0 ] || mode="outage (every gh call fails)"
{ echo "fixture at $D (master $sha; fail mode: $mode)"
  echo "use it with the env below, from $D/repo"; } >&2
printf '. %q && export GH_FAKE_STATE=%q GH_FAKE_LOG=%q GH_FAKE_ORIGIN=%q GH_FAKE_CLONE=%q\n' \
  "$IT/env.sh" "$D/gh-state" "$D/gh.log" "$D/origin.git" "$D/repo"
