# The driver's routing module. Sourced, not executed. From a skill:
#   source "{plugin}/scripts/route.sh"
#
# Contract: ../references/coordination-route.md.
#
#   route_next <issue> [<envelope-file> <skill>]
#                          print the one action that comes next for <issue>:
#                          DISPATCH <skill> <args>[ @<branch>][ & ...], a
#                          git writer's step naming the branch it starts on,
#                          WAIT <what>, VERIFY <pr-url> <sha>, SETTLE <pr-url>
#                          <sha> <kind> [— <reason>], CLOSE <issue> — <reason>,
#                          START_FEATURE <prd>, CLOSE_SLICE <slice> <pr-url>,
#                          MERGE_SLICE <pr-url> <reviewed-sha> <feature-branch>,
#                          SYNC_FEATURE <prd>, FINAL_PR <prd>
#                          or HANDBACK <kind> <url> [— <reason>].
#                          STENSWF_ROUTE_ENTRY names the issue the driver was
#                          started on (default <issue>). A hand-back for a
#                          parent driven in slice scope also writes its
#                          detail to the file STENSWF_ROUTE_REPORT names.
#                          <skill> is the skill whose worker wrote the
#                          envelope: an evidence line it owes and did not
#                          repeat goes to stderr and the friction log, never
#                          into the route. No known <skill>: exit 2
#   route_issues <issue>   print the issues a driver run on <issue> records: the
#                          issue and its PRD, as far as read
#   route_goal <issue>     print the goal a driver run on <issue> has: `parent
#                          <issue>...` (a PRD or bug brief, and the request it
#                          came from) or, for a slice entry in slice scope,
#                          `slice <issue>`
#   route_run <issue>      print the open driver run with that goal, or
#                          nothing; exit 1 when the issue or a run cannot be read
#   route_unrouted <run>   print `UNROUTED: <issue> <file> <skill>` per report of
#                          the run that still has to be routed, where nothing else
#                          shows its result: BLOCKED until route_next has read it,
#                          ROUTE_HEAVY, listed first, until its re-route is
#                          applied; exit 1 when the run or a report cannot be read
#   route_edges            print the edge table, one `<from> <to>` per line
#   route_owed <from> <to> print the evidence-line prefixes that edge owes, one
#                          per line
#
# Route state is derived, never stored. Each call takes one observation of
# the parent's delivery (delivery_state, scripts/delivery.sh) and decides
# from it alone; only what an envelope alone can tell is settled in the
# driver's run, for one invocation. The PR scope is stenswf_config prScope,
# as the driver's briefs name it. A parked checkpoint holds back every slice
# that waits for it (_route_hold); with STENSWF_UNATTENDED set its own issue
# too, else its worker resumes.

. "$(dirname -- "${BASH_SOURCE[0]}")/delivery.sh" || return 1
ROUTE_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

# The route's edges: every skill a skill's NEXT_STEP names, as `<from> <to>`.
# route_next dispatches a NEXT_STEP as it is; tests/coordination.test.sh checks
# this table against every NEXT_STEP line in the skills, both ways. After the
# edge, comma-separated, the evidence lines <from> owes when it ends there
# (reasoning-effects.md#evidence-line).
ROUTE_EDGES='
triage-issue       prd-to-issues      Reflection triage:
triage-issue       plan-light         Reflection triage:
triage-issue       plan               Reflection triage:
triage-issue       prd-from-grill-me
prd-from-grill-me  prd-to-issues      Pre-mortem:, Reflection 4b:
prd-to-issues      plan-light         Reflection 5b:
prd-to-issues      plan               Reflection 5b:
plan-light         ship-light         Reflection plan-light:
plan               ship               Pre-mortem:, Reflection plan:
ship-light         review-loop
ship               review-loop        Seams:
ship               ship
review             apply
apply              review-loop
'

# The driver records these issues for its hand-back.
route_issues() {
  local n=${1:?usage: route_issues <issue>} p
  p=$(_route_parent "$n" 2>/dev/null) || p=""
  printf '%s\n' "$n" $p
}

# A run's goal is what it drives, never the set of issues it touches: a
# slice-only invocation never resumes or closes its PRD's run. An issue that
# cannot be read fails, so no second run starts.
route_goal() {
  local n=${1:?usage: route_goal <issue>} f TYPE MODE SLICE_TYPE p
  f=$(_route_body "$n") || { echo "route: cannot read issue #$n to find its PRD" >&2; return 1; }
  TYPE=$(get_fm type "$f"); p=$(_route_prd_ref "$f")
  if ! head -5 "$f" | grep '^<!-- stenswf:v1' >/dev/null; then
    rm -f "$f"; p=$(_route_triaged "$n") || { echo "route: cannot read the comments of #$n" >&2; return 1; }
    echo "parent $n${p:+ $p}"; return 0
  fi
  rm -f "$f"
  if ! parse_type 2>/dev/null || [ "$MODE" != slice ]; then echo "parent $n"
  elif [ -n "$p" ] && [ "$(_route_scope)" = prd ]; then echo "parent $p"
  else echo "slice $n"; fi
}

route_run() {
  local g
  g=$(route_goal "${1:?usage: route_run <issue>}") || return 1
  bash "$ROUTE_HOME/run-record.sh" run_find_goal coordinate $g
}

route_unrouted() {
  local d="$STENSWF_TOP/.stenswf/_runs/${1:?usage: route_unrouted <run>}" e n last blocked="" _ROUTE_REROUTES
  [ -f "$d/state.md" ] && _ROUTE_REROUTES=$(_route_reroutes) || { echo "route: cannot read run $1" >&2; return 1; }
  for e in "$d"/envelope-*.txt; do
    case $e in */envelope-apply-loop-*|*/envelope-review-loop-*) continue ;; esac   # routed joined
    [ -e "$e" ] && [ ! -e "$e.routed" ] || continue
    last=$(_route_last "$e") || { echo "route: cannot read $e" >&2; return 1; }
    n=${e##*/envelope-} n=${n%.txt}
    case $last in
      "ROUTE_HEAVY:"*) ! _route_rerouted "${n##*-}" || continue
        echo "UNROUTED: ${n##*-} $e ${n%-*}" ;;
      "BLOCKED:"*) blocked+="UNROUTED: ${n##*-} $e ${n%-*}"$'\n' ;;
    esac
  done
  printf '%s' "$blocked"
}

route_edges() { awk 'NF { print $1, $2 }' <<<"$ROUTE_EDGES"; }

route_owed() {
  awk -v f="${1:?usage: route_owed <from> <to>}" -v t="${2:-}" '$1 == f && $2 == t && NF > 2 {
    $1 = $2 = ""; sub(/^ +/, ""); gsub(/, */, "\n"); print }' <<<"$ROUTE_EDGES"
}

# <issue> is the issue the envelope's worker ran on; at entry, the issue the
# owner named. The envelope is the worker's final output; its last non-empty
# line is the terminal line.
route_next() {
  local usage='usage: route_next <issue> [<envelope-file> <skill>]'
  local n=${1:?$usage} env=${2:-} _ROUTE_OPEN_PARKS _ROUTE_REROUTES scope last _ROUTE_S="" _ROUTE_ERR="" _ROUTE_PENDING=""
  if [ -n "$env" ]; then
    _route_knows "${3:-}" || { echo "$usage: '${3:-}' is no skill of the route; name the one whose worker wrote the envelope" >&2; return 2; }
    _route_evidence "$n" "$env" "$3" >&2 || :   # reporting never changes the route
  fi
  [ -z "${STENSWF_ROUTE_REPORT:-}" ] || : > "$STENSWF_ROUTE_REPORT"
  scope=$(stenswf_config prScope 2>&1) || { _route_handback blocked "$n" "$scope"; return 0; }
  local STENSWF_PR_SCOPE=$scope   # one scope for the whole call
  local _ROUTE_E=${STENSWF_ROUTE_ENTRY:-$n}   # the issue the driver was started on
  _ROUTE_OPEN_PARKS=$(_route_open_parks) || { _route_handback blocked "$n" "cannot read the driver's parks"; return 0; }
  _ROUTE_REROUTES=$(_route_reroutes) || _ROUTE_REROUTES=""
  if [ -z "$env" ]; then _route_entry "$n"; return; fi
  last=$(_route_last "$env") || [ ! -e "$env" ] || { _route_handback blocked "$n" "cannot read the report $env"; return 0; }
  _route_terminal "$n" "$env" "$last"
  [ -n "$_ROUTE_PENDING" ] || [ ! -e "$env" ] || : > "$env.routed"   # route_unrouted
}

# Whether <skill> is one the driver dispatches: an end of an edge, or the
# loop pair as its DISPATCH line names it.
_route_knows() { { route_edges | tr ' ' '\n'; echo review-loop+apply-loop; } | grep -xF -- "$1" >/dev/null; }

# The evidence lines <skill> owes for the edge its envelope names, each one
# missing printed and logged on the worker's issue. The driver names <skill>:
# the terminal line does not tell which skill wrote it.
#   _route_evidence <issue> <envelope-file> <skill>
_route_evidence() {
  local last to p m
  last=$(_route_last "$2") || :
  [[ $last == "NEXT_STEP: /stenswf:"* ]] || return 0
  read -r to _ <<<"${last#NEXT_STEP: /stenswf:}"
  route_owed "$3" "$to" | while IFS= read -r p; do
    ! grep -E "^[[:space:]]*$p.*[^[:space:]]" "$2" >/dev/null || continue
    m="$3 ended without its evidence line \`$p\`"
    echo "route: #$1: $m"
    STENSWF_SKILL=coordinate STENSWF_ISSUE=$1 bash "$ROUTE_HOME/log-issue.sh" contract_violation "$m" "$3: $p" </dev/null \
      || echo "route: cannot log it"
  done
}

# An envelope's terminal line, or nothing.
_route_last() {
  local last
  last=$(awk 'NF { l = $0 } END { print l }' "$1" 2>/dev/null) || return 1
  printf '%s\n' "${last#"${last%%[![:space:]]*}"}"
}

