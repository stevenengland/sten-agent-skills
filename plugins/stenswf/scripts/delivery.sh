#!/usr/bin/env bash
# Delivery discovery: which slices a PRD or bug brief has, where each one
# stands, and which PR delivers it. Source it, or run `delivery.sh <function>
# <args>`. Contract: ../references/coordination-route.md#delivery.
#
#   delivery_members <parent> [open|closed]
#                     print the parent's slices, one per line, in issue
#                     order: its sub-issues and the slices its manifest
#                     lists (triage's one slice is no sub-issue); with a
#                     state, only those open or closed
#   delivery_state <issue>
#                     print one observation of GitHub and .stenswf/ as JSON:
#                     {parent, slices, others, default_branch}; each open
#                     slice's branch is the one its manifest records, else
#                     its PR's, else the one impl/<N>-* branch a run left
#                     (the parent's cleanup_branch likewise). For a slice,
#                     its parent and every member, the slice itself included;
#                     a slice with no PRD is its own view, parent null
#   capstone_fresh <prd> <review-xml> [<state-json>]
#                     exit 0 when the capstone review covers what was
#                     delivered: for the PRD, from its prd_base_sha, and
#                     reviewed at a commit holding every merged slice PR
#   delivery_eligible <parent> [<state-json>]
#                     print the slices that count toward "two or more",
#                     "<number> <state>" one per line, in issue order: the
#                     members _DL_COUNTS keeps. The one count rule, a cost
#                     hint for thermo_waits; the end never counts
#   delivery_count <parent> [<state-json>]
#                     print how many slices delivery_eligible lists
#   capstone_due <parent> [<state-json>]
#                     print yes when <parent> gets the capstone once every
#                     slice is closed, else no: a PRD always; a bug brief
#                     by evidence, never by count: yes when a delivered
#                     slice's PR (merged_by) lacks thermo by
#                     capstone_specialists (an unreadable marker lacks
#                     it), or once it entered the capstone
#                     (capstone_started); no when every one lists it or
#                     none delivered
#   capstone_started <bug-brief> [<state-json>]
#                     print yes while the open bug brief is in the
#                     capstone: a capstone review for it on disk, an open
#                     review or apply run on it, or its open cleanup PR;
#                     else no. A started capstone stays due until its
#                     review is consumed
#   thermo_waits [<parent>] [yes|no]
#                     print yes when thermo waits for <parent>'s capstone:
#                     in slice scope, for a review that does not close the
#                     parent (yes|no: whether it does), with two or more
#                     slices (delivery_count); else no. Read by review-loop
#                     (specialists_due) and a slice review alike. A
#                     prediction: a wrong one costs a thermo run at the
#                     end, never loses one (capstone_specialists)
#
# One definition each. A slice PR is the open PR into the default branch
# whose closing references include the slice (no PR is stacked on another).
# The PRD-scope PR is prd_target's: an impl/<PRD>-* PR into the default
# branch that closes the PRD or a slice of it. The cleanup PR is the open
# prd/<N>-cleanup PR that closes the parent. A slice's merged_by is the
# merged PR into the default branch that closes it, found by searching
# merged PRs for its number and keeping those whose closing references name
# it; a slice closed as completed by hand has none.
#
# A read that fails fails the whole call, naming it on stderr: callers hand
# back `blocked`, never act on a partial view. Nothing is stored.

. "$(dirname -- "${BASH_SOURCE[0]}")/pr-threads.sh" || return 1 2>/dev/null || exit 1
_DL_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

delivery_members() {
  local p=${1:?usage: delivery_members <parent> [open|closed]} want=${2:-} subs ms="" all n st
  local m="$STENSWF_TOP/.stenswf/$p/manifest.json"
  subs=$(_sub_issues "$p" 2>/dev/null) || { echo "delivery: cannot read the slices of #$p" >&2; return 1; }
  [ ! -e "$m" ] || ms=$(jq -r '.slices // [] | .[]' "$m" 2>/dev/null) \
    || { echo "delivery: cannot read the manifest of #$p" >&2; return 1; }
  all=$({ awk '{ print $1 }' <<<"$subs"; printf '%s\n' "$ms"; } | awk NF | sort -nu)
  for n in $all; do
    if [ -n "$want" ]; then
      st=$(gh api "repos/{owner}/{repo}/issues/$n" -q .state 2>/dev/null) \
        || { echo "delivery: cannot read slice #$n" >&2; return 1; }
      [ "$st" = "$want" ] || continue
    fi
    printf '%s\n' "$n"
  done
}

# One issue as {number, body, state, state_reason, html_url}.
_dl_issue() {
  gh api "repos/{owner}/{repo}/issues/$1" \
    -q '{number, body, state: .state, state_reason: .state_reason, html_url}' 2>/dev/null
}

