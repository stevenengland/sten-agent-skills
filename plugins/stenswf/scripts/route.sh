# The driver's routing module. Sourced, not executed. From a skill directory:
#   source ../../scripts/route.sh
#
# Contract: ../references/coordination-route.md.
#
#   route_next <issue> [<envelope-file>]
#                          print the one action that comes next for <issue>:
#                          DISPATCH <skill> <args>[ & <skill> <args>]...,
#                          WAIT <what>, SETTLE <pr-url> <sha> <kind>
#                          [— <reason>], CLOSE <issue> — <reason> or
#                          HANDBACK <kind> <url> [— <reason>].
#                          STENSWF_ROUTE_ENTRY names the issue the driver was
#                          started on (default <issue>)
#   route_report <issue>   print the detail of a slice-scope PRD's hand-back:
#                          each slice PR's verdict, then what waits
#   route_issues <issue>   print the issues a driver run on <issue> records: the
#                          issue and its PRD, as far as read
#   route_goal <issue>     print the goal a driver run on <issue> has: `parent
#                          <issue>...` (a PRD or bug brief, and the request it
#                          came from) or, for a slice entry in slice scope,
#                          `slice <issue>`
#   route_run <issue>      print the open driver run with that goal, or
#                          nothing; exit 1 when the issue or a run cannot be read
#   route_edges            print the edge table, one `<from> <to>` per line
#
# Route state is derived, never stored: every call reads GitHub (through `gh`)
# and the .stenswf/ files of the route's issues again; only what an envelope
# alone can tell is settled in the driver's run, for one invocation. The PR scope is
# stenswf_config prScope, as the driver's briefs name it. A parked
# checkpoint holds back every slice that waits for it (_route_hold); with
# STENSWF_UNATTENDED set its own issue too, else its worker resumes.

. "$(dirname -- "${BASH_SOURCE[0]}")/pr-threads.sh" || return 1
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

# The driver records these issues; a slice never recorded finds the run
# through its PRD (route_run).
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
  if ! head -5 "$f" | grep -q '^<!-- stenswf:v1'; then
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

# <issue> is the issue the envelope's worker ran on; at entry, the issue the
# owner named. The envelope is the worker's final output; its last non-empty
# line is the terminal line.
route_next() {
  local n=${1:?usage: route_next <issue> [<envelope-file>]} env=${2:-} _ROUTE_OPEN_PARKS scope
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
  if ! head -5 "$f" | grep -q '^<!-- stenswf:v1'; then
    _route_raw "$n"
  elif [ "$TYPE" = wayfinder ] || [ "$TYPE" = wayfinder-ticket ]; then
    _route_handback stopped "$n" "#$n is a $TYPE issue; the driver routes requests, PRDs, bug briefs and slices"
  elif ! parse_type 2>/dev/null; then
    _route_handback stopped "$n" "no entry rule: #$n has type '$TYPE'"
  elif [ "$MODE" = slice ]; then
    _route_slice "$n" "$f"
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
  done | head -1
}

