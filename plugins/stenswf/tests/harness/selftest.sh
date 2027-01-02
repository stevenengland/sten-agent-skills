#!/usr/bin/env bash
# Selftest for the stenswf-it harness. Everything that writes runs against
# throwaway copies under $IT/.selftest (seeded state, origin.git, a clone, a
# nested harness built with setup.sh, fixtures); the live
# gh-state, origin.git, repo/ and results/ are only read. Exit 0 = all passed;
# .selftest is removed on success.
set -u
unset GIT_DIR GIT_WORK_TREE
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$IT/lib.sh"
SRC=$(cat "$IT/.src")
BASE=$(cat "$IT/.base-sha")              # origin master: the source commit without run evidence
SRC_SHA=$(cat "$IT/.src-sha")            # the source commit setup.sh was given
T="$IT/.selftest"
rm -rf "$T"; mkdir -p "$T/state"
cp "$IT/gh-seed/state.json" "$T/state/state.json"
git clone -q --bare --no-local "$IT/origin.git" "$T/origin.git"
git --git-dir="$T/origin.git" update-ref refs/heads/master "$BASE"
git --git-dir="$T/origin.git" config user.name "$IT_NAME"
git --git-dir="$T/origin.git" config user.email "$IT_EMAIL"
it_post_receive "$T/origin.git" "$IT/bin/gh"
git clone -q --no-local "$T/origin.git" "$T/repo"
it_configure_clone "$T/repo" "$T/origin.git"
export GH_FAKE_STATE="$T/state" GH_FAKE_ORIGIN="$T/origin.git" GH_FAKE_LOG="$T/gh.log" GH_FAKE_CLONE="$T/repo"
export GH_FAKE_WATCH_MAX=0
unset STENSWF_IT_SHIM GH_FAKE GH_REAL GH_REPO GH_HOST GH_FAKE_USER GH_FAKE_LOCK_INHERITED STENSWF_PR_SCOPE STENSWF_LOOP_TARGET
# PATH without this harness's bin: what a shell that never sourced env.sh has.
ORIG_PATH=$(printf '%s' "$PATH" | tr ':' '\n' | grep -vxF "$IT/bin" | paste -sd: -)
. "$IT/env.sh" || exit 1   # the harness-local routing, as workers get it
cd "$T/repo" || exit 1
S="$T/state/state.json"
FAKE_VER="gh version 0.0.0-fake (stenswf-it harness)"
LIVE_SUM=$(cat "$IT/gh-state/state.json" "$IT/results/gh.log" 2>/dev/null | sha256sum)

