#!/usr/bin/env bash
# The forge's operations (scripts/forge.sh) over a fake `gh api` that serves
# canned REST answers: what each operation prints for what GitHub says, what a
# failed read does, and that both thread transports give one answer.
#
# Run:  bash plugins/stenswf/tests/forge.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
FORGE="$HERE/../scripts/forge.sh"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export API="$WORK/api" CALLS="$WORK/calls"; mkdir -p "$API" "$WORK/bin"; : > "$CALLS"

# The file "<METHOD> <path>" under $API, its slashes as dots, is the answer to
# that request, `.2` its second page, `.fail` its failure ("<code> <message>").
cat > "$WORK/bin/gh" <<GHEOF
#!/usr/bin/env bash
. "$HERE/lib/gh-api.sh"
all=""; case " \$* " in *" --paginate "*) all=1 ;; esac
gh_api "\$@"
f="\$API/\$METHOD \${P//\//.}"
{ printf '%s %s' "\$METHOD" "\$P"
  for k in q state head event body title base state_reason 'assignees[]' sub_issue_id id sha merge_method; do
    [ -z "\${PARAM[\$k]+x}" ] || printf ' %s=%s' "\$k" "\${PARAM[\$k]}"; done; echo "\${INPUT:+ \$INPUT}"; } >> "\$CALLS"
[ ! -f "\$f.fail" ] || { read -r c m < "\$f.fail"; http "\$c" "\$m"; }
n=\$(param page); n=\${n:-1}; [ "\$n" = 1 ] || f="\$f.\$n"
if [ ! -f "\$f" ]; then [ "\$n" = 1 ] && http 404 "Not Found: \$P" || { echo '[]'; exit 0; }; fi
cat "\$f"; [ -z "\$all" ] || [ ! -f "\$f.2" ] || cat "\$f.2"
GHEOF
chmod +x "$WORK/bin/gh"; PATH="$WORK/bin:$PATH"
f()     { bash "$FORGE" "$@"; }
serve() { cat > "$API/${1//\//.}"; }            # serve "<METHOD> <path>[.<page>]" < json
broken() { echo "$2" > "$API/${1//\//.}.fail"; } # broken "<METHOD> <path>" "<code> <message>"
mended() { rm -f "$API/${1//\//.}.fail"; }
W=https://github.com/o/r

# pull <n> <body> [<jq edit>]: PR <n> on GitHub, open, into the default branch.
pull() {
  jq -n --argjson n "$1" --arg b "$2" --arg w "$W" '{number: $n, html_url: "\($w)/pull/\($n)", title: "T", body: $b,
    state: "open", merged_at: null, draft: false, user: {login: "dev"}, mergeable: true, merge_commit_sha: "m\($n)",
    head: {ref: "impl/7-x", sha: "h\($n)"}, base: {ref: "main", sha: "b0", repo: {default_branch: "main"}}} | '"${3:-.}" \
    | serve "GET pulls/$1"
}
echo '{"login": "me"}' | serve "GET user"
repo() { jq -n --arg w "$W" --argjson p "${1:-true}" '{html_url: $w, full_name: "o/r", default_branch: "main", permissions: {push: $p}}' | serve "GET "; }
repo

# --- the contract -------------------------------------------------------------
OUT=$(f nonsense 2>&1); assert_eq "an unknown operation is a usage error" "$?" "2"
assert_match "that lists the operations" "$OUT" "issue_json <issue>"
OUT=$(f issue_json 2>&1); assert_eq "a missing argument is a usage error" "$?:$OUT" "2:usage: forge.sh issue_json <issue>; <issue> is missing or empty"
for a in "issue_get body ''" "viewer extra" "issue_json 7 8" "comment issue 7"; do eval "f $a" >/dev/null 2>&1; assert_eq "so is: $a" "$?" "2"; done
f comment issue 7 "$WORK/none" >/dev/null 2>&1; assert_eq "an unreadable body file is refused before any request" "$?:$(grep -c POST "$CALLS")" "2:0"
UNDEF=$(. "$FORGE"; sed -n "/^_FORGE_OPS='/,/^'/p" "$FORGE" | sed '1d;$d' | while read -r op _; do
  declare -F "backend_$op" >/dev/null || echo "$op"; done)
assert_eq "the backend defines every operation of the contract" "$UNDEF" ""
assert_eq "sourcing works under set -eu, twice" "$(bash -euc '. "$1"; . "$1"; forge viewer' _ "$FORGE")" "me"

# --- which issues a body closes -------------------------------------------------
closes() { pull 9 "$1" "${2:-.}"; f pr_closes 9 | paste -sd' ' -; }
T='`'
while IFS='|' read -r want body; do
  assert_eq "closes [$want]: $body" "$(closes "$(printf '%b' "$body")")" "$want"
done <<TABLE
7|Closes #7
7|close #7
7|closed #7
7|fix #7
7|fixes #7
7|fixed #7
7|resolve #7
7|resolves #7
7|RESOLVED: #7
7|Why.\n\nCloses #7\r\n
7 8|Closes #7, closes #8
7|Closes #7, #8
7|Closes #7\nCloses #7
7|Closes o/r#7
7|Closes O/R#7
7|Closes $W/issues/7
|Closes x/y#7
|Closes https://github.com/x/y/issues/7
|Closes https://gitlab.com/o/r/issues/7
|See #7
|Discloses #7
|Closes#7
|Closes #7th
|Write ${T}Closes #7${T} in the body
|${T}${T}a ${T} Closes #7${T}${T}
7|A stray ${T} tick.\n\nCloses #7, not ${T}#8
|${T}${T}${T}\nCloses #7\n${T}${T}${T}
8|${T}${T}${T}md\nCloses #7\n${T}${T}${T}\nCloses #8
|~~~\nCloses #7\n${T}${T}${T}\nCloses #8\n~~~
|${T}${T}${T}\nCloses #7
|<!-- Closes #7 -->
8|<!--\nCloses #7\n-->\nCloses #8
8|${T}<!--${T} Closes #8 ${T}-->${T}
TABLE
assert_eq "an empty body closes nothing" "$(closes "" '.body = null')" ""
# What a PR is about does not depend on its base (#165): a PR into a PRD's
# feature branch is reviewed for its slice. What was delivered does: below,
# pr_merged_closing counts only the base it is asked for.
assert_eq "a PR into another branch names its issues too" "$(closes "Closes #7" '.base.ref = "prd/6-integration"')" "7"