# A slice's next undone step. Once it has pushed, while a blocker has not,
# or while a park is open on its PRD's route, its PRD's route decides (PRD
# scope); otherwise its blocker's. In slice scope a slice the driver was not
# started on is its PRD's (_route_each); the entry slice is driven alone.
_route_slice() {
  local n=$1 f=$2 hitl plans prd b unmet st slices
  prd=$(_route_prd_ref "$f")
  if [ -n "$prd" ] && [ "$(_route_scope)" = slice ] && [ "$n" != "$_ROUTE_E" ]; then
    _route_prd "$prd"; return 0   # the driver drives the PRD, not this slice alone
  fi
  if ! hitl=$(hitl_status "$f" 2>/dev/null); then
    _route_handback blocked "$n" "slice #$n has invalid HITL front-matter"; return 0
  fi
  plans=$(_route_plans "$n")
  [ "$plans" != both ] || { _route_both "$n"; return 0; }
  st=$(gh api "repos/{owner}/{repo}/issues/$n" -q '.state + ":" + (.state_reason // "")') \
    || { _route_handback stopped "$n" "cannot read issue #$n"; return 0; }
  [ "$st" != closed:not_planned ] || { _route_handback stopped "$n" "slice #$n was closed as not planned"; return 0; }
  slices=""
  if [ -n "$prd" ] && [ "$(_route_scope)" = prd ]; then
    slices=$(_route_slices "$prd" 2>/dev/null) \
      || { _route_handback blocked "$n" "cannot read the slices of #$prd"; return 0; }
  fi
  if grep -qxF -- "$n" <<<"$slices"; then
    [ -z "$(_route_parks "$prd" $slices)" ] || { _route_prd "$prd"; return 0; }
  elif [ -n "$(_route_parks "$n" $prd)" ]; then
    _route_park_stop "$n" "$n" $prd; return 0
  fi
  [ -z "$prd" ] || ! _route_slicing "$prd" || return 0
  _route_own_pr "$n" "$plans" || return 0
  unmet=$(_route_unmet "$n" "$n" $(get_fm blocked_by "$f")) \
    || { _route_handback blocked "$n" "cannot tell whether #$n or its blockers have pushed"; return 0; }
  if ! grep -qxF -- "$n" <<<"$unmet"; then
    if [ "$(_route_scope)" = slice ]; then _route_handback done "$n" "slice #$n has shipped"
    elif [ -n "$prd" ]; then _route_prd "$prd"; else _route_handback stopped "$n" "slice #$n has shipped"; fi
    return 0
  fi
  b=$(grep -vxF -- "$n" <<<"$unmet" | head -1)
  if [ -n "$b" ]; then
    if [ -n "$prd" ] && [ "$(_route_scope)" = prd ]; then _route_prd "$prd"
    else _route_blocker "$n" "$b"; fi
  elif [ "$hitl" = open ] && [ "$plans" = none ]; then
    _route_hitl_open "$n"
  elif b=$(_route_step "$n" "$plans" "$(get_fm lite_eligible "$f")"); then
    printf 'DISPATCH %s\n' "$b"
  else
    _route_handback blocked "$n" "cannot read the planner runs of #$n"
  fi
}

# A PRD's or bug brief's route: slice it, then plan each slice just in time
# and ship one at a time; in PRD scope, then the loop pair on its PR (slice
# scope: _route_each). <pr-url>, when given,
# is the PR the last shipper named: the pair runs there once every slice has
# pushed. Every step that can start now is on the one DISPATCH line: at most
# one shipper, then every planner. What a park holds back waits (_route_hold);
# attended, a parked worker resumes first, pushed or not. A park on the PRD
# stops its route.
_route_prd() {
  local p=$1 url=${2:-} slices open="" s f st dir blockers="" unmet="" line="" ship="" plans step hitl="" wait="" b held
  [ -z "$(_route_parks "$p")" ] || { _route_park_stop "$p" "$p"; return 0; }
  slices=$(_route_slices "$p") || { _route_handback blocked "$p" "cannot read the slices of #$p"; return 0; }
  if [ -z "$slices" ]; then
    if [ -n "$url" ]; then _route_dispatch review-loop "$url"
    elif ! st=$(gh api "repos/{owner}/{repo}/issues/$p" -q .state); then
      _route_handback blocked "$p" "cannot read #$p"
    elif [ "$st" = closed ]; then
      _route_handback stopped "$p" "#$p is closed and has no slices"
    else printf 'DISPATCH prd-to-issues %s\n' "$p"; fi
    return 0
  fi
  [ -n "$url" ] || ! _route_slicing "$p" || return 0
  if [ "$(_route_scope)" = slice ]; then
    if [ "$_ROUTE_E" != "$p" ] && grep -qxF -- "$_ROUTE_E" <<<"$slices"; then
      _route_entry "$_ROUTE_E"   # started on one slice: that slice alone
    else _route_each "$p" "$slices"; fi
    return 0
  fi
  dir=$(mktemp -d) || return 1
  for s in $slices; do
    f=$(_route_body "$s") || { rm -rf "$dir"; _route_handback blocked "$p" "cannot read slice #$s"; return 0; }
    mv "$f" "$dir/$s"
    st=$(gh api "repos/{owner}/{repo}/issues/$s" -q .state) \
      || { rm -rf "$dir"; _route_handback blocked "$p" "cannot read slice #$s"; return 0; }
    [ "$st" != closed ] || continue
    open="${open:+$open }$s"; blockers="$blockers $(get_fm blocked_by "$dir/$s")"
  done
  held=$(_route_hold "$dir" $slices)
  [ -n "${STENSWF_UNATTENDED:-}" ] || while read -r step; do
    case $step in
      ship*) ship=${ship:-$step} ;;
      ?*)    line="$line & $step" ;;
    esac
  done < <(_route_resume $held)
  if [ -n "$open" ]; then
    unmet=$(_route_unmet ${open%% *} $open $blockers) || {
      rm -rf "$dir"; _route_handback blocked "$p" "cannot tell which slices of #$p have pushed"; return 0; }
  fi
  for s in $open; do
    f="$dir/$s"; plans=$(_route_plans "$s")
    if [ "$plans" = both ]; then rm -rf "$dir"; _route_both "$s"; return 0; fi
    ! grep -qxF -- "$s" <<<"$held" || continue
    grep -qxF -- "$s" <<<"$unmet" || continue
    _route_own_pr "$s" "$plans" || { rm -rf "$dir"; return 0; }
    b=$(get_fm blocked_by "$f" | tr ' ' '\n' | grep -xF -f <(printf '%s\n' $unmet) | head -1)
    if [ -n "$b" ]; then wait=${wait:-"slice #$s is blocked by #$b"}; continue; fi
    if [ "$plans" = none ] && [ "$(hitl_status "$f" 2>/dev/null)" = open ]; then hitl=${hitl:-$s}; continue; fi
    step=$(_route_step "$s" "$plans" "$(get_fm lite_eligible "$f")") || {
      rm -rf "$dir"; _route_handback blocked "$s" "cannot read the planner runs of #$s"; return 0; }
    case $step in
      ship*) ship=${ship:-$step} ;;
      *)     line="$line & $step" ;;
    esac
  done
  rm -rf "$dir"
  line="${ship}${line}"; line=${line#" & "}
  if [ -n "$line" ]; then printf 'DISPATCH %s\n' "$line"
  elif [ -n "$held" ]; then _route_parked "$p" $held
  elif [ -n "$hitl" ]; then _route_hitl_open "$hitl"
  elif [ -n "$wait" ]; then _route_handback blocked "$p" "$wait, which no ready slice of #$p ships"
  else _route_pair "$p" "$url" "${open:-${slices%%$'\n'*}}"; fi
}

