#!/usr/bin/env bash
# Delivery discovery: which slices a PRD or bug brief has, where each one
# stands, and which PR delivers it. Source it, or run `delivery.sh <function>
# <args>`. Contract: ../references/coordination-route.md#delivery.
#
#   delivery_members <parent> [open|closed]        the parent's slices
#   delivery_state <issue>                         one observation, as JSON
#   capstone_fresh <prd> <review-xml> [<state-json>]
#                                                  exit 0: the review is fresh
#   delivery_eligible <parent> [<state-json>]      the slices that count
#   delivery_count <parent> [<state-json>]         how many count
#   capstone_due <parent> [<state-json>]           yes|no: the capstone runs
#   capstone_started <bug-brief> [<state-json>]    yes|no: it entered the capstone
#   thermo_waits [<parent>] [yes|no]               yes|no: thermo waits for it
#   delivery_merged_by <issue> <default-branch>    the merged PR that closes it,
#                                                  as JSON, or null
#   delivery_landed_by <issue> <default-branch>    the same, or the one into its
#                                                  PRD's feature branch, unless
#                                                  that branch is abandoned
#
# One definition each. A slice PR is the open PR into the default branch
# whose closing references include the slice (no PR is stacked on another).
# The PRD-scope PR is prd_target's: an impl/<PRD>-* PR into the default
# branch that closes the PRD or a slice of it. The cleanup PR is the open
# prd/<N>-cleanup PR that closes the parent. A slice's merged_by is the
# merged PR into the default branch that closes it, found by searching
# merged PRs for its number and keeping those that close it; a slice closed as completed by hand has none.
# On a PRD with a feature branch (feature.sh) a slice's PR goes there. One that
# merged is its integrated_by: the code is on the feature branch, and the slice
# is delivered only when the final PR merges that branch into the default one.
#
# A read that fails fails the whole call, naming it on stderr: callers hand
# back `blocked`, never act on a partial view. Nothing is stored.

. "$(dirname -- "${BASH_SOURCE[0]}")/pr-threads.sh" || return 1 2>/dev/null || exit 1

# The parent's slices, one per line, in issue order: its sub-issues and the
# slices its manifest lists (triage's one slice is no sub-issue); with a
# state, only those open or closed.
delivery_members() {
  local p=${1:?usage: delivery_members <parent> [open|closed]} want=${2:-} subs ms="" all n st
  local m="$STENSWF_TOP/.stenswf/$p/manifest.json"
  subs=$(_sub_issues "$p" 2>/dev/null) || { echo "delivery: cannot read the slices of #$p" >&2; return 1; }
  [ ! -e "$m" ] || ms=$(jq -r '.slices // [] | .[]' "$m" 2>/dev/null) \
    || { echo "delivery: cannot read the manifest of #$p" >&2; return 1; }
  all=$({ awk '{ print $1 }' <<<"$subs"; printf '%s\n' "$ms"; } | awk NF | sort -nu)
  for n in $all; do
    if [ -n "$want" ]; then
      st=$(awk -v n="$n" '$1 == n { print $2; exit }' <<<"$subs")
      [ -n "$st" ] || st=$(forge issue_get state "$n" 2>/dev/null) \
        || { echo "delivery: cannot read slice #$n" >&2; return 1; }
      [ "$st" = "$want" ] || continue
    fi
    printf '%s\n' "$n"
  done
}

# One issue, in the forge's shape. The caller names a failure.
_dl_issue() { forge issue_json "$1" 2>/dev/null; }

# Whether <slice>'s tree is only kept for the slices after it: its issue was
# closed (archive-closed.sh). Reopened, it has no plan and no branch yet.
_dl_spent() { [ -e "$STENSWF_TOP/.stenswf/$1/spent" ]; }

# The plans a slice has on disk: none, lite, heavy or both.
_dl_plans() {
  ! _dl_spent "$1" || { echo none; return 0; }
  local d="$STENSWF_TOP/.stenswf/$1" l="" h=""
  [ ! -e "$d/plan-light.md" ] || l=lite
  [ ! -e "$d/manifest.json" ] || h=heavy
  case $l$h in liteheavy) echo both ;; "") echo none ;; *) echo "$l$h" ;; esac
}

