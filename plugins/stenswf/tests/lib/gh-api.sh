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
GRAPHQL_REFUSAL='gh: GitHub GraphQL is not available from Claude Code sessions; use the REST API (gh api repos/{owner}/{repo}/...).'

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

gh_refused() {
  [ -n "${FAKE_NO_GRAPHQL:-}" ] || return 0
  case "$1 ${2:-}" in "issue "*|"pr "*|"repo "*|"api graphql") echo "$GRAPHQL_REFUSAL (HTTP 403)" >&2; exit 1 ;; esac
}

gh_api() {
  local a kv
  gh_refused "$@"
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
      -*) echo "fake gh: unknown flag $a" >&2; exit 3 ;;
      *) P=$a ;;
    esac
  done
  [ -n "$METHOD" ] || { [ ${#PARAM[@]} -eq 0 ] && METHOD=GET || METHOD=POST; }
  case $P in *\?*)
    while IFS= read -r kv; do _gh_set "${kv%%=*}" "${kv#*=}" typed; done < <(tr '&' '\n' <<<"${P#*\?}"); P=${P%%\?*} ;;
  esac
  [[ ! $P =~ ^repos/[^/]+/[^/]+(/(.*))?$ ]] || P=${BASH_REMATCH[2]}
}