# What the parks hold back, pushed or not, one issue per line: each of
# <issue>... with an open park, and every slice in <dir> (one body per
# slice, named by its number) blocked by one of those, directly or
# transitively.
#   _route_hold <dir> <issue>...
_route_hold() {
  local dir=$1 held="" s more=1; shift
  for s; do [ -z "$(_route_parks "$s")" ] || held="$held $s"; done
  while [ -n "$held" ] && [ -n "$more" ]; do
    more=""
    for s in "$dir"/*; do
      s=${s##*/}
      [[ " $held " != *" $s "* ]] || continue
      get_fm blocked_by "$dir/$s" | tr ' ' '\n' | grep -qxF -f <(printf '%s\n' $held) || continue
      held="$held $s"; more=1
    done
  done
  [ -z "$held" ] || printf '%s\n' $held
}

# The worker of each park on <issue>..., as `<skill> <issue>`, one per line:
# attended, it resumes and asks the owner in chat.
_route_resume() {
  local i c
  for i; do
    for c in $(_route_parks "$i"); do c=${c%/C*}; printf '%s %s\n' "${c%-*}" "$i"; done
  done | awk '!seen[$0]++'
}

# A park on <issue>... stops the route at <n>: unattended, HANDBACK parked;
# attended, its workers resume.
#   _route_park_stop <n> <issue>...
_route_park_stop() {
  local n=$1; shift
  if [ -n "${STENSWF_UNATTENDED:-}" ]; then _route_parked "$n" "$@"; return 0; fi
  printf 'DISPATCH %s\n' "$(_route_resume "$@" | awk '{ printf "%s%s", (NR > 1 ? " & " : ""), $0 }')"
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

# Every slice has pushed: the loop pair on the PRD's PR, or, once it has
# converged on the PR's head, the checks there.
_route_pair() {
  local p=$1 url=$2 anchor=${3%% *} t pr head
  if [ -z "$url" ]; then
    t=$(STENSWF_PR_SCOPE=prd prd_target "$anchor" 2>/dev/null) && pr=$(jq -r '.pr // empty' <<<"$t") \
      || { _route_handback blocked "$p" "cannot read the PR of #$p"; return 0; }
    [ -n "$pr" ] || { _route_handback stopped "$p" "every slice of #$p has shipped and no PR is open"; return 0; }
    url=$(gh pr view "$pr" --json url -q .url) || { _route_handback blocked "$p" "cannot read PR #$pr"; return 0; }
    _route_on_pr "$url"; return 0
  fi
  _route_dispatch review-loop "$url"
}

# A pushed PR with no envelope: the checks once the pair has converged on its
# head, else the pair.
_route_on_pr() {
  local head
  head=$(gh pr view "$1" --json headRefOid -q .headRefOid 2>/dev/null) \
    || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$1"; return 0; }
  _route_act "$1" "$(_route_verdict "$1" "$head")"
}

# In slice scope a slice has pushed once its own PR is open, though
# blockers_unmet counts it met only once closed: print that PR's action and
# fail, so the caller stops. Succeeds, printing nothing, when there is no
# such PR (or in PRD scope, or without a plan).
#   _route_own_pr <slice> <plans>
_route_own_pr() {
  local u
  [ "$(_route_scope)" != prd ] && [ "$2" != none ] || return 0
  u=$(gh pr list --state open --limit 200 --json url,closingIssuesReferences \
    -q ".[] | select(any(.closingIssuesReferences[]; .number == $1)) | .url" 2>/dev/null) \
    || { _route_handback blocked "$1" "cannot read the open PRs of #$1"; return 1; }
  [ -n "$u" ] || return 0
  [ "$(wc -l <<<"$u")" -eq 1 ] || { _route_handback blocked "$1" "#$1 has several open PRs"; return 1; }
  _route_on_pr "$u"; return 1
}

# The issues among <issue>... not pushed: neither closed as completed nor,
# in PRD scope, closed by the open PR of <slice>'s PRD (blockers_unmet).
#   _route_unmet <slice> <issue>...
_route_unmet() { STENSWF_PR_SCOPE=$(_route_scope) blockers_unmet "$@"; }

# The PR scope, by the plugin's one precedence rule (scripts/config.sh): env,
# git config, then the default, slice. The driver's briefs name the same.
_route_scope() { stenswf_config prScope; }

# --- slice scope: one PR per slice (coordination-route.md#a-prds-slices) -------

# A PRD's or bug brief's route in slice scope: each slice ships on its own PR,
# which then gets its own loop pair, checks and merge check. Depth first: an
# open slice PR that still needs work (the pair, or its checks) comes before
# a new shipper; planners join a shipper's line, never the pair's. A slice
# whose blocker is not closed as completed waits. When nothing else can
# start, one hand-back for the PRD; the most urgent kind wins: parked,
# blocked, capped, then merge. route_report gives the detail.
#   _route_each <prd> <slices>
_route_each() {
  local p=$1 slices=$2 prs u survey k a b c d rship="" ship="" line="" pair="" wait="" _ROUTE_SETTLED
  prs=$(_route_open_prs) || { _route_handback blocked "$p" "cannot read the open PRs of #$p"; return 0; }
  u=$(jq -r --arg h "impl/$p-" '[.[] | select(.headRefName | startswith($h)) | .url] | join(", ")' <<<"$prs")
  [ -z "$u" ] || { _route_handback stopped "$p" "#$p has an open PRD-scope PR ($u): finish it with prScope=prd, or close it"; return 0; }
  _ROUTE_SETTLED=$(_route_settled) || { _route_handback blocked "$p" "cannot read the driver's run"; return 0; }
  survey=$(_route_survey "$p" "$slices" "$prs")
  u=$(awk -F '\t' '$1 == "stop" { print $2; exit }' <<<"$survey")
  [ -z "$u" ] || { printf '%s\n' "$u"; return 0; }
  while IFS=$'\t' read -r k a b c d; do
    case $k:$a$b in
      resume:ship*) rship=${rship:-$a} ;;
      resume:*)     line="$line & $a" ;;
      step:*)       case $b in ship*) ship=${ship:-$b} ;; *) line="$line & $b" ;; esac ;;
      pr:*)         case $d in pair*) pair=${pair:-$b} ;; wait*) wait=${wait:-$b} ;; esac ;;
    esac
  done <<<"$survey"
  if [ -n "$rship" ]; then line="$rship$line"
  elif [ -n "$pair" ]; then _route_dispatch review-loop "$pair"; return 0
  elif [ -n "$wait" ]; then printf 'WAIT checks %s\n' "$wait"; return 0
  else line="$ship$line"; fi
  line=${line#" & "}
  if [ -n "$line" ]; then printf 'DISPATCH %s\n' "$line"
  elif ! awk -F '\t' '$1 != "closed"' <<<"$survey" | grep -q .; then
    _route_finish "$p" "$prs" "$survey"
  else _route_each_handback "$p" "$survey"; fi
}

