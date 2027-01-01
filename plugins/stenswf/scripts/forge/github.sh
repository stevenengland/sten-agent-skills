# The GitHub backend of forge.sh, and the only file that calls `gh`. Sourced
# by forge.sh, whose header is the contract; arguments arrive checked.
#
# Everything goes through GitHub's REST API (`gh api`), which every host that
# has `gh` offers; a Claude Code cloud session refuses GraphQL. REST lacks one
# thing, whether a review thread is resolved: see _gh_resolved.

# --- transport ----------------------------------------------------------------

# One request's JSON. gh prints an error's body on stdout: dropped here, so a
# failed read never passes for an answer. gh names the failure on stderr.
# Pass a list on by stdin, not --argjson: bodies soon pass the limit on the
# length of an argument.
_gh_api() {
  local out
  out=$(gh api "$@") || return 1
  printf '%s\n' "$out"
}

# A page that is no array is a broken answer, not an empty list.
_GH_LIST='def list: if type == "array" then . else error("no list") end;'

# Every page of a list, as one array. <jq> finds the items of a page.
#   _gh_all <path> [<jq>]
_gh_all() {
  local out sep='?'
  case $1 in *\?*) sep='&' ;; esac
  out=$(_gh_api --paginate "$1${sep}per_page=100") || return 1
  jq -sc "$_GH_LIST"' map('"${2:-.}"' | list) | add | list' <<<"$out" 2>/dev/null \
    || { echo "forge: GitHub's answer for ${1##*\}/} is not the list expected" >&2; return 1; }
}

# The first <limit> items of a list that pass <keep>, page by page.
#   _gh_first <limit> <jq items> <jq keep> <gh api argument>...
_gh_first() {
  local limit=$1 items=$2 keep=$3 page=1 out all=''; shift 3
  while :; do
    out=$(_gh_api -X GET "$@" -F per_page=100 -F page="$page") || return 1
    out=$(jq -ce "$_GH_LIST $items | list" <<<"$out") || return 1
    all+=$(jq -c ".[] | select($keep)" <<<"$out")$'\n' || return 1
    [ "$(jq length <<<"$out")" -eq 100 ] && [ "$(grep -c . <<<"$all")" -lt "$limit" ] || break
    page=$((page + 1))
  done
  jq -sc --argjson n "$limit" '.[:$n]' <<<"$all"
}