# The plans a slice has on disk: none, lite, heavy or both.
_dl_plans() {
  local d="$STENSWF_TOP/.stenswf/$1" l="" h=""
  [ ! -e "$d/plan-light.md" ] || l=lite
  [ ! -e "$d/manifest.json" ] || h=heavy
  case $l$h in liteheavy) echo both ;; "") echo none ;; *) echo "$l$h" ;; esac
}

# The branch <slice>'s manifest records (ship's first run), or nothing.
delivery_recorded_branch() {
  local m="$STENSWF_TOP/.stenswf/${1:?usage: delivery_recorded_branch <slice>}/manifest.json"
  [ ! -f "$m" ] || jq -r '.branch // empty' "$m" 2>/dev/null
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
     {number, state, state_reason, html_url, member: $member,
      blocked_by: ($bb | gsub("[^0-9 ]"; "") | split(" ") | map(select(. != "") | tonumber)),
      lite_eligible: ($lite == "true"), plans: $plans, hitl: ($hitl | opt),
      recorded_branch: ($rec | opt), left_branch: ($left | opt)}' <<<"$j"
  rm -f "$f"
}

# The merged PR into <default> that closes <slice>, as {number, url,
# merge_sha}, or null. Fails when the PRs cannot be read, or when a full page
# of search hits holds none: the PR may lie past it.
_dl_merged_by() {
  local l
  l=$(gh pr list --state merged --search "$1" --limit 100 \
    --json number,url,mergeCommit,baseRefName,closingIssuesReferences 2>/dev/null) \
    || { echo "delivery: cannot read the merged PRs of #$1" >&2; return 1; }
  jq -c --argjson s "$1" --arg d "$2" '. as $all
    | [.[] | select(.baseRefName == $d and any(.closingIssuesReferences[]; .number == $s))]
    | if . == [] and ($all | length) >= 100 then error("full") else . end
    | sort_by(.number) | last | if . == null then null else {number, url, merge_sha: .mergeCommit.oid} end' <<<"$l" 2>/dev/null \
    || { echo "delivery: cannot tell which merged PR closed #$1: the search found 100 or more" >&2; return 1; }
}