# Every slice of <prd> is closed. A PRD gets its capstone: an open PR that
# closes it (the cleanup PR) gets the pair and the checks; else an open
# review or apply run resumes; else review, until its prd-review.xml is on
# disk, then apply. A bug brief has no capstone: once every slice is closed
# as completed, CLOSE asks the driver to close it. A closed PRD or bug brief
# is done.
#   _route_finish <prd> <open-prs-json> <survey>
_route_finish() {
  local p=$1 u f TYPE MODE SLICE_TYPE st r np
  u=$(jq -r --argjson p "$p" '.[] | select(any(.closingIssuesReferences[]; .number == $p)) | .url' <<<"$2")
  if [ -n "$u" ]; then
    [ "$(wc -l <<<"$u")" -eq 1 ] || { _route_handback blocked "$p" "#$p has several open PRs"; return 0; }
    _route_on_pr "$u"; return 0
  fi
  st=$(gh api "repos/{owner}/{repo}/issues/$p" -q .state) || { _route_handback blocked "$p" "cannot read #$p"; return 0; }
  [ "$st" != closed ] || { _route_handback done "$p" "#$p is closed, and every slice of it"; return 0; }
  f=$(_route_body "$p") || { _route_handback blocked "$p" "cannot read #$p"; return 0; }
  TYPE=$(get_fm type "$f"); rm -f "$f"
  parse_type 2>/dev/null || MODE=""
  if [ "$MODE" = bug-brief ]; then
    np=$(awk -F '\t' '$1 == "closed" && $3 != "completed" { print "#" $2 }' <<<"$3" | paste -sd, - | sed 's/,/, /g')
    if [ -n "$np" ]; then
      _route_handback blocked "$p" "every slice of bug brief #$p is closed, $np as not planned: close #$p by hand"
    else
      printf 'CLOSE %s — every slice of bug brief #%s is closed as completed: %s\n' "$p" "$p" \
        "$(awk -F '\t' '$1 == "closed" { print "#" $2 }' <<<"$3" | paste -sd, - | sed 's/,/, /g')"
    fi
    return 0
  fi
  [ "$MODE" = prd ] || { _route_handback stopped "$p" "every slice of #$p is closed"; return 0; }
  for r in review apply; do
    u=$(bash "$ROUTE_HOME/run-record.sh" run_find "$r" "$p") \
      || { _route_handback blocked "$p" "cannot read the $r runs of #$p"; return 0; }
    [ -z "$u" ] || { printf 'DISPATCH %s %s\n' "$r" "$p"; return 0; }
  done
  if [ -s "$STENSWF_TOP/.stenswf/$p/review/prd-review.xml" ]; then printf 'DISPATCH apply %s\n' "$p"
  else printf 'DISPATCH review %s\n' "$p"; fi
}