# Where an issue with no envelope stands on the route. A shape with no rule
# stops with its reason; the driver never guesses. An issue the route leads
# back to stops too, so a cycle of blockers or links cannot loop.
_route_entry() {
  local n=$1 f TYPE MODE SLICE_TYPE
  case " ${_ROUTE_SEEN:-} " in
    *" $n "*) _route_handback stopped "$n" "the route leads back to #$n"; return 0 ;;
  esac
  local _ROUTE_SEEN="${_ROUTE_SEEN:-} $n"
  f=$(_route_body "$n") || { _route_handback stopped "$n" "cannot read issue #$n"; return 0; }
  TYPE=$(get_fm type "$f")
  if ! head -5 "$f" | grep '^<!-- stenswf:v1' >/dev/null; then
    _route_raw "$n"
  elif [ "$TYPE" = wayfinder ] || [ "$TYPE" = wayfinder-ticket ]; then
    _route_handback stopped "$n" "#$n is a $TYPE issue; the driver routes requests, PRDs, bug briefs and slices"
  elif ! parse_type 2>/dev/null; then
    _route_handback stopped "$n" "no entry rule: #$n has type '$TYPE'"
  elif [ "$MODE" = slice ]; then
    _route_slice "$n"
  else
    _route_prd "$n"
  fi
  rm -f "$f"
}

# A raw request: triaged already when a comment or a bug brief's manifest
# names what triage made of it; else triage, or the PRD interview when triage
# left its handoff (a feature or refactor request).
_route_raw() {
  local n=$1 p st
  [ -z "$(_route_parks "$n")" ] || { _route_park_stop "$n" "$n"; return 0; }
  p=$(_route_triaged "$n") || { _route_handback blocked "$n" "cannot read the comments of #$n"; return 0; }
  if [ -n "$p" ]; then _route_entry "$p"; return 0; fi
  st=$(forge issue_get state "$n") \
    || { _route_handback blocked "$n" "cannot read #$n"; return 0; }
  if [ "$st" = closed ]; then
    _route_handback stopped "$n" "#$n is closed and names no PRD or bug brief"
  elif [ -e "$STENSWF_TOP/.stenswf/$n/triage-handoff.md" ]; then
    printf 'DISPATCH prd-from-grill-me %s\n' "$n"
  else
    printf 'DISPATCH triage-issue %s\n' "$n"
  fi
}

