# What every fake `gh` shares: reading a `gh api` command line, and refusing
# GraphQL as a Claude Code cloud session does. Sourced by the fakes, which
# then answer the raw REST JSON of one request.
#
#   gh_api "$@"   sets METHOD, P (the path after repos/<owner>/<repo>/, or the
#                 whole path, without its query) and the parameters, of the
#                 query and of -f/-F alike; `graphql` is P for GraphQL
#   param <name>  one parameter's value; a repeated one's, newline-separated
#   http <code> <message>  fail as gh does on an HTTP error
#
# With FAKE_NO_GRAPHQL set, a call that GraphQL would serve gets the cloud's
# 403, `gh issue`, `gh pr` and `gh repo` included.
declare -A PARAM=()
GRAPHQL_REFUSAL='gh: GitHub GraphQL is not available from Claude Code sessions; use the REST API (gh api repos/{owner}/{repo}/...). For review threads use the CCR routes on api.github.com: GET /repos/{owner}/{repo}/pulls/{n}/ccr/review_threads.'

http() { echo '{"message": "error"}'; echo "gh: $2 (HTTP $1)" >&2; exit 1; }
param() { printf '%s' "${PARAM[$1]:-}"; }

_gh_set() {
  local v=$2
  if [ "$3" = typed ]; then
    v=${v//\{owner\}/o}; v=${v//\{repo\}/r}
    case $v in @-) v=$(cat; printf x); v=${v%x} ;; @*) v=$(cat -- "${v#@}"; printf x) || exit 1; v=${v%x} ;; esac
  fi
  if [ -n "${PARAM[$1]+x}" ]; then PARAM[$1]+=$'\n'$v; else PARAM[$1]=$v; fi
}

gh_refused() { [ -z "${FAKE_NO_GRAPHQL:-}" ] || { echo "$GRAPHQL_REFUSAL (HTTP 403)" >&2; exit 1; }; }

gh_api() {
  local a kv
  case $1 in issue|pr|repo) gh_refused ;; esac
  [ "$1" = api ] || { echo "fake gh: only gh api is answered: $*" >&2; exit 3; }
  shift; METHOD="" P=""
  while [ $# -gt 0 ]; do
    a=$1; shift
    case $a in
      -X|--method) METHOD=$1; shift ;;
      -f|--raw-field) _gh_set "${1%%=*}" "${1#*=}" raw; shift ;;
      -F|--field) _gh_set "${1%%=*}" "${1#*=}" typed; shift ;;
      --input) INPUT=$(cat -- "${1/#-/\/dev\/stdin}"); shift; METHOD=${METHOD:-POST} ;;
      --paginate) ;;
      --cache) shift ;;
      -*) echo "fake gh: unknown flag $a" >&2; exit 3 ;;
      *) P=$a ;;
    esac
  done
  [ "$P" != graphql ] || gh_refused
  [ -n "$METHOD" ] || { [ ${#PARAM[@]} -eq 0 ] && METHOD=GET || METHOD=POST; }
  case $P in *\?*)
    a=${P#*\?}; P=${P%%\?*}
    while IFS= read -r kv; do _gh_set "${kv%%=*}" "${kv#*=}" typed; done <<<"${a//&/$'\n'}" ;;
  esac
  [[ ! $P =~ ^repos/[^/]+/[^/]+(/(.*))?$ ]] || P=${BASH_REMATCH[2]}
}

# jq: REST answers from the forge's own shapes (scripts/forge.sh), in which the
# suites keep their state. A PR without a body closes what its
# closingIssuesReferences say; one without a base is into <default>.
#   rest_pull(<default>), rest_comment, rest_checks, rest_required
REST_JQ='
def rest_pull($default): {number, html_url: (.url // "https://github.com/o/r/pull/\(.number)"), title: (.title // "T"),
  body: (.body // ([.closingIssuesReferences[]? | "Closes #\(.number)"] | join("\n"))),
  state: (if .state == null or .state == "OPEN" then "open" else "closed" end),
  merged_at: (if .state == "MERGED" then .mergedAt else null end), merge_commit_sha: .mergeCommit.oid,
  user: {login: (.author // "dev")}, mergeable: ({MERGEABLE: true, CONFLICTING: false}[.mergeable // "MERGEABLE"]),
  head: {ref: (.headRefName // "impl/\(.number)-x"), sha: .headRefOid},
  base: {ref: (.baseRefName // $default), sha: (.baseRefOid // "5a"), repo: {default_branch: $default}}};
def rest_comment: {id: (.id // 1), html_url: (.url // "u"), body, created_at: (.created_at // "t"),
  user: {login: (.author // "owner")}, author_association: (.authorAssociation // "OWNER")};
def rest_checks: {total_count: length, check_runs: [to_entries[] | .key as $i | .value | (.state | ascii_downcase) as $s
  | {id: $i, name, app: {slug: "ci"}, check_suite: {id: 1}, started_at: "t", html_url: "u"}
    + if .state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED") then {status: $s, conclusion: null}
      else {status: "completed", conclusion: $s} end]};
def rest_required: {protection: {required_status_checks: {contexts: [.[] | select(.required) | .name]}}};
'