# The API path of an issue or PR given as a number or its URL. Another
# repository's URL is refused: its number would name something else here.
#   _gh_path <issues|pulls> <ref>
_gh_path() {
  local url='^(https?://[^/]+/[^/]+/[^/]+)/(issues|pull)/([0-9]+)([/?#].*)?$' n=${2#\#} there here
  if [[ $2 =~ $url ]]; then
    there=${BASH_REMATCH[1]} n=${BASH_REMATCH[3]}
    here=$(_gh_api --cache 1h 'repos/{owner}/{repo}') && here=$(jq -er .html_url <<<"$here") || return 1
    [ "${there,,}" = "${here,,}" ] || { echo "forge: $2 is not in $here" >&2; return 1; }
  fi
  [[ $n =~ ^[0-9]+$ ]] || { echo "forge: '$2' is no issue or pull request number or URL" >&2; return 1; }
  printf 'repos/{owner}/{repo}/%s/%s\n' "$1" "$n"
}

# The API path of a PR given as a number, its URL or a branch: a branch's open
# PR, else its newest. Without one, the PR `gh pr checkout` recorded for the
# current branch, or that of its remote branch. Exit 3 when a branch has none.
_gh_pull_path() {
  local ref=${1:-} n branch=${1:-}
  if [ -z "$ref" ]; then
    ref=$(git branch --show-current) && [ -n "$ref" ] \
      || { echo "forge: not on a branch; name the pull request" >&2; return 1; }
    n=$(git config "branch.$ref.merge") || n=""
    [[ ! $n =~ ^refs/pull/([0-9]+)/head$ ]] || { _gh_path pulls "${BASH_REMATCH[1]}"; return; }
    branch=$(_gh_remote_branch "$ref" "$n") || return 1
  elif [[ $ref =~ ^#?[0-9]+$ || $ref =~ ^https?:// ]]; then _gh_path pulls "$ref"; return; fi
  n=$(_gh_pulls all "$branch" "$ref") || return 1
  n=$(jq -r '(map(select(.state == "open")) + . | first | .number) // empty' <<<"$n")
  [ -n "$n" ] || { echo "forge: no pull request found for branch '$branch'" >&2; return 3; }
  _gh_path pulls "$n"
}

# The name local <branch> has on its remote: the one it tracks (<merge ref>),
# unless it was pushed under its own or only cut from the default branch.
_gh_remote_branch() {
  local own=$1 tracked=${2#refs/heads/} def
  if [ -n "$tracked" ] && [ "$tracked" != "$own" ] \
    && ! git show-ref -q --verify "refs/remotes/$(git for-each-ref --format='%(push:remotename)' "refs/heads/$own")/$own"; then
    def=$(backend_default_branch) || return 1
    [ "$tracked" = "$def" ] || own=$tracked
  fi
  printf '%s\n' "$own"
}

# The conversation comments of an issue or PR live under issues/.
_gh_comments_path() {
  local p
  if [ "$1" = pr ]; then p=$(_gh_pull_path "$2"); else p=$(_gh_path issues "$2"); fi || return 1
  printf '%s\n' "${p/\/pulls\///issues/}"
}

# --- shapes --------------------------------------------------------------------

# `closing`: the issues a PR's body closes, once each, in order. GitHub's
# documented keywords, before `#n`, `owner/repo#n` or the issue's URL, in the
# PR's own repository. HTML comments, fenced code and code spans do not count;
# one pattern finds them all, so whichever starts first wins.
_GH_JQ='
def login: (.user.login // "ghost") | sub("\\[bot\\]$"; "");
def web: .html_url | sub("/(pull|issues)/[0-9]+$"; "");
def hidden:
  "(?<html><!--[\\s\\S]*?-->)"
  + "|(?<fence>(?:\\A|(?<=\n)) {0,3}(?<f>`{3,}|~{3,})[^\n]*(?:\n[\\s\\S]*?(?:\n {0,3}\\k<f>[`~]*[ \t]*(?=\n|\\z)|\\z)|\\z))"
  + "|(?<span>(?<!`)(?<t>`+)(?!`)(?:(?!\n[ \t]*\n)[\\s\\S])*?(?<!`)\\k<t>(?!`))";
def closing: web as $web | ($web | sub("^https?://[^/]+/"; "") | ascii_downcase) as $repo
  | [(.body // "") | gsub("\r"; "") | gsub(hidden; " ")
     | capture("(?<![A-Za-z0-9_])(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?):?[ \t]+(?:(?<url>https?://[^\\s/]+/[^\\s/]+/[^\\s/]+)/issues/|(?<repo>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)?#)(?<n>[0-9]+)(?![A-Za-z0-9_])"; "gi")
     | select((.url // $web | ascii_downcase) == ($web | ascii_downcase) and (.repo // $repo | ascii_downcase) == $repo)
     | .n | tonumber]
  | reduce .[] as $n ([]; if index([$n]) then . else . + [$n] end);
# An answer without a body field is broken, not an empty body: callers rewrite
# the whole body from this one.
def text: if has("body") then .body // "" else error("GitHub sent no body") end;
def pull: {number, url: .html_url, title, body: text,
  state: (if .merged_at != null then "MERGED" else .state | ascii_upcase end),
  author: (.user.login // "ghost"),
  headRefName: .head.ref, headRefOid: .head.sha, baseRefName: .base.ref, baseRefOid: .base.sha,
  mergeable: (if .mergeable == true then "MERGEABLE" elif .mergeable == false then "CONFLICTING" else "UNKNOWN" end),
  isCrossRepository: (.head.repo.full_name != .base.repo.full_name),
  merge_sha: (if .merged_at then .merge_commit_sha else null end), merged_at: (.merged_at // null),
  closingIssuesReferences: [closing[] | {number: .}]};
def issue: {number, url: .html_url, title, body: text, state, state_reason, author: login,
  assignees: [.assignees[]?.login], parent: (((.parent_issue_url // "") | capture("/(?<n>[0-9]+)$").n | tonumber) // null)};
def members_only: select(.author_association | IN("OWNER", "MEMBER", "COLLABORATOR"));
'

# One field of a shape, raw. <name> names the shape in the error.
_gh_field() {
  jq -rn --arg f "$1" --arg what "$2" 'input | if has($f) then .[$f] | values else error("no field \($f) in \($what)") end' <<<"$3"
}

# --- repository ----------------------------------------------------------------

backend_default_branch() {
  local j
  j=$(_gh_api 'repos/{owner}/{repo}') && jq -er .default_branch <<<"$j"
}

# An app's token may not ask REST who it is, but GraphQL tells it. REST names
# an app `<slug>[bot]` wherever it is an author.
backend_viewer() {
  local j err
  err=$(mktemp) || return 1
  if j=$(_gh_api user 2>"$err"); then j=$(jq -er .login <<<"$j")
  elif _gh_refused "$err" && j=$(_gh_graphql -f query='{viewer{login}}'); then
    j=$(jq -er '.data.viewer.login | sub("\\[bot\\]$"; "") + "[bot]"' <<<"$j")
  else cat "$err" >&2; j=""; fi || j=""
  rm -f "$err"; [ -n "$j" ] && printf '%s\n' "$j"
}

# Whether gh's error message in <file> says the host refuses such a request at
# all: 403, but not for a rate limit, which passes.
_gh_refused() { grep -q 'HTTP 403' "$1" && ! grep -qiE 'rate limit|abuse' "$1"; }

# What is missing, then gh's own last message.
backend_check() {
  local err out why
  command -v gh >/dev/null || { echo "BLOCKED: the GitHub CLI (gh) is not installed; install it and run gh auth login"; return 1; }
  err=$(mktemp) || return 1
  if out=$(_gh_preflight 2>"$err"); then echo "$out"; rm -f "$err"; return 0; fi
  why=$(tail -n1 "$err"); rm -f "$err"
  echo "BLOCKED: $out${why:+: $why}"; return 1
}

# Reads the repository, the login and the threads of the newest PR, no more. A
# repository without a PR proves the session route by the refusal's text, which
# names it.
_gh_preflight() {
  local j out n rc=0 how="GraphQL"
  j=$(_gh_api 'repos/{owner}/{repo}') || { echo "cannot read this repository through gh api"; return 1; }
  jq -e '.permissions.push != false' <<<"$j" >/dev/null \
    || { echo "this gh account cannot write to $(jq -r .full_name <<<"$j"); log in with one that can"; return 1; }
  backend_viewer >/dev/null || { echo "cannot read which account gh is logged in as"; return 1; }
  # shellcheck disable=SC2016  # the variables are GraphQL's
  out=$(_gh_graphql -F owner='{owner}' -F name='{repo}' -f query='query($owner:String!,$name:String!){repository(owner:$owner,name:$name){pullRequests(last:1){nodes{reviewThreads(first:1){nodes{isResolved}}}}}}') || rc=$?
  case $rc in
    0) jq -e '.data.repository.pullRequests.nodes | type == "array" and all(.[]; .reviewThreads.nodes | type == "array")' <<<"$out" >/dev/null ;;
    2) how="the Claude Code session route"
       n=$(_gh_api 'repos/{owner}/{repo}/pulls?state=all&per_page=1') && n=$(jq -r '.[0].number // empty' <<<"$n") \
         && if [ -n "$n" ]; then _gh_all "repos/{owner}/{repo}/pulls/$n/ccr/review_threads" >/dev/null
            else [[ $out == */ccr/review_threads* ]] || { printf '%s\n' "$out" >&2; false; }; fi ;;
    *) false ;;
  esac || { echo "cannot read whether a review thread is resolved"; return 1; }
  echo "forge: GitHub, $(jq -r .full_name <<<"$j"); review threads through $how"
}

# --- issues --------------------------------------------------------------------

backend_issue_json() {
  local p j
  p=$(_gh_path issues "$1") && j=$(_gh_api "$p") && jq -c "$_GH_JQ issue" <<<"$j"
}

backend_issue_get() {
  local j
  j=$(backend_issue_json "$2") && _gh_field "$1" "an issue" "$j"
}

backend_issue_list() {
  local j
  j=$(_gh_first "$2" . '.pull_request == null' 'repos/{owner}/{repo}/issues' -f state="$1") \
    && jq -c "$_GH_JQ map(issue)" <<<"$j"
}

# A search GitHub cut short could miss the one issue looked for.
_gh_search() {
  local out
  out=$(_gh_first "$1" '(if .incomplete_results then error("GitHub cut the search short") else .items end)' true \
    search/issues -F q="repo:{owner}/{repo} $2") && printf '%s\n' "$out"
}

backend_issue_search() {
  local j
  j=$(_gh_search "${2:-30}" "is:issue in:title,body $1") && jq -c "$_GH_JQ map(issue)" <<<"$j"
}

backend_issue_create() {
  _gh_url -X POST 'repos/{owner}/{repo}/issues' -f title="$1" -F body=@"$2"
}

# A write that answers with the URL of what it made or changed.
_gh_url() {
  local j
  j=$(_gh_api "$@") && jq -er .html_url <<<"$j"
}

backend_issue_edit_body() {
  local p
  p=$(_gh_path issues "$1") && _gh_url -X PATCH "$p" -F body=@"$2"
}

backend_issue_close() {
  local p why=${2:-completed}
  p=$(_gh_path issues "$1") && _gh_api -X PATCH "$p" -f state=closed -f state_reason="${why// /_}" >/dev/null
}

backend_issue_reopen() {
  local p
  p=$(_gh_path issues "$1") && _gh_api -X PATCH "$p" -f state=open >/dev/null
}

backend_issue_reopened_at() {
  local p j
  p=$(_gh_path issues "$1") && j=$(_gh_all "$p/events") \
    && jq -r 'map(select(.event == "reopened") | .created_at) | max // empty' <<<"$j"
}

_gh_assignee() {
  local p me
  p=$(_gh_path issues "$2") && me=$(backend_viewer) && _gh_api -X "$1" "$p/assignees" -f "assignees[]=$me" >/dev/null
}
backend_issue_assign()   { _gh_assignee POST "$1"; }
backend_issue_unassign() { _gh_assignee DELETE "$1"; }

backend_sub_issues() {
  local p j
  p=$(_gh_path issues "$1") && j=$(_gh_all "$p/sub_issues") && jq -c "$_GH_JQ map(issue)" <<<"$j"
}

backend_sub_issue_add() {
  local p c id
  p=$(_gh_path issues "$1") && c=$(_gh_path issues "$2") && id=$(_gh_api "$c") && id=$(jq -er .id <<<"$id") \
    && _gh_api -X POST "$p/sub_issues" -F sub_issue_id="$id" >/dev/null
}

# --- comments on an issue or PR ------------------------------------------------

backend_comments() {
  local p j me=""
  p=$(_gh_comments_path "$1" "$2") && j=$(_gh_all "$p/comments") || return 1
  [ "$j" = '[]' ] || me=$(backend_viewer) || return 1
  jq -c --arg me "$me" "$_GH_JQ"' map((.user.login == $me) as $mine
    | {id, url: .html_url, author: login, body: (.body // ""), created_at, mine: $mine,
       trusted: ($mine or ([members_only] != []))})' <<<"$j"
}

backend_comment() {
  local p
  p=$(_gh_comments_path "$1" "$2") && _gh_url -X POST "$p/comments" -F body=@"$3"
}

# A comment's ID is unique in its repository, whatever it is on.
_gh_comment_path() {
  local p
  p=$(_gh_comments_path "$1" "$2") && printf '%s/comments/%s\n' "${p%/*}" "$3"
}
backend_comment_edit() {
  local p
  p=$(_gh_comment_path "$1" "$2" "$3") && _gh_url -X PATCH "$p" -F body=@"$4"
}
backend_comment_delete() {
  local p
  p=$(_gh_comment_path "$1" "$2" "$3") && _gh_api -X DELETE "$p" >/dev/null
}

# --- pull requests ---------------------------------------------------------------

# The raw PR.
_gh_pull() {
  local p
  p=$(_gh_pull_path "${1:-}") && _gh_api "$p"
}

# The raw PRs, newest first: <open|closed|all> [<head branch> [<local branch>]].
# The head's owner is that of the remote the local branch, by default of the
# same name, pushes to: a fork's maybe.
_gh_pulls() {
  local q="state=$1" owner='{owner}' r
  if [ -n "${2:-}" ]; then
    r=$(git for-each-ref --format='%(push:remotename)' "refs/heads/${3:-$2}") && r=$(git remote get-url --push "$r" 2>/dev/null || echo "$r")
    [[ ! $r =~ (://|@).*[:/]([^/:]+)/[^/]+$ ]] || owner=${BASH_REMATCH[2]}
    q+="&head=$owner:$(jq -rn --arg b "$2" '$b | @uri')"
  fi
  _gh_all "repos/{owner}/{repo}/pulls?$q"
}

backend_pr_json() {
  local j
  j=$(_gh_pull "${1:-}") && jq -c "$_GH_JQ pull" <<<"$j"
}

backend_pr_get() {
  local j
  j=$(backend_pr_json "${2:-}") && _gh_field "$1" "a pull request" "$j"
}

backend_pr_closes() {
  local j
  j=$(backend_pr_json "${1:-}") && jq -r '.closingIssuesReferences[].number' <<<"$j"
}

backend_pr_list() {
  local j st=$1
  [ "$st" != merged ] || st=closed
  j=$(_gh_pulls "$st" "${2:-}") \
    && jq -c --arg st "$1" "$_GH_JQ"' map(pull | select($st != "merged" or .state == "MERGED"))' <<<"$j"
}

# Without a limit every page is read.
backend_pr_list_into() {
  local j st=$1 keep
  keep=".base.ref == $(jq -n --arg b "$2" '$b')"
  [ "$st" != merged ] || { st=closed; keep+=' and .merged_at != null'; }
  j=$(_gh_first "${3:-1000000}" . "$keep" 'repos/{owner}/{repo}/pulls' -f state="$st" -f base="$2") \
    && jq -c "$_GH_JQ map(pull)" <<<"$j"
}

# The search finds the number anywhere in a PR, and gives no base and no merge
# commit: keep the hits whose body closes the issue, then read each, newest
# first. A full page of hits without one may hide it past the page.
backend_pr_merged_closing() {
  local hits closers n j
  hits=$(_gh_search 100 "is:pr is:merged $1") \
    && closers=$(jq -r --argjson s "$1" "$_GH_JQ"' map(select(closing | index($s)) | .number) | sort | reverse[]' <<<"$hits") || return 1
  for n in $closers; do
    j=$(_gh_pull "$n") || return 1
    j=$(jq -c --arg b "$2" --argjson s "$1" "$_GH_JQ"' select(.base.ref == $b and (pull | any(.closingIssuesReferences[]; .number == $s)))
      | {number, url: .html_url, merge_sha: .merge_commit_sha, merged_at}' <<<"$j") || return 1
    [ -z "$j" ] || { printf '%s\n' "$j"; return 0; }
  done
  [ "$(jq length <<<"$hits")" -lt 100 ] \
    || { echo "forge: cannot tell which merged PR closed #$1: the search found 100 or more" >&2; return 3; }
  echo null
}

backend_pr_create() {
  _gh_url -X POST 'repos/{owner}/{repo}/pulls' -f head="$1" -f base="$2" -f title="$3" -F body=@"$4"
}

backend_pr_edit_body() {
  local p
  p=$(_gh_pull_path "$1") && _gh_url -X PATCH "$p" -F body=@"$2"
}

backend_pr_approve() {
  local p
  p=$(_gh_pull_path "$1") && _gh_api -X POST "$p/reviews" -f event=APPROVE -f body="${2:-}" >/dev/null
}

# GitHub lets an administrator's merge request pass rules it would hold
# another's back for, so mergeable_state is asked first: `blocked` and `behind`
# are rules not met. `sha` makes GitHub refuse a head that moved meanwhile. It
# has no such guard for the base, so that is compared on the read right before
# the merge, from the PR itself, in the repository it is merged in.
backend_pr_merge() {
  local p j why repo how out i=0
  p=$(_gh_pull_path "$1") && repo=$(_gh_api 'repos/{owner}/{repo}') || return 1
  while :; do   # GitHub computes mergeable_state after a push
    j=$(_gh_api "$p") || return 1
    [ "$(jq -r '.mergeable_state // "unknown"' <<<"$j")" = unknown ] && [ "$i" -lt "${STENSWF_MERGEABLE_TRIES:-3}" ] || break
    i=$((i + 1)); sleep "${STENSWF_MERGEABLE_WAIT:-5}"
  done
  why=$(jq -r --arg sha "$2" --arg base "${3:-}" '
    if (.base.repo.default_branch // "") == "" then "GitHub does not say which branch is the default"
    elif .base.ref == .base.repo.default_branch then "its base is \(.base.ref), the default branch: that merge is the owner\u0027s"
    elif $base != "" and .base.ref != $base then "its base is \(.base.ref), not \($base)"
    elif .state != "open" then "it is \(if .merged_at then "merged" else "closed" end)"
    elif .head.repo.full_name != .base.repo.full_name then "its head is in another repository"
    elif .head.sha != $sha then "its head is \(.head.sha), not \($sha)"
    elif .draft then "it is a draft"
    else (.mergeable_state // "unknown") as $s | if $s | IN("clean", "unstable", "has_hooks") then empty
      elif $s == "dirty" then "it conflicts with \(.base.ref)"
      elif $s == "behind" then "a rule wants it up to date with \(.base.ref)"
      elif $s == "blocked" then "a rule of \(.base.ref) is not met (a review or a check it requires)"
      else "GitHub has not said whether it can merge (\($s))" end end' <<<"$j") || return 1
  [ -z "$why" ] || { echo "forge: PR ${p##*/} not merged: $why" >&2; return 1; }
  how=$(jq -r 'if .allow_merge_commit != false then "merge" elif .allow_squash_merge != false then "squash" else empty end' <<<"$repo") || return 1
  [ -n "$how" ] || { echo "forge: PR ${p##*/} not merged: this repository allows only rebase merges, whose result cannot be told from the PR; merge it by hand" >&2; return 1; }
  out=$(_gh_api -X PUT "$p/merge" -f sha="$2" -f merge_method="$how") && jq -er 'select(.merged) | .sha' <<<"$out" || return 1
}

backend_pr_feedback() {
  local p c r i
  p=$(_gh_pull_path "$1") && c=$(_gh_all "${p/\/pulls\///issues/}/comments") && r=$(_gh_all "$p/reviews") && i=$(_gh_all "$p/comments") || return 1
  _gh_feedback "$c" "$r" "$i"
}

# The same, and the threads, from one read of each collection.
backend_pr_conversation() {
  local p c r i t
  p=$(_gh_pull_path "$1") && c=$(_gh_all "${p/\/pulls\///issues/}/comments") && r=$(_gh_all "$p/reviews") && i=$(_gh_all "$p/comments") || return 1
  c=$(_gh_feedback "$c" "$r" "$i") && t=$(_gh_threads "$p" "$i" "$r") || return 1
  jq -c --slurpfile t <(printf '%s' "$t") '{feedback: ., threads: $t}' <<<"$c"
}

# feedback, from a PR's raw comments, reviews and inline comments.
_gh_feedback() {
  local c=$1 r=$2 i=$3 me=""
  [ "$c$r$i" = '[][][]' ] || me=$(backend_viewer) || return 1
  jq -sc --arg me "$me" "$_GH_JQ"' . as [$c, $r, $i]
    | [($c[] | .source = "comment"), ($r[] | select(.state != "PENDING") | .source = "review"), ($i[] | .source = "inline")]
    | map(select((.body // "") | test("\\S"))
      | (.user.login == $me) as $mine | (.created_at // .submitted_at) as $at
      | {key: "\(.source)-\(.id)", source, id, url: .html_url, author: login, body, created_at: $at,
         updated_at: (.updated_at // $at), mine: $mine, trusted: ($mine or ([members_only] != []))})
    | sort_by(.created_at)' <<<"$c$r$i"
}

# Anyone may review on a public repository: only those who could merge count.
backend_pr_review_decision() {
  local p j
  p=$(_gh_pull_path "$1") && j=$(_gh_all "$p/reviews") \
    && jq -r "$_GH_JQ"' [.[] | members_only | select(.state | IN("APPROVED", "CHANGES_REQUESTED", "DISMISSED"))]
      | group_by(.user.login) | map(last.state)
      | if index(["CHANGES_REQUESTED"]) then "CHANGES_REQUESTED" elif index(["APPROVED"]) then "APPROVED" else empty end' <<<"$j"
}

# --- checks ------------------------------------------------------------------------

# The checks a PR into <base> needs, branch protection's and the rulesets', as
# [{name, app}]: the ID of the app that must report it, null for any. GitHub
# offers no rulesets to a free private repository (403, "Upgrade") or on an
# older server (404): none then.
#   _gh_required <pull path> <base>
_gh_required() {
  local repo=${1%/pulls/*} b prot rules err
  b=$(jq -rn --arg b "$2" '$b | @uri')
  prot=$(_gh_api "$repo/branches/$b") || return 1
  err=$(mktemp) || return 1
  rules=$(_gh_all "$repo/rules/branches/$b" 2>"$err") || {
    grep -qE 'HTTP 404|Upgrade to' "$err" || { cat "$err" >&2; rm -f "$err"; return 1; }
    rules='[]'; }
  rm -f "$err"
  jq -c --argjson rules "$rules" '(.protection.required_status_checks // {}) as $p
    | [$p.checks[]? | {context, app: .app_id}] as $checks
    | $checks + [($p.contexts // [] | . - [$checks[].context])[] | {context: .}]
      + [$rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]? | {context, app: .integration_id}]
    | map({name: .context, app: (if .app == -1 then null else .app end)})
    | reduce .[] as $n ([]; if index([$n]) then . else . + [$n] end)' <<<"$prot"
}

# The latest run of each check at <sha>, and its commit statuses:
# [{name, state, id, app, app_id, url}]. Two workflows may both have a job called
# `test`: only a rerun or a new event's run of the same workflow replaces the
# older one, so equal names are told apart by their workflow run. An app's
# commit status names the app only in its avatar's address.
#   _gh_reported <pull path> <sha>
_gh_reported() {
  local repo=${1%/pulls/*} runs st wf='[]'
  runs=$(_gh_all "$repo/commits/$2/check-runs?filter=latest" .check_runs) || return 1
  st=$(_gh_all "$repo/commits/$2/status" .statuses) || return 1
  if jq -e '(map(.name) | unique | length) < length' <<<"$runs" >/dev/null; then
    wf=$(_gh_all "$repo/actions/runs?head_sha=$2" .workflow_runs) || return 1
  fi
  jq -sc '. as [$runs, $st, $wf]
    | ($wf | map({key: (.check_suite_id | tostring), value: [.workflow_id, .event]}) | from_entries) as $of
    | ($runs | group_by([.name, .app.slug, $of[.check_suite.id // 0 | tostring]]) | map(max_by([.started_at, .id])
       | {name, state: (if .status == "completed" then .conclusion else .status end | ascii_upcase), id, app: .app.slug, app_id: .app.id, url: .html_url}) | sort_by(.id))
      + ($st | map({name: .context, state: (.state | ascii_upcase), id: null, app: null,
          app_id: ((.avatar_url // "" | capture("/in/(?<n>[0-9]+)").n | tonumber) // null), url: .target_url}))' <<<"$runs$st$wf"
}

backend_required_checks() {
  local r
  r=$(_gh_required 'repos/{owner}/{repo}/pulls/0' "$1") && jq -c 'map(.name) | unique' <<<"$r"
}

backend_pr_checks() {
  local p j req all
  p=$(_gh_pull_path "${1:-}") && j=$(_gh_api "$p") || return 1
  req=$(_gh_required "$p" "$(jq -r .base.ref <<<"$j")") || return 1
  all=$(_gh_reported "$p" "$(jq -r .head.sha <<<"$j")") || return 1
  jq -c --argjson req "$req" '. as $all | map({name, state, app}) as $shown
    | {req: [$req[] as $r | [$all[] | select(.name == $r.name and ($r.app == null or .app_id == $r.app)) | {name, state}]
         | if . == [] then {name: $r.name, state: "EXPECTED"} else .[] end], all: $shown}' <<<"$all"
}

# Polls the PR's current head every STENSWF_CHECKS_INTERVAL seconds (15); the
# third failed read in a row ends it. A required check that never reports,
# such as one a path filter skips, would hold it for ever: once only such are
# left, STENSWF_CHECKS_EXPECTED seconds (600) are enough.
backend_pr_checks_wait() {
  local p checks left since="" failed=0
  p=$(_gh_pull_path "${1:-}") || return 1
  while :; do
    until checks=$(backend_pr_checks "${p##*/}"); do
      failed=$((failed + 1)); [ "$failed" -lt 3 ] || return 1
      sleep "${STENSWF_CHECKS_INTERVAL:-15}"
    done
    failed=0
    left=$(jq -r --arg only "${2:-}" '.req + (if $only == "required" then [] else .all end)
      | [.[] | select(.state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED", "EXPECTED"))]
      | if . == [] then "" elif all(.[]; .state == "EXPECTED") then "expected " + (map(.name) | join(", ")) else "pending" end' <<<"$checks") || return 1
    case $left in
      '') return 0 ;;
      pending) since="" ;;
      *) since=${since:-$SECONDS}
         [ $((SECONDS - since)) -lt "${STENSWF_CHECKS_EXPECTED:-600}" ] \
           || { echo "forge: a required check has not reported: ${left#expected }" >&2; return 3; } ;;
    esac
    sleep "${STENSWF_CHECKS_INTERVAL:-15}"
  done
}

# An Actions check run's ID is its job's.
backend_pr_failed_logs() {
  local p j all id app name url rc=0
  p=$(_gh_pull_path "${1:-}") && j=$(_gh_api "$p") && all=$(_gh_reported "$p" "$(jq -r .head.sha <<<"$j")") || return 1
  while IFS=$'\t' read -r id app url name; do
    [ -n "$id" ] || continue
    printf '== %s (%s)\n' "$name" "$url"
    if [ "$app" != github-actions ]; then echo "(no Actions log; see the link)"
    elif ! _gh_api "${p%/pulls/*}/actions/jobs/$id/logs"; then
      echo "forge: cannot read the log of $name ($url)" >&2; rc=1
    fi
  done < <(jq -r '.[] | select(.state | IN("FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE"))
    | [.id // "-", .app // "-", .url // "-", .name] | @tsv' <<<"$all")
  return "$rc"
}

# --- review threads -------------------------------------------------------------

# A GraphQL request: exit 2, the refusal on stdout, when the host refuses
# GraphQL, and 1 when it only failed (a 502, a rate limit), which never picks
# another route.
_gh_graphql() {
  local err out rc=0
  err=$(mktemp) || return 1
  if out=$(gh api graphql "$@" 2>"$err"); then printf '%s\n' "$out"
  elif _gh_refused "$err"; then cat "$err"; rc=2
  else cat "$err" >&2; rc=1; fi
  rm -f "$err"
  return "$rc"
}

# Whether each thread is resolved, which REST does not say: one line per
# comment that identifies a thread, `<comment-id> <true|false> <node-id>`.
# GraphQL's answer names a thread by its first comment. Where GraphQL is
# refused, a Claude Code cloud session serves its own route, which lists every
# comment; the node ID is `-` then. A GraphQL comment's `databaseId` stops at 32 bits,
# which IDs have passed, so its URL gives the ID.
#   _gh_resolved <pull path>
_gh_resolved() {
  local out rc=0 owner name
  IFS=/ read -r _ owner name _ <<<"$1"
  # shellcheck disable=SC2016  # the variables are GraphQL's
  out=$(_gh_graphql --paginate -F owner="$owner" -F name="$name" -F pr="${1##*/}" -f query='query($owner:String!,$name:String!,$pr:Int!,$endCursor:String){repository(owner:$owner,name:$name){pullRequest(number:$pr){reviewThreads(first:100,after:$endCursor){pageInfo{hasNextPage endCursor}nodes{id isResolved comments(first:1){nodes{url}}}}}}}') || rc=$?
  case $rc in
    0) jq -r '.data.repository.pullRequest.reviewThreads.nodes[]
         | "\(.comments.nodes[0].url // "" | capture("(?<n>[0-9]+)$").n) \(.isResolved) \(.id)"' <<<"$out" ;;
    2) out=$(_gh_all "$1/ccr/review_threads") \
         || { echo "forge: cannot read whether a review thread is resolved: this host refuses GraphQL and has no session route" >&2; return 1; }
       jq -r '.[] | .resolved as $r | .comment_ids[] | "\(.) \($r) -"' <<<"$out" ;;
    *) return 1 ;;
  esac
}

# This account's draft reviews on a PR, one ID per line; [<reviews>] saves the
# read. GitHub shows a draft to its author only.
_gh_drafts() {
  local j=${2:-}
  [ -n "$j" ] || j=$(_gh_all "$1/reviews") || return 1
  jq -r '.[] | select(.state == "PENDING") | .id' <<<"$j"
}

# A thread is a comment and its replies; its ID is that comment's.
backend_threads() {
  local p comments
  p=$(_gh_pull_path "$1") && comments=$(_gh_all "$p/comments") && _gh_threads "$p" "$comments"
}

# _gh_threads <pull path> <inline comments> [<reviews>]
_gh_threads() {
  local p=$1 comments=$2 id n resolved out
  id=$(_gh_drafts "$p" "${3:-}") || return 1
  for id in $id; do
    n=$(_gh_all "$p/reviews/$id/comments") || return 1
    [ "$n" = '[]' ] || {
      echo "PENDING_REVIEW: PR ${p##*/} has an unsubmitted review of this account (review $id); only this account can see it. Submit or discard that review on the PR, then rerun." >&2
      return 1; }
  done
  [ "$comments" != '[]' ] || return 0
  resolved=$(_gh_resolved "$p") || return 1
  out=$(jq -c --arg r "$resolved" "$_GH_JQ"' ($r | split("\n") | map(split(" ") | {key: .[0], value: (.[1] == "true")}) | from_entries) as $done
    | group_by(.in_reply_to_id // .id)[] | sort_by(.id) | (.[0] | .in_reply_to_id // .id) as $id
    | [.[] | $done[.id | tostring] | values] as $state
    | if $state == [] then error("forge: GitHub does not say whether review thread \($id) is resolved") else . end
    | {id: ($id | tostring), resolved: $state[0], comments: map({author: login, body: (.body // "")})}' <<<"$comments") || return 1
  printf '%s\n' "$out"
}

# The API path of the PR that review thread <id> is on.
_gh_thread_pull() {
  local j
  j=$(_gh_api "repos/{owner}/{repo}/pulls/comments/$1") && jq -er '.pull_request_url | capture("(?<p>repos/.*)$").p' <<<"$j"
}

# A reply over a draft review could join the draft, unseen (#43).
backend_thread_reply() {
  local p d j
  p=$(_gh_thread_pull "$1") && d=$(_gh_drafts "$p") || return 1
  [ -z "$d" ] || {
    echo "PENDING_REVIEW: a reply on thread $1 could join this account's unsubmitted review ($(paste -sd' ' - <<<"$d")); not posted. Submit or discard that review on the PR" >&2
    return 1; }
  j=$(_gh_api -X POST "$p/comments/$1/replies" -F body=@"$2") && jq -er .id <<<"$j"
}

backend_thread_resolve() {
  local p row node
  p=$(_gh_thread_pull "$1") && row=$(_gh_resolved "$p") || return 1
  node=$(awk -v id="$1" '$1 == id { print $3 }' <<<"$row")
  case $node in
    '') echo "forge: PR ${p##*/} has no review thread $1" >&2; return 1 ;;
    -)  _gh_api -X POST "$p/ccr/comments/$1/resolve" >/dev/null || return 1 ;;
    # shellcheck disable=SC2016  # the variable is GraphQL's
    *)  _gh_graphql -f id="$node" -f query='mutation($id:ID!){resolveReviewThread(input:{threadId:$id}){thread{isResolved}}}' \
          | jq -e '.data.resolveReviewThread.thread.isResolved' >/dev/null || { echo "forge: thread $1 was not resolved" >&2; return 1; } ;;
  esac
  echo true
}

# `event` submits the review at once; without it GitHub keeps a draft.
backend_review_post() {
  local p sha j n
  p=$(_gh_pull_path "$1") && sha=$(_gh_api "$p") || return 1
  j=$(jq -c --arg sha "$(jq -r .head.sha <<<"$sha")" --arg body "$2" \
        '{commit_id: $sha, event: "COMMENT", body: $body, comments: map({path, line, side: "RIGHT", body})}' < <(cat -- "$3")) || return 1
  j=$(_gh_api -X POST "$p/reviews" --input - <<<"$j") || return 1
  n=$(_gh_all "$p/reviews/$(jq -r .id <<<"$j")/comments") || return 1
  printf '%s %s\n' "$(jq -r .state <<<"$j")" "$(jq length <<<"$n")"
}