# --- one PR ----------------------------------------------------------------------
for c in true:MERGEABLE false:CONFLICTING null:UNKNOWN; do
  pull 9 x ".mergeable = ${c%%:*}"; assert_eq "mergeable ${c%%:*} reads ${c#*:}" "$(f pr_get mergeable 9)" "${c#*:}"
done
pull 9 x '.state = "closed" | .merged_at = "2026-01-01T00:00:00Z"'; assert_eq "a merged PR reads MERGED" "$(f pr_get state 9)" "MERGED"
pull 9 x '.state = "closed"'; assert_eq "a closed one CLOSED" "$(f pr_get state 9)" "CLOSED"
pull 9 x; assert_eq "an open one OPEN, by its URL too" "$(f pr_get state "$W/pull/9/files")" "OPEN"
f pr_get nope 9 >/dev/null 2>&1 && fail "an unknown field fails" || ok "an unknown field fails"
jq -s '[(.[0] | .number = 12 | .state = "closed"), .[0]]' "$API/GET pulls.9" | serve "GET pulls"
assert_eq "a branch names its open PR, not a newer closed one" "$(f pr_get number impl/7-x)" "9"
assert_match "asking GitHub for that head" "$(cat "$CALLS")" "head=o:impl%2F7-x"
git checkout -qb impl/7-x; git -c user.name=t -c user.email=t@t commit -q --allow-empty -m c; assert_eq "no PR given: the current branch's" "$(f pr_get number)" "9"
git config branch.impl/7-x.merge refs/pull/9/head; echo '[]' | serve "GET pulls"
assert_eq "a fork's PR checked out by gh is found by its recorded ref" "$(f pr_get number)" "9"
head_asked() { : > "$CALLS"; f pr_json >/dev/null 2>&1; grep -o 'head=[^ ]*' "$CALLS"; }
git config branch.impl/7-x.merge refs/heads/impl/7-x; git config branch.impl/7-x.remote fork; git remote add fork git@github.com:forker/r.git
assert_eq "a branch pushed to a fork is looked for under the fork's owner" "$(head_asked)" "head=forker:impl%2F7-x"
git config branch.impl/7-x.remote https://github.com/other/r; assert_eq "also when its remote is a URL" "$(head_asked)" "head=other:impl%2F7-x"
git config branch.impl/7-x.remote /srv/git/r.git; assert_eq "a local remote names no owner" "$(head_asked)" "head=o:impl%2F7-x"
# A local branch may track a remote one of another name, unless it was only cut from it.
track() { git config branch.impl/7-x.remote "$1"; git config branch.impl/7-x.merge "refs/heads/$2"; }
track fork feature; assert_eq "a local branch that tracks another name is looked for under that" "$(head_asked)" "head=forker:feature"
assert_eq "a branch named in the call is taken as named" "$(: > "$CALLS"; f pr_json impl/7-x >/dev/null 2>&1; grep -o 'head=[^ ]*' "$CALLS")" "head=forker:impl%2F7-x"
git remote set-url --push fork git@github.com:pusher/r.git; assert_eq "the owner is that of the push URL" "$(head_asked)" "head=pusher:feature"
git update-ref refs/remotes/fork/impl/7-x HEAD; assert_eq "one pushed under its own name keeps it" "$(head_asked)" "head=pusher:impl%2F7-x"
git update-ref -d refs/remotes/fork/impl/7-x
git remote add mine git@github.com:mine/r.git; git config branch.impl/7-x.pushRemote mine; git update-ref refs/remotes/mine/impl/7-x HEAD
assert_eq "so does one pushed to another remote than it tracks" "$(head_asked)" "head=mine:impl%2F7-x"
git remote remove mine; git config --unset branch.impl/7-x.pushRemote || true
track fork main; assert_eq "one cut from the default branch is not looked for there" "$(head_asked)" "head=pusher:impl%2F7-x"
track fork feature; f pr_json >/dev/null 2>&1; assert_eq "no PR for a branch is exit 3" "$?" "3"
broken "GET pulls" "502 Bad Gateway"; f pr_get number >/dev/null 2>&1; assert_eq "a failed lookup is not" "$?" "1"; mended "GET pulls"
git remote remove fork
git config --remove-section branch.impl/7-x

# --- another repository's URL -------------------------------------------------------
: > "$CALLS"
for op in "pr_get number" "pr_json" "comments pr" "issue_get body"; do
  f $op https://github.com/x/y/pull/9 >/dev/null 2>"$WORK/err"; assert_eq "$op refuses another repository's URL" "$?" "1"
done
assert_match "naming it" "$(cat "$WORK/err")" "https://github.com/x/y/pull/9 is not in $W"
echo b | f comment pr https://github.com/x/y/pull/9 - >/dev/null 2>&1; f issue_close https://github.com/x/y/issues/9 >/dev/null 2>&1
assert_eq "and no write, nor any other read, is made" "$(grep -vc '^GET $' "$CALLS")" "0"
assert_eq "this repository's URL is taken in any case" "$(f pr_get number https://GitHub.com/O/R/pull/9)" "9"
OUT=$(f pr_json other 2>&1); assert_eq "a branch without a PR fails, saying so" "$?:$OUT" "3:forge: no pull request found for branch 'other'"

# --- failed reads ------------------------------------------------------------------
broken "GET pulls/9" "502 Bad Gateway"
for op in pr_json pr_closes pr_checks threads; do
  OUT=$(f $op 9 2>"$WORK/err"); assert_eq "$op on a 502 fails and prints nothing" "$?:$OUT" "1:"
done 2>/dev/null
mended "GET pulls/9"
OUT=$(f issue_json 404 2>"$WORK/err"); assert_eq "an unknown issue fails and prints nothing" "$?:$OUT" "1:"
assert_match "naming the failure" "$(cat "$WORK/err")" "HTTP 404"