# The PRD or bug brief a raw request became: the last `Triaged → PRD #<p>` or
# `Triaged → bug-brief #<p>` in its comments, else the bug brief whose
# manifest names it as its `bug_ref`. Nothing when it has none.
_route_triaged() {
  local c m
  c=$(forge comments issue "$1") && c=$(jq -r '.[].body' <<<"$c") || return 1
  m=$(grep -oE 'Triaged → (PRD|bug-brief) #[0-9]+' <<<"$c" | tail -1)
  if [ -n "$m" ]; then printf '%s\n' "${m##*#}"; return 0; fi
  for m in "$STENSWF_TOP"/.stenswf/*/manifest.json; do
    [ -f "$m" ] || continue
    jq -r --argjson n "$1" 'select(.kind == "bug-brief" and .bug_ref == $n) | .issue' "$m" 2>/dev/null
  done | sed -n 1p
}

# The one observation this call decides from: delivery_state of <issue>,
# kept in _ROUTE_S while it covers <issue>. Fails with the reason in
# _ROUTE_ERR: a partial view is never routed.
_route_load() {
  local e
  [ -z "$_ROUTE_S" ] || ! jq -e --argjson n "$1" '.parent.number == $n or any(.slices[]; .number == $n)' \
    <<<"$_ROUTE_S" >/dev/null || return 0
  e=$(mktemp) || return 1
  _ROUTE_S=$(delivery_state "$1" 2>"$e") || { _ROUTE_ERR=$(sed -n '$s/^delivery: //p' "$e"); _ROUTE_S=""; rm -f "$e"; return 1; }
  rm -f "$e"
}

# A field of the observation: _route_s <jq> [<jq-arg>...].
_route_s() { jq -r "$@" <<<"$_ROUTE_S"; }

# A slice's next undone step. In slice scope a slice the driver was not
# started on is its PRD's (_route_each); the entry slice is driven alone. In
# PRD scope, once it has pushed, while a blocker has not, or while a park is
# open on its PRD's route, its PRD's route decides.
_route_slice() {
  local n=$1 p rec plans st b scope
  _route_load "$n" || { _route_handback blocked "$n" "$_ROUTE_ERR"; return 0; }
  p=$(_route_s '.parent.number // empty'); scope=$(_route_scope)
  if [ -n "$p" ] && [ "$scope" = slice ] && [ "$n" != "$_ROUTE_E" ]; then
    _route_prd "$p"; return 0   # the driver drives the PRD, not this slice alone
  fi
  rec=$(_route_s --argjson n "$n" '.slices[] | select(.number == $n)')
  [ "$(jq -r .hitl <<<"$rec")" != invalid ] || { _route_handback blocked "$n" "slice #$n has invalid HITL front-matter"; return 0; }
  plans=$(_route_plans "$n" "$(jq -r .plans <<<"$rec")")
  [ "$plans" != both ] || { _route_both "$n"; return 0; }
  st=$(jq -r '.state + ":" + (.state_reason // "")' <<<"$rec")
  [ "$st" != closed:not_planned ] || { _route_handback stopped "$n" "slice #$n was closed as not planned"; return 0; }
  if [ "$scope" = prd ] && [ "$(jq -r .member <<<"$rec")" = true ]; then
    [ -z "$(_route_parks "$p" $(_route_members))" ] || { _route_prd "$p"; return 0; }
  elif [ -n "$(_route_parks "$n" $p)" ]; then
    _route_park_stop "$n" "$n" $p; return 0
  fi
  [ -z "$p" ] || ! _route_slicing "$p" || return 0
  [ -z "$p" ] || _route_guard "$p" || return 0
  if _route_met "$n"; then
    if [ "$scope" = slice ]; then _route_handback done "$n" "slice #$n has shipped"
    elif [ -n "$p" ]; then _route_prd "$p"; else _route_handback stopped "$n" "slice #$n has shipped"; fi
    return 0
  fi
  IFS=$'\t' read -r -a rec <<<"$(_route_record "$n" "")"   # the survey's own rule, for one slice
  case ${rec[0]} in
    close) printf 'CLOSE_SLICE %s %s\n' "$n" "${rec[2]}" ;;
    stop) printf '%s\n' "${rec[1]}" ;;
    pr)   _route_act "${rec[2]}" "${rec[4]}" ;;
    resume|held) _route_ask_stop "$n" "$n" $p ;;   # a question holds its ready PR
    wait) b=${rec[2]%% *}
          if [ -n "$p" ] && [ "$scope" = prd ]; then _route_prd "$p"
          else _route_handback blocked "$n" "blocked by #$b: $(_route_retry "$n" "$b")"; fi ;;
    hitl) _route_hitl_open "$n" ;;
    *)    printf 'DISPATCH %s\n' "${rec[2]}" ;;
  esac
}

_route_retry() {
  echo "retry /stenswf:coordinate $1 once #$2 is closed as completed (or, with prScope=prd, closed by the PRD's open PR)"
}

# A parent's PRD-scope PRs, from any entry. In slice scope one stops the
# route: finish it with prScope=prd, or close it. In PRD scope several block
# it, as prd_target does: which one delivers the PRD is ambiguous; and an open
# feature branch stops it, which only slice scope ships into. Fails, printing
# that hand-back.
_route_guard() {
  local u
  u=$(_route_feature)
  if [ -n "$u" ] && [ "$(_route_scope)" = prd ]; then
    _route_handback stopped "$1" "#$1 ships into $u: finish it with prScope=slice"; return 1
  fi
  u=$(_route_s '[.parent.prd_scope_pr.url // empty, (.parent.several_prd_scope_prs // [])[]] | join(", ")')
  if [ -z "$u" ]; then return 0
  elif [ "$(_route_scope)" = slice ]; then
    _route_handback stopped "$1" "#$1 has an open PRD-scope PR ($u): finish it with prScope=prd, or close it"
  elif [[ $u == *,* ]]; then
    _route_handback blocked "$1" "#$1 has several open PRD-scope PRs ($u): close all but one"
  else return 0; fi
  return 1
}

# The open feature branch of the observation's parent, or nothing
# (pr-ci-merge.md#feature-branch).
_route_feature() { _route_s '.parent.feature | values | select(.state == "open") | .branch'; }

# The slices of the observation's parent, one per line.
_route_members() { _route_s '.slices[] | select(.member) | .number'; }

# Whether <issue> has pushed: closed as completed or, in PRD scope, closed
# by the PRD's open PR (blockers_unmet's rule, from the observation). A slice
# of another PRD that is only on that PRD's feature branch has not.
_route_met() {
  _route_s --argjson n "$1" --arg sc "$(_route_scope)" '
    ([.slices[], .others[] | select(.number == $n and (.undelivered | not)) | .state + ":" + (.state_reason // "")] | first) == "closed:completed"
    or ($sc == "prd" and ((.parent.prd_scope_pr.closes // []) | index($n)) != null)' | grep -x true >/dev/null
}

# The blockers of <slice> that have not pushed, in its blocked_by order.
_route_unmet() {
  local b
  for b in $(_route_s --argjson n "$1" '.slices[] | select(.number == $n) | .blocked_by[]'); do
    _route_met "$b" || printf '%s\n' "$b"
  done
}

# The PR scope, by the plugin's one precedence rule (scripts/config.sh): env,
# git config, then the default, slice. The driver's briefs name the same.
_route_scope() { stenswf_config prScope; }

# A PRD's or bug brief's route: slice it, then plan each slice just in time
# and ship one at a time. In slice scope each slice gets its own PR
# (_route_each); in PRD scope the loop pair runs on the PRD's PR once every
# slice has pushed. <pr-url>, when given, is the PR the last shipper named.
# A park on the PRD stops its route.
_route_prd() {
  local p=$1 url=${2:-} e=$_ROUTE_E
  _route_load "$p" || { _route_handback blocked "$p" "$_ROUTE_ERR"; return 0; }
  [ -z "$(_route_parks "$p")" ] || { _route_park_stop "$p" "$p"; return 0; }
  if [ -z "$(_route_members)" ]; then
    if [ -n "$url" ]; then _route_dispatch review-loop "$url"
    elif [ "$(_route_s .parent.state)" = closed ]; then _route_handback stopped "$p" "#$p is closed and has no slices"
    else printf 'DISPATCH prd-to-issues %s\n' "$p"; fi
    return 0
  fi
  [ -n "$url" ] || ! _route_slicing "$p" || return 0
  if [ "$(_route_scope)" = slice ] && [ "$e" != "$p" ] && _route_members | grep -xF -- "$e" >/dev/null; then
    _route_slice "$e"   # started on one slice: that slice alone
  elif ! _route_guard "$p"; then :
  elif [ "$(_route_scope)" = prd ]; then _route_prd_scope "$p" "$url"
  elif ! _route_start "$p"; then :
  else _route_each "$p"; fi
}

# A new PRD of two or more slices starts its feature branch before anything is
# planned, so planners and shippers read one commit (ownerReview=capstone).
# One whose delivery has begun without it goes on as it began: a slice that is
# closed as completed, has a PR into the default branch, or has a branch, here or
# on origin. So does one whose feature branch was abandoned. Prints that action, or the
# hand-back of a setting or an origin that cannot be read, and fails; else succeeds. feature_start asks it again
# before it pushes.
_route_start() {
  local r n refs=()
  [ "$(_route_scope)" = slice ] || return 0
  _route_s "if .parent.type == \"prd\" and .parent.state == \"open\" and .parent.feature == null and .parent.cleanup_pr == null
      and .parent.prd_scope_pr == null and .parent.several_prd_scope_prs == null
      and ([.slices[] | select(.member) | select($_DL_COUNTS)] | length >= 2
           and all(.[]; .state == \"open\" and .pr == null and .several_prs == null and .unlinked_pr == null and .branch == null))
    then \"new\" else \"\" end" | grep -x new >/dev/null || return 0
  r=$(stenswf_config ownerReview 2>&1) || { _route_handback blocked "$1" "$r"; return 1; }
  [ "$r" = capstone ] || return 0
  if git remote get-url origin >/dev/null 2>&1; then
    for n in $(_route_s ".slices[] | select(.member) | select($_DL_COUNTS) | .number"); do refs+=("refs/heads/impl/$n-*"); done
    r=$(git ls-remote --heads origin "${refs[@]}" 2>/dev/null) \
      || { _route_handback blocked "$1" "cannot read whether origin has a branch of a slice of #$1"; return 1; }
    [ -z "$r" ] || return 0
  fi
  printf 'START_FEATURE %s\n' "$1"; return 1
}

# What each slice of the observation's parent stands at, one tab-separated
# record per line, in issue order:
#   closed <slice> <state_reason>       closed, as completed or not planned
#   resume <step>                       a parked worker, or one whose question
#                                       holds a ready PR, resumes (attended)
#   held <slice>                        a park, or that question, holds it back
#   pushed <slice>                      in PRD scope, closed by the PRD's PR
#   pr <slice> <url> <head> <verdict>   in slice scope, its own open PR
#   close <slice> <url>                 that PR merged into the feature branch,
#                                       its issue still open
#   wait <slice> <blocker>...           blockers that have not pushed
#   hitl <slice>                        an unresolved HITL slice, no plan
#   step <slice> <step>                 its planner or shipper can start
#   stop <action>                       the route stops with <action>
_route_survey() {
  local s held r
  _route_s '.slices[] | select(.member and .state == "closed") | "closed\t\(.number)\t\(.state_reason // "")"'
  held=$(_route_hold)
  if [ -z "${STENSWF_UNATTENDED:-}" ]; then
    r=$(_route_resume $held) || { printf 'stop\t%s\n' "$r"; return 0; }
    [ -z "$r" ] || sed 's/^/resume\t/' <<<"$r"
  fi
  for s in $(_route_s '.slices[] | select(.member and .state != "closed") | .number'); do
    _route_record "$s" "$held" || return 0
  done
}

# One open slice's survey record; fails after a `stop` record.
#   _route_record <slice> <held-slices>
_route_record() {
  local s=$1 plans pr r b f url at base since
  r=$(_route_s --argjson s "$s" '.slices[] | select(.number == $s)
    | [.plans, .hitl, .lite_eligible, (if .several_prs then "stop\t#\($s) has several open PRs"
       elif .unlinked_pr then "stop\t\(.unlinked_pr) is on #\($s)'"'"'s branch but does not close it: add \"Closes #\($s)\" to its body"
       elif .pr then "\(.pr.url)\t\(.pr.head)\t\(.pr.base)"
       elif .integrated_by then "merged\t\(.integrated_by.url)\t\(.integrated_by.merge_sha)\t\(.integrated_by.merged_at)\t\(.state_reason // "")" else "-" end)] | join("\t")')
  IFS=$'\t' read -r plans _ _ pr <<<"$r"
  plans=$(_route_plans "$s" "$plans")
  [ "$plans" != both ] || { printf 'stop\t%s\n' "$(_route_both "$s")"; return 1; }
  if grep -qxF -- "$s" <<<"$2"; then printf 'held\t%s\n' "$s"
  elif [ "$(_route_scope)" = prd ]; then _route_met "$s" && printf 'pushed\t%s\n' "$s"
  elif [[ $pr == stop* ]]; then printf 'stop\t%s\n' "$(_route_handback blocked "$s" "${pr#*$'\t'}")"; return 1
  elif [[ $pr == merged* ]]; then
    IFS=$'\t' read -r _ url at since b <<<"$pr"; r=1; f=""
    [ "$b" != reopened ] || { r=0; _ft_reopened_since "$s" "$since" || r=$?; }
    case $r in
      0) f="#$s was reopened after that PR merged: close it again and add a slice for what is missing" ;;
      1) ;;
      *) f="cannot read when #$s was reopened" ;;
    esac
    if [ -n "$f" ]; then printf 'pr\t%s\t%s\t%s\tblocked — %s\n' "$s" "$url" "$at" "$f"
    else printf 'close\t%s\t%s\n' "$s" "$url"; fi
  elif [ "$pr" != - ]; then
    IFS=$'\t' read -r url at base <<<"$pr"; f=$(_route_feature)
    if [ -n "$f" ] && [ "$base" != "$f" ]; then b="blocked — it targets $base, but the PRD ships into $f: change the PR's base to $f"
    elif [ -z "${_ROUTE_MERGES:-}" ]; then b=$(_route_unasked "$(_route_verdict "$url" "$at")" "$s" $(_route_s '.parent.number // empty'))
    else b=$(_route_eligible "$s" "$(_route_s .parent.number)" "$url" "$at" "$(_route_s .default_branch)" "$2"); fi
    if [[ $b == asked* ]]; then
      if [ -z "${STENSWF_UNATTENDED:-}" ]; then
        b=$(_route_resume_asked "$s" $(_route_s '.parent.number // empty')) || { printf 'stop\t%s\n' "$b"; return 1; }
        sed 's/^/resume\t/' <<<"$b"
      fi
      printf 'held\t%s\n' "$s"; return 0
    fi
    printf 'pr\t%s\t%s\t%s\t%s\n' "$s" "$url" "$at" "$b"
  else false; fi && return 0
  b=$(_route_unmet "$s" | paste -sd' ' -)
  if [ -n "$b" ]; then printf 'wait\t%s\t%s\n' "$s" "$b"
  elif [ "$plans" = none ] && [ "$(cut -f2 <<<"$r")" = open ]; then printf 'hitl\t%s\n' "$s"
  elif b=$(_route_step "$s" "$plans" "$(cut -f3 <<<"$r")"); then printf 'step\t%s\t%s\n' "$s" "$b"
  else printf 'stop\t%s\n' "$(_route_handback blocked "$s" "$b")"; return 1; fi
}

# The one DISPATCH line of a survey, or nothing: a parked worker's shipper or
# loop pair first, else the first ready shipper; then the resumed and planner
# steps, which never join the pair.
_route_line() {
  awk -F '\t' '
    $1 == "resume" && seen[$2]++ { next }
    $1 == "resume" && $2 ~ /^(ship|review-loop)/ { if (rs == "") rs = $2; next }
    $1 == "resume" { line = line " & " $2 }
    $1 == "step" && $3 ~ /^ship/ { if (sh == "") sh = $3; next }
    $1 == "step" { line = line " & " $3 }
    END { if (rs ~ /^review-loop/) line = ""; l = (rs != "" ? rs : sh) line; sub(/^ & /, "", l); if (l != "") print "DISPATCH " l }' <<<"$1"
}

# PRD scope: every step that can start now is on the one DISPATCH line; once
# every slice has pushed, the loop pair on the PRD's PR. <pr-url>, when
# given, is the PR the last shipper named.
_route_prd_scope() {
  local p=$1 url=$2 sv w
  sv=$(_route_survey)
  w=$(awk -F '\t' '$1 == "stop" { print $2; exit }' <<<"$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; return 0; }
  w=$(_route_line "$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; return 0; }
  w=$(awk -F '\t' '$1 == "held" { print $2 }' <<<"$sv")
  [ -z "$w" ] || { _route_parked "$p" $w; return 0; }
  w=$(awk -F '\t' '$1 == "hitl" { print $2; exit }' <<<"$sv")
  [ -z "$w" ] || { _route_hitl_open "$w"; return 0; }
  w=$(awk -F '\t' '$1 == "wait" { split($3, b, " "); print "slice #" $2 " is blocked by #" b[1]; exit }' <<<"$sv")
  [ -z "$w" ] || { _route_handback blocked "$p" "$w, which no ready slice of #$p ships"; return 0; }
  if [ -n "$url" ]; then _route_dispatch review-loop "$url"; return 0; fi
  url=$(_route_s '.parent.prd_scope_pr.url // empty')
  [ -n "$url" ] || { _route_handback stopped "$p" "every slice of #$p has shipped and no PR is open"; return 0; }
  _route_on_pr "$url" "$p" $(_route_members)
}

# What the parks hold back, pushed or not, one issue per line: each slice of
# the observation's parent with an open park, and every slice blocked by one
# of those, directly or transitively.
_route_hold() {
  local held="" s b more=1 deps
  deps=$(_route_s '.slices[] | select(.member) | "\(.number) \(.blocked_by | join(" "))"')
  for s in $(_route_members); do [ -z "$(_route_parks "$s")" ] || held="$held $s"; done
  while [ -n "$held" ] && [ -n "$more" ]; do
    more=""
    while read -r s b; do
      [[ " $held " != *" $s "* ]] || continue
      tr ' ' '\n' <<<"$b" | grep -xF -f <(printf '%s\n' $held) >/dev/null || continue
      held="$held $s"; more=1
    done <<<"$deps"
  done
  [ -z "$held" ] || printf '%s\n' $held
}

# The worker of each park on <issue>..., as `<skill> <issue>[ @<branch>]`,
# one per line: attended, it resumes and asks the owner in chat. A git
# writer resumes only on its named branch: when that cannot be read, prints
# the hand-back that says so and fails.
_route_resume() {
  local i c out=""
  for i; do
    for c in $(_route_parks "$i"); do c=$(_route_worker "$c" "$i") || { printf '%s\n' "$c"; return 1; }; out+=$c$'\n'; done
  done
  printf '%s' "$out" | awk '!seen[$0]++'
}

# The same for each question still open on <issue>..., posted or not.
_route_resume_asked() {
  local i c a out=""
  a=$(_route_asked "$@") || { _route_handback blocked "$1" "cannot read the workers' runs"; return 1; }
  while IFS=$'\t' read -r c i; do c=$(_route_worker "$c" "$i") || { printf '%s\n' "$c"; return 1; }; out+=$c$'\n'; done <<<"$a"
  printf '%s' "$out" | awk '!seen[$0]++'
}

# A question still open on <issue>... stops a ready PR's hand-back at <n>:
# unattended, HANDBACK parked; attended, its workers resume, one git writer.
#   _route_ask_stop <n> <issue>...
_route_ask_stop() {
  local n=$1 r; shift
  _route_load "$n" || { _route_handback blocked "$n" "$_ROUTE_ERR"; return 0; }
  if [ -n "${STENSWF_UNATTENDED:-}" ]; then _ROUTE_ASKED=yes _route_parked "$n" "$@"; return 0; fi
  if r=$(_route_resume_asked "$@"); then _route_line "$(sed 's/^/resume\t/' <<<"$r")"; else printf '%s\n' "$r"; fi
}

# The step of the worker that opened <checkpoint-id> on <issue>, or the
# hand-back that its branch cannot be read. A loop's is the pair on the PR: the
# slice's, or for a question on the parent its open final, cleanup or PRD-scope PR.
_route_worker() {
  local c=${1%/C*} i=$2 u at; c=${c%-*}
  case $c in
    review-loop|apply-loop)
      u=$(_route_s --argjson n "$i" '
        if .parent.number == $n then .parent | (.feature.final // empty | select(.state == "OPEN")) // .cleanup_pr // .prd_scope_pr
        else .slices[] | select(.number == $n) | .pr end | .url // empty')
      [ -z "$u" ] || { c=review-loop+apply-loop; i=$u; } ;;
  esac
  at=$(_route_at "$c" "$i") || { _route_handback blocked "$i" "cannot tell which branch $c $i resumes on"; return 1; }
  printf '%s %s%s\n' "$c" "$i" "$at"
}

# The questions workers still wait for on <issue>..., `<checkpoint-id>\t<issue>`
# per line; fails when a run record cannot be read.
_route_asked() { bash "$ROUTE_HOME/run-record.sh" run_asked "$@"; }

# A park on <issue>... stops the route at <n>: unattended, HANDBACK parked;
# attended, its workers resume.
#   _route_park_stop <n> <issue>...
_route_park_stop() {
  local n=$1; shift
  local r
  if [ -n "${STENSWF_UNATTENDED:-}" ]; then _route_parked "$n" "$@"; return 0; fi
  r=$(_route_resume "$@") || { printf '%s\n' "$r"; return 0; }
  printf 'DISPATCH %s\n' "$(awk '{ printf "%s%s", (NR > 1 ? " & " : ""), $0 }' <<<"$r")"
}

# The open checkpoints a driver parked on <issue>..., one ID per line
# (coordination-route.md#unattended), from the parks route_next read once.
_route_parks() {
  [ -n "${_ROUTE_OPEN_PARKS+x}" ] || local _ROUTE_OPEN_PARKS=$(_route_open_parks)
  awk -F '\t' 'NR == FNR { want[$0]; next } ($2 in want) && !seen[$1]++ { print $1 }' \
    <(printf '%s\n' "$@") <(printf '%s\n' "$_ROUTE_OPEN_PARKS")
}

# Every open park, as `<checkpoint-id>\t<issue>` lines; fails when the run
# records cannot be read. A park is a driver run's applied issue_comment
# effect keyed `park-<id>` on the issue; it holds while the worker's
# checkpoint <id> is pending, whether or not the driver run that posted it
# is still open.
_route_open_parks() {
  local a k i st
  a=$(bash "$ROUTE_HOME/run-record.sh" run_applied coordinate --all) || return 1
  while IFS=$'\t' read -r k i; do
    k=${k#*/park-}
    st=$(bash "$ROUTE_HOME/run-record.sh" checkpoint_status "$k") || return 1
    [ "$st" != pending ] || printf '%s\t%s\n' "$k" "$i"
  done < <(awk -F '\t' '$3 == "issue_comment" && $4 ~ /\/park-/ { print $4 "\t" $5 }' <<<"$a")
}