# The open PRs, as JSON, read once per route.
_route_open_prs() {
  gh pr list --state open --limit 200 --json url,headRefName,headRefOid,closingIssuesReferences
}

# What each slice of <prd> stands at in slice scope, one tab-separated record
# per line:
#   closed <slice> <state_reason>       closed, as completed or not planned
#   resume <step>                       a parked worker resumes (attended)
#   held <slice>                        a park holds it back
#   pr <slice> <url> <head> <verdict>   its own open PR (_route_verdict)
#   wait <slice> <blocker>...           blockers not closed as completed
#   hitl <slice>                        an unresolved HITL slice, no plan
#   step <slice> <step>                 its planner or shipper can start
#   stop <action>                       the route stops with <action>
#   _route_survey <prd> <slices> <open-prs-json>
_route_survey() {
  local p=$1 slices=$2 prs=$3 dir s f st open="" blockers="" unmet="" held plans u b step
  dir=$(mktemp -d) || return 1
  for s in $slices; do
    f=$(_route_body "$s") || { rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_handback blocked "$p" "cannot read slice #$s")"; return 0; }
    mv "$f" "$dir/$s"
    st=$(gh api "repos/{owner}/{repo}/issues/$s" -q '.state + ":" + (.state_reason // "")') \
      || { rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_handback blocked "$p" "cannot read slice #$s")"; return 0; }
    case $st in closed:*) printf 'closed\t%s\t%s\n' "$s" "${st#closed:}"; continue ;; esac
    open="${open:+$open }$s"; blockers="$blockers $(get_fm blocked_by "$dir/$s")"
  done
  held=$(_route_hold "$dir" $slices)
  [ -n "${STENSWF_UNATTENDED:-}" ] || _route_resume $held | sed 's/^/resume\t/'
  if [ -n "$open" ]; then
    unmet=$(_route_unmet ${open%% *} $open $blockers) || {
      rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_handback blocked "$p" "cannot tell which slices of #$p are closed")"; return 0; }
  fi
  for s in $open; do
    plans=$(_route_plans "$s")
    [ "$plans" != both ] || { rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_both "$s")"; return 0; }
    if grep -qxF -- "$s" <<<"$held"; then printf 'held\t%s\n' "$s"; continue; fi
    u=$(jq -r --argjson s "$s" '.[] | select(any(.closingIssuesReferences[]; .number == $s)) | "\(.url)\t\(.headRefOid)"' <<<"$prs")
    if [ -n "$u" ]; then
      [ "$(wc -l <<<"$u")" -eq 1 ] || { rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_handback blocked "$s" "#$s has several open PRs")"; return 0; }
      printf 'pr\t%s\t%s\t%s\n' "$s" "$u" "$(_route_verdict "${u%%$'\t'*}" "${u#*$'\t'}")"; continue
    fi
    b=$(get_fm blocked_by "$dir/$s" | tr ' ' '\n' | grep -xF -f <(printf '%s\n' $unmet) | paste -sd' ' -)
    if [ -n "$b" ]; then printf 'wait\t%s\t%s\n' "$s" "$b"; continue; fi
    if [ "$plans" = none ] && [ "$(hitl_status "$dir/$s" 2>/dev/null)" = open ]; then printf 'hitl\t%s\n' "$s"; continue; fi
    step=$(_route_step "$s" "$plans" "$(get_fm lite_eligible "$dir/$s")") || {
      rm -rf "$dir"; printf 'stop\t%s\n' "$(_route_handback blocked "$s" "cannot read the planner runs of #$s")"; return 0; }
    printf 'step\t%s\t%s\n' "$s" "$step"
  done
  rm -rf "$dir"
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

# route_report <issue>: the detail of the hand-back of a PRD or bug brief
# driven in slice scope, from the route's own survey: a line per slice PR,
# `#<slice> <pr-url> at <head>: <verdict>`, then a line per wait, naming
# what must happen first. Nothing for a slice driven alone or PRD scope.
route_report() {
  local n=${1:?usage: route_report <issue>} scope p slices prs sv _ROUTE_OPEN_PARKS _ROUTE_SETTLED
  scope=$(stenswf_config prScope) || return 1
  local STENSWF_PR_SCOPE=$scope _ROUTE_E=${STENSWF_ROUTE_ENTRY:-$n}
  p=$(_route_driven) || return 1
  [ -n "$p" ] || return 0
  _ROUTE_OPEN_PARKS=$(_route_open_parks) || return 1
  slices=$(_route_slices "$p") && prs=$(_route_open_prs) && _ROUTE_SETTLED=$(_route_settled) || return 1
  sv=$(_route_survey "$p" "$slices" "$prs")
  awk -F '\t' -v p="$p" -v e="$_ROUTE_E" '
    $1 == "stop" { print "stopped: " $2; next }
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
          print s } } }' <<<"$sv"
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
  if ! head -5 "$f" | grep -q '^<!-- stenswf:v1'; then rm -f "$f"; _route_triaged "$e"; return; fi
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
# checks' and merge check's (_route_ci_verdict).
#   _route_verdict <pr-url> <head> [<envelope>]
_route_verdict() {
  local v
  v=$(_route_settled_at "$1" "$2")
  case $v in capped*|blocked*) printf '%s\n' "$v"; return 0 ;; esac
  if [ -n "$2" ] && _converged_on "$1" "$2"; then _route_ci_verdict "$1" "$2" "${3:-}"; else echo pair; fi
}