# --- issues and comments -------------------------------------------------------------
iss() { jq -n --argjson n "$1" --arg w "$W" '{number: $n, id: ($n + 5000), html_url: "\($w)/issues/\($n)", title: "I\($n)", body: null, state: "open",
  state_reason: null, user: {login: "dev"}, parent_issue_url: "https://api.github.com/repos/o/r/issues/3"} | '"${2:-.}"; }
iss 7 | serve "GET issues/7"
assert_eq "an issue's shape" "$(f issue_json 7)" \
  '{"number":7,"url":"https://github.com/o/r/issues/7","title":"I7","body":"","state":"open","state_reason":null,"author":"dev","assignees":[],"parent":3}'
{ for i in $(seq 1 99); do iss "$i" ".body = (\"x\" * 3000)"; done; iss 100 '.pull_request = {url: "u"}'; } | jq -s . | serve "GET issues"
{ iss 101; iss 102; } | jq -s . | serve "GET issues.2"
assert_eq "a list reads every page and leaves PRs out" "$(f issue_list all 1000 | jq -c '[length, last.number]')" "[101,102]"
assert_eq "a limit counts issues only, across pages" "$(f issue_list all 100 | jq -c '[length, last.number]')" "[100,101]"
echo '{"total_count": 1, "incomplete_results": false, "items": []}' | serve "GET search/issues"
f issue_search "dark mode" >/dev/null
assert_match "a search asks for issues of this repository, in title and body" "$(tail -n1 "$CALLS")" "q=repo:o/r is:issue in:title,body dark mode"
echo '{"total_count": 1, "incomplete_results": true, "items": []}' | serve "GET search/issues"
f issue_search x >/dev/null 2>&1; assert_eq "a search GitHub cut short fails" "$?" "1"

cm() { jq -n --argjson id "$1" --arg u "$2" --arg a "$3" '{id: $id, html_url: "u#issuecomment-\($id)", user: (if $u == "" then null else {login: $u} end),
  author_association: $a, body: "b\($id)", created_at: "t"}'; }
{ cm 1 me NONE; cm 2 owner OWNER; } | jq -s . | serve "GET issues/7/comments"
{ cm 3 stranger CONTRIBUTOR; cm 4 "ci[bot]" NONE; cm 5 "" NONE; } | jq -s . | serve "GET issues/7/comments.2"
assert_eq "comments: every page, whose they are and whom to trust" \
  "$(f comments issue 7 | jq -r '.[] | "\(.id) \(.author) \(.mine) \(.trusted)"' | paste -sd';' -)" \
  "1 me true true;2 owner false true;3 stranger false false;4 ci false false;5 ghost false false"
broken "GET user" "502 Bad Gateway"; f comments issue 7 >/dev/null 2>&1; assert_eq "an account that cannot be read fails the read" "$?" "1"
broken "GET user" "403 API rate limit exceeded"; f comments issue 7 >/dev/null 2>&1; assert_eq "so does a rate limit" "$?" "1"
broken "GET user" "403 Resource not accessible by integration"
echo '{"data": {"viewer": {"login": "ci"}}}' | serve "POST graphql"
assert_eq "an app's token asks GraphQL, and is named as REST names it" "$(f viewer)" "ci[bot]"
echo '{"data": {"viewer": {"login": "ci[bot]"}}}' | serve "POST graphql"
assert_eq "so its own comments are found, and only its own" "$(f comments issue 7 | jq -c 'map(select(.mine) | .id)')" "[4]"
OUT=$(FAKE_NO_GRAPHQL=1 f viewer 2>"$WORK/err"); assert_match "when neither tells, it fails with REST's reason" "$?:$OUT$(cat "$WORK/err")" "1:gh: Resource not accessible"
mended "GET user"; rm "$API/POST graphql"
assert_eq "a PR's author is named as the viewer is, so an app never approves its own" "$(pull 9 x '.user.login = "ci[bot]"'; f pr_get author 9)" "ci[bot]"; pull 9 x
(. "$FORGE"; _gh_field draft "a shape" "") >/dev/null 2>&1 && fail "an empty answer is no missing field" || ok "an empty answer is no missing field"
assert_eq "a field that is false is printed as such" "$(. "$FORGE"; _gh_field draft "a shape" '{"draft": false}'; echo "$?")" $'false\n0'

echo '{"html_url": "u#1", "id": 1}' | tee "$API/POST issues.7.comments" "$API/PATCH issues.comments.4" "$API/PATCH issues.7" "$API/POST issues" \
  "$API/POST pulls" "$API/POST issues.7.assignees" "$API/DELETE issues.7.assignees" "$API/POST issues.3.sub_issues" "$API/PATCH pulls.9" > "$API/POST pulls.9.reviews"
echo '' > "$API/DELETE issues.comments.4"
printf 'true' > "$WORK/body"; : > "$CALLS"
{ f comment issue 7 "$WORK/body"; echo hi | f comment issue 7 -; f comment_edit issue 7 4 "$WORK/body"; f comment_delete issue 7 4
  f issue_create "A = b" "$WORK/body"; f issue_edit_body 7 "$WORK/body"; f issue_close 7; f issue_close 7 "not planned"
  f issue_assign 7; f issue_unassign 7; f sub_issue_add 3 7
  f pr_create impl/7-x main T "$WORK/body"; f pr_edit_body 9 "$WORK/body"; f pr_approve 9 fine; } > "$WORK/out" 2>&1
assert_eq "each write sends one request" "$(grep -v '^GET' "$CALLS")" 'POST issues/7/comments body=true
POST issues/7/comments body=hi

PATCH issues/comments/4 body=true
DELETE issues/comments/4
POST issues body=true title=A = b
PATCH issues/7 body=true
PATCH issues/7 state=closed state_reason=completed
PATCH issues/7 state=closed state_reason=not_planned
POST issues/7/assignees assignees[]=me
DELETE issues/7/assignees assignees[]=me
POST issues/3/sub_issues sub_issue_id=5007
POST pulls head=impl/7-x body=true title=T base=main
PATCH pulls/9 body=true
POST pulls/9/reviews event=APPROVE body=fine'
assert_eq "and prints the URL of what it made, or nothing" "$(sort -u "$WORK/out")" "u#1"