# HANDBACK parked <issue>, listing each park on <issue>... and where it is
# posted, then, where an open question holds a merge (_ROUTE_ASKED), each one not
# posted.
#   _route_parked <issue> <parked-issue>...
_route_parked() {
  local n=$1 i c list=""; shift
  for i in "$@"; do
    for c in $(_route_parks "$i"); do list="${list:+$list; }$c posted on $(_route_url "$i")"; done
  done
  [ -z "${_ROUTE_ASKED:-}" ] || while IFS=$'\t' read -r c i; do
    [ -z "$c" ] || [[ "$list; " == *"$c posted on "* ]] || list="${list:+$list; }$c open on $(_route_url "$i")"
  done < <(_route_asked "$n" "$@" 2>/dev/null | sort -u)
  _route_handback parked "$n" "waiting on the owner: $list"
}

# Slicing <prd> left unfinished (its run is open): resume it, or block when
# its runs cannot be read. Prints that action and succeeds; fails, printing
# nothing, when slicing is done.
_route_slicing() {
  local r
  r=$(bash "$ROUTE_HOME/run-record.sh" run_find prd-to-issues "$1") \
    || { _route_handback blocked "$1" "cannot read the slicing runs of #$1"; return 0; }
  [ -n "$r" ] || return 1
  printf 'DISPATCH prd-to-issues %s\n' "$1"
}

# A pushed PR with no envelope: the checks once the pair has converged on its
# head, else the pair. It waits for the questions on <issue>..., the first of which
# is the one the PR delivers.
#   _route_on_pr <pr-url> <issue>...
_route_on_pr() {
  local url=$1 head v; shift
  head=$(forge pr_get headRefOid "$url" 2>/dev/null) \
    || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$url"; return 0; }
  v=$(_route_unasked "$(_route_verdict "$url" "$head")" "$@")
  if [[ $v == asked* ]]; then _route_ask_stop "$1" "$@"; else _route_act "$url" "$v"; fi
}

# --- slice scope: one PR per slice (coordination-route.md#a-prds-slices) -------

