# The driver's routing module. Sourced, not executed. From a skill directory:
#   source ../../scripts/route.sh
#
# Contract: ../references/coordination-route.md.
#
#   route_next <issue> [<envelope-file>]
#                          print the one action that comes next for <issue>:
#                          DISPATCH <skill> <args>, WAIT <what> or
#                          HANDBACK <kind> <url> [— <reason>]
#   route_edges            print the edge table, one `<from> <to> <via>` per line
#
# Route state is derived, never stored: every call reads GitHub (through `gh`)
# and the issue's .stenswf/ files again.

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/extractors.sh" || return 1

# The route's edges. `via` says which line takes the edge:
#   NEXT_STEP    the skill names it; route_next dispatches it as it is
#   ROUTE_HEAVY  route_next re-routes to it
#   pair         route_next dispatches both skills together
# Every NEXT_STEP line in the skills must be a NEXT_STEP edge here
# (tests/coordination.test.sh checks it). An edge no skill names is added here.
ROUTE_EDGES='
triage-issue       prd-to-issues  NEXT_STEP
triage-issue       plan-light     NEXT_STEP
triage-issue       plan           NEXT_STEP
prd-from-grill-me  prd-to-issues  NEXT_STEP
prd-to-issues      plan-light     NEXT_STEP
prd-to-issues      plan           NEXT_STEP
plan-light         ship-light     NEXT_STEP
plan               ship           NEXT_STEP
ship-light         review-loop    NEXT_STEP
ship               review-loop    NEXT_STEP
ship               ship           NEXT_STEP
plan-light         plan           ROUTE_HEAVY
ship-light         plan           ROUTE_HEAVY
review-loop        apply-loop     pair
'

route_edges() { awk 'NF { print $1, $2, $3 }' <<<"$ROUTE_EDGES"; }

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
  local n=$1 last prev skill args url sha _
  read -r prev _ <<<"$(awk 'NF { p = l; l = $0 } END { print p }' "$2" 2>/dev/null)"
  last=$(awk 'NF { l = $0 } END { print l }' "$2" 2>/dev/null)
  last=${last#"${last%%[![:space:]]*}"}
  case $last in
    "NEXT_STEP: /stenswf:"*)
      read -r skill args <<<"${last#NEXT_STEP: /stenswf:}"
      if [ "$prev $skill" = "BATCH_DONE ship" ]; then _route_batch "$n" "$args"
      else _route_dispatch "$skill" "$args"; fi ;;
    "LOOP_CONVERGED "*)
      read -r _ url sha _ <<<"$last"
      _route_checks "$url" "$sha" ;;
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

# BATCH_DONE: the next ship batch, on the same branch, only once the
# batch's worker has ended. It closes its run before its final lines, so a
# shipper beat naming a run still open means it has not ended yet.
_route_batch() {
  local n=$1 run state
  run=$(awk '{ print $2; exit }' "$STENSWF_TOP/.stenswf/$n/heartbeat/shipper" 2>/dev/null)
  state="$STENSWF_TOP/.stenswf/_runs/$run/state.md"
  if [ -n "$run" ] && [ -f "$state" ] && ! grep -qx 'phase: done' "$state"; then
    printf 'WAIT shipper %s\n' "$n"
  else
    _route_dispatch ship "$2"
  fi
}

# ROUTE_HEAVY: re-plan with the full planner, unless the slice is an
# unresolved HITL one, which only the owner can clear.
_route_heavy() {
  local n=$1 f hitl
  f=$(_route_body "$n") && hitl=$(hitl_status "$f" 2>/dev/null) && [ "$hitl" = open ] \
    && { rm -f "$f"; _route_hitl_open "$n"; return 0; }
  rm -f "$f"
  printf 'DISPATCH %s %s\n' "$(route_edges | awk '$3 == "ROUTE_HEAVY" { print $2; exit }')" "$n"
}

_route_hitl_open() {
  _route_handback blocked "$1" "HITL slice #$1 unresolved: resolve its judgment calls with /stenswf:plan-light $1"
}

# BLOCKED: blocked by #<b>: the blocker's own next step when it is on this
# run's route, else back to the owner.
_route_blocker() {
  local n=$1 reason=$2 b
  b=${reason#blocked by #}; b=${b%%[!0-9]*}
  if [ -n "$b" ] && _route_on_route "$n" "$b"; then _route_entry "$b"
  else _route_handback blocked "$n" "$reason"; fi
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

# After convergence: wait for the checks at the converged head, then hand back.
# A head that moved past it was never reviewed, so the pair runs again.
_route_checks() {
  local url=$1 sha=$2 head checks red
  head=$(gh pr view "$url" --json headRefOid -q .headRefOid) \
    || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$url"; return 0; }
  [ "$head" = "$sha" ] || { _route_dispatch review-loop "$url"; return 0; }
  checks=$(gh pr checks "$url" --json name,bucket 2>&1) || case $checks in
    *"no checks reported"*) checks="[]" ;;
    *) printf 'HANDBACK blocked %s — cannot read the checks: %s\n' "$url" "${checks%%$'\n'*}"; return 0 ;;
  esac
  red=$(jq -r '[.[] | select(.bucket == "fail" or .bucket == "cancel") | .name] | join(", ")' <<<"$checks")
  if [ -n "$red" ]; then
    printf 'HANDBACK blocked %s — CI red at %s: %s\n' "$url" "$sha" "$red"
  elif jq -e 'any(.[]; .bucket == "pending")' <<<"$checks" >/dev/null; then
    printf 'WAIT checks %s\n' "$url"
  else
    printf 'HANDBACK merge %s\n' "$url"
  fi
}

# DISPATCH <skill> <args>, or both skills of a pair as <skill>+<partner>.
_route_dispatch() {
  local partner
  partner=$(route_edges | awk -v s="$1" '$1 == s && $3 == "pair" { print $2; exit }')
  printf 'DISPATCH %s%s%s\n' "$1" "${partner:++$partner}" "${2:+ $2}"
}

# HANDBACK <kind> <issue-url> [— <reason>]. Falls back to #<n> when the
# issue's URL cannot be read.
_route_handback() {
  local kind=$1 n=$2 reason=${3:-} url
  url=$(gh api "repos/{owner}/{repo}/issues/$n" -q .html_url 2>/dev/null) && [ -n "$url" ] || url="#$n"
  printf 'HANDBACK %s %s%s\n' "$kind" "$url" "${reason:+ — $reason}"
}
