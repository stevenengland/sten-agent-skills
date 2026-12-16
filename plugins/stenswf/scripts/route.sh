# The driver's routing module. Sourced, not executed. From a skill directory:
#   source ../../scripts/route.sh
#
# Contract: ../references/coordination-route.md.
#
#   route_next <issue> [<envelope-file>]
#                          print the one action that comes next for <issue>:
#                          DISPATCH <skill> <args>, WAIT <what> or
#                          HANDBACK <kind> <url> [— <reason>]
#   route_edges            print the edge table, one `<from> <to>` per line
#
# Route state is derived, never stored: every call reads GitHub (through `gh`)
# and the issue's .stenswf/ files again.

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/extractors.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/pr-threads.sh" || return 1   # ci_snapshot, stenswf_config

# The route's edges: every skill a skill's NEXT_STEP names, as `<from> <to>`.
# route_next dispatches a NEXT_STEP as it is; tests/coordination.test.sh checks
# this table against every NEXT_STEP line in the skills, both ways.
ROUTE_EDGES='
triage-issue       prd-to-issues
triage-issue       plan-light
triage-issue       plan
prd-from-grill-me  prd-to-issues
prd-to-issues      plan-light
prd-to-issues      plan
plan-light         ship-light
plan               ship
ship-light         review-loop
ship               review-loop
'

route_edges() { awk 'NF { print $1, $2 }' <<<"$ROUTE_EDGES"; }

# <issue> is the issue the envelope's worker ran on; at entry, the issue the
# owner named. The envelope is the worker's final output; its last non-empty
# line is the terminal line.
route_next() {
  local n=${1:?usage: route_next <issue> [<envelope-file>]} env=${2:-}
  if [ -z "$env" ]; then _route_entry "$n"; else _route_terminal "$n" "$env"; fi
}

# Where an issue with no envelope enters the route. Each case not handled yet
# stops with its reason; the driver never guesses.
_route_entry() {
  local n=$1 f TYPE MODE SLICE_TYPE lite hitl
  f=$(_route_body "$n") || { _route_handback stopped "$n" "cannot read issue #$n"; return 0; }
  if ! head -5 "$f" | grep -q '^<!-- stenswf:v1'; then
    _route_handback stopped "$n" "no entry rule: #$n has no stenswf:v1 front-matter"
  elif TYPE=$(get_fm type "$f"); ! parse_type 2>/dev/null; then
    _route_handback stopped "$n" "no entry rule: #$n has type '$TYPE'"
  elif [ "$MODE" != slice ]; then
    _route_handback stopped "$n" "no entry rule: #$n is a $MODE, not a slice"
  elif ! hitl=$(hitl_status "$f" 2>/dev/null); then
    _route_handback blocked "$n" "slice #$n has invalid HITL front-matter"
  elif [ "$hitl" = open ]; then
    _route_hitl_open "$n"
  elif lite=$(get_fm lite_eligible "$f"); [ "$lite" != true ]; then
    _route_handback stopped "$n" "no entry rule: slice #$n is not lite-eligible"
  elif _route_planned "$n"; then
    _route_handback stopped "$n" "no entry rule: slice #$n already has a plan"
  else
    printf 'DISPATCH plan-light %s\n' "$n"
  fi
  rm -f "$f"
}

# Whether the issue has a plan-light or heavy plan on disk.
_route_planned() {
  [ -e "$STENSWF_TOP/.stenswf/$1/plan-light.md" ] || [ -e "$STENSWF_TOP/.stenswf/$1/manifest.json" ]
}

# What a worker's terminal line means: the terminal mapping.
_route_terminal() {
  local n=$1 last skill args url sha _
  last=$(awk 'NF { l = $0 } END { print l }' "$2" 2>/dev/null)
  last=${last#"${last%%[![:space:]]*}"}
  case $last in
    "NEXT_STEP: /stenswf:"*)
      read -r skill args <<<"${last#NEXT_STEP: /stenswf:}"
      if _route_hold "$n" "$skill"; then _route_entry "$STENSWF_ROUTE_GOAL"
      else _route_dispatch "$skill" "$args"; fi ;;
    "LOOP_CONVERGED "*)
      read -r _ url sha _ <<<"$last"
      _route_checks "$url" "$sha" "$2" ;;
    "LOOP_CAPPED "*) read -r _ url _ <<<"$last"; printf 'HANDBACK capped %s\n' "$url" ;;
    "CI_BLOCKER "*)  read -r _ url _ <<<"$last"; printf 'HANDBACK blocked %s\n' "$url" ;;
    "ROUTE_HEAVY:"*) _route_heavy "$n" ;;
    "BLOCKED: blocked by #"*) _route_blocker "$n" "${last#BLOCKED: }" ;;
    "BLOCKED: "*)    _route_handback blocked "$n" "${last#BLOCKED: }" ;;
    "PARKED: "*)     _route_handback parked "$n" "${last#PARKED: }" ;;
    "ABORT_NOT_SLICE: "*) _route_handback stopped "$n" "$last" ;;
    *)               _route_handback stopped "$n" "no route for the terminal line: ${last:-(none)}" ;;
  esac
}

# ROUTE_HEAVY: re-plan with the full planner. An unresolved HITL slice only
# the owner can clear, and a HITL status that cannot be read or validated
# blocks: the planner is never sent blind.
_route_heavy() {
  local n=$1 f hitl=""
  f=$(_route_body "$n") && hitl=$(hitl_status "$f" 2>/dev/null)
  rm -f "${f:-}"
  case $hitl in
    open) _route_hitl_open "$n" ;;
    not-hitl|cleared) printf 'DISPATCH plan %s\n' "$n" ;;
    *) _route_handback blocked "$n" "cannot read or validate the HITL status of #$n" ;;
  esac
}