# A PRD's or bug brief's route in slice scope: each slice ships on its own PR,
# which then gets its own loop pair, checks and merge check. Depth first: an
# open slice PR that still needs work (the pair, or its checks) comes before
# a new shipper; planners join a shipper's line, never the pair's. A slice
# whose blocker is not closed as completed waits. When nothing else can
# start, one hand-back for the PRD; the most urgent kind wins: parked,
# blocked, capped, then merge. Its detail goes to STENSWF_ROUTE_REPORT, from
# the same survey.
_route_each() {
  local p=$1 sv w _ROUTE_SETTLED _ROUTE_MERGES=""
  _ROUTE_SETTLED=$(_route_settled) || { _route_handback blocked "$p" "cannot read the driver's run"; return 0; }
  if [ -n "$(_route_feature)" ] && _route_s 'any(.slices[]; .member and .state == "open" and .pr != null)' | grep -x true >/dev/null; then
    _ROUTE_MERGES=$(_route_merges) || { _route_handback blocked "$p" "$_ROUTE_MERGES"; return 0; }
  fi
  sv=$(_route_survey)
  w=$(awk -F '\t' '$1 == "stop" { print $2; exit }' <<<"$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; _route_report_to "$p" "$sv" "$w"; return 0; }
  w=$(awk -F '\t' '$1 == "resume" && $2 ~ /^(ship|review-loop)/' <<<"$sv")
  [ -z "$w" ] || { _route_line "$sv"; return 0; }   # a parked git writer resumes first
  w=$(awk -F '\t' '$1 == "close" { print "CLOSE_SLICE " $2 " " $3; exit }' <<<"$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; return 0; }   # its code is in: say so before anything waits for it
  [ -z "$_ROUTE_MERGES" ] || w=$(_route_feature)
  [ -z "$w" ] || w=$(awk -F '\t' -v f="$w" '$1 == "pr" && index($5, "ready") == 1 { print "MERGE_SLICE " $3 " " $4 " " f; exit }' <<<"$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; return 0; }
  for w in pair wait verify; do   # depth first: an open slice PR that needs work
    w=$(awk -F '\t' -v w="$w" '$1 == "pr" && index($5, w) == 1 { print $3 "\t" $5; exit }' <<<"$sv")
    [ -z "$w" ] || { _route_act "${w%%$'\t'*}" "${w#*$'\t'}"; return 0; }
  done
  w=$(_route_line "$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; return 0; }
  if grep -qv '^closed' <<<"$sv"; then w=$(_route_each_handback "$p" "$sv"); else w=$(_route_finish "$p"); fi
  printf '%s\n' "$w"
  _route_report_to "$p" "$sv" "$w"
}

# A hand-back's detail, to STENSWF_ROUTE_REPORT: the survey's report, then
# each open slice a stopped survey never reached.
#   _route_report_to <prd> <survey> <action>
_route_report_to() {
  local s
  [ -n "${STENSWF_ROUTE_REPORT:-}" ] && [[ $3 == HANDBACK* ]] || return 0
  { _route_report "$1" "$2"
    for s in $(_route_s '.slices[] | select(.member and .state != "closed") | .number'); do
      cut -f2 <<<"$2" | grep -xF -- "$s" >/dev/null || echo "#$s not inspected: the route stopped first"
    done; } > "$STENSWF_ROUTE_REPORT"
}

# Every slice of <prd> is closed. A PRD gets its capstone, and so does a bug
# brief when capstone_due says yes: its open cleanup PR gets the pair and the
# checks; else an open review run resumes; else apply, which resumes an open
# apply run, once a fresh capstone review is on disk (capstone_fresh), else
# review: a stale review is never applied. A bug brief without it:
# _route_close_brief. A closed PRD or bug brief is done.
# The request a delivered PRD came from is closed with it, if its PR did not.
#   _route_finish <prd>
_route_finish() {
  local p=$1 u x
  if [ "$(_route_s '.parent.state + ":" + (.parent.state_reason // "")')" = closed:completed ] && [ -z "$(_route_feature)" ] && x=$(_route_s '.parent.request // empty') && [ -n "$x" ]; then
    u=$(forge issue_get state "$x" 2>/dev/null) || { _route_handback blocked "$p" "cannot read #$x, the request #$p came from"; return 0; }
    [ "$u" != open ] || { printf 'CLOSE %s — PRD #%s, which it became, has been delivered\n' "$x" "$p"; return 0; }
  fi
  ! _route_s 'if .parent.state == "open" then .parent.feature.state? // "" else "" end' | grep -xE 'open|delivered' >/dev/null \
    || { _route_final "$p"; return 0; }
  u=$(_route_s '.parent.cleanup_pr.url // empty')
  [ -z "$u" ] || { _route_on_pr "$u" "$p"; return 0; }
  [ "$(_route_s .parent.state)" != closed ] || { _route_handback done "$p" "#$p is closed, and every slice of it"; return 0; }
  case $(_route_s .parent.type) in
    bug-brief) u=$(capstone_due "$p" "$_ROUTE_S") \
                 || { _route_handback blocked "$p" "cannot tell whether bug brief #$p gets the capstone"; return 0; }
               [ "$u" = yes ] || { _route_close_brief "$p"; return 0; } ;;
    prd) ;;
    *) _route_handback stopped "$p" "every slice of #$p is closed"; return 0 ;;
  esac
  u=$(bash "$ROUTE_HOME/run-record.sh" run_find review "$p") \
    || { _route_handback blocked "$p" "cannot read the review runs of #$p"; return 0; }
  [ -z "$u" ] || { _route_dispatch review "$p"; return 0; }
  x="$STENSWF_TOP/.stenswf/$p/review/prd-review.xml"
  if capstone_fresh "$p" "$x" "$_ROUTE_S" 2>/dev/null; then _route_dispatch apply "$p"
  else printf 'DISPATCH review %s\n' "$p"; fi
}

# A PRD on its feature branch, every slice closed: the branch takes in the
# default branch, then its one final PR is opened, and the loop pair, checks
# and merge check on that PR are the capstone, also when it finds nothing. No
# separate review or cleanup PR. What the PR says about its slices is made
# again on every call (feature_summary): while it differs, FINAL_PR comes
# first, so what somebody wrote on a merged slice PR is there before the pair
# and before any hand-back. A reference beside them that closes another issue
# holds the PR (feature_strays).
#   _route_final <prd>
_route_final() {
  local p=$1 f url want have pr rc=0
  f=$(_route_s .parent.feature); url=$(jq -r '.final.url // empty' <<<"$f")
  if [ "$(_route_s '[.slices[] | select(.member and .integrated_by)] | length')" -eq 0 ]; then
    _route_handback blocked "$p" "every slice is closed, but none has merged into $(jq -r .branch <<<"$f")"
  elif [ "$(jq -r .state <<<"$f")" = delivered ]; then
    printf 'CLOSE %s — its final PR %s has merged\n' "$p" "$url"
  elif [ "$(jq -r .final.state <<<"$f")" = CLOSED ]; then
    printf 'HANDBACK blocked %s — the final PR was closed without merging: reopen it, or say that the feature branch is to be abandoned\n' "$url"
  elif [ "$(jq -r .synced <<<"$f")" != true ]; then printf 'SYNC_FEATURE %s\n' "$p"
  elif [ -z "$url" ]; then printf 'FINAL_PR %s\n' "$p"
  else
    want=$(feature_summary "$_ROUTE_S" 2>/dev/null) || rc=$?
    [ "$rc" -ne 3 ] || { printf 'HANDBACK blocked %s — %s\n' "$url" "$want"; return 0; }
    [ "$rc" -eq 0 ] && pr=$(forge pr_json "$url" 2>/dev/null) && have=$(jq -r .body <<<"$pr") && f=$(feature_strays "$_ROUTE_S" "$pr") \
      || { printf 'HANDBACK blocked %s — cannot read what the slice PRs left open\n' "$url"; return 0; }
    if [ "$want" != "$(feature_region <<<"$have")" ]; then printf 'FINAL_PR %s\n' "$p"
    elif [ -n "$f" ]; then printf 'HANDBACK blocked %s — %s\n' "$url" "$f"
    else _route_on_pr "$url" "$p"; fi
  fi
}

# A bug brief with no capstone due, every slice closed: CLOSE once every
# slice merged; a slice closed as not planned, or by hand, is the owner's
# call.
#   _route_close_brief <bug-brief>
_route_close_brief() {
  local p=$1 u
  u=$(_route_s '[.slices[] | select(.member and .state_reason != "completed") | "#\(.number)"] | join(", ")')
  [ -z "$u" ] || { _route_handback blocked "$p" "every slice of bug brief #$p is closed, $u as not planned: close #$p by hand"; return 0; }
  u=$(_route_s '[.slices[] | select(.member and .merged_by == null) | "#\(.number)"] | join(", ")')
  [ -z "$u" ] || { _route_handback blocked "$p" "every slice of bug brief #$p is closed, but $u has no merged PR (closed by hand): close #$p yourself, or link the PR that delivered it"; return 0; }
  printf 'CLOSE %s — every slice of bug brief #%s has merged: %s\n' "$p" "$p" \
    "$(_route_s '[.slices[] | select(.member) | "#\(.number) by \(.merged_by.url)"] | join(", ")')"
}

# The waiting slices of <survey> that no slice of the PRD will unblock, one
# per line as `<slice> <blocker>`: a wait clears once each of its blockers
# has a PR, a park or a wait that clears.
_route_orphans() {
  awk -F '\t' '
    $1 == "pr" || $1 == "held" { ok[$2] = 1 }
    $1 == "wait" { w[$2] = $3 }
    END {
      do { more = 0
        for (s in w) if (!(s in ok)) {
          n = split(w[s], b, " "); all = 1
          for (i = 1; i <= n; i++) if (!(b[i] in ok)) all = 0
          if (all) { ok[s] = 1; more = 1 } }
      } while (more)
      for (s in w) if (!(s in ok)) {
        n = split(w[s], b, " ")
        for (i = 1; i <= n; i++) if (!(b[i] in ok)) { print s, b[i]; break } }
    }' <<<"$1" | sort -n
}

# The one hand-back of a PRD in slice scope when nothing can start.
#   _route_each_handback <prd> <survey>
_route_each_handback() {
  local p=$1 sv=$2 held orph hitl ready blk cap wait kind=merge why=""
  held=$(awk -F '\t' '$1 == "held" { print $2 }' <<<"$sv")
  [ -z "$held" ] || { _ROUTE_ASKED=yes _route_parked "$p" $held; return 0; }
  orph=$(_route_orphans "$sv"); hitl=$(awk -F '\t' '$1 == "hitl" { print $2 }' <<<"$sv")
  if ! grep -q '^pr' <<<"$sv"; then   # nothing shipped: the reason itself
    if [ -n "$hitl" ]; then _route_hitl_open "${hitl%%$'\n'*}"
    else set -- ${orph%%$'\n'*}
      _route_handback blocked "$p" "slice #${1:-?} is blocked by #${2:-?}, which no ready slice of #$p ships"; fi
    return 0
  fi
  ready=$(_route_count pr ready "$sv"); blk=$(_route_count pr blocked "$sv"); cap=$(_route_count pr capped "$sv")
  orph=$(awk 'NF { n++ } END { print n + 0 }' <<<"$orph")
  wait=$(( $(_route_count wait "" "$sv") - orph ))
  orph=$(( orph + $(_route_count hitl "" "$sv") ))   # with the HITL slices: the slices blocked
  if [ "$blk" -gt 0 ] || [ "$orph" -gt 0 ]; then kind=blocked; elif [ "$cap" -gt 0 ]; then kind=capped; fi
  [ "$ready" -eq 0 ] || why="$why, $(_route_n "$ready" "PR ready" "PRs ready")"
  [ "$blk" -eq 0 ] || why="$why, $(_route_n "$blk" "PR blocked" "PRs blocked")"
  [ "$cap" -eq 0 ] || why="$why, $(_route_n "$cap" "PR capped" "PRs capped")"
  [ "$wait" -le 0 ] || why="$why, $(_route_n "$wait" "slice waits" "slices wait")"
  [ "$orph" -eq 0 ] || why="$why, $(_route_n "$orph" "slice blocked" "slices blocked")"
  _route_handback "$kind" "$p" "${why#, }"
}

# How many <survey> records are <kind>, with a verdict starting <word>.
#   _route_count <kind> <word> <survey>
_route_count() {
  awk -F '\t' -v k="$1" -v w="$2" '$1 == k && index($5, w) == 1 { n++ } END { print n + 0 }' <<<"$3"
}

_route_n() { if [ "$1" -eq 1 ]; then echo "1 $2"; else echo "$1 $3"; fi; }

# The detail of a slice-scope parent's hand-back, from its survey: a line
# per slice PR, `#<slice> <pr-url> at <head>: <verdict>`, then a line per
# wait, naming what must happen first.
#   _route_report <prd> <survey>
_route_report() {
  awk -F '\t' -v p="$1" -v e="$_ROUTE_E" '
    $1 == "pr" { url[$2] = $3; v = $5; sub(/ .*/, "", v); word[$2] = v
      print "#" $2 " " $3 " at " $4 ": " $5 }
    $1 == "wait" || $1 == "held" || $1 == "hitl" { later[++m] = $0; mine[$2] = 1 }
    END {
      for (i = 1; i <= m; i++) {
        split(later[i], r, "\t")
        if (r[1] == "held") { print "#" r[2] " parked → waits for the owner'"'"'s answer"; continue }
        if (r[1] == "hitl") { print "#" r[2] " HITL, unresolved → resolve its judgment calls with /stenswf:plan-light " r[2]; continue }
        n = split(r[3], b, " ")
        for (j = 1; j <= n; j++) {
          s = "#" r[2] " blocked by #" b[j] " → "
          if (b[j] in url) s = s "merge " url[b[j]] (word[b[j]] == "ready" ? "" : " (now " word[b[j]] ")") ", then re-run /stenswf:coordinate " e
          else if (b[j] in mine) s = s "#" b[j] " ships first"
          else s = s "no slice of #" p " ships it"
          print s } } }' <<<"$2"
}

# The PRD or bug brief this invocation drives in slice scope: the entry
# issue itself, or the one a raw request was triaged into. Nothing for a
# slice entry (driven alone), an untriaged request, or PRD scope. Fails when
# the entry cannot be read.
_route_driven() {
  local e=$_ROUTE_E f TYPE MODE SLICE_TYPE
  [ "$(_route_scope)" = slice ] || return 0
  f=$(_route_body "$e") || return 1
  TYPE=$(get_fm type "$f")
  if ! head -5 "$f" | grep '^<!-- stenswf:v1' >/dev/null; then rm -f "$f"; _route_triaged "$e"; return; fi
  rm -f "$f"
  parse_type 2>/dev/null || return 0
  [ "$MODE" = slice ] || printf '%s\n' "$e"
}

# The settled verdicts (run_settled) of the open driver run that drives the
# first of <issue>... to have one, by default the entry; nothing outside a run.
_route_settled() {
  local i r
  for i in "${@:-$_ROUTE_E}"; do
    r=$(route_run "$i" 2>/dev/null) || return 1
    [ -z "$r" ] || { bash "$ROUTE_HOME/run-record.sh" run_settled "$r"; return; }
  done
}

# Whose merge a ready slice PR on the feature branch is, by the owner's setting
# now, not when the PRD started: `yes` when the driver's (ownerReview=capstone),
# nothing when the owner's. Prints why and fails for a setting that is invalid.
_route_merges() {
  local r
  r=$(stenswf_config ownerReview 2>&1) || { printf '%s\n' "$r"; return 1; }
  [ "$r" != capstone ] || echo yes
}

# The one rule for the driver's own merge, which the route asks before
# MERGE_SLICE and feature_merge (integration.sh) asks again: the verdict of a
# slice PR at <head>, `ready` only when the driver may merge it there. Beside
# _route_gate's verdicts: `held`, a park on the slice, on what it waits for
# (<held-slices>, _route_hold) or on the PRD; `blocked`, a blocker as it is now is
# not done, added or reopened since the slice started; and `asked — <ids>`
# (_route_unasked) for the slice and its PRD. The caller reads the run state first, into
# _ROUTE_SETTLED (_route_settled); without it nothing is ready.
# First comes what the merge is for: an open PRD, and an open slice of it whose one
# open PR is this one, at this head, into the feature branch. Else `blocked`, or
# `moved` for what only a replayed line can meet.
#   _route_eligible <slice> <prd> <pr-url> <head> <default> <held-slices>
_route_eligible() {
  local v b _ROUTE_CI=""
  [ -n "${_ROUTE_SETTLED+x}" ] || { echo "blocked — the driver's settled verdicts were not read"; return 0; }
  v=$(_route_s --argjson s "$1" --arg u "$3" --arg h "$4" '
    (.parent.feature | if .state == "open" then .branch else null end) as $b
    | (.slices[] | select(.number == $s and .member)) as $x
    | if .parent.state != "open" then "blocked — PRD #\(.parent.number) is closed: reopen it, or merge or close the PR yourself"
      elif $x.state != "open" then "moved — #\($s) is closed"
      elif $x.several_prs or $b == null or ($x.pr | .url != $u or .head != $h or .base != $b) then "moved — it is not the one open PR of #\($s) at \($h)"
      else "ok" end')
  [ "$v" = ok ] || { printf '%s\n' "${v:-blocked — cannot tell whether the merge is still wanted}"; return 0; }
  ! grep -qxF -- "$1" <<<"$6" && [ -z "$(_route_parks "$2")" ] || { echo held; return 0; }
  if v=$(_route_reviewed "$3" "$4"); then
    _ROUTE_CI=$(_route_ci_read "$3" "$4")   # one read, for both judges of it
    v=$(_route_gate "$3" "$4" "$(_route_ci_verdict "$3" "$4" "")" "$5")
  fi
  b=$(_route_unmet "$1" | sed 's/^/#/' | paste -sd' ' -)
  [[ $v != ready* ]] || [ -z "$b" ] || v="blocked — #$1 is blocked by ${b// /, }, which is not done"
  _route_unasked "$v" "$1" "$2"
}

# A PR's <verdict>, but no merge, the driver's or the owner's, over a question: a
# `ready` one is `asked — <ids>` while a worker still waits for an answer on one
# of <issue>..., parked or not, and blocked when that cannot be read.
#   _route_unasked <verdict> <issue>...
_route_unasked() {
  local v=$1 a; shift
  if [[ $v == ready* ]]; then
    if ! a=$(_route_asked "$@" 2>/dev/null); then v="blocked — cannot read the workers' runs to tell whether a question is open"
    elif [ -n "$a" ]; then v="asked — $(cut -f1 <<<"$a" | sort -u | paste -sd' ' -)"; fi
  fi
  printf '%s\n' "$v"
}

# The settled kind (and reason) of <pr-url> at <sha>, or nothing.
_route_settled_at() {
  awk -v u="$1" -v s="$2" '$1 == u && $2 == s { $1 = $2 = ""; k = substr($0, 3) } END { if (k != "") print k }' \
    <<<"${_ROUTE_SETTLED:-}"
}

# A slice PR's verdict at <head>, one line: settled `capped` or `blocked —
# <reason>`; else `pair` until the pair has converged on <head>; else the
# checks' and merge check's (_route_ci_verdict). PR comments that cannot be
# read are blocked, never the pair: the pair may have converged.
#   _route_verdict <pr-url> <head> [<envelope>]
_route_verdict() {
  local v
  if v=$(_route_reviewed "$1" "$2"); then _route_ci_verdict "$1" "$2" "${3:-}"; else printf '%s\n' "$v"; fi
}

# Whether the pair has converged on <head> and nothing is settled there; else
# prints that part of the verdict and fails.
#   _route_reviewed <pr-url> <head>
_route_reviewed() {
  local v rc=0
  v=$(_route_settled_at "$1" "$2")
  case $v in capped*|blocked*) printf '%s\n' "$v"; return 1 ;; esac
  [ -n "$2" ] || { echo pair; return 1; }
  _converged_on "$1" "$2" || rc=$?
  case $rc in
    0) return 0 ;;
    1) echo pair ;;
    *) echo "blocked — cannot read the PR's comments to tell whether the pair converged" ;;
  esac
  return 1
}

