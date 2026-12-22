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
#                          <sha> <kind> [— <reason>], CLOSE <issue> — <reason>
#                          or HANDBACK <kind> <url> [— <reason>].
#                          STENSWF_ROUTE_ENTRY names the issue the driver was
#                          started on (default <issue>). A hand-back for a
#                          parent driven in slice scope also writes its
#                          detail to the file STENSWF_ROUTE_REPORT names.
#                          <skill> is the one the driver dispatched for the
#                          envelope's worker; an envelope that ends that
#                          skill's run without an evidence line it owes
#                          (route_evidence) gets a stderr line and a
#                          friction entry. Exit 2, printing no action, when
#                          <skill> is missing or names no skill of the route
#   route_issues <issue>   print the issues a driver run on <issue> records: the
#                          issue and its PRD, as far as read
#   route_goal <issue>     print the goal a driver run on <issue> has: `parent
#                          <issue>...` (a PRD or bug brief, and the request it
#                          came from) or, for a slice entry in slice scope,
#                          `slice <issue>`
#   route_run <issue>      print the open driver run with that goal, or
#                          nothing; exit 1 when the issue or a run cannot be read
#   route_edges            print the edge table, one `<from> <to>` per line
#   route_evidence         print the evidence table, one
#                          `<skill>|next:<to>|<prefix>[|<prefix>]` per line
#
# Route state is derived, never stored. Each call takes one observation of
# the parent's delivery (delivery_state, scripts/delivery.sh) and decides
# from it alone; only what an envelope alone can tell is settled in the
# driver's run, for one invocation. Its one write is a missing evidence
# line, to the feedback log (log-issue.sh), once per trace. The PR scope is
# stenswf_config prScope, as the driver's briefs name it. A parked checkpoint holds back every slice
# that waits for it (_route_hold); with STENSWF_UNATTENDED set its own issue
# too, else its worker resumes.

. "$(dirname -- "${BASH_SOURCE[0]}")/delivery.sh" || return 1
ROUTE_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

# The route's edges: every skill a skill's NEXT_STEP names, as `<from> <to>`.
# route_next dispatches a NEXT_STEP as it is; tests/coordination.test.sh checks
# this table against every NEXT_STEP line in the skills, both ways.
ROUTE_EDGES='
triage-issue       prd-to-issues
triage-issue       plan-light
triage-issue       plan
triage-issue       prd-from-grill-me
prd-from-grill-me  prd-to-issues
prd-to-issues      plan-light
prd-to-issues      plan
plan-light         ship-light
plan               ship
ship-light         review-loop
ship               review-loop
ship               ship
review             apply
apply              review-loop
'

# What a skill run owes above the envelope that ends it, by the NEXT_STEP it
# ends with (reasoning-effects.md#evidence-line), as `<skill>|next:<to>|<prefix>...`:
# `|`-separated, as prefixes hold spaces. A shipper's `next:review-loop` ends
# its run only after `PR_OPENED`. tests/reflection-lines.test.sh checks each
# prefix against its skill's template, and each row against ROUTE_EDGES.
ROUTE_EVIDENCE='
triage-issue|next:plan|Reflection triage:
triage-issue|next:plan-light|Reflection triage:
triage-issue|next:prd-to-issues|Reflection triage:
prd-from-grill-me|next:prd-to-issues|Pre-mortem:|Reflection 4b:
prd-to-issues|next:plan|Reflection 5b:
prd-to-issues|next:plan-light|Reflection 5b:
plan|next:ship|Pre-mortem:|Reflection plan:
plan-light|next:ship-light|Reflection plan-light:
ship|next:review-loop|Seams:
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

route_edges() { awk 'NF { print $1, $2 }' <<<"$ROUTE_EDGES"; }

route_evidence() { awk 'NF' <<<"$ROUTE_EVIDENCE"; }