_route_hitl_open() {
  _route_handback blocked "$1" "HITL slice #$1 unresolved: resolve its judgment calls with /stenswf:plan-light $1"
}

# BLOCKED: blocked by #<b>: the blocker's entry action when it is on this
# run's route and can start, else back to the owner.
_route_blocker() {
  local n=$1 reason=$2 b action=""
  b=${reason#blocked by #}; b=${b%%[!0-9]*}
  [ -n "$b" ] && _route_on_route "$n" "$b" && action=$(_route_entry "$b")
  case $action in
    "DISPATCH "*) printf '%s\n' "$action" ;;
    *) _route_handback blocked "$n" "$reason" ;;
  esac
}

# Hold review while the driven slice has not pushed: a review-loop named by a
# worker on another issue (a blocker the driver routed first) returns to the
# goal, STENSWF_ROUTE_GOAL, which the driver sets to the issue it drives.
_route_hold() {
  [ "$2" = review-loop ] && [ -n "${STENSWF_ROUTE_GOAL:-}" ] && [ "$1" != "$STENSWF_ROUTE_GOAL" ]
}

# Whether <other> is on the route of <issue>: both are slices of one PRD.
_route_on_route() {
  local a b
  a=$(_route_prd "$1") && b=$(_route_prd "$2") && [ -n "$a" ] && [ "$a" = "$b" ]
}

_route_prd() {
  local f p
  f=$(_route_body "$1") || return 1
  p=$(get_fm prd_ref "$f"); rm -f "$f"
  printf '%s\n' "${p//\"/}"
}

# The issue's body in a temporary file, printed as its path.
_route_body() {
  local f
  f=$(mktemp) || return 1
  gh api "repos/{owner}/{repo}/issues/$1" -q .body > "$f" 2>/dev/null || { rm -f "$f"; return 1; }
  printf '%s\n' "$f"
}

# After convergence: the checks at the converged head decide, read once by
# ci_snapshot (pr-threads.sh) so a newer head's checks never count. A head
# that moved past it was never reviewed, so the pair runs again. In
# final-only, the writer's own outcome line in the envelope must be green too.
_route_checks() {
  local url=$1 sha=$2 env=$3 mode snap verdict writer
  mode=$(stenswf_config ciMode) || { printf 'HANDBACK blocked %s — cannot read ciMode\n' "$url"; return 0; }
  if [ "$mode" = skip ]; then
    snap=$(gh pr view "$url" --json headRefOid -q .headRefOid 2>/dev/null) \
      || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$url"; return 0; }
    [ "$snap" = "$sha" ] || { _route_dispatch review-loop "$url"; return 0; }
    printf 'HANDBACK merge %s — CI not checked: ciMode=skip leaves it to the caller\n' "$url"; return 0
  fi
  snap=$(ci_snapshot "$url" "$sha")
  case $? in
    0) ;;
    2) _route_dispatch review-loop "$url"; return 0 ;;
    *) printf 'HANDBACK blocked %s — CI unknown at %s: %s\n' "$url" "$sha" "${snap#ci-unknown "$sha" }"; return 0 ;;
  esac
  verdict=$(jq -rn --argjson s "$snap" "$CI_JQ_DEFS"'
    ([$s.all[] | select(failed) | .name] | uniq) as $red
    | if $red != [] then "red " + ($red | join(", "))
      elif any(($s.all + $s.req)[]; pending) then "pending"
      elif any($s.req[]; .state != "SUCCESS") then
        "unconfirmed " + ([$s.req[] | select(.state != "SUCCESS") | "\(.name): \(.state | ascii_downcase)"] | uniq | join(", "))
      else "green" end') || verdict="unknown"
  case $verdict in
    "red "*)         printf 'HANDBACK blocked %s — CI red at %s: %s\n' "$url" "$sha" "${verdict#red }"; return 0 ;;
    pending)         printf 'WAIT checks %s\n' "$url"; return 0 ;;
    "unconfirmed "*) printf 'HANDBACK blocked %s — CI unconfirmed at %s: %s\n' "$url" "$sha" "${verdict#unconfirmed }"; return 0 ;;
    green) ;;
    *)               printf 'HANDBACK blocked %s — CI unknown at %s: malformed check list\n' "$url" "$sha"; return 0 ;;
  esac
  if [ "$mode" = final-only ]; then
    writer=$(grep -oE 'ci-(green|failed|unconfirmed|no-checks|discarded|unknown) [0-9a-f]{7,}[^`]*' "$env" 2>/dev/null | tail -n1)
    writer=${writer%"${writer##*[![:space:]]}"}
    case $writer in
      "ci-green $sha"|"ci-no-checks $sha") ;;
      *) printf "HANDBACK blocked %s — the writer's final checks: %s\n" "$url" "${writer:-none reported}"; return 0 ;;
    esac
  fi
  printf 'HANDBACK merge %s\n' "$url"
}

# DISPATCH <skill> <args>; review-loop runs paired with apply-loop.
_route_dispatch() {
  local skill=$1
  [ "$skill" != review-loop ] || skill=review-loop+apply-loop
  printf 'DISPATCH %s%s\n' "$skill" "${2:+ $2}"
}

# HANDBACK <kind> <issue-url> [— <reason>]. Falls back to #<n> when the
# issue's URL cannot be read.
_route_handback() {
  local kind=$1 n=$2 reason=${3:-} url
  url=$(gh api "repos/{owner}/{repo}/issues/$n" -q .html_url 2>/dev/null) && [ -n "$url" ] || url="#$n"
  printf 'HANDBACK %s %s%s\n' "$kind" "$url" "${reason:+ — $reason}"
}