# --- the merged PR that closes an issue --------------------------------------------------
hits() { jq -s '{total_count: length, incomplete_results: false, items: .}' | serve "GET search/issues"; }
hit() { jq -n --argjson n "$1" --arg b "$2" --arg w "$W" '{number: $n, html_url: "\($w)/pull/\($n)", body: $b}'; }
M='.state = "closed" | .merged_at = "2026-01-02T00:00:00Z"'
pull 20 "Closes #7" "$M"; pull 21 "Closes #7" "$M | .base.ref = \"impl/6-y\""
{ hit 20 "Closes #7"; hit 21 "Closes #7"; hit 22 "mentions 7"; } | hits; : > "$CALLS"
assert_eq "it is the one into the base that closes the issue" "$(f pr_merged_closing 7 main)" \
  '{"number":20,"url":"https://github.com/o/r/pull/20","merge_sha":"m20","merged_at":"2026-01-02T00:00:00Z"}'
assert_nomatch "a PR that only mentions it is not read" "$(cat "$CALLS")" "pulls/22"
assert_eq "asked for another base, the one merged there" "$(f pr_merged_closing 7 impl/6-y | jq .number)" "21"
hit 22 "mentions 7" | hits; assert_eq "none closes it: null" "$(f pr_merged_closing 7 main)" "null"
for i in $(seq 100 199); do hit "$i" "7"; done | hits
OUT=$(f pr_merged_closing 7 main 2>&1); assert_eq "a full page without it: refused, never null" "$?:${OUT##*: }" "3:the search found 100 or more"

# --- checks ---------------------------------------------------------------------------------
pull 9 x
run() { jq -n --arg n "$1" --arg c "$2" --argjson id "$3" --argjson suite "${4:-1}" '{name: $n, id: $id, app: {id: 15368, slug: "github-actions"}, html_url: "l\($id)",
  check_suite: {id: $suite}, started_at: "2026-01-01T00:00:0\($id)Z"} + (if ($c | test("^[a-z]+(_progress|ed)$") and ($c | IN("skipped", "cancelled", "timed_out") | not)) then {status: $c, conclusion: null} else {status: "completed", conclusion: $c} end)'; }
runs() { jq -s '{total_count: length, check_runs: .}' | serve "GET commits/h9/check-runs"; }
rules() { jq -n '[{type: "required_status_checks", parameters: {required_status_checks: ($ARGS.positional | map({context: .}))}}]' --args "$@" | serve "GET rules/branches/main"; }
echo '{"statuses": []}' | serve "GET commits/h9/status"; echo '{"protection": {"enabled": false}}' | serve "GET branches/main"; rules
runs </dev/null; assert_eq "no checks at all" "$(f pr_checks 9)" '{"req":[],"all":[]}'
{ run unit success 1; run lint skipped 2; run e2e in_progress 3; run old failure 4; } | runs
echo '{"statuses": [{"context": "deploy", "state": "pending", "target_url": null}]}' | serve "GET commits/h9/status"
rules unit; echo '{"protection": {"required_status_checks": {"contexts": ["deploy"], "checks": [{"context": "deploy"}, {"context": "never"}]}}}' | serve "GET branches/main"
OUT=$(f pr_checks 9)
assert_eq "every check with its state, commit statuses included" "$(jq -r '.all | map("\(.name) \(.state)") | sort | join(", ")' <<<"$OUT")" \
  "deploy PENDING, e2e IN_PROGRESS, lint SKIPPED, old FAILURE, unit SUCCESS"
assert_eq "a check run names its app, a commit status none" "$(jq -r '.all[] | select(.name | IN("unit", "deploy")) | "\(.name) \(.app)"' <<<"$OUT" | sort | paste -sd, -)" "deploy null,unit github-actions"
assert_eq "required by protection or ruleset; one that never ran is EXPECTED, not missing" \
  "$(jq -r '.req | map("\(.name) \(.state)") | join(", ")' <<<"$OUT")" "deploy PENDING, never EXPECTED, unit SUCCESS"
echo '{"statuses": []}' | serve "GET commits/h9/status"; echo '{}' | serve "GET branches/main"
jq -n '{workflow_runs: [{check_suite_id: 1, workflow_id: 50, event: "push"}, {check_suite_id: 2, workflow_id: 50, event: "push"},
  {check_suite_id: 3, workflow_id: 60, event: "push"}]}' | serve "GET actions/runs"
{ run unit failure 1 1; run unit success 2 2; } | runs; assert_eq "a rerun replaces the older run" "$(f pr_checks 9 | jq -c .all)" '[{"name":"unit","state":"SUCCESS","app":"github-actions","app_id":15368}]'
{ run unit failure 1 1; run unit success 3 3; } | runs
assert_eq "a job of the same name in another workflow does not hide a failure" "$(f pr_checks 9 | jq -c '[.all[].state] | sort')" '["FAILURE","SUCCESS"]'
broken "GET rules/branches/main" "403 Upgrade to GitHub Pro or make this repository public"; f pr_checks 9 >/dev/null; assert_eq "a plan without rulesets has none" "$?" "0"
broken "GET rules/branches/main" "502 Bad Gateway"; f pr_checks 9 >/dev/null 2>&1; assert_eq "rules that cannot be read fail" "$?" "1"; mended "GET rules/branches/main"