# A verdict as the route's action on that PR: pair → the loop pair, wait →
# WAIT checks, ready → HANDBACK merge, blocked or capped → that hand-back.
#   _route_act <pr-url> <verdict>
_route_act() {
  local url=$1 v=$2 why=""
  case $v in *" — "*) why=${v#* — } ;; esac
  case ${v%% *} in
    pair)  _route_dispatch review-loop "$url" ;;
    wait)  printf 'WAIT checks %s\n' "$url" ;;
    ready) printf 'HANDBACK merge %s%s\n' "$url" "${why:+ — $why}" ;;
    *)     printf 'HANDBACK %s %s%s\n' "${v%% *}" "$url" "${why:+ — $why}" ;;
  esac
}

# A PRD's slices: its sub-issues and the slices its manifest lists (triage's
# one slice is not a sub-issue), in issue order.
_route_slices() {
  local subs m="$STENSWF_TOP/.stenswf/$1/manifest.json"
  subs=$(_sub_issues "$1") || return 1
  { awk '{ print $1 }' <<<"$subs"; [ ! -f "$m" ] || jq -r '.slices // [] | .[]' "$m"; } | awk NF | sort -nu
}

_route_prd_ref() { local p; p=$(get_fm prd_ref "$1"); printf '%s\n' "${p//\"/}"; }