# The verdict of a slice PR that nobody but the driver looks at again before it
# merges into the feature branch: `ready` also needs that no reviewer asks for
# changes, and CI as it is at <head>, read here whatever ciMode says. What the
# PRs into <default> have tells which checks were to be expected
# (_route_ci_expected): a workflow limited to that branch never runs here.
# Checks may only be starting, so the list is read STENSWF_CHECKS_TRIES times
# (3), STENSWF_CHECKS_WAIT seconds apart (20), before a gap counts. The first
# of them is the caller's, when it has one in _ROUTE_CI.
#   _route_gate <pr-url> <head> <verdict> <default>
_route_gate() {
  local url=$1 sha=$2 v=$3 d want="" snap ci=${_ROUTE_CI:-} note gap i=1
  [[ $v == ready* ]] || { printf '%s\n' "$v"; return 0; }
  d=$(read_review_decision "$url" 2>/dev/null) || { echo "blocked — cannot read the PR's reviews"; return 0; }
  [ "$d" != CHANGES_REQUESTED ] || { echo "blocked — a reviewer asks for changes"; return 0; }
  while :; do
    [ -n "$ci" ] || ci=$(_route_ci_read "$url" "$sha")
    snap=${ci#*$'\n'}; ci=${ci%%$'\n'*}
    case $ci in green|none) ;; *) printf '%s\n' "$ci"; return 0 ;; esac
    note=""; [ "$ci" != none ] || note="no checks reported at $sha"
    [ -n "$want" ] || want=$(_route_ci_expected "$4") \
      || { printf 'blocked — %s, and cannot read which ones PRs into %s get\n' "${note:-checks green at $sha}" "$4"; return 0; }
    gap=$(jq -rn --argjson s "$snap" --argjson w "$want" "$CI_JQ_DEFS"'
      [$w.each[] as $r | select(any($s.all[]; meets($r)) | not) | $r.name + (if $r.app then " from app \($r.app)" else "" end)] + (if any($s.all[]; {name, app} | IN($w.any[])) then [] else [$w.any[].name] end) | unique | join(", ")') \
      || { echo "blocked — CI unknown at $sha: malformed check list"; return 0; }
    [ -n "$gap" ] || break
    if [ "$i" -ge "${STENSWF_CHECKS_TRIES:-3}" ]; then
      printf 'blocked — %s, though PRs into %s get %s: run that CI for PRs into this branch too, or merge the PR yourself\n' \
        "${note:-CI incomplete at $sha}" "$4" "$gap"; return 0
    fi
    i=$((i + 1)); ci=""; sleep "${STENSWF_CHECKS_WAIT:-20}"
  done
  # As strict as a check this branch requires itself: skipped or neutral confirms nothing.
  gap=$(jq -rn --argjson s "$snap" --argjson w "$want" "$CI_JQ_DEFS"' [$s.all[] as $c | select(any($w.each[]; . as $r | $c | meets($r))) | $c] | unconfirmed') \
    || { echo "blocked — CI unknown at $sha: malformed check list"; return 0; }
  [ -z "$gap" ] || { printf 'blocked — CI unconfirmed at %s: %s\n' "$sha" "$gap"; return 0; }
  printf 'ready%s\n' "${note:+ — $note}"
}