# The branch <slice>'s manifest records (ship's first run), or nothing.
delivery_recorded_branch() {
  local m="$STENSWF_TOP/.stenswf/${1:?usage: delivery_recorded_branch <slice>}/manifest.json"
  [ ! -f "$m" ] || _dl_spent "$1" || jq -r '.branch // empty' "$m" 2>/dev/null
}

# The one local or origin branch matching <pattern>, or nothing.
_dl_left() {
  local b
  b=$(git -C "$STENSWF_TOP" for-each-ref --format='%(refname:lstrip=2)' "refs/heads/$1" 2>/dev/null)
  [ -n "$b" ] || b=$(git -C "$STENSWF_TOP" for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/origin/$1" 2>/dev/null)
  [ "$(grep -c . <<<"$b")" -ne 1 ] || printf '%s\n' "$b"
}

# One slice's record, from its issue JSON: front-matter, plans, HITL, and
# for an open slice the branch its manifest records or an earlier run left.
_dl_slice() {
  local j=$1 member=$2 f TYPE n st hitl="" rec="" left=""
  f=$(mktemp) || return 1
  jq -r '.body // ""' <<<"$j" > "$f"
  n=$(jq -r .number <<<"$j"); st=$(jq -r .state <<<"$j")
  if [ "$st" != closed ]; then
    hitl=$(STENSWF_ISSUE=$n hitl_status "$f" 2>/dev/null) || hitl=invalid   # logged on the slice
    rec=$(delivery_recorded_branch "$n"); left=$(_dl_left "impl/$n-*")
  fi
  jq -c --argjson member "$member" --arg bb "$(get_fm blocked_by "$f")" --arg lite "$(get_fm lite_eligible "$f")" \
    --arg plans "$(_dl_plans "$n")" --arg hitl "$hitl" --arg rec "$rec" --arg left "$left" \
    'def opt: if . == "" then null else . end;
     {number, state, state_reason, html_url: .url, member: $member,
      blocked_by: ($bb | gsub("[^0-9 ]"; "") | split(" ") | map(select(. != "") | tonumber)),
      lite_eligible: ($lite == "true"), plans: $plans, hitl: ($hitl | opt),
      recorded_branch: ($rec | opt), left_branch: ($left | opt)}' <<<"$j"
  rm -f "$f"
}

# The merged PR into <default> that closes <slice>, as {number, url,
# merge_sha, merged_at}, or null. Fails when the PRs cannot be read, or when a
# full page of search hits holds none: the PR may lie past it.
delivery_merged_by() {
  local rc=0
  forge pr_merged_closing "$1" "$2" 2>/dev/null || rc=$?
  case $rc in
    0) ;;
    3) echo "delivery: cannot tell which merged PR closed #$1: the search found 100 or more" >&2; return 1 ;;
    *) echo "delivery: cannot read the merged PRs of #$1" >&2; return 1 ;;
  esac
}

# The merged PR that closes <issue>: into <default>, else into its PRD's
# feature branch, by name, also once a delivered one is gone. A merge into an
# abandoned one delivered nothing: the issue ships again. Fails when that
# branch's state cannot be read.
delivery_landed_by() {
  local m p st
  m=$(delivery_merged_by "$1" "$2") || return 1
  if [ "$m" = null ]; then
    p=$(_ft_prd "$1") || { echo "delivery: cannot read #$1" >&2; return 1; }
    [ -z "$p" ] || m=$(delivery_merged_by "$1" "$(feature_name "$p")") || return 1
    if [ "$m" != null ]; then
      st=$(feature_state "$p") || return 1
      [ "$(jq -r .state <<<"$st")" != abandoned ] || m=null
    fi
  fi
  printf '%s\n' "$m"
}