# <issue> is the issue the envelope's worker ran on; at entry, the issue the
# owner named. The envelope is the worker's final output; its last non-empty
# line is the terminal line. <skill> is the skill the driver dispatched for
# that worker: the envelope cannot tell which skill ended.
route_next() {
  local n=${1:?usage: route_next <issue> [<envelope-file> <skill>]} env=${2:-} _ROUTE_OPEN_PARKS scope _ROUTE_S="" _ROUTE_ERR=""
  if [ -n "$env" ] && ! _route_skill "${3:-}"; then
    echo "usage: route_next <issue> [<envelope-file> <skill>]: <skill> is the skill dispatched for the envelope's worker, not '${3:-}'" >&2
    return 2
  fi
  [ -z "$env" ] || _route_evidence "$n" "$env" "$3"
  [ -z "${STENSWF_ROUTE_REPORT:-}" ] || : > "$STENSWF_ROUTE_REPORT"
  scope=$(stenswf_config prScope 2>&1) || { _route_handback blocked "$n" "$scope"; return 0; }
  local STENSWF_PR_SCOPE=$scope   # one scope for the whole call
  local _ROUTE_E=${STENSWF_ROUTE_ENTRY:-$n}   # the issue the driver was started on
  _ROUTE_OPEN_PARKS=$(_route_open_parks) || { _route_handback blocked "$n" "cannot read the driver's parks"; return 0; }
  if [ -z "$env" ]; then _route_entry "$n"; else _route_terminal "$n" "$env"; fi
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
  st=$(gh api "repos/{owner}/{repo}/issues/$n" -q '.state // "open"') \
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
  c=$(gh api --paginate "repos/{owner}/{repo}/issues/$1/comments" -q '.[].body') || return 1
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
    stop) printf '%s\n' "${rec[1]}" ;;
    pr)   _route_act "${rec[2]}" "${rec[4]}" ;;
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
# it, as prd_target does: which one delivers the PRD is ambiguous. Fails,
# printing that hand-back.
_route_guard() {
  local u
  u=$(_route_s '[.parent.prd_scope_pr.url // empty, (.parent.several_prd_scope_prs // [])[]] | join(", ")')
  if [ -z "$u" ]; then return 0
  elif [ "$(_route_scope)" = slice ]; then
    _route_handback stopped "$1" "#$1 has an open PRD-scope PR ($u): finish it with prScope=prd, or close it"
  elif [[ $u == *,* ]]; then
    _route_handback blocked "$1" "#$1 has several open PRD-scope PRs ($u): close all but one"
  else return 0; fi
  return 1
}

# The slices of the observation's parent, one per line.
_route_members() { _route_s '.slices[] | select(.member) | .number'; }