# The checks a PR into <branch> can be expected to have, as JSON {each: [{name, app}],
# any: [{name, app}]}: each of the first must succeed, and one of the second report.
# `each` holds those the branch requires, with the app (its ID) that must report
# them, null for any. The rest is habit: what each of its
# last three merged PRs had (fewer prove none). A path filter may rightly leave
# out one such check, so one is enough, but it must be CI: a review bot that
# reports everywhere must not stand in for it. CI is what GitHub Actions ran;
# without any, every app's check runs. A commit status names no app, so a habit
# of statuses alone cannot be told from a bot's: each of them must be there. A
# failed read fails, never "none".
#   _route_ci_expected <branch>
_route_ci_expected() {
  local req prs n c all=""
  req=$(forge required_checks "$1" 2>/dev/null) && prs=$(forge pr_list_into merged "$1" 3 2>/dev/null) || return 1
  if [ "$(jq length <<<"$prs")" -eq 3 ]; then
    for n in $(jq -r '.[].number' <<<"$prs"); do
      c=$(forge pr_checks "$n" 2>/dev/null) || return 1
      all+=$(jq -c '[.all[] | {name, app}] | unique' <<<"$c")$'\n' || return 1
    done
  fi
  jq -cs --argjson req "$req" '(if length == 3 then . as [$a, $b, $c] | $a - ($a - $b) | . - (. - $c) else [] end)
    | map(select(.app == "github-actions")) as $actions | map(select(.app != null)) as $runs
    | {each: ($req + (if $runs == [] then map({name, app: null}) else [] end) | unique), any: (if $actions != [] then $actions else $runs end)}' <<<"$all"
}

# A verdict as the route's action on that PR: pair → the loop pair, wait →
# WAIT checks, verify → VERIFY (the driver regenerates the final-only
# verification), ready → HANDBACK merge, blocked or capped → that hand-back.
#   _route_act <pr-url> <verdict>
_route_act() {
  local url=$1 v=$2 why=""
  case $v in *" — "*) why=${v#* — } ;; esac
  case ${v%% *} in
    pair)  _route_dispatch review-loop "$url" ;;
    wait)  printf 'WAIT checks %s\n' "$url" ;;
    verify) printf 'VERIFY %s %s\n' "$url" "${v#verify }" ;;
    ready) printf 'HANDBACK merge %s%s\n' "$url" "${why:+ — $why}" ;;
    *)     printf 'HANDBACK %s %s%s\n' "${v%% *}" "$url" "${why:+ — $why}" ;;
  esac
}

_route_prd_ref() { local p; p=$(get_fm prd_ref "$1"); printf '%s\n' "${p//\"/}"; }

# The plans a slice has, from the observation's <on-disk> plans: both after a
# re-route the driver recorded is the heavy plan: the re-route left the lite
# one behind.
#   _route_plans <slice> <on-disk>
_route_plans() {
  if [ "$2" = both ] && _route_rerouted "$1"; then echo heavy; else echo "$2"; fi
}

# Whether an open driver run holds an applied re-route of <slice>: a
# checkpoint whose question starts `Re-route #<slice> to plan and ship`
# (coordination-route.md#re-route). Runs that cannot be read hold none: the
# slice then stops with both plans.
_route_rerouted() { grep -xF "Re-route #$1 to plan and ship" <<<"$_ROUTE_REROUTES" >/dev/null; }

# Read once per call, into _ROUTE_REROUTES.
_route_reroutes() {
  local a
  a=$(bash "$ROUTE_HOME/run-record.sh" run_applied coordinate 2>/dev/null) || return 1
  cut -f2 <<<"$a"
}

_route_both() {
  _route_handback stopped "$1" "slice #$1 has both a lite and a heavy plan; keep the one that applies"
}

# The step that comes next for a ready slice: its planner, by lite_eligible
# and an applied re-route,
# or the shipper its plan names, on its branch. A plan whose planner's run is
# still open is a draft (its plan review may not have run): the planner
# resumes. Fails, printing why, when the runs or the shipper's branch cannot
# be read.
#   _route_step <slice> <plans> <lite_eligible>
_route_step() {
  local r p s at
  if [ "$2" != heavy ] && _route_rerouted "$1"; then echo "plan $1"; return 0; fi
  case $2 in
    lite)  p=plan-light s=ship-light ;;
    heavy) p=plan s=ship ;;
    *)     if [ "$3" = true ]; then echo "plan-light $1"; else echo "plan $1"; fi; return 0 ;;
  esac
  r=$(bash "$ROUTE_HOME/run-record.sh" run_find "$p" "$1") || { echo "cannot read the planner runs of #$1"; return 1; }
  [ -z "$r" ] || { echo "$p $1"; return 0; }
  at=$(_route_at "$s" "$1") || { echo "cannot tell which branch $s $1 starts on"; return 1; }
  echo "$s $1$at"
}

# What a worker's terminal line means: the terminal mapping.
#   _route_terminal <issue> <envelope-file> <terminal-line>
_route_terminal() {
  local n=$1 last=$3 skill args url sha prd _
  case $last in
    "NEXT_STEP: /stenswf:"*)
      read -r skill args <<<"${last#NEXT_STEP: /stenswf:}"
      if [ "$skill" = plan ] || [ "$skill" = plan-light ]; then _route_planner "$skill" "$args"
      elif [ "$skill" != review-loop ]; then _route_dispatch "$skill" "$args"
      elif prd=$(_route_held "$n"); then _route_prd "$prd" "$args"
      elif [ $? -eq 2 ]; then _route_handback blocked "$n" "cannot read #$n to tell whether its PRD has slices left before review"
      else _route_dispatch "$skill" "$args"; fi ;;
    "LOOP_CONVERGED "*|"LOOP_CAPPED "*|"CI_BLOCKER "*)
      read -r _ url sha _ <<<"$last"
      prd=$(_route_driven) || { _route_handback blocked "$n" "cannot read #$_ROUTE_E to tell what this run drives"; return 0; }
      if [ -n "$prd" ]; then _route_settle "$prd" "$last"; return 0; fi
      case $last in
        LOOP_CONVERGED*) _route_checks "$url" "$sha" "$2" "$n" ;;
        LOOP_CAPPED*)    printf 'HANDBACK capped %s\n' "$url" ;;
        *)               printf 'HANDBACK blocked %s\n' "$url" ;;
      esac ;;
    "ROUTE_HEAVY:"*) _route_heavy "$n" ;;
    "BLOCKED: blocked by #"*) _route_blocker "$n" "${last#BLOCKED: blocked by #}" ;;
    "BLOCKED: "*)    _route_handback blocked "$n" "${last#BLOCKED: }" ;;
    "PARKED: "*)     _route_handback parked "$n" "${last#PARKED: }" ;;
    "DONE: "*)       _route_handback done "$n" "${last#DONE: }" ;;
    "ABORT_NOT_SLICE: "*) _route_handback stopped "$n" "$last" ;;
    *)               _route_handback stopped "$n" "no route for the terminal line: ${last:-(none)}" ;;
  esac
}

# The pair's or a shipper's outcome on a PR of a PRD driven in slice scope.
# A spent budget only the envelope tells is settled first, at the head the
# envelope names: SETTLE asks the driver to record it (run_settled) for this
# invocation and route its entry again. A CI_BLOCKER that names no head (an
# older worker) settles nothing: that PR is handed back. The rest is
# derived: the PRD's route.
#   _route_settle <prd> <terminal-line>
_route_settle() {
  local url sha
  read -r _ url sha _ <<<"$2"
  case $2 in
    LOOP_CAPPED*) printf 'SETTLE %s %s capped\n' "$url" "$sha" ;;
    CI_BLOCKER*)
      if [ -n "$sha" ]; then printf 'SETTLE %s %s blocked — CI_BLOCKER: the CI budget is spent\n' "$url" "$sha"
      else printf 'HANDBACK blocked %s — CI_BLOCKER names no head: the CI budget is spent; re-run the driver to start its pair afresh\n' "$url"; fi ;;
    *) _route_prd "$1" ;;
  esac
}

# A planner named at the end of slicing or triage: the slice's PRD's route,
# as fresh entry gives it, so slices with no blocker plan together. A slice
# with no PRD: the planner as named.
_route_planner() {
  local s=${2%% *} prd
  _route_load "$s" || { _route_handback blocked "$s" "$_ROUTE_ERR"; return 0; }
  prd=$(_route_prd_of "$s")
  if [ -n "$prd" ]; then _route_prd "$prd"; else _route_dispatch "$1" "$2"; fi
}

# The PRD of <slice> in the observation, or nothing (a PRD has none).
_route_prd_of() { _route_s --argjson n "$1" 'if .parent.number != $n then .parent.number // empty else empty end'; }

# In PRD scope a slice's shipper names the loop pair on the PRD's PR; the
# pair waits until every slice has pushed. Prints the slice's PRD; exits 1
# when nothing is held, 2 when the issue cannot be read.
_route_held() {
  [ "$(_route_scope)" = prd ] || return 1
  _route_load "$1" || return 2
  _route_prd_of "$1" | grep .
}

# ROUTE_HEAVY: re-plan with the full planner. An unresolved HITL slice only
# the owner can clear, and a HITL status that cannot be read or validated
# blocks: the planner is never sent blind.
_route_heavy() {
  local n=$1 hitl=""
  ! _route_load "$n" || hitl=$(_route_s --argjson n "$n" '.slices[] | select(.number == $n) | .hitl')
  [ "$hitl" = open ] || _ROUTE_PENDING=1   # route_unrouted names it until the re-route is applied
  case $hitl in
    open) _route_hitl_open "$n" ;;
    not-hitl|cleared) printf 'DISPATCH plan %s\n' "$n" ;;
    *) _route_handback blocked "$n" "cannot read or validate the HITL status of #$n" ;;
  esac
}

_route_hitl_open() {
  _route_handback blocked "$1" "HITL slice #$1 unresolved: resolve its judgment calls with /stenswf:plan-light $1"
}

# BLOCKED: blocked by #<b>. In PRD scope, the blocker's entry action when it
# is on this run's route (both slices name the same PRD) and can start: once
# it has pushed, its shipper's held review routes the PRD again, so the
# blocked slice is retried before any review. In slice scope, a PRD the
# driver drives: its route, where the blocker's own verdict says what waits.
# Otherwise, where the blocker is met only once closed as completed, which
# no step of the run can do: back to the owner, naming the blocker and what
# must happen first.
#   _route_blocker <issue> <blocker>[<rest of the reason>]
_route_blocker() {
  local n=$1 b=${2%%[!0-9]*} action="" p q
  p=$(_route_driven 2>/dev/null) || p=""
  [ -z "$p" ] || { _route_prd "$p"; return 0; }   # slice scope, a driven PRD: its route decides
  if [ "$(_route_scope)" = prd ] && [ -n "$b" ] && p=$(_route_parent "$n") && q=$(_route_parent "$b") \
    && [ -n "$p" ] && [ "$p" = "$q" ]; then action=$(_route_entry "$b"); fi
  case $action in
    "DISPATCH "*) printf '%s\n' "$action" ;;
    *) _route_handback blocked "$n" "blocked by #$b: $(_route_retry "$n" "$b")" ;;
  esac
}