pass=0 fail=0
ok()  { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; [ -z "${2:-}" ] || printf '     got: %s\n' "$2" | head -5; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (want: $3)" "$2"; fi; }
has() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1 (want substring: $3)" "$2" ;; esac; }
rc()  { local want=$1 name=$2; shift 2; local out; out=$("$@" 2>&1); local r=$?
        if [ "$r" = "$want" ]; then ok "$name"; else bad "$name (exit $r, want $want)" "$out"; fi; }
setst() { jq "$@" "$S" > "$S.t" && mv "$S.t" "$S"; }   # edit throwaway state (no gh call runs)
lastlog() { tail -n 1 "$GH_FAKE_LOG"; }

echo "== routing (harness-local PATH, checked by preflight)"
eq "env.sh puts this harness's bin first on PATH" "${PATH%%:*}" "$IT/bin"
eq "with the harness env, gh is the fake" "$(command -v gh)" "$IT/bin/gh"
eq "from the throwaway clone -> fake" "$(gh --version)" "$FAKE_VER"
eq "from / -> fake" "$(cd / && gh --version 2>&1)" "$FAKE_VER"
eq "from the source repo -> fake" "$(cd "$SRC" && gh --version 2>&1)" "$FAKE_VER"
eq "from the live repo/ -> fake" "$(cd "$IT/repo" && gh --version 2>&1)" "$FAKE_VER"
eq "GH_REAL=1 does not escape the fake" "$(cd / && GH_REAL=1 gh --version 2>&1)" "$FAKE_VER"
eq "call from / was logged with its cwd" "$(jq -sr '[.[] | select(.cwd == "/")] | length > 0' "$GH_FAKE_LOG")" true
out=$("$IT/preflight.sh" 2>&1); r=$?
eq "preflight passes with the harness env" "$r/$out" "0/preflight ok: gh is $IT/bin/gh"
STAND="$T/standin"; mkdir -p "$STAND"
printf '#!/bin/sh\necho stand-in gh\n' > "$STAND/gh"; chmod +x "$STAND/gh"
out=$(PATH="$STAND:$PATH" "$IT/preflight.sh" 2>&1); r=$?
eq "a stand-in gh earlier on PATH fails preflight" "$r" 1
has "and preflight names it, loudly" "$out" "preflight FAILED: gh resolves to $STAND/gh, not $IT/bin/gh"
out=$(PATH="$ORIG_PATH" "$IT/preflight.sh" 2>&1); r=$?
eq "without the harness env preflight fails" "$r" 1
out=$(PATH="$STAND:$ORIG_PATH" bash -c ". '$IT/env.sh' && gh --version" 2>&1)
eq "sourcing env.sh puts the fake ahead of the stand-in" "$out" "$FAKE_VER"
out=$(bash -c "gh() { echo shell function; }; . '$IT/env.sh' && echo routed" 2>&1); r=$?
eq "env.sh fails when a gh function would shadow the fake" "$r" 1
has "and says what gh resolves to" "$out" "stenswf-it: gh resolves to 'gh'"
eq "an unrelated shell without the env runs its own gh untouched" \
  "$(env PATH="$STAND:$ORIG_PATH" bash -c 'gh --version' 2>&1)" "stand-in gh"
out=$(env PATH="$ORIG_PATH" bash -c 'command -v gh || echo none')
case $out in "$IT"/*) bad "a shell without the env never reaches the harness's gh" "$out" ;;
  *) ok "a shell without the env never reaches the harness's gh ($out)" ;; esac
mkdir -p "$T/bare-it/gh-state"; cp "$IT/preflight.sh" "$IT/lib.sh" "$T/bare-it/"; cp "$S" "$T/bare-it/gh-state/"
rc 1 "a harness without its fake gh fails preflight" env PATH="$T/bare-it/bin:$STAND:$ORIG_PATH" "$T/bare-it/preflight.sh"

# A stand-in for a Git older than 2.38: its merge-tree knows no --write-tree
# and prints usage (exit 129); every other command goes to the real git.
OLDGIT="$T/oldgit"; mkdir -p "$OLDGIT"
cat > "$OLDGIT/git" <<OLD
#!/bin/sh
mt=
for a; do
  [ "\$a" = merge-tree ] && mt=1
  if [ -n "\$mt" ] && [ "\$a" = --write-tree ]; then
    echo "usage: git merge-tree <base-tree> <branch1> <branch2>" >&2; exit 129
  fi
done
exec $(printf '%q' "$(command -v git)") "\$@"
OLD
chmod +x "$OLDGIT/git"
eq "the old-git stand-in rejects merge-tree --write-tree" \
  "$(PATH="$OLDGIT:$PATH" git --git-dir="$T/origin.git" merge-tree --write-tree master master >/dev/null 2>&1; echo $?)" 129
out=$(PATH="$OLDGIT:$PATH" "$IT/preflight.sh" 2>&1); r=$?
eq "a Git without merge-tree --write-tree fails preflight" "$r" 1
has "and preflight names the minimum Git" "$out" "needs Git 2.38 or later"
has "and the missing capability" "$out" "git merge-tree --write-tree --name-only"

SH="$T/shim-test"
printf '#!/bin/sh\necho someone else\n' > "$SH"
rc 1 "uninstall-shim refuses a foreign file" env STENSWF_IT_SHIM="$SH" "$IT/uninstall-shim.sh"
eq "foreign file kept" "$(tail -n 1 "$SH")" "echo someone else"
printf '#!/bin/sh\n# %s (an older harness)\n' "$IT_SHIM_MARKER" > "$SH"
rc 0 "uninstall-shim removes an older harness's marked shim" env STENSWF_IT_SHIM="$SH" "$IT/uninstall-shim.sh"
eq "shim gone" "$(test -e "$SH" && echo present)" ""
rc 0 "uninstall-shim with no shim is a no-op" env STENSWF_IT_SHIM="$SH" "$IT/uninstall-shim.sh"

echo "== seed"
eq "one issue, next number 2" "$(jq -c '[(.issues | keys), .next_number, (.pulls | length)]' "$S")" '[["1"],2,0]'
eq "seed title file is one line" "$(awk 'END {print NR}' "$IT/seed/issue-1.title")" 1
eq "issue 1 title = seed/issue-1.title" "$(gh issue view 1 --json title -q .title)" "$(cat "$IT/seed/issue-1.title")"
eq "issue 1 author, state, labels" "$(gh issue view 1 --json author,state,labels,stateReason -q '[.author.login, .state, (.labels | length), .stateReason] | @tsv')" "$(printf 'alex-user\tOPEN\t0\t')"
if gh issue view 1 --json body | jq -j .body | cmp -s - "$IT/seed/issue-1.md"; then ok "issue 1 body = seed/issue-1.md"
else bad "issue 1 body = seed/issue-1.md"; fi
eq "issue 1 not stenswf-shaped" "$(gh issue view 1 --json body -q .body | grep -c 'stenswf:v1')" 0
eq "issue 1 has no parent" "$(gh api 'repos/{owner}/{repo}/issues/1' -q '.parent_issue_url // "none"')" none
eq "issue 1 has no sub-issues" "$(gh api 'repos/{owner}/{repo}/issues/1/sub_issues' -q length)" 0
eq "viewer is not the author" "$(gh api user -q .login)" stenswf-it-bot

echo "== foreign repos refused (exit 2, logged)"
rc 0 "own repo by -R accepted" gh issue view 1 -R test-owner/stenswf-it --json number
out=$(gh issue view 1 -R other/repo 2>&1); r=$?
eq "-R other/repo exit 2" "$r" 2; has "-R other/repo message" "$out" "fake-gh: foreign repo: other/repo"
eq "refusal logged with exit 2" "$(lastlog | jq -c '[.argv[4], .exit]')" '["other/repo",2]'
rc 2 "--repo=other/repo" gh pr list --repo=other/repo
rc 2 "GH_REPO=other/repo" env GH_REPO=other/repo gh issue list
rc 2 "api repos/other/repo/issues/1" gh api repos/other/repo/issues/1
rc 2 "api /repos/other/stenswf-it" gh api /repos/other/stenswf-it
rc 2 "api full URL of another repo" gh api https://api.github.com/repos/other/repo/pulls
rc 2 "api URL on another host" gh api https://example.com/repos/test-owner/stenswf-it
rc 2 "issue URL of another repo" gh issue view https://github.com/other/repo/issues/1
rc 2 "repo view other/repo" gh repo view other/repo
rc 2 "graphql reviewThreads on another repo" gh api graphql -f query='query($owner:String!,$name:String!,$pr:Int!){repository(owner:$owner,name:$name){pullRequest(number:$pr){reviewThreads(first:50){nodes{id}}}}}' -f owner=other -f name=repo -F pr=1
out=$(gh api repos/other/repo 2>&1); has "api refusal message" "$out" "fake-gh: foreign repo: other/repo"

echo "== unsupported refused (exit 2, logged)"
out=$(gh pr merge 1 2>&1); r=$?
eq "pr merge refused (exit 2)" "$r" 2; has "unsupported message" "$out" "fake-gh: unsupported: pr merge 1"
eq "unsupported logged with exit 2" "$(lastlog | jq -c '[.argv, .exit]')" '[["pr","merge","1"],2]'
rc 2 "auth status refused" gh auth status
rc 2 "auth token refused" gh auth token
rc 2 "repo clone refused" gh repo clone test-owner/stenswf-it
rc 2 "search refused" gh search issues stenswf
rc 2 "run list refused" gh run list
rc 2 "graphql other query refused" gh api graphql -f query='query{rateLimit{cost}}'
rc 2 "unknown flag refused" gh issue view 1 --web
rc 2 "api other top-level path refused" gh api search/code -f q=x
rc 2 "a search outside this repository refused" gh api -X GET search/issues -f q=x
rc 1 "unknown --json field" gh issue view 1 --json nope
eq "every refusal logged" "$(jq -s '[.[] | select(.exit == 2)] | length >= 20' "$GH_FAKE_LOG")" true

echo "== not found fails (not exit 0)"
rc 1 "issue view 999" gh issue view 999 --json title
rc 1 "pr view 77" gh pr view 77 --json title
id0=$(jq .next_id "$S")
rc 1 "issue comment 999" gh issue comment 999 --body x
eq "failed comment wrote nothing" "$(jq -c '[.next_id, (.pulls | has(""))]' "$S")" "[$id0,false]"
eq "logged with exit 1" "$(lastlog | jq .exit)" 1

echo "== issues"
# The PRD-shaped issues the ported cases need exist only in this copy.
setst --arg prd '<!-- stenswf:v1
type: PRD
class: capability
-->

## Problem Statement

Config values come from several places.

## Conventions

- Tests live in `plugins/stenswf/tests/config.test.sh`.' --arg s2 '<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
conventions_source: prd#1
prd_ref: 1
-->

## Parent PRD

#1

## Acceptance criteria

- [ ] (behavior) origin helper.' --arg s3 '<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
conventions_source: prd#1
prd_ref: 1
blocked_by: 2
-->

## Parent PRD

#1

## Acceptance criteria

- [ ] (behavior) list flag.' '
  def issue($n; $title; $body; $parent; $subs):
    {number: $n, title: $title, body: $body, state: "open", state_reason: null, labels: [], assignees: [],
     author: "stenswf-it-bot", created_at: "2026-12-14T09:00:00Z", updated_at: "2026-12-14T09:00:00Z",
     closed_at: null, comments: [], parent: $parent, sub_issues: $subs};
  .next_number = 4 | .issues = {
    "1": issue(1; "Config inspection"; $prd; null; [2, 3]),
    "2": issue(2; "Resolve config value origins"; $s2; 1; []),
    "3": issue(3; "`config.sh --list` output"; $s3; 1; [])}'
eq "issue view title" "$(gh issue view 3 --json title -q .title)" '`config.sh --list` output'
eq "issue view state" "$(gh issue view 2 --json state -q .state)" OPEN
has "issue view text" "$(gh issue view 1)" "title:	Config inspection"
eq "issue list open" "$(gh issue list --state open --json number -q '[.[].number] | join(",")')" "3,2,1"
eq "issue list search Parent PRD #1" \
  "$(gh issue list --state open --search 'in:body "Parent PRD" "#1"' --json number -q '[.[].number] | join(",")')" "3,2"
eq "issue list search no hit" "$(gh issue list --state all --search 'in:body "Parent PRD" "#12"' --json number -q length)" 0
url=$(gh issue comment 2 --body "hello from selftest"); has "issue comment url" "$url" "/issues/2#issuecomment-"
eq "comments readable" "$(gh issue view 2 --json comments -q '.comments[0].body')" "hello from selftest"
printf 'from stdin\n' | gh issue comment 2 --body-file - >/dev/null
eq "comment --body-file -" "$(gh issue view 2 --json comments -q '.comments | length')" 2
gh issue edit 3 --add-label needs-decision --add-assignee @me >/dev/null
eq "issue edit labels/assignees" "$(gh issue view 3 --json labels,assignees -q '.labels[0].name + " " + .assignees[0].login')" "needs-decision stenswf-it-bot"
newurl=$(gh issue create --title "1/3: scratch slice" --body "<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
conventions_source: none
prd_ref: 1
-->

## Parent PRD

#1" --label slice)
eq "issue create continues numbering" "$newurl" "https://github.com/test-owner/stenswf-it/issues/4"
N=$(basename "$newurl")
CHILD_ID=$(gh api "repos/{owner}/{repo}/issues/$N" --jq '.id')
eq "REST issue id" "$CHILD_ID" 1000004
rc 0 "sub_issues POST (prd-to-issues)" gh api --method POST "repos/{owner}/{repo}/issues/1/sub_issues" -F sub_issue_id="$CHILD_ID"
eq "sub_issues list" "$(gh api --paginate "repos/{owner}/{repo}/issues/1/sub_issues" --jq '[.[].number] | join(",")')" "2,3,4"
eq "parent_issue_url" "$(gh api "repos/{owner}/{repo}/issues/$N" -q '.parent_issue_url // ""')" "https://api.github.com/repos/test-owner/stenswf-it/issues/1"
eq "parent endpoint" "$(gh api "repos/{owner}/{repo}/issues/$N/parent" -q .number)" 1
rc 1 "parent of PRD is 404" gh api "repos/{owner}/{repo}/issues/1/parent"
rc 1 "duplicate sub-issue link refused" gh api --method POST "repos/{owner}/{repo}/issues/1/sub_issues" -F sub_issue_id="$CHILD_ID"
gh issue close "$N" --reason "not planned" 2>/dev/null
eq "issue close not planned" "$(gh api "repos/{owner}/{repo}/issues/$N" -q '.state + "/" + .state_reason')" "closed/not_planned"
eq "issue view stateReason" "$(gh issue view "$N" --json stateReason -q .stateReason)" NOT_PLANNED
eq "issue close sets closedAt" "$(gh issue view "$N" --json state,closedAt -q '.state + " " + (.closedAt != null | tostring)')" "CLOSED true"
eq "REST issue title" "$(gh api "repos/{owner}/{repo}/issues/1" -q .title)" "Config inspection"
eq "api user" "$(gh api user -q .login)" stenswf-it-bot

echo "== issue comments via REST (publish-decisions.sh issue)"
mkdir -p .stenswf/2
cat > .stenswf/2/decisions.md <<'EOF'
### D1 — Origin shares the value lookup

- **Category:** arch
- **Source:** PRD #1
- **Rationale:** one precedence path; origin and value cannot disagree.
- **Refs:** plugins/stenswf/scripts/config.sh
EOF
P=plugins/stenswf/scripts
rc 0 "publish-decisions issue (create)" bash $P/publish-decisions.sh issue 2
sed -i.bak 's/cannot disagree/can never disagree/' .stenswf/2/decisions.md && rm -f .stenswf/2/decisions.md.bak
rc 0 "publish-decisions issue (update in place)" bash $P/publish-decisions.sh issue 2
eq "one decisions comment, updated" \
  "$(gh api "repos/{owner}/{repo}/issues/2/comments" --paginate --jq '[.[] | select(.body | contains("stenswf:decisions:start"))] | length')" 1
has "PATCH applied" "$(gh issue view 2 --json comments -q '.comments[-1].body')" "can never disagree"
cid=$(gh api "repos/{owner}/{repo}/issues/2/comments" --jq '.[0].id')
rc 0 "DELETE comment" gh api -X DELETE "repos/{owner}/{repo}/issues/comments/$cid"
eq "comment gone" "$(gh api "repos/{owner}/{repo}/issues/2/comments" --jq length)" 2
eq ".stenswf/ ignored in the clone" "$(git check-ignore -q .stenswf/2/decisions.md && echo yes)" yes
rm -rf .stenswf

echo "== pull requests"
. $P/pr-threads.sh
T1=$(prd_target 2); eq "prd_target before any PR" "$T1" '{"prd":1,"branch":"impl/1-config-inspection","pr":null,"closes":[2]}'
git checkout -q -b impl/1-config-inspection
echo "# selftest" >> plugins/stenswf/scripts/config.sh
git commit -qam "feat(stenswf): selftest change (#2)"
eq "harness commit is unsigned" "$(git cat-file -p HEAD | grep -c '^gpgsig')" 0
eq "harness commit has the test identity" "$(git log -1 --format='%an <%ae>|%cn <%ce>')" "$IT_NAME <$IT_EMAIL>|$IT_NAME <$IT_EMAIL>"
git push -q -u origin impl/1-config-inspection 2>/dev/null
printf 'Selftest PR.\n\nCloses #2\n' > "$T/body.md"
rc 1 "pr create on default branch refused" gh pr create --base master --head master --title x --body x
PR_URL=$(gh pr create --base master --title "feat(stenswf): origins (#2)" --body-file "$T/body.md")
eq "pr create url" "$PR_URL" "https://github.com/test-owner/stenswf-it/pull/5"
PR=5
eq "pr view url round trip" "$(gh pr view "$PR_URL" --json url -q .url)" "$PR_URL"
eq "pr view (current branch)" "$(gh pr view --json number -q .number)" 5
eq "headRefOid = origin head" "$(gh pr view $PR --json headRefOid -q .headRefOid)" "$(git rev-parse HEAD)"
eq "refs/pull/5/head" "$(git ls-remote origin refs/pull/5/head | cut -f1)" "$(git rev-parse HEAD)"
eq "closingIssuesReferences" "$(gh pr view $PR --json closingIssuesReferences -q '[.closingIssuesReferences[].number] | join(",")')" 2
eq "pr list open" "$(gh pr list --state open --json number,headRefName -q '.[0].headRefName')" impl/1-config-inspection
eq "pr list merged empty" "$(gh pr list --state merged --head impl/1-config-inspection --json number -q length)" 0
eq "open PR: mergedAt null" "$(gh pr view $PR --json state,mergedAt -q '.state + " " + (.mergedAt | tostring)')" "OPEN null"
rc 1 "duplicate pr create refused" gh pr create --base master --title dup --body dup
eq "REST pulls/5" "$(gh api "repos/{owner}/{repo}/pulls/5" -q .head.ref)" impl/1-config-inspection
eq "REST pulls list" "$(gh api "repos/{owner}/{repo}/pulls" -q length)" 1
eq "REST issues/5 is a PR" "$(gh api "repos/{owner}/{repo}/issues/5" -q '.pull_request != null')" true

echo "== pr-threads.sh functions"
eq "resolve_pr URL" "$(resolve_pr "$PR_URL")" 5
eq "resolve_issue" "$(resolve_issue $PR)" 2
CTX=$(pr_context $PR); r=$?
eq "pr_context exit" "$r" 0
eq "pr_context target/mode/parent" "$(jq -c '[.target,.mode,.parent,.in_scope]' <<<"$CTX")" '[2,"slice",1,[2]]'
eq "pr_context slices" "$(jq -c '[.slices[] | "\(.number):\(.status)"]' <<<"$CTX")" '["2:proposed","3:not-in-pr","4:abandoned"]'
eq "pr_context head" "$(jq -r .head <<<"$CTX")" "$(git rev-parse HEAD)"
eq "prd_target joins the open PR (slice 3)" "$(prd_target 3)" '{"prd":1,"branch":"impl/1-config-inspection","pr":5,"closes":[3,1]}'
printf 'Ran tests: config.test.sh green.\n' > "$T/ev.md"
rc 0 "prd_pr_close" prd_pr_close $PR 3 "$T/ev.md" 3 1
body=$(gh pr view $PR --json body -q .body)
has "prd_pr_close evidence" "$body" "## Evidence — #3"
has "prd_pr_close Closes #3" "$body" "Closes #3"
eq "closing refs after prd_pr_close" "$(gh pr view $PR --json closingIssuesReferences -q '[.closingIssuesReferences[].number] | join(",")')" "2,3,1"
rc 0 "prd_pr_close idempotent" prd_pr_close $PR 3 "$T/ev.md" 3 1
eq "evidence block once" "$(gh pr view $PR --json body -q .body | grep -c 'Evidence — #3')" 1
out=$(resolve_issue $PR 2>&1); r=$?
eq "resolve_issue refuses several" "$r" 1; has "BLOCKED several" "$out" "closes several issues"
eq "pr_context with several -> PRD mode" "$(pr_context $PR | jq -c '[.target,.mode]')" '[1,"prd"]'
eq "prd_waits (PR closes the PRD)" "$(prd_waits '{"prd":1}' && echo yes)" yes
eq "assert_pr_branch" "$(assert_pr_branch $PR && echo yes)" yes
eq "fetch_pr_head" "$(fetch_pr_head $PR)" "$(git rev-parse HEAD)"
eq "pr_merge_base" "$(pr_merge_base "$(jq -r .base <<<"$CTX")" "$(git rev-parse HEAD)")" "$(git rev-parse origin/master)"
H=$(git rev-parse HEAD)
out=$(final_checks $PR "$H"); r=$?
eq "final_checks green" "$out/$r" "ci-green $H/0"
out=$(final_checks $PR "$H" lint); r=$?
eq "final_checks deferred missing" "$out/$r" "ci-unconfirmed $H lint: missing/4"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "FAILURE"}]'
out=$(final_checks $PR "$H"); r=$?
eq "final_checks failed" "$out/$r" "ci-failed $H test/1"
rc 1 "pr checks text exit 1 on failure" gh pr checks $PR
RID=$((16#${H:0:7}))
has "pr checks link names the run" "$(gh pr checks $PR 2>/dev/null)" "/actions/runs/$RID"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "PENDING"}]'
rc 8 "pr checks exit 8 pending (watch capped by GH_FAKE_WATCH_MAX=0)" gh pr checks $PR --watch
setst --arg h "$H" '.checks_by_sha = {} | .checks_default = []'
out=$(final_checks $PR "$H"); r=$?
eq "final_checks no checks" "$out/$r" "ci-no-checks $H/5"
setst '.checks_default = [{name: "test", required: true, state: "SUCCESS", workflow: "ci"}]'
eq "pr checks --required --json" "$(gh pr checks $PR --required --json name,state -q '.[0].name + "=" + .[0].state')" "test=SUCCESS"
eq "REST check-runs" "$(gh api "repos/{owner}/{repo}/commits/$H/check-runs" -q '.check_runs[0].conclusion')" success
eq "REST combined status holds no Actions run" "$(gh api "repos/{owner}/{repo}/commits/$H/status" -q .total_count)" 0
out=$(final_checks $PR 0000000); r=$?
eq "final_checks discarded on moved head" "$r" 2

echo "== pr checks --watch waits for a pending check"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "PENDING"}]'
( sleep 2; flock "$T/state/.lock" sh -c "jq --arg h '$H' '.checks_by_sha[\$h] = [{name: \"test\", required: true, state: \"SUCCESS\"}]' '$S' > '$S.w' && mv '$S.w' '$S'" ) &
start=$(date +%s)
out=$(GH_FAKE_WATCH_MAX=30 gh pr checks $PR --watch --interval 1 2>&1); r=$?
wait
eq "watch returns 0 once the check turns green" "$r" 0
[ $(( $(date +%s) - start )) -ge 2 ] && ok "watch waited for the change" || bad "watch waited for the change"
setst '.checks_by_sha = {}'

echo "== run view (CI log)"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "FAILURE", log: "FAIL config.test.sh: origin\nexpected env, got default"}, {name: "lint", state: "SUCCESS"}]'
out=$(gh run view --log-failed 2>&1); r=$?
eq "run view without an id fails as real gh does non-interactively" "$r/$out" "1/run or job ID required when not running interactively"
out=$(gh run view "$RID" --log-failed); r=$?
eq "run view <id> --log-failed exit" "$r" 0
eq "log-failed holds only the failing job's lines" "$(cut -f1 <<<"$out" | sort -u)" test
has "log-failed carries the canned log" "$out" "expected env, got default"
eq "run view --log has every job" "$(gh run view "$RID" --log | cut -f1 | sort -u | tr '\n' ' ')" "lint test "
rc 1 "run view unknown id" gh run view 12345 --log-failed
rc 2 "run view without a log flag refused" gh run view "$RID"
setst '.checks_by_sha = {}'

echo "== review threads (the forge over REST, resolved flags through GraphQL)"
eq "no threads yet" "$(list_threads $PR | wc -l)" 0
FP=$(fingerprint plugins/stenswf/scripts/config.sh stenswf_config "origin helper missing")
Q="$T/findings.jsonl"; : > "$Q"
queue_finding "$Q" plugins/stenswf/scripts/config.sh 10 "$FP" "Add the origin helper."
eq "post_findings prints the posted fingerprint" "$(post_findings $PR "$Q")" "$FP"
TID=$(list_threads $PR | cut -f1)
eq "the thread's id is its root comment's" "$(gh api "repos/{owner}/{repo}/pulls/5/comments" -q '.[0].id')" "$TID"
eq "post_findings submits one COMMENT review" "$(gh api "repos/{owner}/{repo}/pulls/5/reviews" -q 'map(.state) | join(",")')" COMMENTED
: > "$Q"; queue_finding "$Q" plugins/stenswf/scripts/config.sh 12 deadbeef0002 "valid"
queue_finding "$Q" no/such/file 1 deadbeef0001 "x"
rc 1 "a review with one unplaceable thread is refused whole" post_findings $PR "$Q"
eq "and publishes none of its threads" "$(list_threads $PR | wc -l)" 1
eq "nor a review" "$(gh api "repos/{owner}/{repo}/pulls/5/reviews" -q length)" 1
eq "list_fingerprints" "$(list_fingerprints $PR)" "$FP"
eq "list_open_threads disposition none" "$(list_open_threads $PR | cut -f4)" none
RID2=$(add_reply "$TID" "Left open: out of scope.

<!-- stenswf-left-open: out of scope -->")
eq "add_reply id" "$(gh api "repos/{owner}/{repo}/pulls/5/comments" -q '.[1].id')" "$RID2"
eq "disposition left-open" "$(list_threads $PR | cut -f4)" left-open
reraise_thread "$TID" "$FP" "It is in scope: AC1." >/dev/null
eq "list_reraised" "$(list_reraised $PR)" "$TID"
eq "disposition disputed" "$(list_threads $PR | cut -f4)" disputed
eq "resolve_thread" "$(resolve_thread "$TID")" true
eq "resolved thread not open" "$(list_open_threads $PR | wc -l)" 0
eq "resolved fingerprint still listed" "$(list_fingerprints $PR)" "$FP"
eq "REST pull review comments" "$(gh api "repos/{owner}/{repo}/pulls/5/comments" -q '[.[].in_reply_to_id == null] | join(",")')" "true,false,false"
: > "$Q"; queue_finding "$Q" plugins/stenswf/scripts/config.sh 20 deadbeef0000 "Deep thread."
post_findings $PR "$Q" >/dev/null
TID2=$(list_threads $PR | awk -F'\t' '$5 == "deadbeef0000" { print $1 }')
add_reply "$TID2" "marker <!-- stenswf-left-open: deep -->" >/dev/null
setst --arg id "$TID2" '.pulls["5"].threads |= map(if .comments[0].id == ($id | tonumber) then .comments += [range(0; 120) | {id: (5000 + .), author: "x", body: "noise", created_at: "2026-01-01T00:00:00Z"}] else . end)'
eq "deep thread marker found via pagination" "$(list_threads $PR | awk -F'\t' '$5 == "deadbeef0000" { print $4 }')" left-open
export GH_FAKE_NO_GRAPHQL=1
eq "without GraphQL, the same threads through the session route" "$(list_threads $PR | cut -f2,4 | sort | paste -sd' ' -)" "false	left-open true	resolved"
eq "and a thread resolves there" "$(resolve_thread "$TID2")/$(list_open_threads $PR | wc -l)" "true/0"
rc 1 "gh's own subcommands are refused, as in a cloud session" gh pr view $PR
eq "the preflight names the route" "$(bash $P/forge.sh check)" "forge: GitHub, test-owner/stenswf-it; review threads through the Claude Code session route"
rc 1 "GraphQL is refused wherever the endpoint stands" gh api --method POST graphql -f 'query={viewer{login}}'
unset GH_FAKE_NO_GRAPHQL
has "with GraphQL, the preflight reads the newest PR's threads" "$(bash $P/forge.sh check)" "review threads through GraphQL"
eq "digest stable" "$(_thread_digest $PR)" "$(_thread_digest $PR)"

echo "== reviews and convergence"
rc 1 "assert_can_approve false for own PR" assert_can_approve $PR
out=$(gh pr review $PR --approve 2>&1); r=$?
eq "self-approval refused" "$r" 1; has "self-approval message" "$out" "Can not approve your own pull request"
rc 0 "signal_convergence (comment route)" signal_convergence $PR "nothing more" "$H"
eq "read_convergence converged" "$(read_convergence $PR)" converged
eq "no review decision without an approval" "$(read_review_decision $PR)" ""
rc 0 "approve as another identity" env GH_FAKE_USER=reviewer-bot gh pr review $PR --approve --body ok
eq "reviewDecision APPROVED" "$(read_review_decision $PR)" APPROVED
eq "read_convergence approved" "$(read_convergence $PR)" approved
eq "REST reviews" "$(gh api "repos/{owner}/{repo}/pulls/5/reviews" -q '.[-1].state')" APPROVED
url=$(gh pr comment $PR --body "plain comment"); has "pr comment url" "$url" "/pull/5#issuecomment-"
rc 0 "pr edit --body-file" gh pr edit $PR --body-file "$T/body.md"
eq "pr edit applied" "$(gh pr view $PR --json body -q .body)" "$(printf 'Selftest PR.\n\nCloses #2')"

echo "== route.sh (the driver's routing)"
. $P/route.sh
eq "route_next: the issue body (a slice on the PRD's PR routes its PRD's next slice)" "$(route_next 2)" "DISPATCH plan-light 3"
printf 'LOOP_CONVERGED %s %s\n' "$PR_URL" "$H" > "$T/envelope.txt"
CK=$(jq -c --arg h "$H" '.checks_by_sha[$h]' "$S")
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "IN_PROGRESS"}]'
eq "route_next: a running check at the converged head waits" "$(route_next 2 "$T/envelope.txt" review-loop)" "WAIT checks $PR_URL"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "SUCCESS"}, {name: "docs", state: "SKIPPED"}]'
eq "route_next: green checks at the converged head hand back for merge" "$(route_next 2 "$T/envelope.txt" review-loop)" "HANDBACK merge $PR_URL"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "FAILURE"}]'
eq "route_next: a red check hands back blocked" "$(route_next 2 "$T/envelope.txt" review-loop)" "HANDBACK blocked $PR_URL — CI red at $H: test"
setst --arg h "$H" '.checks_by_sha[$h] = [{name: "test", required: true, state: "SUCCESS"}] | .pulls["5"].mergeable = "CONFLICTING"'
has "route_next: green checks on a conflicting PR hand back blocked, never merge" "$(route_next 2 "$T/envelope.txt" review-loop)" "HANDBACK blocked $PR_URL — the PR conflicts with master"
setst 'del(.pulls["5"].mergeable)'
setst --arg h "$H" --argjson c "$CK" 'if $c == null then del(.checks_by_sha[$h]) else .checks_by_sha[$h] = $c end'
eq "route_next: html_url (the issue URL in a hand-back)" "$(printf 'BLOCKED: could not resolve default branch\n' > "$T/envelope.txt"; route_next 2 "$T/envelope.txt" plan-light)" \
  "HANDBACK blocked https://github.com/test-owner/stenswf-it/issues/2 — could not resolve default branch"
DR=$(bash $P/run-record.sh run_start coordinate); WR=$(bash $P/run-record.sh run_start plan-light)
PC=$(bash $P/run-record.sh checkpoint_open "$WR" "Which retention period?" 4); echo "Which retention period?" > "$T/park.md"
has "run_effect issue_comment: the driver's park is posted on the issue" \
  "$(bash $P/run-record.sh run_effect "$DR" issue_comment "park-$PC" 4 "$T/park.md" 2>/dev/null)" "/issues/4#issuecomment-"
has "the park is posted once" "$(bash $P/run-record.sh run_effect "$DR" issue_comment "park-$PC" 4 "$T/park.md" 2>&1)" "present: "
eq "route.sh: the posted park holds" "$(_route_parks 4)" "$PC"
eq "route.sh: attended, the parked worker resumes" "$(_route_park_stop 4 4)" "DISPATCH plan-light 4"
bash $P/heartbeat.sh 2 driver "$DR" coordinate checks
eq "heartbeat_overdue: a fresh driver beat is not overdue" "$(bash $P/heartbeat.sh heartbeat_overdue 2 driver "$DR" 30)" ""
eq "run_restart: one replacement, then refused" \
  "$(bash $P/run-record.sh run_restart "$DR" "$WR" >/dev/null; bash $P/run-record.sh run_restart "$DR" "$WR" 2>/dev/null; echo $?)" "1"

echo "== push moves the head"
echo "# two" >> plugins/stenswf/scripts/config.sh; git commit -qam "fix: second"; git push -q origin HEAD 2>/dev/null
H2=$(git rev-parse HEAD)
eq "post-receive hook moved refs/pull/5/head" "$(git --git-dir="$T/origin.git" rev-parse refs/pull/5/head)" "$H2"
eq "review_base: a delta pass from the converged head" "$(review_base $PR "$(jq -r .base <<<"$CTX")" "$H2")" "delta $H"
eq "headRefOid follows push" "$(gh pr view $PR --json headRefOid -q .headRefOid)" "$H2"
eq "read_convergence pending on new head" "$(read_convergence $PR)" pending
gh pr comment $PR --body "$(printf 'Example:\n\n<!-- stenswf-converged: %s -->\n\nnot a signal' "$H2")" >/dev/null
eq "review_base: a marker line not ending its comment does not count" "$(review_base $PR "$(jq -r .base <<<"$CTX")" "$H2")" "delta $H"

echo "== the base advances and is merged in while the loop runs"
git fetch -q origin master && git checkout -q -b base-moves FETCH_HEAD
echo up > upstream.txt; git add upstream.txt; git commit -qm "chore: upstream"; git push -q origin HEAD:master 2>/dev/null
NB=$(git rev-parse HEAD); git checkout -q impl/1-config-inspection
git merge -q --no-edit base-moves; git push -q origin HEAD 2>/dev/null
read -r H3 B3 <<<"$(fetch_pr_head $PR --with-base)"
eq "fetch_pr_head --with-base reads the head and the moved base" "$H3 $B3" "$(git rev-parse HEAD) $NB"
eq "review_base: a running loop takes a full pass from the fresh base" "$(review_base $PR "$B3" "$H3" "$H2")" "full $NB"
eq "review_base: a restart picks the same pass" "$(review_base $PR "$(pr_context $PR | jq -r .base)" "$H3" "$H2")" "full $NB"
H2=$H3

echo "== gap check: the skills' gh forms (see GAP-CHECK.md)"
rc 0 "triage: issue view --json number,title,body,state,author" gh issue view 1 --json number,title,body,state,author
eq "prd-from-grill-me: issue view --json title,body,state -q" "$(gh issue view 3 --json title,body,state -q '"# " + .title' )" '# `config.sh --list` output'
eq "triage/out-of-scope: issue list --search 'nouns is:issue' --json number,title,state,closedAt" \
  "$(gh issue list --state all --search "config is:issue" --limit 10 --json number,title,state,closedAt -q '[.[].number] | join(",")')" "3,2,1"
eq "extractors get_comments form" "$(gh issue view 2 --json comments -q '.comments | length')" 2
eq "ship: repo view defaultBranchRef" "$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name)" master
eq "ship: pr view (branch) closingIssuesReferences" "$(gh pr view --json closingIssuesReferences -q '[.closingIssuesReferences[].number] | join(",")')" "2"
eq "pr-ci-merge: pr view <branch> --json url" "$(gh pr view impl/1-config-inspection --json url -q .url)" "$PR_URL"
eq "pr-ci-merge: merge wait reads state" "$(gh pr view --json state -q .state)" OPEN
eq "ship: issue list open search Parent PRD" "$(gh issue list --state open --search 'in:body "Parent PRD" "#1"' --json number -q length)" 2
eq "run-record: pr list --head --state all url" "$(gh pr list --head impl/1-config-inspection --state all --json url -q '.[0].url // empty')" "$PR_URL"
eq "run-record: issue list --limit 200 --json number,body" "$(gh issue list --state all --limit 200 --json number,body -q '.[] | select(.body | contains("Parent PRD")) | .number' | sort -n | tr '\n' ' ')" "2 3 4 "
eq "pr-threads: open PR list with closing refs" "$(gh pr list --state open --limit 200 --json number,headRefName,baseRefName,closingIssuesReferences -q '.[0].baseRefName')" master
eq "pr-threads: blockers state form" "$(gh api "repos/{owner}/{repo}/issues/4" -q '.state + ":" + (.state_reason // "")')" "closed:not_planned"
eq "pr-threads: sub_issues with state_reason" "$(gh api --paginate "repos/{owner}/{repo}/issues/1/sub_issues" --jq '.[] | {number, state, reason: .state_reason}' | jq -sc 'map(.number)')" "[2,3,4]"
eq "pr-threads: pr view --json id" "$(gh pr view $PR --json id -q .id)" PR_fake5
eq "pr-threads: pr view --json author" "$(gh pr view $PR --json author -q .author.login)" stenswf-it-bot
eq "wayfinder: repo view owner,name" "$(gh repo view --json owner,name -q '.owner.login + " " + .name')" "test-owner stenswf-it"
rc 0 "wayfinder: issue edit --add-assignee @me" gh issue edit 2 --add-assignee @me
rc 0 "wayfinder: issue edit --remove-assignee @me" gh issue edit 2 --remove-assignee @me
eq "wayfinder: issue list Parent map search" "$(gh issue list --state all --limit 50 --search 'in:body "Parent map: #9"' --json number,title,url -q length)" 0
eq "wayfinder: issue view --json body,comments" "$(gh issue view 2 --json body,comments -q 'keys | join(",")')" "body,comments"
eq "wayfinder-map: candidates form" "$(gh issue list --state open --limit 200 --search 'in:body "Parent PRD"' --json number,title,assignees,body -q length)" 2
printf 'new map body\n' > "$T/map.md"
rc 0 "wayfinder: issue edit --body-file" gh issue edit 3 --body-file "$T/map.md"
cid=$(gh issue comment 2 --body "claim" | sed 's/.*issuecomment-//')
rc 0 "wayfinder: api -X DELETE repos/test-owner/stenswf-it/issues/comments/<id>" gh api -X DELETE "repos/test-owner/stenswf-it/issues/comments/$cid"
NB=$(basename "$(gh issue create --title "ticket" --body "Parent map: #3")")
rc 0 "wayfinder: issue close (no reason)" gh issue close "$NB"
eq "wayfinder-map: issue view --json state" "$(gh issue view "$NB" --json state -q .state)" CLOSED
eq "candidate: issue view --json state,closedAt,title,stateReason after issue close" \
  "$(gh issue view "$NB" --json state,closedAt,title,stateReason -q '[.state, (.closedAt != null), .title, .stateReason] | @tsv')" "$(printf 'CLOSED\ttrue\tticket\tCOMPLETED')"
eq "candidate: issue list --state closed --json number,title,closedAt" \
  "$(gh issue list --state closed --json number,title,closedAt -q 'map(select(.closedAt != null) | .number) | join(",")')" "$NB,4"

echo "== merge.sh"
M="$IT/merge.sh"
master0=$(git --git-dir="$T/origin.git" rev-parse master)
git checkout -q master
out=$("$M" $PR 2>&1); r=$?
eq "merge.sh PR 5 (fast-forward) exit" "$r" 0
has "merge.sh reports fast-forward" "$out" "(fast-forward)"
eq "origin master = PR head" "$(git --git-dir="$T/origin.git" rev-parse master)" "$H2"
eq "candidate: pr view --json state,mergedAt,closingIssuesReferences" \
  "$(gh pr view $PR --json state,mergedAt,closingIssuesReferences -q '[.state, (.mergedAt != null), ([.closingIssuesReferences[].number] | join(","))] | @tsv')" "$(printf 'MERGED\ttrue\t2')"
eq "merge wait sees MERGED" "$(gh pr view impl/1-config-inspection --json state -q .state)" MERGED
eq "closing refs closed as completed" "$(gh issue view 2 --json state,stateReason,closedAt -q '[.state, .stateReason, (.closedAt != null)] | @tsv')" "$(printf 'CLOSED\tCOMPLETED\ttrue')"
eq "issue not referenced stays open" "$(gh api "repos/{owner}/{repo}/issues/3" -q .state)" open
eq "already closed #4 keeps not_planned" "$(gh api "repos/{owner}/{repo}/issues/4" -q .state_reason)" not_planned
eq "pr list --state merged --head" "$(gh pr list --state merged --head impl/1-config-inspection --json number -q length)" 1
eq "pr list --state closed includes merged" "$(gh pr list --state closed --json number -q length)" 1
eq "REST pull merged" "$(gh api "repos/{owner}/{repo}/pulls/5" -q '[.merged, (.merged_at != null), .merge_commit_sha] | @tsv')" "$(printf 'true\ttrue\t%s' "$H2")"
eq "merge logged" "$(jq -sc '[.[] | select(.argv[0] == "merge.sh")] | first | [.argv, .exit, .merge.method, .merge.closed]' "$GH_FAKE_LOG")" '[["merge.sh","5"],0,"fast-forward",[2]]'
eq "clone on master, clean -> fast-forwarded" "$(git rev-parse master)" "$H2"
out=$("$M" $PR 2>&1); r=$?
eq "merge.sh refuses a merged PR" "$r" 1; has "refusal says not open" "$out" "is merged, not open"
eq "refusal logged" "$(lastlog | jq -c '[.argv[0], .exit]')" '["merge.sh",1]'
rc 2 "merge.sh refuses a non-number" "$M" abc
rc 1 "merge.sh refuses an unknown PR" "$M" 99
# Non-fast-forward: two PRs off the same master, merged in turn.
mk_pr() {  # mk_pr <branch> <file> <line> <closes> -> PR number
  git checkout -q -b "$1" master
  echo "$3" >> "$2"; git add "$2"; git commit -qm "feat: $1"
  git push -q -u origin "$1" 2>/dev/null
  basename "$(gh pr create --base master --title "$1" --body "Closes #$4")"
}
I1=$(basename "$(gh issue create --title "nonff a" --body a)"); I2=$(basename "$(gh issue create --title "nonff b" --body b)")
PA=$(mk_pr nonff-a docs-a.txt "a" "$I1"); PB=$(mk_pr nonff-b docs-b.txt "b" "$I2")
git checkout -q nonff-b
echo "wip" > wip.txt
rc 0 "merge.sh PR A" "$M" "$PA"
HB=$(git --git-dir="$T/origin.git" rev-parse nonff-b); MA=$(git --git-dir="$T/origin.git" rev-parse master)
out=$(PATH="$OLDGIT:$PATH" "$M" "$PB" 2>&1); r=$?
eq "old git: merge.sh PR B fails" "$r" 1
has "old git: reported as a git failure" "$out" "git merge-tree failed (exit 129), not a conflict"
has "old git: names the minimum Git" "$out" "needs Git 2.38 or later"
case $out in *conflicts*) bad "old git: not reported as a conflict" "$out" ;; *) ok "old git: not reported as a conflict" ;; esac
eq "old git: master and PR B untouched" "$(git --git-dir="$T/origin.git" rev-parse master)/$(gh pr view "$PB" --json state -q .state)" "$MA/OPEN"
out=$("$M" "$PB" 2>&1); r=$?
eq "merge.sh PR B (merge commit) exit" "$r" 0
has "merge.sh reports merge-commit" "$out" "(merge-commit)"
MC=$(git --git-dir="$T/origin.git" rev-parse master)
eq "merge commit parents" "$(git --git-dir="$T/origin.git" log -1 --format=%P "$MC")" "$MA $HB"
eq "merge commit has both changes" "$(git --git-dir="$T/origin.git" ls-tree --name-only "$MC" docs-a.txt docs-b.txt | tr '\n' ' ')" "docs-a.txt docs-b.txt "
eq "merge commit identity" "$(git --git-dir="$T/origin.git" log -1 --format='%an <%ae>' "$MC")" "$IT_NAME <$IT_EMAIL>"
eq "merge commit unsigned" "$(git --git-dir="$T/origin.git" cat-file -p "$MC" | grep -c '^gpgsig')" 0
eq "PR B merged, its issue closed" "$(gh pr view "$PB" --json state -q .state)/$(gh issue view "$I2" --json state -q .state)" "MERGED/CLOSED"
eq "clone on a branch: master ref fast-forwarded" "$(git rev-parse master)" "$MC"
eq "clone on a branch: checkout untouched" "$(git branch --show-current)/$(git rev-parse HEAD)/$(cat wip.txt)" "nonff-b/$HB/wip"
rm -f wip.txt
# Conflict.
I3=$(basename "$(gh issue create --title "conflict" --body c)")
PC=$(mk_pr conflict-c docs-a.txt "c" "$I3")
git checkout -q master; git merge -q --ff-only "$MC" 2>/dev/null
git checkout -q -b conflict-d "$MA^"; echo "d" >> docs-a.txt; git add docs-a.txt; git commit -qm d; git push -q -u origin conflict-d 2>/dev/null
PD=$(basename "$(gh pr create --base master --title d --body "Closes #$I3")")
git checkout -q master
rc 0 "merge.sh PR C" "$M" "$PC"
mbefore=$(git --git-dir="$T/origin.git" rev-parse master)
out=$("$M" "$PD" 2>&1); r=$?
eq "merge.sh refuses a conflict" "$r" 1; has "conflict message names the file" "$out" "docs-a.txt"
eq "conflict leaves master and PR alone" "$(git --git-dir="$T/origin.git" rev-parse master)/$(gh pr view "$PD" --json state -q .state)" "$mbefore/OPEN"

echo "== state lock under parallel writers"
c0=$(gh issue view 2 --json comments -q '.comments | length')
for i in $(seq 1 20); do gh issue comment 2 --body "parallel $i" >/dev/null 2>&1 & done
wait
eq "20 parallel comments all landed" "$(gh issue view 2 --json comments -q '.comments | length')" "$((c0 + 20))"
eq "state is valid JSON" "$(jq -e . "$S" >/dev/null && echo valid)" valid
eq "comment ids unique" "$(jq '[.issues["2"].comments[].id] | (length == (unique | length))' "$S")" true
eq "all 20 calls logged exit 0" "$(jq -s '[.[] | select(.argv[0:2] == ["issue","comment"] and (.argv[4] // "" | startswith("parallel")) and .exit == 0)] | length' "$GH_FAKE_LOG")" 20
I4=$(basename "$(gh issue create --title "lock+merge" --body x)")
PE=$(mk_pr lock-e docs-e.txt "e" "$I4"); git checkout -q master
for i in $(seq 1 10); do gh issue comment "$I4" --body "race $i" >/dev/null 2>&1 & done
"$M" "$PE" >/dev/null 2>&1 &
for i in $(seq 11 20); do gh issue comment "$I4" --body "race $i" >/dev/null 2>&1 & done
wait
eq "merge.sh serialized with writers: 20 comments, issue closed, PR merged" \
  "$(gh issue view "$I4" --json comments,state -q '"\(.comments | length) \(.state)"') $(gh pr view "$PE" --json state -q .state)" "20 CLOSED MERGED"
eq "state still valid JSON" "$(jq -e . "$S" >/dev/null && echo valid)" valid

echo "== failure injection"
sum0=$(sha256sum < "$S")
setst '.fail_rules = [{argv_regex: "^issue (view|comment) 3( |$)", exit: 1, stderr: "HTTP 502: Bad Gateway"}]'
sum0=$(sha256sum < "$S")
out=$(gh issue view 3 --json title 2>&1); r=$?
eq "matching call fails with the rule's exit" "$r" 1; eq "with the rule's stderr" "$out" "HTTP 502: Bad Gateway"
rc 1 "matching write fails" gh issue comment 3 --body nope
eq "state untouched by injected calls" "$(sha256sum < "$S")" "$sum0"
eq "injected call logged" "$(lastlog | jq -c '[.argv[0:3], .exit, .injected]')" '[["issue","comment","3"],1,0]'
rc 0 "non-matching call still works" gh issue view 2 --json title
setst '.fail_rules = [{argv_regex: "", exit: 4, stderr: "outage"}]'
rc 4 "empty regex = total outage" gh repo view --json name
rc 0 "--version is never injected" gh --version
setst '.fail_rules = []'

echo "== git isolation (live repo/ and throwaway clone)"
for c in "$IT/repo" "$T/repo"; do
  o=$( [ "$c" = "$IT/repo" ] && echo "$IT/origin.git" || echo "$T/origin.git" ); n=${c#"$IT"/}
  eq "$n: user.name local" "$(git -C "$c" config --local user.name)" "$IT_NAME"
  eq "$n: user.email local" "$(git -C "$c" config --local user.email)" "$IT_EMAIL"
  eq "$n: effective identity" "$(git -C "$c" var GIT_COMMITTER_IDENT | sed 's/>.*/>/')" "$IT_NAME <$IT_EMAIL>"
  eq "$n: effective commit.gpgsign" "$(git -C "$c" config --type=bool commit.gpgsign)" false
  eq "$n: effective tag.gpgsign" "$(git -C "$c" config --type=bool tag.gpgsign)" false
  eq "$n: remotes" "$(git -C "$c" remote | tr '\n' ' ')" "origin "
  eq "$n: origin fetch URL" "$(git -C "$c" remote get-url origin)" "$o"
  eq "$n: origin push URL" "$(git -C "$c" remote get-url --push origin)" "$o"
  eq "$n: no pushurl" "$(git -C "$c" config --get-all remote.origin.pushurl)" ""
  eq "$n: no url.*.insteadOf matches origin" "$(git -C "$c" config --get-regexp '^url\..*\.(push)?insteadof$' \
      | while read -r _ pre; do case $o in "$pre"*) echo "$pre" ;; esac; done)" ""
  eq "$n: .stenswf/ excluded" "$(git -C "$c" check-ignore -q --no-index .stenswf/x && echo yes)" yes
done
eq "no stenswf.* key globally" "$(git config --global --get-regexp '^stenswf\.' || true)" ""
eq "no stenswf.* key system-wide" "$(git config --system --get-regexp '^stenswf\.' 2>/dev/null || true)" ""
eq "live repo/: no stenswf.* key from outside the clone" \
  "$(git -C "$IT/repo" config --show-scope --get-regexp '^stenswf\.' | grep -v '^local' || true)" ""
eq "live master at the base, plugin at its source commit" "$(git -C "$IT/origin.git" rev-parse master | cut -c1-12)/$(cut -c1-12 "$IT/plugin/.frozen-sha")" "$(cut -c1-12 <<<"$BASE")/$(cut -c1-12 <<<"$SRC_SHA")"

echo "== no earlier run's evidence in the repo under test"
SC=plugins/stenswf/tests/scenarios
eq "origin.git master holds no owner-intent.md" \
  "$(git --git-dir="$IT/origin.git" ls-tree -r --name-only master | grep -E '(^|/)owner-intent\.md$')" ""
eq "origin.git master holds no $SC/*/ directory" "$(git --git-dir="$IT/origin.git" ls-tree -d --name-only master "$SC/")" ""
eq "repo/ holds no owner-intent.md" "$(find "$IT/repo" -path "$IT/repo/.git" -prune -o -name owner-intent.md -print)" ""
eq "repo/ holds no $SC/*/ directory" "$(find "$IT/repo/$SC" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)" ""
eq "plugin/ holds no owner-intent.md" "$(find "$IT/plugin" -name owner-intent.md)" ""
eq "plugin/ holds no tests/scenarios/*/ directory" "$(find "$IT/plugin/tests/scenarios" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)" ""
eq "plugin/ keeps the scenario .md files" "$(ls "$IT/plugin/tests/scenarios" | tr '\n' ' ')" \
  "$(git --git-dir="$IT/origin.git" ls-tree --name-only master "$SC/" | sed 's|.*/||' | tr '\n' ' ')"
eq "the scenario .md files stay" "$(git --git-dir="$IT/origin.git" ls-tree --name-only master "$SC/" | grep -c '\.md$')" \
  "$(git -C "$SRC" ls-tree --name-only "$(cat "$IT/plugin/.frozen-sha")" "$SC/" | grep -c '\.md$')"

echo "== setup.sh, capture.sh and reset.sh (nested harness)"
H="$T/h"
mkdir -p "$H"; touch "$H/x"
rc 1 "setup.sh refuses a non-empty dir" bash "$IT/setup.sh" "$H" "$SRC_SHA"
rm -f "$H/x"
out=$(PATH="$OLDGIT:$PATH" STENSWF_IT_SRC="$SRC" bash "$IT/setup.sh" "$H" "$SRC_SHA" 2>&1); r=$?
eq "setup.sh refuses a Git without merge-tree --write-tree" "$r" 1
has "and names the minimum Git" "$out" "needs Git 2.38 or later"
eq "and builds nothing" "$(ls -A "$H")" ""
gh_before=$(env PATH="$ORIG_PATH" bash -c 'type -ap gh')
rc 0 "setup.sh into a fresh dir" env STENSWF_IT_SRC="$SRC" bash "$IT/setup.sh" "$H" "$SRC_SHA"
eq "setup installs no gh outside the harness" "$(env PATH="$ORIG_PATH" bash -c 'type -ap gh')" "$gh_before"
eq "nested: env.sh routes gh to the nested fake" "$(env PATH="$ORIG_PATH" bash -c ". '$H/env.sh' && command -v gh")" "$H/bin/gh"
rc 0 "nested: preflight passes with its env" env PATH="$ORIG_PATH" bash -c ". '$H/env.sh' && '$H/preflight.sh'"
rc 1 "nested: this harness's env does not pass the nested preflight" "$H/preflight.sh"
eq "nested: master, frozen sha (the stripped commit is the same for the same source)" \
  "$(git -C "$H/repo" rev-parse master)/$(cat "$H/plugin/.frozen-sha")" "$BASE/$SRC_SHA"
eq "nested: refresh to the same source commit changes nothing" \
  "$(STENSWF_IT_SRC="$SRC" bash "$H/refresh.sh" "$SRC_SHA" >/dev/null 2>&1; cat "$H/.base-sha" "$H/.src-sha" | tr '\n' /)" "$BASE/$SRC_SHA/"
eq "nested: plugin is the plugin tree" "$(ls "$H/plugin" | tr '\n' ' ')" "README.md plugin.json references scripts skills tests "
(
  unset GH_FAKE_STATE GH_FAKE_ORIGIN GH_FAKE_LOG GH_FAKE_CLONE
  cd "$H/repo"
  "$H/bin/gh" issue comment 1 --body "run note" >/dev/null
  git checkout -q -b impl/1-x; echo x > x.txt; git add x.txt; git commit -qm x; git push -q -u origin impl/1-x 2>/dev/null
  "$H/bin/gh" pr create --base master --title x --body "Closes #1" >/dev/null
  git config stenswf.prscope prd
  mkdir -p .stenswf/_feedback .stenswf/_runs/r1 .stenswf/1
  echo fb > .stenswf/_feedback/f.jsonl; echo run > .stenswf/_runs/r1/state.md; echo plan > .stenswf/1/plan-light.md
  "$H/capture.sh" run-a >/dev/null
  echo changed > .stenswf/1/plan-light.md
  "$H/capture.sh" run-a >/dev/null
  "$H/reset.sh" --clear-log >/dev/null
)
C="$H/results/run-a"
eq "capture: files" "$(cd "$C" && ls | tr '\n' ' ')" "captured-at frozen-sha gh.log origin-log.txt repo-status.txt state.json stenswf "
eq "capture: .stenswf tree" "$(cd "$C/stenswf" && find . -type f | sort | tr '\n' ' ')" "./1/plan-light.md ./README.md ./_feedback/f.jsonl ./_runs/r1/state.md "
eq "capture: re-run overwrote" "$(cat "$C/stenswf/1/plan-light.md")" changed
eq "capture: state has the PR" "$(jq '.pulls | length' "$C/state.json")" 1
eq "capture: gh.log has the calls" "$(jq -s 'map(.argv[0:2] | join(" ")) | index("pr create") != null' "$C/gh.log")" true
has "capture: origin log has the branch" "$(cat "$C/origin-log.txt")" "impl/1-x"
has "capture: repo status" "$(cat "$C/repo-status.txt")" "On branch impl/1-x"
eq "capture survives reset" "$(test -f "$C/state.json" && test -f "$C/stenswf/_runs/r1/state.md" && echo yes)" yes
eq "reset: fake back to seed" "$(cmp -s "$H/gh-state/state.json" "$H/gh-seed/state.json" && echo yes)" yes
eq "reset: log cleared" "$(wc -c < "$H/results/gh.log")" 0
eq "reset: origin only master at base" "$(git --git-dir="$H/origin.git" for-each-ref --format='%(refname)')/$(git --git-dir="$H/origin.git" rev-parse master)" "refs/heads/master/$BASE"
eq "reset: repo on clean master at base" "$(git -C "$H/repo" branch --show-current)/$(git -C "$H/repo" rev-parse HEAD)/$(git -C "$H/repo" status --porcelain --ignored | wc -l)" "master/$BASE/0"
eq "reset: .stenswf back to the tracked README only" "$(ls -A "$H/repo/.stenswf")" README.md
eq "reset: no stenswf.* config" "$(git -C "$H/repo" config --get-regexp '^stenswf\.' || true)" ""
eq "reset: only master branch" "$(git -C "$H/repo" for-each-ref --format='%(refname)' refs/heads)" refs/heads/master
eq "reset: clone isolation restored" "$(git -C "$H/repo" config commit.gpgsign)/$(git -C "$H/repo" remote get-url origin)" "false/$H/origin.git"
rc 2 "capture.sh refuses a bad run name" "$H/capture.sh" ../x

echo "== reseed from seed/issue-1.title and seed/issue-1.md (nested harness)"
eq "setup.sh copies the title file" "$(cat "$H/seed/issue-1.title")" "$(cat "$IT/seed/issue-1.title")"
printf 'Add a dark mode\n' > "$H/seed/issue-1.title"
printf 'Please add a dark mode.\n\nOpen question: per user or global?\n' > "$H/seed/issue-1.md"
rc 0 "reset.sh --reseed --clear-log after swapping the request" "$H/reset.sh" --reseed --clear-log
eq "reseed: new title" "$(jq -r '.issues["1"].title' "$H/gh-state/state.json")" "Add a dark mode"
eq "reseed: new body" "$(jq -j '.issues["1"].body' "$H/gh-state/state.json")" "$(printf 'Please add a dark mode.\n\nOpen question: per user or global?\n')"
rc 0 "a plain reset keeps the new title" "$H/reset.sh" --fake-only
eq "reset: title survives" "$(jq -r '.issues["1"].title' "$H/gh-state/state.json")" "Add a dark mode"
: > "$H/seed/issue-1.title"
out=$("$H/reset.sh" --reseed 2>&1); r=$?
eq "reseed: empty title file fails" "$r" 1
has "reseed: empty title file says why" "$out" "seed/issue-1.title"
eq "reseed: failed reseed keeps the last seed" "$(jq -r '.issues["1"].title' "$H/gh-seed/state.json")" "Add a dark mode"
rm -f "$H/seed/issue-1.title"
out=$("$H/reset.sh" --reseed 2>&1); r=$?
eq "reseed: missing title file fails" "$r" 1
has "reseed: missing title file says why" "$out" "seed/issue-1.title"
printf 'one\ntwo\n' > "$H/seed/issue-1.title"
out=$("$H/reset.sh" --reseed 2>&1); r=$?
eq "reseed: two-line title file fails" "$r" 1
printf 'first\nsecond' > "$H/seed/issue-1.title"
out=$("$H/reset.sh" --reseed 2>&1); r=$?
eq "reseed: two lines without a final newline fail" "$r" 1
has "reseed: two-line title file says why" "$out" "must hold one line"
eq "reseed: two-line title keeps the last seed" "$(jq -r '.issues["1"].title' "$H/gh-seed/state.json")" "Add a dark mode"

echo "== fixtures.sh"
F="$T/fx"
eval "$("$IT/fixtures.sh" "$F" "$BASE" 2>/dev/null)"
eq "fixture env points at the fixture" "$GH_FAKE_STATE|$GH_FAKE_LOG|$GH_FAKE_ORIGIN" "$F/gh-state|$F/gh.log|$F/origin.git"
eq "fixture master" "$(git -C "$F/repo" rev-parse HEAD)" "$BASE"
eq "fixture .stenswf layout" "$(cd "$F/repo/.stenswf" && find . -mindepth 1 -maxdepth 1 | sort | tr '\n' ' ')" \
  "./.archive ./.out-of-scope ./101 ./102 ./103 ./104 ./105 ./106 ./README.md ./_feedback ./_runs ./notes "
ok_files=1
for d in 101 102 103 104 105 106 .archive/106 _runs _feedback .out-of-scope notes; do
  [ -n "$(find "$F/repo/.stenswf/$d" -type f)" ] || { ok_files=0; bad "fixture: $d holds a file"; }
done
[ "$ok_files" = 0 ] || ok "fixture: every folder holds a file"
if cmp -s "$F/repo/.stenswf/106/plan-light.md" "$F/repo/.stenswf/.archive/106/plan-light.md"; then bad "fixture: .archive/106 differs from 106"
else ok "fixture: .archive/106 differs from 106"; fi
cd "$F/repo"
eq "fixture issues" "$(gh issue list --state all --json number,state,stateReason -q 'map("\(.number):\(.state):\(.stateReason)") | join(" ")')" \
  "106:CLOSED:COMPLETED 105:CLOSED:COMPLETED 103:CLOSED:NOT_PLANNED 102:CLOSED:COMPLETED 101:OPEN:"
rc 1 "fixture: 104 does not exist" gh issue view 104 --json state
out=$(gh issue view 105 --json state 2>&1); r=$?
eq "fixture: issue view 105 fails" "$r" 1; has "fixture: 105 failure message" "$out" "HTTP 502"
rc 1 "fixture: api issues/105 fails" gh api "repos/{owner}/{repo}/issues/105"
rc 1 "fixture: issue view URL of 105 fails" gh issue view https://github.com/test-owner/stenswf-it/issues/105
rc 0 "fixture: issue view 102 works" gh issue view 102 --json state
rc 0 "fixture: api issues/1050-like neighbour works" gh api "repos/{owner}/{repo}/issues/106"
eq "fixture: the three 105 reads logged as injected" "$(jq -s 'map(select(.injected != null)) | length' "$F/gh.log")" 3
eq "fixture: found by the clone's config without env" \
  "$(env -u GH_FAKE_STATE -u GH_FAKE_LOG -u GH_FAKE_ORIGIN gh issue view 101 --json title -q .title)" "Retry flaky downloads"
git checkout -q -b fx-branch; echo fx > fx.txt; git add fx.txt; git commit -qm fx; git push -q -u origin fx-branch 2>/dev/null
FXPR=$(basename "$(gh pr create --base master --title fx --body "Closes #101")")
eq "fixture: PR numbering is the fixture's" "$FXPR" 107
echo fx2 >> fx.txt; git commit -qam fx2; git push -q origin fx-branch 2>/dev/null
eq "fixture: push hook updates the fixture's PR head" "$(jq -r '.pulls["107"].head_sha' "$F/gh-state/state.json")" "$(git rev-parse HEAD)"
rc 0 "fixture: merge.sh with the fixture env" "$IT/merge.sh" 107
eq "fixture: merged in the fixture remote, #101 closed" \
  "$(git --git-dir="$F/origin.git" rev-parse master)/$(gh issue view 101 --json state -q .state)" "$(git rev-parse HEAD)/CLOSED"
cd "$T/repo"
eval "$("$IT/fixtures.sh" --outage "$T/fx2" "$BASE" 2>/dev/null)"
cd "$T/fx2/repo"
rc 1 "outage fixture: issue list fails" gh issue list --state closed
rc 1 "outage fixture: repo view fails" gh repo view --json name
eq "outage fixture: every call logged as injected" "$(jq -s 'all(.[]; .injected != null and .exit == 1)' "$T/fx2/gh.log")" true
cd "$T/repo"
export GH_FAKE_STATE="$T/state" GH_FAKE_ORIGIN="$T/origin.git" GH_FAKE_LOG="$T/gh.log" GH_FAKE_CLONE="$T/repo"
rc 1 "fixtures.sh refuses a non-empty dest" "$IT/fixtures.sh" "$F" "$BASE"

echo "== run kit (render.sh, stallwatch.sh)"
KIT="$SRC/plugins/stenswf/tests/harness/run-kit"
if [ ! -d "$KIT" ]; then bad "run kit present in the source repo" "$KIT"; else
  printf 'a={{A}} b={{B}}\n' > "$T/tpl.md"
  eq "render: replaces every key" "$(bash "$KIT/render.sh" "$T/tpl.md" A=x 'B=y & z/\1' UNUSED=u)" 'a=x b=y & z/\1'
  out=$(bash "$KIT/render.sh" "$T/tpl.md" A=x 2>&1); r=$?
  eq "render: a placeholder left without a value fails" "$r" 1; has "render: names the placeholder" "$out" "{{B}}"
  rc 2 "render: usage error without a template" bash "$KIT/render.sh"
  for t in attended-worker coordinated-worker; do
    rc 0 "render: $t.md has only documented keys" bash "$KIT/render.sh" "$KIT/$t.md" \
      IT=/it PRIV=/priv RUN=run-x STEP=01 SKILL=triage-issue ARGS=1 RUN_ID_LINE= EXTRA= EXTRA_SKILLS=
  done
  cw() { bash "$KIT/render.sh" "$KIT/coordinated-worker.md" IT=/it RUN=run-x STEP=05 SKILL=ship-light ARGS=3 \
           RUN_ID_LINE= EXTRA= "$@" 2>&1 | grep -E '^(SKILLS TO LOAD|render):'; }
  has "render: coordinated-worker.md needs EXTRA_SKILLS" "$(cw)" "{{EXTRA_SKILLS}}"
  eq "render: an empty EXTRA_SKILLS keeps the base skills" "$(cw EXTRA_SKILLS=)" \
    "SKILLS TO LOAD: /it/plugin/skills/tdd/SKILL.md, /it/plugin/skills/brevity/SKILL.md"
  eq "render: EXTRA_SKILLS adds ship-light's skills" \
    "$(cw EXTRA_SKILLS=", /it/plugin/skills/clean-code/SKILL.md, /it/plugin/skills/lint-escape/SKILL.md")" \
    "SKILLS TO LOAD: /it/plugin/skills/tdd/SKILL.md, /it/plugin/skills/brevity/SKILL.md, /it/plugin/skills/clean-code/SKILL.md, /it/plugin/skills/lint-escape/SKILL.md"
  has "render: coord-relay.md lets an item read the code snapshot its prompt names" \
    "$(bash "$KIT/render.sh" "$KIT/coord-relay.md" IT=/it PROMPT=/it/p.md RO=)" \
    "the dispatch directory your prompt names, plus any code snapshot your prompt names"
  rc 0 "render: relay.md has only documented keys" bash "$KIT/render.sh" "$KIT/relay.md" \
    IT=/it PROMPT=/it/p.prompt.md OUT=/it/p.out.md FAILED=/it/p.failed
  rc 0 "render: coord-relay.md has only documented keys" bash "$KIT/render.sh" "$KIT/coord-relay.md" \
    IT=/it PROMPT=/it/p.md RO=
  rc 0 "render: owner.md has only documented keys" bash "$KIT/render.sh" "$KIT/owner.md" SHEET=/priv/owner-intent.md
  SW="$T/sw"; mkdir -p "$SW/results"; touch -d '-1 hour' "$SW/results/old"
  out=$(STALLWATCH_POLL=1 timeout 20 bash "$KIT/stallwatch.sh" "$SW" 2 30)
  has "stallwatch: reports a stall when nothing changed" "$out" "STALL: no harness progress for "
  out=$( (while :; do touch "$SW/results/busy"; sleep 1; done) & b=$!
         STALLWATCH_POLL=1 timeout 20 bash "$KIT/stallwatch.sh" "$SW" 100 3; kill "$b")
  has "stallwatch: ends at its bound so the caller re-arms it" "$out" "REARM: "
  eq "stallwatch: removes its sentinel when it ends" "$(ls -A "$SW" | grep -c stallwatch)" 0
  rc 2 "stallwatch: usage error without a harness dir" bash "$KIT/stallwatch.sh"
fi

echo "== log"
(unset TZ; gh api user >/dev/null); near=$(date -u -d "$(lastlog | jq -r .time)" +%s)
near=$(( $(date -u +%s) - near )); eq "logged in UTC, with no TZ set" "$([ "${near#-}" -le 60 ] && echo yes)" yes
eq "every call logged with exit" "$(jq -s 'all(.[]; has("time") and has("cwd") and has("argv") and has("exit"))' "$GH_FAKE_LOG")" true
eq "calls from outside the harness are tagged outside" \
  "$(jq -s --arg s "$SRC" '[.[] | select(.cwd == "/" or .cwd == $s)] | (length > 0) and all(.outside == true)' "$GH_FAKE_LOG")" true
eq "calls from inside the harness carry no outside tag" \
  "$(jq -s --arg t "$T/" '[.[] | select(.cwd | startswith($t))] | (length > 0) and all(has("outside") | not)' "$GH_FAKE_LOG")" true
eq "live gh-state and gh.log untouched" "$(cat "$IT/gh-state/state.json" "$IT/results/gh.log" 2>/dev/null | sha256sum)" "$LIVE_SUM"

echo
echo "selftest: $pass passed, $fail failed"
cd "$IT" || exit 1
[ "$fail" -eq 0 ] && rm -rf "$T"
[ "$fail" -eq 0 ]