# The plans a slice has on disk: none, lite (plan-light.md), heavy
# (manifest.json) or both. Both after a re-route the driver recorded is the
# heavy plan: the re-route left the lite one behind.
_route_plans() {
  local d="$STENSWF_TOP/.stenswf/$1" l="" h=""
  [ ! -e "$d/plan-light.md" ] || l=1
  [ ! -e "$d/manifest.json" ] || h=1
  case $l$h in
    11) if _route_rerouted "$1"; then echo heavy; else echo both; fi ;;
    1) [ -n "$l" ] && echo lite || echo heavy ;;
    *) echo none ;;
  esac
}

# Whether an open driver run holds an applied re-route of <slice>: a
# checkpoint whose question starts `Re-route #<slice> to plan and ship`
# (coordination-route.md#re-route). Runs that cannot be read hold none: the
# slice then stops with both plans.
_route_rerouted() {
  local a
  a=$(bash "$ROUTE_HOME/run-record.sh" run_applied coordinate 2>/dev/null) || return 1
  cut -f2 <<<"$a" | grep -qxF "Re-route #$1 to plan and ship"
}

_route_both() {
  _route_handback stopped "$1" "slice #$1 has both a lite and a heavy plan; keep the one that applies"
}

# The step that comes next for a ready slice: its planner, by lite_eligible,
# or the shipper its plan names. A plan whose planner's run is still open is
# a draft (its plan review may not have run): the planner resumes. Fails when
# the runs cannot be read.
#   _route_step <slice> <plans> <lite_eligible>
_route_step() {
  local r
  case $2 in
    lite)  r=$(bash "$ROUTE_HOME/run-record.sh" run_find plan-light "$1") || return 1
           if [ -n "$r" ]; then echo "plan-light $1"; else echo "ship-light $1"; fi ;;
    heavy) r=$(bash "$ROUTE_HOME/run-record.sh" run_find plan "$1") || return 1
           if [ -n "$r" ]; then echo "plan $1"; else echo "ship $1"; fi ;;
    *)     if [ "$3" = true ]; then echo "plan-light $1"; else echo "plan $1"; fi ;;
  esac
}

# What a worker's terminal line means: the terminal mapping.
_route_terminal() {
  local n=$1 last skill args url sha prd _
  last=$(awk 'NF { l = $0 } END { print l }' "$2" 2>/dev/null) || last=""
  last=${last#"${last%%[![:space:]]*}"}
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
      if [ -n "$prd" ]; then _route_settle "$prd" "$last" "$2"; return 0; fi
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
# What only the envelope tells is settled first: SETTLE asks the driver to
# record it (run_settled) and route its entry again, so the PRD's route
# reads it as that PR's verdict at that head. The rest is derived: the
# PRD's route.
#   _route_settle <prd> <terminal-line> <envelope>
_route_settle() {
  local p=$1 url sha w
  read -r _ url sha _ <<<"$2"
  case $2 in
    LOOP_CAPPED*) printf 'SETTLE %s %s capped\n' "$url" "$sha" ;;
    CI_BLOCKER*)
      sha=$(gh pr view "$url" --json headRefOid -q .headRefOid 2>/dev/null) && [ -n "$sha" ] \
        || { printf "HANDBACK blocked %s — cannot read the PR's head\n" "$url"; return 0; }
      printf 'SETTLE %s %s blocked — CI_BLOCKER: the CI budget is spent\n' "$url" "$sha" ;;
    *) if [ "$(stenswf_config ciMode 2>/dev/null)" = final-only ]; then
         w=$(_route_writer "$3")
         case $w in
           "ci-green $sha"|"ci-no-checks $sha") printf 'SETTLE %s %s green\n' "$url" "$sha" ;;
           *) printf "SETTLE %s %s blocked — the writer's final checks: %s\n" "$url" "$sha" "${w:-none reported}" ;;
         esac
       else _route_prd "$p"; fi ;;
  esac
}