# A rule may pin the app that must report a check; no app, or -1, is any. An
# app's commit status names it only by its avatar.
echo '{}' | serve "GET branches/main"; { run build success 1; run lint success 2; run any success 3; } | runs
pin() { jq -n --argjson a "$1" '[{type: "required_status_checks", parameters: {required_status_checks: [{context: "build", integration_id: $a}]}}]' | serve "GET rules/branches/main"; }
req() { f pr_checks 9 | jq -c '[.req[] | "\(.name) \(.state)"] | sort'; }
pin 15368; assert_eq "a check of the app a ruleset pins counts" "$(req)" '["build SUCCESS"]'
assert_eq "required_checks names that app" "$(f required_checks main)" '[{"name":"build","app":15368}]'
pin 99; assert_eq "another app's check of that name does not" "$(req)" '["build EXPECTED"]'
echo '{"statuses": [{"context": "build", "state": "failure", "avatar_url": "https://avatars.githubusercontent.com/in/99?v=4"}]}' | serve "GET commits/h9/status"
assert_eq "the pinned app's commit status does" "$(req)" '["build FAILURE"]'; echo '{"statuses": []}' | serve "GET commits/h9/status"
rules; echo '{"protection": {"required_status_checks": {"contexts": ["build", "lint", "any"], "checks": [{"context": "build", "app_id": 99}, {"context": "lint", "app_id": null}, {"context": "any", "app_id": -1}]}}}' | serve "GET branches/main"
assert_eq "branch protection pins alike" "$(req)" '["any SUCCESS","build EXPECTED","lint SUCCESS"]'
echo '{}' | serve "GET branches/main"

# A list of the wrong shape is no empty list.
for a in "check-runs {}" "status {}" 'check-runs {"check_runs": null}'; do
  runs </dev/null; echo '{"statuses": []}' | serve "GET commits/h9/status"; echo "${a#* }" | serve "GET commits/h9/${a%% *}"
  OUT=$(f pr_checks 9 2>/dev/null); assert_eq "$a is an error, not \"no checks\"" "$?:$OUT" "1:"
done; runs </dev/null; echo '{"statuses": []}' | serve "GET commits/h9/status"
: | serve "GET pulls/9/reviews"; f pr_review_decision 9 >/dev/null 2>&1; assert_eq "nor is an empty answer an empty list" "$?" "1"
echo '{}' | serve "GET issues"; rm "$API/GET issues.2"; f issue_list all 5 >/dev/null 2>&1; assert_eq "nor one read up to a limit" "$?" "1"

export STENSWF_CHECKS_INTERVAL=0.2
{ run unit success 1; run slow in_progress 2; } | runs; rules unit
f pr_checks_wait 9 required; assert_eq "waiting for required checks ignores another's" "$?" "0"
(sleep 0.6; { run unit success 1; run slow failure 2; } | runs) & f pr_checks_wait 9; RC=$?; wait
assert_eq "the wait ends when nothing is pending, whatever the outcome" "$RC:$(jq -r '.check_runs[1].conclusion' "$API/GET commits.h9.check-runs")" "0:failure"
rules unit never; OUT=$(STENSWF_CHECKS_EXPECTED=0 f pr_checks_wait 9 required 2>&1)
assert_eq "a required check that never reports ends the wait, named" "$?:$OUT" "3:forge: a required check has not reported: never"
rules unit; echo "502 Bad Gateway" > "$API/GET commits.h9.check-runs.fail"; (sleep 0.3; mended "GET commits/h9/check-runs") & f pr_checks_wait 9 required 2>/dev/null; RC=$?; wait
assert_eq "one failed poll does not end the wait" "$RC" "0"
# The first read says never is missing, the second fails after the time for it is up.
rules unit never; (sleep 0.5; broken "GET commits/h9/check-runs" "502 Bad Gateway") &
OUT=$(STENSWF_CHECKS_INTERVAL=1.2 STENSWF_CHECKS_EXPECTED=1 f pr_checks_wait 9 required 2>&1); RC=$?; wait
assert_eq "a failed poll is never the verdict that a check is missing" "$RC:$(grep -c 'has not reported' <<<"$OUT")" "1:0"; rules unit
broken "GET commits/h9/check-runs" "502 Bad Gateway"; f pr_checks_wait 9 >/dev/null 2>&1; assert_eq "polls that keep failing do, as a failed read" "$?" "1"; mended "GET commits/h9/check-runs"
{ run unit failure 1; run gone failure 2; run lint success 3; } | runs; printf 'boom\n' | serve "GET actions/jobs/1/logs"
OUT=$(f pr_failed_logs 9 2>"$WORK/err"); assert_eq "failed logs: each under its name; one unreadable fails" "$?:$OUT" $'1:== unit (l1)\nboom\n== gone (l2)'
assert_match "and is named" "$(cat "$WORK/err")" "cannot read the log of gone (l2)"

# --- review decision ---------------------------------------------------------------------------
rev() { jq -n --arg u "$1" --arg s "$2" --arg a "${3:-MEMBER}" '{id: 1, user: {login: $u}, state: $s, author_association: $a}'; }
reviews() { jq -s . | serve "GET pulls/9/reviews"; }
dec() { reviews; f pr_review_decision 9; }
assert_eq "no review: nothing" "$(dec </dev/null)" ""
assert_eq "an approval, not undone by a later comment" "$( { rev a APPROVED; rev a COMMENTED; } | dec)" "APPROVED"
assert_eq "one reviewer's change request outweighs another's approval" "$( { rev a CHANGES_REQUESTED; rev b APPROVED; } | dec)" "CHANGES_REQUESTED"
assert_eq "their later approval lifts it" "$( { rev a CHANGES_REQUESTED; rev a APPROVED; } | dec)" "APPROVED"
assert_eq "a dismissed approval is none" "$( { rev a APPROVED; rev a DISMISSED; } | dec)" ""
assert_eq "a stranger's approval does not count" "$(rev x APPROVED CONTRIBUTOR | dec)" ""