delivery_state() {
  local n=${1:?usage: delivery_state <issue>} j f TYPE MODE SLICE_TYPE p="" pj="null" members list s sj
  local slices="" others="" prs def b mb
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
  def=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name 2>/dev/null) && [ -n "$def" ] \
    || { echo "delivery: cannot resolve the default branch" >&2; return 1; }
  prs=$(gh pr list --state open --limit 200 \
    --json number,url,headRefName,headRefOid,baseRefName,closingIssuesReferences 2>/dev/null) \
    || { echo "delivery: cannot read the open PRs" >&2; return 1; }
  [ "$(jq length <<<"$prs")" -lt 200 ] \
    || { echo "delivery: cannot read every open PR: there are 200 or more" >&2; return 1; }
  for s in $list; do
    if [ "$s" = "$n" ]; then sj=$j
    else sj=$(_dl_issue "$s") || { echo "delivery: cannot read slice #$s" >&2; return 1; }; fi
    sj=$(_dl_slice "$sj" "$(grep -qxF -- "$s" <<<"$members" && echo true || echo false)") || return 1
    if [ "$(jq -r '.state + ":" + (.state_reason // "")' <<<"$sj")" = closed:completed ]; then
      mb=$(_dl_merged_by "$s" "$def") && sj=$(jq -c --argjson m "$mb" '.merged_by = $m' <<<"$sj") || return 1
    fi
    slices+="$sj"$'\n'
  done
  for b in $(jq -r '.blocked_by[]' <<<"$slices" | sort -nu); do
    grep -qxF -- "$b" <<<"$list" && continue
    sj=$(gh api "repos/{owner}/{repo}/issues/$b" -q '{number, state: .state, state_reason: .state_reason}' 2>/dev/null) \
      || { echo "delivery: cannot read #$b" >&2; return 1; }
    others+="$sj"$'\n'
  done
  jq -n --argjson pj "$pj" --argjson prs "$prs" --arg def "$def" --arg cl "$(_dl_left "prd/$p-cleanup")" \
    --slurpfile slices <(printf '%s' "$slices") --slurpfile others <(printf '%s' "$others") '
    def pr: {number, url, branch: .headRefName, head: .headRefOid, base: .baseRefName,
             closes: [.closingIssuesReferences[].number]};
    def closes($n): any(.closingIssuesReferences[]; .number == $n);
    ($prs | map(select(.baseRefName == $def))) as $into
    | ([$slices[] | select(.member) | .number]) as $own
    | {default_branch: $def,
       parent: (if $pj == null then null else ($pj.number) as $p | {
         number: $p, html_url: $pj.html_url, state: $pj.state, state_reason: $pj.state_reason,
         prd_base_sha: (($pj.body // "") | capture("(?m)^prd_base_sha: *(?<s>[0-9a-f]+)").s // null),
         type: (($pj.body // "") | capture("(?m)^type: *(?<t>.*)$").t // "" | gsub(" +$"; "")
                | if . == "PRD" then "prd" elif . == "bug-brief" then "bug-brief" else . end),
         prd_scope_prs: [$into[] | select((.headRefName | startswith("impl/\($p)-"))
                          and any(.closingIssuesReferences[].number; . as $x | $x == $p or ($own | index($x)))) | pr],
         cleanup_pr: ([$into[] | select(.headRefName == "prd/\($p)-cleanup" and closes($p)) | pr] | first)}
         | .cleanup_branch = (.cleanup_pr.branch // (if $cl == "" then null else $cl end))
         | .prd_scope_pr = (if (.prd_scope_prs | length) == 1 then .prd_scope_prs[0] else null end)
         | . + (if (.prd_scope_prs | length) > 1 then {several_prd_scope_prs: [.prd_scope_prs[].url]} else {} end)
         | del(.prd_scope_prs) end),
       slices: [$slices[] | . as $s | ([$into[] | select(closes($s.number))]) as $mine
         | . + {pr: (if ($mine | length) == 1 then ($mine[0] | pr) else null end),
                merged_by: (.merged_by // null)}
         | .branch = (.recorded_branch // .pr.branch // .left_branch) | del(.recorded_branch, .left_branch)
         + (if ($mine | length) > 1 then {several_prs: [$mine[].url]} else {} end)],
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

delivery_eligible() {
  local p=${1:?usage: delivery_eligible <parent> [<state-json>]} st=${2:-} members s r all=""
  if [ -z "$st" ]; then
    members=$(delivery_members "$p") || return 1
    for s in $members; do
      r=$(gh api "repos/{owner}/{repo}/issues/$s" -q '.state + ":" + (.state_reason // "")' 2>/dev/null) \
        || { echo "delivery: cannot read slice #$s" >&2; return 1; }
      all+="$s:$r"$'\n'
    done
    st=$(jq -Rsc '{slices: [split("\n")[] | select(. != "") | split(":")
      | {number: (.[0] | tonumber), state: .[1], state_reason: (.[2] | if . == "" then null else . end), member: true}]}' <<<"$all") || return 1
  fi
  jq -r ".slices[] | select(.member) | select($_DL_COUNTS) | \"\\(.number) \\(.state)\"" <<<"$st"
}

delivery_count() {
  local e
  e=$(delivery_eligible "${1:?usage: delivery_count <parent> [<state-json>]}" "${2:-}") || return 1
  grep -c . <<<"$e" || true
}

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

# A bug brief that entered the capstone stays in it until its review is
# consumed, whatever the markers read now (one unreadable at the start may
# read thermo later): a capstone review for it on disk (a stale one is
# reviewed again, never applied: capstone_fresh), an open review or apply
# run on it, or its open cleanup PR. Consumed: apply opened the cleanup PR,
# which then routes like any PR, or closed the brief (`DONE:`). A closed
# brief is out of it.
capstone_started() {
  local p=${1:?usage: capstone_started <bug-brief> [<state-json>]} st=${2:-} h k r
  [ -n "$st" ] || st=$(delivery_state "$p") || return 1
  [ "$(jq -r '.parent.state // empty' <<<"$st")" != closed ] || { echo no; return 0; }
  [ -z "$(jq -r '.parent.cleanup_pr.url // empty' <<<"$st")" ] || { echo yes; return 0; }
  h=$(grep -m1 -o '<prd-review[^>]*>' "$STENSWF_TOP/.stenswf/$p/review/prd-review.xml" 2>/dev/null)
  [[ $h != *"for=\"#$p\""* ]] || { echo yes; return 0; }
  for k in review apply; do
    r=$(bash "$_DL_HOME/run-record.sh" run_find "$k" "$p") || { echo "delivery: cannot read the $k runs of #$p" >&2; return 1; }
    [ -z "$r" ] || { echo yes; return 0; }
  done
  echo no
}

# No capstone is routed in PRD scope, so thermo never waits there; a review
# that closes the parent is the delivery's end.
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
    delivery_members|delivery_state|capstone_fresh|delivery_eligible|delivery_count|capstone_due|capstone_started|thermo_waits) "$@" ;;
    *) echo "usage: delivery.sh delivery_members <parent> [open|closed]|delivery_state <issue>|capstone_fresh <prd> <review-xml>|delivery_eligible <parent>|delivery_count <parent>|capstone_due <parent>|capstone_started <bug-brief>|thermo_waits <parent> [yes|no]" >&2; exit 2 ;;
  esac
fi