# A planner named at the end of slicing or triage: the slice's PRD's route,
# as fresh entry gives it, so slices with no blocker plan together. A slice
# with no PRD: the planner as named.
_route_planner() {
  local s=${2%% *} prd
  prd=$(_route_parent "$s") || { _route_handback blocked "$s" "cannot read #$s to find its PRD"; return 0; }
  if [ -n "$prd" ]; then _route_prd "$prd"; else _route_dispatch "$1" "$2"; fi
}

# In PRD scope a slice's shipper names the loop pair on the PRD's PR; the
# pair waits until every slice has pushed. Prints the slice's PRD; exits 1
# when nothing is held, 2 when the issue cannot be read.
_route_held() {
  local f p
  [ "$(_route_scope)" = prd ] || return 1
  f=$(_route_body "$1") || return 2
  p=$(_route_prd_ref "$f"); rm -f "$f"
  [ -n "$p" ] && printf '%s\n' "$p"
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

# BLOCKED: blocked by #<b>. In PRD scope, the blocker's entry action when it
# is on this run's route and can start: once it has pushed, its shipper's
# held review routes the PRD again, so the blocked slice is retried before
# any review. In slice scope, a PRD the driver drives: its route, where the
# blocker's own verdict says what waits. Otherwise, where the blocker is met
# only once closed as completed, which no step of the run can do: back to
# the owner, naming the blocker and what must happen first (blockers_unmet).
#   _route_blocker <issue> <blocker>[<rest of the reason>]
_route_blocker() {
  local n=$1 b=${2%%[!0-9]*} action="" p
  p=$(_route_driven 2>/dev/null) || p=""
  [ -z "$p" ] || { _route_prd "$p"; return 0; }   # slice scope, a driven PRD: its route decides
  [ "$(_route_scope)" = prd ] && [ -n "$b" ] && _route_on_route "$n" "$b" && action=$(_route_entry "$b")
  case $action in
    "DISPATCH "*) printf '%s\n' "$action" ;;
    *) _route_handback blocked "$n" "blocked by #$b: retry /stenswf:coordinate $n once #$b is closed as completed (or, with prScope=prd, closed by the PRD's open PR)" ;;
  esac
}

# Whether <other> is on the route of <issue>: both are slices of one PRD.
_route_on_route() {
  local a b
  a=$(_route_parent "$1") && b=$(_route_parent "$2") && [ -n "$a" ] && [ "$a" = "$b" ]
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
# final-only, the writer's own outcome line in the envelope (or its settled
# green, _route_settle) must be green too. Then _route_merge decides; with
# no checks at all, its hand-back says so.
_route_checks() { _route_act "$1" "$(_route_ci_verdict "$1" "$2" "$3")"; }

# The verdict behind _route_checks, one line: pair, wait, ready[ — <note>]
# or blocked — <reason>.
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
    [ -n "$writer" ] || [ "$(_route_settled_at "$url" "$sha")" != green ] || writer="ci-green $sha"
    case $writer in
      "ci-green $sha"|"ci-no-checks $sha") ;;
      *) [ -n "$writer$env" ] || writer="none on re-entry; a re-run gives this hand-back until a new head lands"
         printf "blocked — the writer's final checks: %s\n" "${writer:-none reported}"; return 0 ;;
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

# DISPATCH <skill> <args>; review-loop runs paired with apply-loop.
_route_dispatch() {
  local skill=$1
  [ "$skill" != review-loop ] || skill=review-loop+apply-loop
  printf 'DISPATCH %s%s\n' "$skill" "${2:+ $2}"
}

# HANDBACK <kind> <issue-url> [— <reason>]. Falls back to #<n> when the
# issue's URL cannot be read.
_route_handback() {
  printf 'HANDBACK %s %s%s\n' "$1" "$(_route_url "$2")" "${3:+ — $3}"
}

_route_url() {
  local url
  url=$(gh api "repos/{owner}/{repo}/issues/$1" -q .html_url 2>/dev/null) && [ -n "$url" ] || url="#$1"
  printf '%s\n' "$url"
}