# --- merging -----------------------------------------------------------------------------------
# A merge is refused in the operation itself, so no caller can merge into the
# default branch, past a rule, or at a head nobody reviewed.
merging() { jq -n --arg w "$W" --argjson m "$1" '{html_url: $w, full_name: "o/r", default_branch: "main"} + $m' | serve "GET "; }
slice() { pull 9 "Closes #7" '.base.ref = "prd/6-integration" | .mergeable_state = "clean" | .head.repo.full_name = "o/r" | .base.repo.full_name = "o/r" | '"${1:-.}"; }
merge() { : > "$CALLS"; OUT=$(STENSWF_MERGEABLE_WAIT=0 f pr_merge 9 "${1:-h9}" 2>&1); RC=$?; PUT=$(grep '^PUT' "$CALLS"); }
echo '{"sha": "m9", "merged": true}' | serve "PUT pulls/9/merge"
merging '{"allow_merge_commit": true, "allow_squash_merge": true}'
slice; merge; assert_eq "pr_merge: a merge commit, only while the head is the one named" "$RC:$OUT:$PUT" "0:m9:PUT pulls/9/merge sha=h9 merge_method=merge"
merging '{"allow_merge_commit": false, "allow_squash_merge": true}'; merge; assert_match "merge commits disabled: a squash" "$PUT" "merge_method=squash"
merging '{"allow_merge_commit": false, "allow_squash_merge": false, "allow_rebase_merge": true}'; merge
assert_eq "only rebase allowed: refused, nothing sent" "$RC:$PUT" "1:"; assert_match "…handing it back" "$OUT" "merge it by hand"
merging '{}'
while IFS='|' read -r edit why; do
  slice "$edit"; merge; assert_eq "pr_merge refuses, sending nothing: $why" "$RC:$PUT" "1:"; assert_match "…saying so" "$OUT" "$why"
done <<'TABLE'
.base.ref = "main"|its base is main, the default branch
.base.repo.default_branch = "prd/6-integration"|the default branch
.base.repo.default_branch = null|does not say which branch is the default
.head.sha = "h8"|its head is h8, not h9
.head.repo.full_name = "x/r"|its head is in another repository
.head.repo = null|its head is in another repository
.state = "closed"|it is closed
.draft = true|it is a draft
.mergeable_state = "blocked"|a rule of prd/6-integration is not met
.mergeable_state = "behind"|up to date with prd/6-integration
.mergeable_state = "dirty"|it conflicts with prd/6-integration
.mergeable_state = "unknown"|has not said whether it can merge
TABLE
into() { slice "$1"; : > "$CALLS"; OUT=$(f pr_merge 9 h9 "$2" 2>&1); RC=$?; }
into . prd/6-integration; assert_eq "the base named is the PR's: merged" "$RC:$OUT" "0:m9"
assert_eq "…compared on the last read before the write" "$(tail -n 2 "$CALLS" | cut -d' ' -f1,2 | paste -sd,)" "GET pulls/9,PUT pulls/9/merge"
into '.base.ref = "other"' prd/6-integration
assert_eq "the base changed to another branch, not the default one: refused, zero writes" "$RC:$(grep -vc '^GET ' "$CALLS")" "1:0"
assert_match "…saying so" "$OUT" "its base is other, not prd/6-integration"
slice; broken "PUT pulls/9/merge" "409 Head branch was modified"; merge; assert_eq "a merge GitHub refuses fails" "$RC" "1"; mended "PUT pulls/9/merge"
echo '{"merged": false}' | serve "PUT pulls/9/merge"; merge; assert_eq "an answer that says it did not merge is no merge" "$RC" "1"
repo
echo '[]' | serve "GET pulls"; : > "$CALLS"; f pr_list_into merged prd/6-integration >/dev/null
assert_match "pr_list_into asks for that base" "$(cat "$CALLS")" "state=closed base=prd/6-integration"
jq -s '[.[0] | (.number = 1), (.number = 2 | .merged_at = "t"), (.number = 3 | .merged_at = "t"), (.number = 4 | .merged_at = "t")]' "$API/GET pulls.9" | serve "GET pulls"
assert_eq "merged ones only, up to the limit" "$(f pr_list_into merged prd/6-integration 2 | jq -c 'map(.number)')" "[2,3]"
rules unit lint; echo '{}' | serve "GET branches/main"; assert_eq "required_checks: what a branch needs" "$(f required_checks main)" '[{"name":"lint","app":null},{"name":"unit","app":null}]'; rules
broken "GET rules/branches/main" "502 Bad Gateway"; f required_checks main >/dev/null 2>&1; assert_eq "…and a failed read is no empty list" "$?" "1"; mended "GET rules/branches/main"
: > "$CALLS"; f issue_reopen 7 >/dev/null 2>&1; assert_match "issue_reopen" "$(cat "$CALLS")" "PATCH issues/7 state=open"
echo '[{"event": "closed", "created_at": "2026-01-01T00:00:00Z"}, {"event": "reopened", "created_at": "2026-01-02T00:00:00Z"}]' | serve "GET issues/7/events"
echo '[{"event": "reopened", "created_at": "2026-01-04T00:00:00Z"}, {"event": "labeled", "created_at": "2026-01-05T00:00:00Z"}]' | serve "GET issues/7/events.2"
assert_eq "issue_reopened_at: the last reopening, from every page" "$(f issue_reopened_at 7)" "2026-01-04T00:00:00Z"
rm "$API/GET issues.7.events.2"; echo '[{"event": "closed", "created_at": "2026-01-01T00:00:00Z"}]' | serve "GET issues/7/events"
assert_eq "…nothing when it never was" "$(f issue_reopened_at 7; echo "rc $?")" "rc 0"
broken "GET issues/7/events" "502 Bad Gateway"; f issue_reopened_at 7 >/dev/null 2>&1; assert_eq "…and a failed read is no such answer" "$?" "1"; mended "GET issues/7/events"