_route_parent() {
  local f p
  f=$(_route_body "$1") || return 1
  p=$(_route_prd_ref "$f"); rm -f "$f"
  printf '%s\n' "$p"
}

# The issue's body in a temporary file, printed as its path.
_route_body() {
  local f
  f=$(mktemp) || return 1
  forge issue_get body "$1" > "$f" 2>/dev/null || { rm -f "$f"; return 1; }
  printf '%s\n' "$f"
}

# After convergence: the checks at the converged head decide, read once by
# ci_snapshot (pr-threads.sh) so a newer head's checks never count. A head
# that moved past it was never reviewed, so the pair runs again, and so it does
# over a review thread it has not handled (_route_threads). In
# final-only, the writer's final_checks outcome for that head must be green
# too: its line in the envelope, else the verification it kept
# (final_checks_evidence); with neither, `verify <sha>` asks the driver to
# regenerate it. Then _route_merge decides; with no checks at all, its
# hand-back says so. A question still open on <issue>, its PRD or, in PRD scope,
# a slice of it comes before a merge (_route_unasked).
#   _route_checks <pr-url> <sha> <envelope> <issue>
_route_checks() {
  local n=$4 v p all
  v=$(_route_ci_verdict "$1" "$2" "$3")
  if [[ $v == ready* ]]; then
    p=$(_route_parent "$n") && all=$([ "$(_route_scope)" != prd ] || delivery_members "${p:-$n}" 2>/dev/null) \
      || { _route_handback blocked "$n" "cannot read #$n to tell whether a question is open"; return 0; }
    v=$(_route_unasked "$v" "$n" $p $all)
    [[ $v != asked* ]] || { _route_ask_stop "$n" "$n" $p $all; return 0; }
  fi
  _route_act "$1" "$v"
}

# The verdict behind _route_checks, one line: pair, wait, verify <sha>,
# ready[ — <note>] or blocked — <reason>. It reads the checks unless the caller has
# in _ROUTE_CI (_route_ci_read's output).
#   _route_ci_verdict <pr-url> <sha> <envelope>
_route_ci_verdict() {
  local url=$1 sha=$2 env=$3 mode verdict writer none=""
  mode=$(stenswf_config ciMode) || { echo "blocked — cannot read ciMode"; return 0; }
  if [ "$mode" = skip ]; then
    _route_threads "$url" "$sha" || return 0
    _route_merge "$url" "$sha" "CI not checked: ciMode=skip leaves it to the caller"; return 0
  fi
  verdict=${_ROUTE_CI:-$(_route_ci_read "$url" "$sha")}; verdict=${verdict%%$'\n'*}
  case $verdict in "blocked — CI unknown"*|pair) printf '%s\n' "$verdict"; return 0 ;; esac
  _route_threads "$url" "$sha" || return 0
  case $verdict in green|none) ;; *) printf '%s\n' "$verdict"; return 0 ;; esac
  if [ "$mode" = final-only ]; then
    writer=$(_route_writer "$env")
    [ -n "$writer" ] || writer=$(final_checks_evidence "$url" "$sha") || writer=""
    case $writer in
      "ci-green $sha"|"ci-no-checks $sha") ;;
      "") echo "verify $sha"; return 0 ;;
      *) printf "blocked — the writer's final checks: %s\n" "$writer"; return 0 ;;
    esac
  fi
  [ "$verdict" = green ] || none="no checks reported at $sha"
  _route_merge "$url" "$sha" "$none"
}

# The checks at <sha>, read once. First line, what they say: `green`; `none`,
# read and there is none; `wait`, one is pending; `pair`, the head moved on; or
# `blocked — <reason>`, a failed read included. After `green` or `none`, the
# snapshot follows.
#   _route_ci_read <pr-url> <sha>
_route_ci_read() {
  local sha=$2 snap rc=0 v
  snap=$(ci_snapshot "$1" "$sha") || rc=$?
  case $rc in
    0) ;;
    2) echo pair; return 0 ;;
    *) printf 'blocked — CI unknown at %s: %s\n' "$sha" "${snap#ci-unknown "$sha" }"; return 0 ;;
  esac
  v=$(jq -rn --argjson s "$snap" --arg sha "$sha" "$CI_JQ_DEFS"'
    ([$s.all[] | select(failed) | .name] | uniq) as $red
    | if $red != [] then "blocked — CI red at \($sha): " + ($red | join(", "))
      elif any(($s.all + $s.req)[]; pending) then "wait"
      elif ($s.req | unconfirmed) != "" then "blocked — CI unconfirmed at \($sha): " + ($s.req | unconfirmed)
      elif $s.all == [] then "none"
      else "green" end' 2>/dev/null) && [ -n "$v" ] || v="blocked — CI unknown at $sha: malformed check list"
  printf '%s\n' "$v"
  case $v in green|none) printf '%s\n' "$snap" ;; esac
}

# Whether every review thread of the PR is handled (unhandled_count), read
# again after convergence: one opened since, at the same head, gets the pair.
# One left open on purpose is handled, so the pair is never sent for it again.
# Else prints that verdict and fails; threads that cannot be read are blocked.
#   _route_threads <pr-url> <sha>
_route_threads() {
  local n
  n=$(unhandled_count "$1" 2>/dev/null) || { echo "blocked — cannot read the review threads at $2"; return 1; }
  [ "$n" -eq 0 ] || { echo pair; return 1; }
}

# The writer's (apply-loop's) final_checks outcome line in <envelope>, or nothing.
_route_writer() {
  local w
  w=$(grep -oE 'ci-(green|failed|unconfirmed|no-checks|discarded|unknown) [0-9a-f]{7,}[^`]*' "$1" 2>/dev/null | tail -n1)
  printf '%s\n' "${w%"${w##*[![:space:]]}"}"
}

# ready[ — <reason>] once GitHub says the PR is conflict-free at <sha>, for
# HANDBACK merge. That is all it claims: branch protection stays the owner's
# to check. A conflicting PR cannot merge and runs no pull_request CI, so it
# is blocked, naming the fix. Mergeability GitHub has not computed yet
# (UNKNOWN) is read again, STENSWF_MERGEABLE_TRIES times (default 3),
# STENSWF_MERGEABLE_WAIT seconds apart (default 5). A head past <sha> was
# never reviewed: pair.
#   _route_merge <pr-url> <sha> [<reason>]
_route_merge() {
  local url=$1 sha=$2 why=${3:-} m head state base br i=1
  while :; do
    m=$(forge pr_json "$url" 2>/dev/null) \
      && m=$(jq -r '[.headRefOid, .mergeable, .baseRefName, .headRefName] | @tsv' <<<"$m") \
      || { echo "blocked — cannot read whether the PR can merge"; return 0; }
    IFS=$'\t' read -r head state base br <<<"$m"
    [ "$head" = "$sha" ] || { echo pair; return 0; }
    [ "$state" = UNKNOWN ] && [ "$i" -lt "${STENSWF_MERGEABLE_TRIES:-3}" ] || break
    i=$((i + 1)); sleep "${STENSWF_MERGEABLE_WAIT:-5}"
  done
  case $state in
    MERGEABLE)   printf 'ready%s\n' "${why:+ — $why}" ;;
    CONFLICTING) printf 'blocked — the PR conflicts with %s: merge origin/%s into %s, push, then re-run the driver\n' \
                   "$base" "$base" "$br" ;;
    *)           printf 'blocked — GitHub has not said whether the PR conflicts with its base (mergeable: %s); re-run the driver\n' \
                   "${state:-none}" ;;
  esac
}

# DISPATCH <skill> <args>[ @<branch>]; review-loop runs paired with
# apply-loop. A git writer names the branch it starts on (_route_at).
_route_dispatch() {
  local skill=$1 at
  [ "$skill" != review-loop ] || skill=review-loop+apply-loop
  at=$(_route_at "$skill" "${2:-}") \
    || { _route_handback blocked "${2%% *}" "cannot tell which branch $skill ${2:-} starts on"; return 0; }
  printf 'DISPATCH %s%s%s\n' "$skill" "${2:+ $2}" "$at"
}

# ` @<branch>`, the branch a git writer starts on, which the driver checks out
# before it dispatches it (coordination-route.md#branch-transitions): for a
# shipper its slice's branch, else (PRD scope) the PRD-scope PR's, else the
# PRD's open feature branch, else the default branch; for the capstone's apply its cleanup branch, else the
# default branch; for the loop pair the PR's head branch. Nothing for a skill
# that writes no git state. Fails when the branch cannot be read.
#   _route_at <skill> <args>
_route_at() {
  local n=${2%% *} b
  case $1 in
    ship|ship-light) b=$(delivery_recorded_branch "$n"); [ -n "$b" ] || { _route_load "$n" && b=$(_route_s --argjson n "$n" --arg sc "$(_route_scope)" --arg f "$(_route_feature)" \
      '(.slices[] | select(.number == $n) | .branch) // (if $sc == "prd" then .parent.prd_scope_pr.branch else null end) // (if $f == "" then null else $f end) // .default_branch'); } ;;
    apply) _route_load "$n" && b=$(_route_s '.parent.cleanup_branch // .default_branch') ;;
    review-loop+apply-loop) b=$(forge pr_get headRefName "$n" 2>/dev/null) ;;
    *) return 0 ;;
  esac
  [ -n "${b:-}" ] && printf ' @%s' "$b"
}

# HANDBACK <kind> <issue-url> [— <reason>]. Falls back to #<n> when the
# issue's URL cannot be read.
_route_handback() {
  printf 'HANDBACK %s %s%s\n' "$1" "$(_route_url "$2")" "${3:+ — $3}"
}

_route_url() {
  local url
  case $1 in https://*) printf '%s\n' "$1"; return 0 ;; esac
  url=$(forge issue_get url "$1" 2>/dev/null) || url="#$1"
  printf '%s\n' "$url"
}