# Whether <issue> has pushed: closed as completed or, in PRD scope, closed
# by the PRD's open PR (blockers_unmet's rule, from the observation).
_route_met() {
  _route_s --argjson n "$1" --arg sc "$(_route_scope)" '
    ([.slices[], .others[] | select(.number == $n) | .state + ":" + (.state_reason // "")] | first) == "closed:completed"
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
  else _route_each "$p"; fi
}

# What each slice of the observation's parent stands at, one tab-separated
# record per line, in issue order:
#   closed <slice> <state_reason>       closed, as completed or not planned
#   resume <step>                       a parked worker resumes (attended)
#   held <slice>                        a park holds it back
#   pushed <slice>                      in PRD scope, closed by the PRD's PR
#   pr <slice> <url> <head> <verdict>   in slice scope, its own open PR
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
  local s=$1 plans pr r b
  r=$(_route_s --argjson s "$s" '.slices[] | select(.number == $s)
    | [.plans, .hitl, .lite_eligible, (if .several_prs then "several" elif .pr then "\(.pr.url)\t\(.pr.head)" else "-" end)] | join("\t")')
  IFS=$'\t' read -r plans _ _ pr <<<"$r"
  plans=$(_route_plans "$s" "$plans")
  [ "$plans" != both ] || { printf 'stop\t%s\n' "$(_route_both "$s")"; return 1; }
  if grep -qxF -- "$s" <<<"$2"; then printf 'held\t%s\n' "$s"
  elif [ "$(_route_scope)" = prd ]; then _route_met "$s" && printf 'pushed\t%s\n' "$s"
  elif [ "$pr" = several ]; then printf 'stop\t%s\n' "$(_route_handback blocked "$s" "#$s has several open PRs")"; return 1
  elif [ "$pr" != - ]; then printf 'pr\t%s\t%s\t%s\n' "$s" "$pr" "$(_route_verdict "${pr%%$'\t'*}" "${pr#*$'\t'}")"
  else false; fi && return 0
  b=$(_route_unmet "$s" | paste -sd' ' -)
  if [ -n "$b" ]; then printf 'wait\t%s\t%s\n' "$s" "$b"
  elif [ "$plans" = none ] && [ "$(cut -f2 <<<"$r")" = open ]; then printf 'hitl\t%s\n' "$s"
  elif b=$(_route_step "$s" "$plans" "$(cut -f3 <<<"$r")"); then printf 'step\t%s\t%s\n' "$s" "$b"
  else printf 'stop\t%s\n' "$(_route_handback blocked "$s" "$b")"; return 1; fi
}

# The one DISPATCH line of a survey, or nothing: a parked worker's shipper
# first, else the first ready shipper; then the resumed and planner steps.
_route_line() {
  awk -F '\t' '
    $1 == "resume" && $2 ~ /^ship/ { if (rs == "") rs = $2; next }
    $1 == "resume" { line = line " & " $2 }
    $1 == "step" && $3 ~ /^ship/ { if (sh == "") sh = $3; next }
    $1 == "step" { line = line " & " $3 }
    END { l = (rs != "" ? rs : sh) line; sub(/^ & /, "", l); if (l != "") print "DISPATCH " l }' <<<"$1"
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
  _route_on_pr "$url"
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
  local i c at out=""
  for i; do
    for c in $(_route_parks "$i"); do
      c=${c%/C*}; c=${c%-*}
      at=$(_route_at "$c" "$i") \
        || { _route_handback blocked "$i" "cannot tell which branch $c $i resumes on"; return 1; }
      out+="$c $i$at"$'\n'
    done
  done
  printf '%s' "$out" | awk '!seen[$0]++'
}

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

# HANDBACK parked <issue>, listing each park on <issue>... and where it is posted.
#   _route_parked <issue> <parked-issue>...
_route_parked() {
  local n=$1 i c list=""; shift
  for i in "$@"; do
    for c in $(_route_parks "$i"); do list="${list:+$list; }$c posted on $(_route_url "$i")"; done
  done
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
# head, else the pair.
_route_on_pr() {
  local head
  head=$(gh pr view "$1" --json headRefOid -q .headRefOid 2>/dev/null) \
    || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$1"; return 0; }
  _route_act "$1" "$(_route_verdict "$1" "$head")"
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
  local p=$1 sv w _ROUTE_SETTLED
  _ROUTE_SETTLED=$(_route_settled) || { _route_handback blocked "$p" "cannot read the driver's run"; return 0; }
  sv=$(_route_survey)
  w=$(awk -F '\t' '$1 == "stop" { print $2; exit }' <<<"$sv")
  [ -z "$w" ] || { printf '%s\n' "$w"; _route_report_to "$p" "$sv" "$w"; return 0; }
  w=$(awk -F '\t' '$1 == "resume" && $2 ~ /^ship/' <<<"$sv")
  [ -z "$w" ] || { _route_line "$sv"; return 0; }   # a parked shipper resumes first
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
#   _route_finish <prd>
_route_finish() {
  local p=$1 u x
  u=$(_route_s '.parent.cleanup_pr.url // empty')
  [ -z "$u" ] || { _route_on_pr "$u"; return 0; }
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
  [ -z "$held" ] || { _route_parked "$p" $held; return 0; }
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

# The driver run's settled verdicts (run_settled), or nothing outside one.
_route_settled() {
  local r
  r=$(route_run "$_ROUTE_E" 2>/dev/null) || return 1
  [ -z "$r" ] || bash "$ROUTE_HOME/run-record.sh" run_settled "$r"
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
  local v rc=0
  v=$(_route_settled_at "$1" "$2")
  case $v in capped*|blocked*) printf '%s\n' "$v"; return 0 ;; esac
  [ -n "$2" ] || { echo pair; return 0; }
  _converged_on "$1" "$2" || rc=$?
  case $rc in
    0) _route_ci_verdict "$1" "$2" "${3:-}" ;;
    1) echo pair ;;
    *) echo "blocked — cannot read the PR's comments to tell whether the pair converged" ;;
  esac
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
_route_rerouted() {
  local a
  a=$(bash "$ROUTE_HOME/run-record.sh" run_applied coordinate 2>/dev/null) || return 1
  cut -f2 <<<"$a" | grep -xF "Re-route #$1 to plan and ship" >/dev/null
}

_route_both() {
  _route_handback stopped "$1" "slice #$1 has both a lite and a heavy plan; keep the one that applies"
}

# The step that comes next for a ready slice: its planner, by lite_eligible,
# or the shipper its plan names, on its branch. A plan whose planner's run is
# still open is a draft (its plan review may not have run): the planner
# resumes. Fails, printing why, when the runs or the shipper's branch cannot
# be read.
#   _route_step <slice> <plans> <lite_eligible>
_route_step() {
  local r p s at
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

# A skill a DISPATCH line names: one of ROUTE_EDGES, or the loop pair.
_route_skill() {
  [ "$1" = review-loop+apply-loop ] || awk -v s="$1" 'NF && ($1 == s || $2 == s) { f = 1 } END { exit !f }' <<<"$ROUTE_EDGES"
}

# The last <n> non-empty lines of an envelope (default 1, 0 for all), each
# without its leading whitespace. Nothing when the file cannot be read.
#   _route_tail <envelope> [<n>]
_route_tail() {
  awk -v n="${2:-1}" 'NF { sub(/^[[:space:]]+/, ""); l[++c] = $0 }
    END { for (i = (n && c > n) ? c - n + 1 : 1; i <= c; i++) print l[i] }' "$1" 2>/dev/null || true
}

# The evidence lines <skill> owes when <envelope> ends its run
# (ROUTE_EVIDENCE): each prefix no line above the terminal line starts with
# is missing (_route_missing). An ending the table does not cover owes
# nothing. Never changes the action, and always succeeds.
#   _route_evidence <issue> <envelope> <skill>
_route_evidence() {
  local lines last body to row p owed
  lines=$(_route_tail "$2" 0); last=${lines##*$'\n'}
  case $last in "NEXT_STEP: /stenswf:"*) ;; *) return 0 ;; esac
  read -r to _ <<<"${last#NEXT_STEP: /stenswf:}"
  body=$(sed '$d' <<<"$lines")
  if [ "$to" = review-loop ] && [[ ${body##*$'\n'} != "PR_OPENED "* ]]; then return 0; fi
  row=$(route_evidence | awk -F'|' -v s="$3" -v e="next:$to" '$1 == s && $2 == e')
  [ -n "$row" ] || return 0
  IFS='|' read -r -a owed <<<"$row"
  for p in "${owed[@]:2}"; do
    awk -v p="$p" 'index($0, p) == 1 { f = 1 } END { exit !f }' <<<"$body" || _route_missing "$1" "$3" "$p"
  done
  return 0
}

# A missing evidence line: on stderr every time; logged as coordinator
# friction (feedback-log.md#coordinator-friction) once per trace, as the
# same envelope can be routed again. A failed log is reported, never fatal.
#   _route_missing <issue> <skill> <prefix>
_route_missing() {
  local sum="$2 ended without its \"$3\" evidence line" log=$ROUTE_HOME/log-issue.sh
  echo "route: $2 on #$1 ended without its evidence line \"$3\"" >&2
  if [ -n "${STENSWF_TRACE:-}" ] && bash "$log" --trace "$STENSWF_TRACE" 2>/dev/null \
    | jq -e --arg n "$1" --arg s "$sum" 'select((.issue | tostring) == $n and .summary == $s)' >/dev/null 2>&1; then
    return 0
  fi
  STENSWF_SKILL=coordinate STENSWF_PHASE="" STENSWF_ISSUE=$1 bash "$log" contract_violation "$sum" "$2: $3" >&2 \
    || echo "route: cannot log the missing evidence line \"$3\" of $2 on #$1" >&2
}

# What a worker's terminal line means: the terminal mapping.
_route_terminal() {
  local n=$1 last skill args url sha prd _
  last=$(_route_tail "$2")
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
        LOOP_CONVERGED*) _route_checks "$url" "$sha" "$2" ;;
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
  gh api "repos/{owner}/{repo}/issues/$1" -q .body > "$f" 2>/dev/null || { rm -f "$f"; return 1; }
  printf '%s\n' "$f"
}

# After convergence: the checks at the converged head decide, read once by
# ci_snapshot (pr-threads.sh) so a newer head's checks never count. A head
# that moved past it was never reviewed, so the pair runs again. In
# final-only, the writer's final_checks outcome for that head must be green
# too: its line in the envelope, else the verification it kept
# (final_checks_evidence); with neither, `verify <sha>` asks the driver to
# regenerate it. Then _route_merge decides; with no checks at all, its
# hand-back says so.
_route_checks() { _route_act "$1" "$(_route_ci_verdict "$1" "$2" "$3")"; }

# The verdict behind _route_checks, one line: pair, wait, verify <sha>,
# ready[ — <note>] or blocked — <reason>.
#   _route_ci_verdict <pr-url> <sha> <envelope>
_route_ci_verdict() {
  local url=$1 sha=$2 env=$3 mode snap verdict writer none=""
  mode=$(stenswf_config ciMode) || { echo "blocked — cannot read ciMode"; return 0; }
  if [ "$mode" = skip ]; then
    _route_merge "$url" "$sha" "CI not checked: ciMode=skip leaves it to the caller"; return 0
  fi
  snap=$(ci_snapshot "$url" "$sha")
  case $? in
    0) ;;
    2) echo pair; return 0 ;;
    *) printf 'blocked — CI unknown at %s: %s\n' "$sha" "${snap#ci-unknown "$sha" }"; return 0 ;;
  esac
  verdict=$(jq -rn --argjson s "$snap" "$CI_JQ_DEFS"'
    ([$s.all[] | select(failed) | .name] | uniq) as $red
    | if $red != [] then "red " + ($red | join(", "))
      elif any(($s.all + $s.req)[]; pending) then "pending"
      elif any($s.req[]; .state != "SUCCESS") then
        "unconfirmed " + ([$s.req[] | select(.state != "SUCCESS") | "\(.name): \(.state | ascii_downcase)"] | uniq | join(", "))
      elif $s.all == [] then "none"
      else "green" end') || verdict="unknown"
  case $verdict in
    "red "*)         printf 'blocked — CI red at %s: %s\n' "$sha" "${verdict#red }"; return 0 ;;
    pending)         echo wait; return 0 ;;
    "unconfirmed "*) printf 'blocked — CI unconfirmed at %s: %s\n' "$sha" "${verdict#unconfirmed }"; return 0 ;;
    green|none) ;;
    *)               printf 'blocked — CI unknown at %s: malformed check list\n' "$sha"; return 0 ;;
  esac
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
    m=$(gh pr view "$url" --json headRefOid,mergeable,baseRefName,headRefName \
      -q '[.headRefOid, .mergeable, .baseRefName, .headRefName] | @tsv' 2>/dev/null) \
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
# default branch; for the capstone's apply its cleanup branch, else the
# default branch; for the loop pair the PR's head branch. Nothing for a skill
# that writes no git state. Fails when the branch cannot be read.
#   _route_at <skill> <args>
_route_at() {
  local n=${2%% *} b
  case $1 in
    ship|ship-light) b=$(delivery_recorded_branch "$n"); [ -n "$b" ] || { _route_load "$n" && b=$(_route_s --argjson n "$n" --arg sc "$(_route_scope)" \
      '(.slices[] | select(.number == $n) | .branch) // (if $sc == "prd" then .parent.prd_scope_pr.branch else null end) // .default_branch'); } ;;
    apply) _route_load "$n" && b=$(_route_s '.parent.cleanup_branch // .default_branch') ;;
    review-loop+apply-loop) b=$(gh pr view "$n" --json headRefName -q .headRefName 2>/dev/null) ;;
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
  url=$(gh api "repos/{owner}/{repo}/issues/$1" -q .html_url 2>/dev/null) && [ -n "$url" ] || url="#$1"
  printf '%s\n' "$url"
}