# --- what people wrote on a PR -------------------------------------------------------------------
pull 9 x
said() { jq -n --argjson id "$1" --arg b "$2" --arg at "$3" --arg u "${4:-owner}" '{id: $id, body: $b, html_url: "l\($id)", user: {login: $u}, author_association: (if $u == "x" then "NONE" else "OWNER" end)}
  + if $at | startswith("s") then {submitted_at: $at[1:], state: "COMMENTED"} else {created_at: $at, updated_at: "\($at)u"} end'; }
said 1 "late" 3 | jq -s . | serve "GET issues/9/comments"
{ said 2 "a review" s2; said 3 "" s4; } | jq -s . | serve "GET pulls/9/reviews"; said 4 "inline" 1 x | jq -s . | serve "GET pulls/9/comments"
assert_eq "pr_feedback: comments, reviews and inline comments, oldest first, empty ones left out" \
  "$(f pr_feedback 9 | jq -r '.[] | "\(.key) \(.trusted) \(.updated_at) \(.body)"')" $'inline-4 false 1u inline\nreview-2 true 2 a review\ncomment-1 true 3u late'
broken "GET pulls/9/reviews" "502 Bad Gateway"; f pr_feedback 9 >/dev/null 2>&1; assert_eq "one failed read fails it" "$?" "1"; mended "GET pulls/9/reviews"
echo '[]' | tee "$API/GET pulls.9.reviews" "$API/GET pulls.9.comments" > "$API/GET issues.9.comments"

# --- review threads, over both transports ------------------------------------------------------
rc() { jq -n --argjson id "$1" --argjson r "$2" --arg u "$3" --arg b "$4" '{id: $id, in_reply_to_id: $r, user: {login: $u}, body: $b,
  pull_request_url: "https://api.github.com/repos/o/r/pulls/9"}'; }
{ rc 5000000001 null rev 'a "quoted" find'; rc 5000000002 null rev two; } | jq -s . | serve "GET pulls/9/comments"
{ rc 5000000003 5000000001 dev fixed; rc 5000000005 5000000004 dev "its root was deleted"; } | jq -s . | serve "GET pulls/9/comments.2"
reviews </dev/null; rc 5000000002 null rev two | serve "GET pulls/comments/5000000002"
gql() { jq -n '{data: {repository: {pullRequest: {reviewThreads: {pageInfo: {}, nodes: ($ARGS.positional | map(split(":")
  | {id: "PRRT_\(.[0])", isResolved: (.[1] == "true"), comments: {nodes: [{url: "u#discussion_r\(.[0])"}]}}))}}}}}' --args "$@"; }
gql 5000000001:true | serve "POST graphql"; gql 5000000002:false 5000000005:false | serve "POST graphql.2"
jq -n '[{comment_ids: [5000000001, 5000000003], resolved: true}, {comment_ids: [5000000002], resolved: false}, {comment_ids: [5000000005], resolved: false}]' \
  | serve "GET pulls/9/ccr/review_threads"
echo '{}' | serve "POST pulls/9/ccr/comments/5000000002/resolve"; echo '{"id": 77}' | serve "POST pulls/9/comments/5000000002/replies"
WANT='{"id":"5000000001","resolved":true,"comments":[{"author":"rev","body":"a \"quoted\" find"},{"author":"dev","body":"fixed"}]}
{"id":"5000000002","resolved":false,"comments":[{"author":"rev","body":"two"}]}
{"id":"5000000004","resolved":false,"comments":[{"author":"dev","body":"its root was deleted"}]}'
for route in GraphQL session; do
  [ "$route" = GraphQL ] || export FAKE_NO_GRAPHQL=1
  assert_eq "$route: every thread, its state and comments, over every page" "$(f threads 9)" "$WANT"
  : > "$CALLS"
  if [ "$route" = GraphQL ]; then
    jq -s 'add * {data: {resolveReviewThread: {thread: {isResolved: true}}}}' "$API/POST graphql" > "$WORK/t"; cp "$API/POST graphql" "$WORK/g1"; cp "$WORK/t" "$API/POST graphql"
  fi
  assert_eq "$route: a thread is resolved" "$(f thread_resolve 5000000002)" "true"
  if [ "$route" = GraphQL ]; then
    assert_match "through its node" "$(tail -n1 "$CALLS")" "id=PRRT_5000000002"; cp "$WORK/g1" "$API/POST graphql"
  else assert_eq "through the session's route" "$(tail -n1 "$CALLS")" "POST pulls/9/ccr/comments/5000000002/resolve"; fi
  assert_eq "$route: a reply prints its ID" "$(echo hi | f thread_reply 5000000002 -)" "77"
done
rc 5000000009 null rev new | jq -s . | serve "GET pulls/9/comments.2"
OUT=$(f threads 9 2>"$WORK/err"); assert_eq "a thread GitHub gives no state for is an error, and nothing is printed" "$?:$OUT" "1:"
assert_match "and named" "$(cat "$WORK/err")" "5000000009"
broken "GET pulls/9/ccr/review_threads" "404 Not Found"; OUT=$(f threads 9 2>"$WORK/err"); assert_eq "neither route: an error" "$?:$OUT" "1:"
assert_match "that says so" "$(cat "$WORK/err")" "refuses GraphQL and has no session route"; mended "GET pulls/9/ccr/review_threads"
unset FAKE_NO_GRAPHQL
for e in "502 Bad Gateway" "403 You have exceeded a secondary rate limit"; do
  broken "POST graphql" "$e"; : > "$CALLS"; f threads 9 >/dev/null 2>&1
  assert_eq "GraphQL that only failed (${e%% *}) is an error, never another route" "$?:$(grep -c ccr "$CALLS")" "1:0"
done; mended "POST graphql"
echo '[]' | serve "GET pulls/9/comments"; rm "$API/GET pulls.9.comments.2"; : > "$CALLS"
assert_eq "no threads: nothing" "$(f threads 9; echo "rc=$?")" "rc=0"

jq -n '[{id: 60, state: "PENDING", user: {login: "me"}}]' | serve "GET pulls/9/reviews"; echo '[]' | serve "GET pulls/9/reviews/60/comments"
f threads 9; assert_eq "a draft review without threads hides none" "$?" "0"
echo '[{"id": 1}]' | serve "GET pulls/9/reviews/60/comments"
OUT=$(f threads 9 2>&1); assert_match "a draft review with threads stops the read" "$?:$OUT" "1:PENDING_REVIEW: PR 9 has an unsubmitted review"
: > "$CALLS"; echo hi | f thread_reply 5000000002 - >/dev/null 2>&1; assert_eq "and a reply, unsent" "$?:$(grep -c POST "$CALLS")" "1:0"

echo '{"id": 61, "state": "COMMENTED"}' | serve "POST pulls/9/reviews"; echo '[{"id": 1}, {"id": 2}]' | serve "GET pulls/9/reviews/61/comments"
OUT=$(jq -n '[{path: "a", line: 1, body: "x", fp: "f"}, {path: "b", line: 2, body: "y"}]' | f review_post 9 "This pass." -)
assert_eq "findings go out as one review; its state and count come back" "$OUT" "COMMENTED 2"
assert_match "submitted at once, on the head" "$(grep 'POST pulls/9/reviews' "$CALLS")" \
  '{"commit_id":"h9","event":"COMMENT","body":"This pass.","comments":[{"path":"a","line":1,"side":"RIGHT","body":"x"},{"path":"b","line":2,"side":"RIGHT","body":"y"}]}'