# The feature branch of <prd> for an observation: feature_state's JSON plus
# `synced`, whether it holds all of <default>; null when it has none.
_dl_feature() {
  local s e
  e=$(mktemp) || return 1
  s=$(feature_state "$1" 2>"$e") || { sed -n '$s/^feature: /delivery: /p' "$e" >&2; rm -f "$e"; return 1; }
  rm -f "$e"
  case $(jq -r .state <<<"$s") in
    none) echo null ;;
    open)
      git fetch -q origin "+refs/heads/$2:refs/remotes/origin/$2" 2>/dev/null || { echo "delivery: cannot fetch origin/$2" >&2; return 1; }
      if git merge-base --is-ancestor "origin/$2" "$(jq -r .sha <<<"$s")"; then jq -c '.synced = true' <<<"$s"; else jq -c '.synced = false' <<<"$s"; fi ;;
    *) printf '%s\n' "$s" ;;
  esac
}

# One observation of GitHub and .stenswf/ as JSON: {parent, slices, others,
# default_branch}; each open slice's branch is the one its manifest records,
# else its PR's, else the one impl/<N>-* branch a run left (the parent's
# cleanup_branch likewise). For a slice, its parent and every member, the
# slice itself included; a slice with no PRD is its own view, parent null.
# parent.feature is _dl_feature's; one of others that is closed as completed
# but only on another PRD's feature branch is `undelivered` (blocker_met).
delivery_state() {
  local n=${1:?usage: delivery_state <issue>} j f TYPE MODE SLICE_TYPE p="" pj="null" members list s sj req="" type base
  local slices="" others="" prs def b mb feat=null met why
  j=$(_dl_issue "$n") || { echo "delivery: cannot read #$n" >&2; return 1; }
  f=$(mktemp) || return 1
  jq -r '.body // ""' <<<"$j" > "$f"; TYPE=$(get_fm type "$f"); p=$(get_fm prd_ref "$f"); rm -f "$f"
  p=${p//\"/}
  if parse_type 2>/dev/null && [ "$MODE" = slice ]; then
    if [ -n "$p" ]; then
      pj=$(_dl_issue "$p") || { echo "delivery: cannot read #$p" >&2; return 1; }
      members=$(delivery_members "$p") || return 1
    else members=""; fi
    list=$(printf '%s\n' $members "$n" | sort -nu)
  else
    p=$n; pj=$j
    members=$(delivery_members "$p") || return 1
    list=$members
  fi
  def=$(forge default_branch 2>/dev/null) \
    || { echo "delivery: cannot resolve the default branch" >&2; return 1; }
  prs=$(forge pr_list open 2>/dev/null) || { echo "delivery: cannot read the open PRs" >&2; return 1; }
  b=$(jq -r '.body // ""' <<<"$pj" 2>/dev/null)
  type=$(get_fm type /dev/stdin <<<"$b"); base=$(get_fm prd_base_sha /dev/stdin <<<"$b"); req=$(get_fm request_ref /dev/stdin <<<"$b")
  [[ $req =~ ^[1-9][0-9]*$ ]] || req=null
  pj=$(jq -c 'if . then del(.body) else . end' <<<"$pj") || return 1   # a body may be too long for an argument
  if [ "$type" = PRD ]; then feat=$(_dl_feature "$p" "$def") || return 1; fi
  for s in $list; do
    if [ "$s" = "$n" ]; then sj=$j
    else sj=$(_dl_issue "$s") || { echo "delivery: cannot read slice #$s" >&2; return 1; }; fi
    sj=$(_dl_slice "$sj" "$(grep -qxF -- "$s" <<<"$members" && echo true || echo false)") || return 1
    mb=$(jq -c --argjson s "$s" 'if .state? == "open" or .state? == "delivered" then first(.merged[] | select(.closes | index($s))) // empty else empty end' <<<"$feat") || return 1
    if [ -n "$mb" ]; then sj=$(jq -c --argjson m "$mb" '.integrated_by = $m' <<<"$sj") || return 1
    elif [ "$(jq -r '.state + ":" + (.state_reason // "")' <<<"$sj")" = closed:completed ]; then
      mb=$(delivery_merged_by "$s" "$def") && sj=$(jq -c --argjson m "$mb" '.merged_by = $m' <<<"$sj") || return 1
    fi
    slices+="$sj"$'\n'
  done
  for b in $(jq -r '.blocked_by[]' <<<"$slices" | sort -nu); do
    grep -qxF -- "$b" <<<"$list" && continue
    sj=$(_dl_issue "$b") || { echo "delivery: cannot read #$b" >&2; return 1; }
    met=0; why=$(blocker_met "$sj" "$p" 2>&1) || met=$?
    [ "$met" -le 1 ] || { why=${why##*$'\n'}; echo "delivery: cannot tell whether #$b has been delivered: ${why#feature: }" >&2; return 1; }
    sj=$(jq -c --argjson met "$met" '{number, state, state_reason}
      + if $met == 1 and .state == "closed" and .state_reason == "completed" then {undelivered: true} else {} end' <<<"$sj") || return 1
    others+="$sj"$'\n'
  done
  jq -n --argjson pj "$pj" --slurpfile open <(printf '%s' "$prs") --arg default_branch "$def" --arg cl "$(_dl_left "prd/$p-cleanup")" --argjson feat "$feat" --argjson req "$req" --arg type "$type" --arg base "$base" \
    --slurpfile slices <(printf '%s' "$slices") --slurpfile others <(printf '%s' "$others") '
    def pr: {number, url, branch: .headRefName, head: .headRefOid, base: .baseRefName,
             closes: [.closingIssuesReferences[].number]};
    def closes($n): any(.closingIssuesReferences[]; .number == $n);
    ($open[0] | map(select(.baseRefName == $default_branch))) as $into
    | (if $feat.state? == "open" then $feat.branch else null end) as $fb
    | ($open[0] | map(select(.baseRefName == $default_branch or .baseRefName == $fb))) as $ships
    | (if $feat.state? == "abandoned" then [$feat.merged[].head] else [] end) as $spent
    | ([$slices[] | select(.member) | .number]) as $own
    | {default_branch: $default_branch,
       parent: (if $pj == null then null else ($pj.number) as $p | {
         number: $p, html_url: $pj.url, state: $pj.state, state_reason: $pj.state_reason,
         request: $req,
         prd_base_sha: ($base | capture("^(?<s>[0-9a-f]+)").s // null),
         feature: $feat,
         type: ($type | gsub(" +$"; "")
                | if . == "PRD" then "prd" elif . == "bug-brief" then "bug-brief" else . end),
         prd_scope_prs: [$into[] | select((.headRefName | startswith("impl/\($p)-"))
                          and any(.closingIssuesReferences[].number; . as $x | $x == $p or ($own | index($x)))) | pr],
         cleanup_pr: ([$into[] | select(.headRefName == "prd/\($p)-cleanup" and closes($p)) | pr] | first)}
         | .cleanup_branch = (.cleanup_pr.branch // (if $cl == "" then null else $cl end))
         | .prd_scope_pr = (if (.prd_scope_prs | length) == 1 then .prd_scope_prs[0] else null end)
         | . + (if (.prd_scope_prs | length) > 1 then {several_prd_scope_prs: [.prd_scope_prs[].url]} else {} end)
         | del(.prd_scope_prs) end),
       slices: [$slices[] | . as $s | ([$ships[] | select(closes($s.number))]) as $mine
         | . + {pr: (if ($mine | length) == 1 then ($mine[0] | pr) else null end),
                merged_by: (.merged_by // null), integrated_by: (.integrated_by // null)}
         | .branch = ([.recorded_branch, .pr.branch, .left_branch] | map(select(. != null and (. as $b | $spent | index([$b]) | not))) | first)
         | del(.recorded_branch, .left_branch)
         + (if ($mine | length) > 1 then {several_prs: [$mine[].url]} else {} end)
         + (if $mine == [] then {unlinked_pr: ([$ships[] | select(.headRefName | startswith("impl/\($s.number)-")) | .url] | first)} else {} end)],
       others: $others}'
}

# The capstone review is fresh when its <prd-review> is for <prd>, from the
# PRD's prd_base_sha, and reviewed at a commit that holds every merged slice
# PR's merge commit, as this clone knows them (an unknown commit is not
# held). Exit 1 naming why, on stderr, when it is stale or missing.
capstone_fresh() {
  local p=${1:?usage: capstone_fresh <prd> <review-xml> [<state-json>]} x=${2:?usage: capstone_fresh <prd> <review-xml> [<state-json>]}
  local st=${3:-} head at base m
  [ -s "$x" ] || { echo "capstone review is stale: there is none" >&2; return 1; }
  head=$(grep -m1 -o '<prd-review[^>]*>' "$x")
  at=$(sed -n 's/.*reviewed-at="\([0-9a-f]*\)".*/\1/p' <<<"$head")
  base=$(sed -n 's/.* base="\([0-9a-f]*\)".*/\1/p' <<<"$head")
  [[ $head == *"for=\"#$p\""* ]] \
    || { echo "capstone review is stale: it reviews $(sed -n 's/.*for="\([^"]*\)".*/\1/p' <<<"$head"), not #$p" >&2; return 1; }
  [ -n "$st" ] || st=$(delivery_state "$p") || return 1
  [ -n "$base" ] && [ "$base" = "$(jq -r '.parent.prd_base_sha // empty' <<<"$st")" ] \
    || { echo "capstone review is stale: its base is not #$p's prd_base_sha" >&2; return 1; }
  while read -r m; do
    set -- $m
    { [ -n "$at" ] && git merge-base --is-ancestor "$3" "$at" 2>/dev/null; } \
      || { echo "capstone review is stale: #$1's PR #$2 merged after it" >&2; return 1; }
  done < <(jq -r '.slices[] | select(.member and .merged_by) | "\(.number) \(.merged_by.number) \(.merged_by.merge_sha)"' <<<"$st")
}

# The members that count toward "two or more slices", as a jq condition on
# {state, state_reason}: one closed as not planned delivers nothing. The one
# count rule (#130): every reader goes through delivery_eligible. A slice
# PR's thermo deferral and the bug-brief skills' children read it; whether
# the end runs thermo is decided by evidence (capstone_due, the capstone).
_DL_COUNTS='.state != "closed" or .state_reason == "completed"'

# The slices that count toward "two or more", "<number> <state>" one per
# line, in issue order: the members _DL_COUNTS keeps. A cost hint for
# thermo_waits; the end never counts.
delivery_eligible() {
  local p=${1:?usage: delivery_eligible <parent> [<state-json>]} st=${2:-} members s r all=""
  if [ -z "$st" ]; then
    members=$(delivery_members "$p") || return 1
    for s in $members; do
      r=$(_dl_issue "$s") || { echo "delivery: cannot read slice #$s" >&2; return 1; }
      all+=$r$'\n'
    done
    st=$(jq -sc '{slices: map({number, state, state_reason, member: true})}' <<<"$all") || return 1
  fi
  jq -r ".slices[] | select(.member) | select($_DL_COUNTS) | \"\\(.number) \\(.state)\"" <<<"$st"
}

# How many slices delivery_eligible lists.
delivery_count() {
  local e
  e=$(delivery_eligible "${1:?usage: delivery_count <parent> [<state-json>]}" "${2:-}") || return 1
  grep -c . <<<"$e" || true
}

# yes when <parent> gets the capstone once every slice is closed, else no: a
# PRD always; a bug brief by evidence, never by count: yes once it entered
# the capstone (capstone_started), or when a delivered slice's PR
# (merged_by) lacks thermo by capstone_specialists (an unreadable marker
# lacks it); no when every one lists it or none delivered.
capstone_due() {
  local p=${1:?usage: capstone_due <parent> [<state-json>]} st=${2:-} j f TYPE t prs
  if [ -n "$st" ]; then
    t=$(jq -r '.parent.type // empty' <<<"$st")
  else
    j=$(_dl_issue "$p") || { echo "delivery: cannot read #$p" >&2; return 1; }
    f=$(mktemp) || return 1
    jq -r '.body // ""' <<<"$j" > "$f"; TYPE=$(get_fm type "$f"); rm -f "$f"
    case $TYPE in PRD) t=prd ;; *) t=$TYPE ;; esac
  fi
  case $t in
    prd) echo yes; return 0 ;;
    bug-brief) ;;
    *) echo "delivery: #$p is neither a PRD nor a bug brief" >&2; return 1 ;;
  esac
  [ -n "$st" ] || st=$(delivery_state "$p") || return 1
  t=$(capstone_started "$p" "$st") || return 1
  [ "$t" = no ] || { echo yes; return 0; }
  prs=$(jq -r '.slices[] | select(.member and .merged_by) | .merged_by.number' <<<"$st") || return 1
  # shellcheck disable=SC2086 # $prs is a list of PR numbers
  if [ -n "$prs" ] && [ "$(capstone_specialists $prs)" = thermo ]; then echo yes; else echo no; fi
}

# yes while the open bug brief is in the capstone: its capstone review on
# disk (a stale one is reviewed again, never applied: capstone_fresh), or its
# open cleanup PR. Once in, it stays in until that review is consumed,
# whatever the markers read now (one unreadable at the start may read thermo
# later): apply opened the cleanup PR, which then routes like any PR, or
# closed the brief (`DONE:`). A closed brief is out of it. Findings can be
# lost only once the review is on disk, so an open review or apply run
# without it is no capstone. A review that cannot be read fails the call.
capstone_started() {
  local p=${1:?usage: capstone_started <bug-brief> [<state-json>]} st=${2:-} h= x
  [ -n "$st" ] || st=$(delivery_state "$p") || return 1
  [ "$(jq -r '.parent.state // empty' <<<"$st")" != closed ] || { echo no; return 0; }
  [ -z "$(jq -r '.parent.cleanup_pr.url // empty' <<<"$st")" ] || { echo yes; return 0; }
  # A missing review is no capstone yet; one that exists but cannot be read
  # fails (grep 2), never a guess. No tag in it (grep 1) is none.
  x="$STENSWF_TOP/.stenswf/$p/review/prd-review.xml"
  if [ -e "$x" ] || [ -L "$x" ]; then
    h=$(grep -m1 -o '<prd-review[^>]*>' "$x" 2>/dev/null)
    [ $? -le 1 ] || { echo "delivery: cannot read the capstone review of #$p" >&2; return 1; }
  fi
  if [[ $h == *"for=\"#$p\""* ]]; then echo yes; else echo no; fi
}

# yes when thermo waits for <parent>'s capstone: in slice scope, for a review
# that does not close the parent (yes|no: whether it does), with two or more
# slices (delivery_count); else no. Read by review-loop (specialists_due) and
# a slice review alike. A prediction: a wrong one costs a thermo run at the
# end, never loses one (capstone_specialists). No capstone is routed in PRD
# scope, so thermo never waits there; a review that closes the parent is the
# delivery's end.
thermo_waits() {
  local p=${1:-} closes=${2:-no} scope n
  [ -n "$p" ] && [ "$closes" != yes ] || { echo no; return 0; }
  scope=$(stenswf_config prScope) || return 1
  [ "$scope" = slice ] || { echo no; return 0; }
  n=$(delivery_count "$p") || return 1
  if [ "$n" -ge 2 ]; then echo yes; else echo no; fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    delivery_members|delivery_state|capstone_fresh|delivery_eligible|delivery_count|capstone_due|capstone_started|thermo_waits|delivery_merged_by|delivery_landed_by) "$@" ;;
    *) echo "usage: delivery.sh delivery_members <parent> [open|closed]|delivery_state <issue>|capstone_fresh <prd> <review-xml>|delivery_eligible <parent>|delivery_count <parent>|capstone_due <parent>|capstone_started <bug-brief>|thermo_waits <parent> [yes|no]|delivery_merged_by <issue> <default-branch>|delivery_landed_by <issue> <default-branch>" >&2; exit 2 ;;
  esac
fi