# --- the skills' own intake blocks, on failed reads -----------------------------------------------
# block <skill> <pattern>: the skill's bash block that holds <pattern>. /tmp first: $HERE may be under it.
block() { awk -v p="$2" '/^```bash/ { b = ""; on = 1; next } /^```/ { if (on && index(b, p)) { printf "%s", b; exit } on = 0 } on { b = b $0 "\n" }' \
  "$HERE/../skills/$1/SKILL.md" | sed "s#/tmp/#$WORK/#g; s#{plugin}#$HERE/..#g; s#<the dedup nouns[^>]*>#dark mode#"; }
export ARGUMENTS=7; echo '[{"number": 1}]' > "$WORK/triage-7-dups.json"
broken "GET search/issues" "502 Bad Gateway"; bash -c "$(block triage-issue issue_search)" >/dev/null 2>&1
assert_eq "triage stops when its duplicate search fails, and leaves no stale result" "$?:$(ls "$WORK" | grep -c dups)" "1:0"
broken "GET issues/7" "502 Bad Gateway"
bash -c "$(block triage-issue issue_json)" >/dev/null 2>&1; assert_eq "and when the issue cannot be read" "$?" "1"
bash -c "$(block prd-from-grill-me issue_)" >/dev/null 2>&1; assert_eq "so does the PRD's intake" "$?" "1"; mended "GET issues/7"
echo '[]' | serve "GET issues/7/comments"; : > "$CALLS"; bash -c "$(block prd-from-grill-me issue_)" >/dev/null
assert_eq "which reads the issue once" "$(head -1 "$WORK/req-7.md"):$(grep -c 'GET issues/7$' "$CALLS")" "# I7:1"

# --- the preflight --------------------------------------------------------------------------------
jq -s . "$API/GET pulls.9" | serve "GET pulls"; echo '[]' | serve "GET pulls/9/ccr/review_threads"; : > "$CALLS"
newest() { jq -n --argjson n "$1" '{data: {repository: {pullRequests: {nodes: $n}}}}' | serve "POST graphql"; }
newest '[{"reviewThreads": {"nodes": []}}]'
assert_eq "check names the backend and the thread transport" "$(f check)" "forge: GitHub, o/r; review threads through GraphQL"
assert_eq "without GraphQL, the session route it proved" "$(FAKE_NO_GRAPHQL=1 f check)" "forge: GitHub, o/r; review threads through the Claude Code session route"
assert_eq "and writes nothing" "$(grep -vE '^GET|^POST graphql' "$CALLS")" ""
blocked() { local out; out=$(f check 2>/dev/null); assert_match "check: $1" "$?:$out" "1:BLOCKED: $2"; }
newest null; blocked "a GraphQL answer without review threads" "cannot read whether a review thread is resolved"
broken "GET user" "401 Bad credentials"; blocked "no login" "cannot read which account gh is logged in as: gh: Bad credentials"; mended "GET user"
broken "POST graphql" "502 Bad Gateway"; blocked "GraphQL failing" "cannot read whether a review thread is resolved: gh: Bad Gateway"
broken "POST graphql" "403 Resource not accessible"; broken "GET pulls/9/ccr/review_threads" "404 Not Found"
blocked "neither route" "cannot read whether a review thread is resolved"; mended "GET pulls/9/ccr/review_threads"
echo '{}' | serve "GET pulls/9/ccr/review_threads"; blocked "a session route that answers something else" "cannot read whether a review thread is resolved"
echo '[]' | serve "GET pulls"; blocked "no PR to prove a route on" "cannot read whether a review thread is resolved"; mended "POST graphql"
assert_match "unless the refusal itself names the session route" "$(FAKE_NO_GRAPHQL=1 f check)" "through the Claude Code session route"
newest '[]'; assert_match "GraphQL proves itself without a PR" "$(f check)" "through GraphQL"
repo false; blocked "a read-only account" "this gh account cannot write to o/r"
printf '#!/bin/sh\necho "none of the git remotes configured for this repository point to a known GitHub host" >&2; exit 1\n' > "$WORK/bin/gh"
blocked "another host, in gh's words" "cannot read this repository through gh api: none of the git remotes configured for this repository point to a known GitHub host"

# --- nothing else calls gh ----------------------------------------------------------------------------
# Skills and scripts name an operation; only the GitHub backend calls gh, so
# another host is one more backend file.
ROOT="$HERE/.."
GH_CALL='(^|[^[:alnum:]_./-])gh[[:space:]]+(api|issue|pr|repo|run|search|label|auth)([^[:alnum:]_]|$)|command -v gh'
for bad in 'gh pr view "$pr"' 'X=$(gh api user)' '   gh issue list' 'run `gh repo view`' 'x && gh run view'; do
  grep -qE "$GH_CALL" <<<"$bad" && ok "the guard catches: $bad" || fail "the guard catches: $bad"
done
for good in 'forge pr_json "$pr"' '"$SHIM/gh" api' 'through gh, the CLI' 'high pressure'; do
  grep -qE "$GH_CALL" <<<"$good" && fail "the guard spares: $good" || ok "the guard spares: $good"
done
assert_eq "only the GitHub backend calls gh" \
  "$(grep -rlE "$GH_CALL" "$ROOT/scripts" "$ROOT"/skills --include='*.sh' | sed 's#.*/\.\./##')" "scripts/forge/github.sh"
# reviewer-environment.md speaks to a reviewer that has no plugin.
assert_eq "no skill or reference tells an agent to run gh" \
  "$(grep -rnE "$GH_CALL" "$ROOT/skills" "$ROOT/references" "$ROOT/README.md" --include='*.md' | grep -v '/reviewer-environment.md:')" ""
assert_eq "nor claims a host the scripts cannot reach" "$(grep -rnwE 'glab|tea' "$ROOT/skills" "$ROOT/references" "$ROOT/README.md")" ""

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
