#!/usr/bin/env bash
# What a driver does to a PRD's feature branch, one function per route action.
# Run `integration.sh <function> <args>` from the repo root.
# Contract: ../references/coordination-route.md#feature-branch.
#
#   feature_start <prd>           START_FEATURE: push prd/<N>-integration, cut from
#                                 stenswf.baseRef when set, else from the freshly
#                                 fetched default branch; prints
#                                 `<branch> <starting-sha>`. `RETRY: <reason>`,
#                                 exit 3, when the PRD starts none any more
#   feature_merge <pr-url> <sha> <feature-branch>
#                                 MERGE_SLICE: check again that the PR is a slice's,
#                                 reviewed at <sha> and ready, merge it into that
#                                 branch and close its slice. `RETRY: <reason>`,
#                                 exit 3, when things moved: route again
#   feature_close <slice> <pr-url>
#                                 CLOSE_SLICE: comment on the slice, naming its PR
#                                 merged into the feature branch, then close it
#   feature_sync <prd> <command>  SYNC_FEATURE: merge the default branch into the
#                                 feature branch, in the checkout, run <command>
#                                 (the repo's checks and full suite) on the result
#                                 and push it only when it passes
#   feature_final <prd>           FINAL_PR: open the one PR into the default branch,
#                                 or bring its summary up to date; prints
#                                 `<pr-url> opened | changed | unchanged`
#   feature_reconcile <issue>     feature_close for every slice of the issue's PRD
#                                 that merged and is still open; nothing without
#                                 an open feature branch. One reopened after its
#                                 merge stays open, with a note: no failure
#   feature_abandon <prd> <reason>
#                                 on the owner's word only: open again each slice
#                                 that is only on the feature branch, archive its
#                                 plan, which was written for it, and record
#                                 that the branch is out of use; removes nothing
#
# Every function reads the state it needs itself and does only what is still
# undone, so after an interruption it is run again. A refusal prints
# `BLOCKED: <reason>` and exits 1, having changed nothing unless it says so.
# The default branch is never written.

IG_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$IG_HOME/route.sh" || return 1 2>/dev/null || exit 1
. "$IG_HOME/base-ref.sh" || return 1 2>/dev/null || exit 1

_ig_blocked() { printf 'BLOCKED: %s\n' "$1"; return 1; }

# The PRD's observation, or the refusal that it cannot be read.
_ig_state() {
  local e s
  e=$(mktemp) || return 1
  s=$(delivery_state "$1" 2>"$e") || { _ig_blocked "$(sed -n '$s/^[a-z]*: //p' "$e")"; rm -f "$e"; return 1; }
  rm -f "$e"; printf '%s\n' "$s"
}

# The feature branch of an observation while it is open, else the refusal.
_ig_branch() {
  jq -er '.parent.feature | select(.state == "open") | .branch' <<<"$1" \
    || _ig_blocked "$(jq -r '"#\(.parent.number) has no open feature branch"' <<<"$1")"
}

# Whether origin is the repository the forge reads: a push to a fork's origin
# would start a branch no PR of the PRD can go into. A local path names none.
_ig_same_repo() {
  local o w
  o=$(git remote get-url origin 2>/dev/null) || { _ig_blocked "there is no remote named origin"; return 1; }
  [[ $o =~ (://|@).*[:/]([^/:]+/[^/]+)$ ]] || return 0
  o=${BASH_REMATCH[2]%.git}
  w=$(forge issue_get url "$1" 2>/dev/null) || { _ig_blocked "cannot read #$1"; return 1; }
  w=${w%/issues/*}; w=${w#*://*/}
  [ "${o,,}" = "${w,,}" ] || _ig_blocked "origin is $o, but the PRD is in $w"
}

feature_start() {
  local p=${1:?usage: feature_start <prd>} st b ref sha c why _ROUTE_S
  st=$(_ig_state "$p") || { printf '%s\n' "$st"; return 1; }
  jq -e '.parent.type == "prd" and .parent.state == "open"' <<<"$st" >/dev/null || { _ig_blocked "#$p is no open PRD"; return 1; }
  b=$(feature_name "$p")
  case $(jq -r '.parent.feature.state // "none"' <<<"$st") in
    none) ;;
    open) printf '%s %s\n' "$b" "$(jq -r .parent.feature.sha <<<"$st")"; return 0 ;;
    *) _ig_blocked "$b is $(jq -r .parent.feature.state <<<"$st")"; return 1 ;;
  esac
  _ig_same_repo "$p" || return 1
  sha=$(base_ref "" 2>/dev/null) || { _ig_blocked "cannot read the starting commit (stenswf.baseRef, else the default branch)"; return 1; }
  # Its first commit names the PRD, so any clone can tell the branch is ours.
  c=$(git commit-tree "$sha^{tree}" -p "$sha" -m "chore(prd): start the feature branch of #$p" \
      -m "Slice pull requests of #$p merge here; one pull request delivers them." -m "Stenswf-Integration: #$p") \
    || { _ig_blocked "cannot create the first commit of $b"; return 1; }
  # By the route's own rule, on what is true now: once the branch is there, every
  # shipper of the PRD goes into it.
  _ROUTE_S=$(_ig_state "$p") || { printf '%s\n' "$_ROUTE_S"; return 1; }
  why=$(_route_start "$p")
  case $why in
    START_FEATURE*) ;;
    '') echo "RETRY: #$p is no new PRD that ships on a feature branch any more"; return 3 ;;
    *) _ig_blocked "${why#* — }"; return 1 ;;
  esac
  # Only where origin has no such branch: another session may have been first.
  git push -q --force-with-lease="refs/heads/$b:" origin "$c:refs/heads/$b" 2>/dev/null \
    || { _ig_blocked "cannot push $b (network, branch protection, or another driver started it: run the driver again)"; return 1; }
  git fetch -q origin "+refs/heads/$b:refs/remotes/origin/$b" 2>/dev/null
  printf '%s %s\n' "$b" "$sha"
}

# Everything MERGE_SLICE rests on is read again here and judged by the route's
# own rule (_route_merges, _route_eligible), so a line replayed after something
# changed merges nothing. The merge itself is the forge's pr_merge, which
# refuses the default branch, any base but the feature branch and any head but
# <sha>.
feature_merge() {
  local usage='usage: feature_merge <pr-url> <sha> <feature-branch>'
  local url=${1:?$usage} sha=${2:?$usage} b=${3:?$usage} p st j why s v open def _ROUTE_OPEN_PARKS _ROUTE_SETTLED _ROUTE_S
  [[ $b =~ ^prd/([0-9]+)-integration$ ]] || { _ig_blocked "$b is no feature branch"; return 1; }
  p=${BASH_REMATCH[1]}
  st=$(_ig_state "$p") || { printf '%s\n' "$st"; return 1; }
  open=$(_ig_branch "$st") || { printf '%s\n' "$open"; return 1; }
  def=$(jq -r .default_branch <<<"$st")
  [ "$open" = "$b" ] && [ "$b" != "$def" ] || { _ig_blocked "$b is not the open feature branch of #$p"; return 1; }
  j=$(forge pr_json "$url" 2>/dev/null) || { _ig_blocked "cannot read $url"; return 1; }
  s=$(jq -r '[.closingIssuesReferences[].number] | if length == 1 then .[0] else "" end' <<<"$j")
  why=$(jq -r --arg b "$b" --arg d "$def" --arg s "$s" --argjson own "$(jq -c '[.slices[] | select(.member) | .number]' <<<"$st")" '
    if .baseRefName != $b then "it targets \(.baseRefName), not \($b)"
    elif .isCrossRepository then "its head is in another repository"
    elif .headRefName == $b or .headRefName == $d then "its head is \(.headRefName)"
    elif $s == "" then "it does not close exactly one issue"
    elif ($own | index($s | tonumber)) == null then "#\($s) is no slice of this PRD"
    else empty end' <<<"$j") || return 1
  [ -z "$why" ] || { _ig_blocked "$url is not #$p's to merge: $why"; return 1; }
  case $(jq -r .state <<<"$j") in
    MERGED) feature_close "$s" "$(jq -r .url <<<"$j")"; return ;;   # merged before an interruption
    OPEN) ;;
    *) _ig_blocked "$url is closed"; return 1 ;;
  esac
  url=$(jq -r .url <<<"$j")
  [ "$(jq -r .headRefOid <<<"$j")" = "$sha" ] || { echo "RETRY: $url has a newer head than $sha"; return 3; }
  why=$(_route_merges) || { _ig_blocked "$why"; return 1; }
  [ -n "$why" ] || { _ig_blocked "ownerReview is slice: merging $url is the owner's"; return 1; }
  _ROUTE_OPEN_PARKS=$(_route_open_parks) || { _ig_blocked "cannot read the driver's parks"; return 1; }
  _ROUTE_SETTLED=$(_route_settled "$p" $(jq -r '.parent.request // empty' <<<"$st") ${STENSWF_ROUTE_ENTRY:-}) \
    || { _ig_blocked "cannot read the driver's run"; return 1; }
  _ROUTE_S=$st
  v=$(_route_eligible "$s" "$p" "$url" "$sha" "$def" "$(_route_hold)")
  case $v in
    ready*) ;;
    held) _ig_blocked "#$s waits for the owner's answer"; return 1 ;;
    capped*) _ig_blocked "$url is capped at $sha: its review loop spent its budget"; return 1 ;;
    blocked*) _ig_blocked "${v#* — }"; return 1 ;;
    *) echo "RETRY: $url is not ready any more ($v)"; return 3 ;;
  esac
  why=$(forge pr_merge "$url" "$sha" "$b" 2>&1 >/dev/null) || {
    # An answer that got lost may have merged: GitHub's state decides.
    [ "$(forge pr_get state "$url" 2>/dev/null)" = MERGED ] || { why=${why##*$'\n'}; _ig_blocked "${why#forge: }"; return 1; }; }
  echo "merged $url into $b"
  # Done is done: what is left of it, the next route finds again.
  feature_close "$s" "$(jq -r .url <<<"$j")" || { echo "RETRY: merged, but #$s is not closed yet"; return 3; }
}

# The comment comes first and the close last, so an interruption anywhere leaves
# the slice open, which the route sees without a read per closed slice, and a
# closed one is done. Whether the owner reopened it after the merge is the
# host's to say (_ft_reopened_since, also _route_record's test), never the comment's.
feature_close() {
  local usage='usage: feature_close <slice> <pr-url>'
  local s=${1:?$usage} url=${2:?$usage} p st b pr said rec did rc=1
  p=$(_ft_prd "$s") && [ -n "$p" ] || { _ig_blocked "#$s names no PRD"; return 1; }
  st=$(_ig_state "$p") && b=$(_ig_branch "$st") || { printf '%s\n' "${b:-$st}"; return 1; }
  rec=$(jq -c --argjson s "$s" --arg u "$url" '.slices[] | select(.number == $s and .member and .integrated_by.url == $u)' <<<"$st")
  [ -n "$rec" ] || { _ig_blocked "$url is not the merged PR that closes slice #$s on $b"; return 1; }
  case $(jq -r '"\(.state):\(.state_reason)"' <<<"$rec") in
    open:*) did=closed ;;
    *:completed) did=recorded ;;
    *) echo "#$s is closed already"; return 0 ;;
  esac
  [ "$(jq -r .state_reason <<<"$rec")" != reopened ] || { rc=0; _ft_reopened_since "$s" "$(jq -r .integrated_by.merged_at <<<"$rec")" || rc=$?; }
  case $rc in
    0) _ig_blocked "#$s was reopened after $url merged; it stays open"; return 1 ;;
    1) ;;
    *) _ig_blocked "cannot read when #$s was reopened"; return 1 ;;
  esac
  pr=$(jq -r .integrated_by.number <<<"$rec")
  said=$(_ft_trusted_last "$s") || { _ig_blocked "cannot read the comments of #$s"; return 1; }
  if grep -qxF -- "$(_ft_integrated_marker "$pr")" <<<"$said"; then
    [ "$did" = closed ] || { echo "#$s is closed already"; return 0; }
  else
    printf 'Integrated into `%s` by %s. It reaches `%s` with the one pull request that delivers #%s.\n\n%s' \
      "$b" "$url" "$(jq -r .default_branch <<<"$st")" "$p" "$(_ft_integrated_marker "$pr")" | forge comment issue "$s" - >/dev/null \
      || { _ig_blocked "cannot comment on #$s: run feature_close again"; return 1; }
  fi
  [ "$did" = recorded ] || forge issue_close "$s" completed || { _ig_blocked "cannot close #$s"; return 1; }
  if [ "$did" = closed ]; then echo "closed #$s: integrated by $url"; else echo "recorded on #$s: integrated by $url"; fi
}

feature_reconcile() {
  local i=${1:?usage: feature_reconcile <issue>} p b st s url why at rc=0
  p=$(_ft_prd "$i") || { _ig_blocked "cannot read #$i"; return 1; }
  b=$(feature_branch "${p:-$i}" 2>&1) || { _ig_blocked "${b#feature: }"; return 1; }
  [ -n "$b" ] || return 0
  st=$(_ig_state "${p:-$i}") || { printf '%s\n' "$st"; return 1; }
  while read -r s url why at; do
    [ -n "$s" ] || continue
    # An unreadable history is feature_close's to refuse.
    if [ "$why" = reopened ] && _ft_reopened_since "$s" "$at"; then echo "#$s stays open: it was reopened after $url merged"; continue; fi
    feature_close "$s" "$url" || rc=1
  done < <(jq -r '.slices[] | select(.member and .state == "open" and .integrated_by != null and .pr == null)
    | "\(.number) \(.integrated_by.url) \(.state_reason) \(.integrated_by.merged_at)"' <<<"$st")
  return "$rc"
}

# The base is merged once, and nothing is resolved here: a conflict, or checks
# that fail on the merge, are handed back. The merge commit then stays on the
# local branch, unpushed, so a repair can be committed on top of it.
feature_sync() {
  local usage='usage: feature_sync <prd> <command>'
  local p=${1:?$usage} cmd=${2:?$usage} st b def out
  st=$(_ig_state "$p") && b=$(_ig_branch "$st") || { printf '%s\n' "${b:-$st}"; return 1; }
  def=$(jq -r .default_branch <<<"$st")
  out=$(bash "$IG_HOME/writer-checkout.sh" writer_checkout "$b") || { printf '%s\n' "$out"; return 1; }
  if git merge-base --is-ancestor "origin/$def" HEAD && [ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$b")" ]; then
    echo "$b holds $def already"; return 0
  fi
  if ! out=$(git merge -q --no-ff --no-edit -m "chore(prd): merge $def into $b" "origin/$def" 2>&1); then
    out=$(git diff --name-only --diff-filter=U | paste -sd' ' -)
    git merge --abort 2>/dev/null
    _ig_blocked "origin/$def does not merge into $b${out:+; in conflict: $out}. Merge it there by hand and commit, then re-run the driver"; return 1
  fi
  bash "$IG_HOME/clean-tree-gate.sh" sh -c "$cmd" >&2 \
    || { _ig_blocked "the checks fail on $b with $def merged in ($(git rev-parse --short HEAD), not pushed). Commit a repair on the local $b, then re-run the driver"; return 1; }
  git push -q origin "$b" 2>/dev/null || { _ig_blocked "cannot push $b"; return 1; }
  echo "$b holds $def at $(git rev-parse HEAD)"
}

# What stands below the summary (stdin), less the closing lines an earlier version
# put right there: blank lines and `Closes #<issue>` of these issues, up to the first
# other line, and only while the <summary> read from the PR has none itself. Later
# ones, and one of any other issue, may be the owner's.
#   _ig_taken_over <summary> <issue>...
_ig_taken_over() {
  case $1 in "Closes #"*) cat; return ;; esac; shift
  awk -v own=" $* " '
    !over && /^Closes #[0-9]+$/ && index(own, " " substr($0, 9) " ") { blank = ""; next }
    !over && /^$/ { blank = blank "\n"; next }
    { over = 1; printf "%s", blank; blank = ""; print }'
}

# The closing lines stand in the summary: they follow the PRD as it is now. Nothing is
# taken out of what people wrote around it; what closes another issue there holds
# the PR for its owner.
feature_final() {
  local p=${1:?usage: feature_final <prd>} st b def url sum f body title how=opened req pair have rc=0
  st=$(_ig_state "$p") && b=$(_ig_branch "$st") || { printf '%s\n' "${b:-$st}"; return 1; }
  def=$(jq -r .default_branch <<<"$st"); url=$(jq -r '.parent.feature.final | values | .url' <<<"$st"); req=$(jq -r '.parent.request // empty' <<<"$st")
  f=$(jq -r 'if any(.slices[]; .member and .state == "open") then "slices are still open"
    elif (.parent.feature.synced | not) then "it lacks commits of \(.default_branch)"
    elif .parent.feature.final.state? == "CLOSED" then "its final PR was closed without merging" else "" end' <<<"$st")
  [ -z "$f" ] || { _ig_blocked "$b: $f"; return 1; }
  sum=$(feature_summary "$st" 2>/dev/null) || rc=$?
  case $rc in 0) ;; 3) _ig_blocked "$sum"; return 1 ;; *) _ig_blocked "cannot read what the slice PRs of #$p left open"; return 1 ;; esac
  body=""; [ -z "$url" ] || body=$(forge pr_get body "$url" 2>/dev/null) || { _ig_blocked "cannot read $url"; return 1; }
  body=${body//$'\r'/}   # a browser saves CRLF
  have=$(feature_region <<<"$body"); [ -z "$url" ] || { how=changed; [ "$sum" != "$have" ] || how=unchanged; }
  f=$(mktemp) || return 1
  # What others wrote around the region stays.
  { printf '%s\n' "$FT_START" "$sum" "_Slice pull requests last read: $(date -u +%FT%TZ)_" "$FT_END"; } > "$f.r"
  printf '%s\n' "$body" > "$f.b"
  pair=$(bash "$IG_HOME/../skills/visual-pr/scripts/pr-body.sh" span "$FT_START" "$FT_END" "$f.b") \
    || { rm -f "$f" "$f.r" "$f.b"; _ig_blocked "the summary markers in $url are malformed: leave one \`$FT_START\` line and, below it, one \`$FT_END\`, or none"; return 1; }
  if [ -n "$pair" ]; then
    { awk -v n="${pair% *}" 'NR < n' "$f.b"; cat "$f.r"; awk -v n="${pair#* }" 'NR > n' "$f.b" | _ig_taken_over "$have" "$p" $req; } > "$f"
  else
    { [ -n "$body" ] && printf '%s\n\n' "$body" || printf 'The whole of #%s, every slice reviewed on its own pull request and this one as a whole. It is the only one to merge.\n\n' "$p"; cat "$f.r"; } > "$f"
  fi
  req=$(jq -Rs length "$f")   # GitHub's limit is in characters
  [ "$req" -le 65536 ] || { rm -f "$f" "$f.r" "$f.b"; _ig_blocked "the body of ${url:-the final PR of $b} would have $req characters, and GitHub takes 65536: shorten what stands outside the summary"; return 1; }
  if [ -n "$url" ]; then forge pr_edit_body "$url" "$f" >/dev/null || url=""
  else
    title=$(forge issue_get title "$p" 2>/dev/null) && url=$(forge pr_create "$b" "$def" "feat: ${title#PRD: } (#$p)" "$f" 2>/dev/null) || url=""
  fi
  rm -f "$f" "$f.r" "$f.b"
  [ -n "$url" ] || { _ig_blocked "cannot write the final PR of $b"; return 1; }
  body=$(forge pr_json "$url" 2>/dev/null) && have=$(feature_strays "$st" "$body") || { _ig_blocked "cannot read which issues $url closes"; return 1; }
  [ -z "$have" ] || { _ig_blocked "$url: $have"; return 1; }
  echo "$url $how"
}

# Archive <slice>'s plan. Its dated name may be taken, by an earlier run of today:
# then the next free one beside it, which every reader of `<n>-*` finds too.
_ig_archive() {
  local s=$1 to rc=0 k=2
  [ -d "$STENSWF_TOP/.stenswf/$s" ] || return 0
  bash "$IG_HOME/archive-closed.sh" "$s" >&2 || rc=$?
  [ "$rc" -eq 3 ] || return "$rc"
  to="$STENSWF_TOP/.stenswf/.archive/$s-$(date +%F)"
  while [ -e "$to-$k" ]; do k=$((k + 1)); done
  mv "$STENSWF_TOP/.stenswf/$s" "$to-$k" && echo "archived #$s → $to-$k" >&2
}

# Which slices come back: the PRD's own, closed as completed or still open, that
# a PR merged into the branch closes, or shipped by the record on the slice
# (_ft_unnamed), and none merged into the default branch does. A PR's body can be edited to name any issue, or several slices: each of them
# comes back, since none is known to have shipped. All of it is undone work on
# a second run too, so an interruption anywhere before the record is finished.
feature_abandon() {
  local usage='usage: feature_abandon <prd> <reason>'
  local p=${1:?$usage} why=${2:?$usage} b merged open last s j back="" f e own def at rc lost
  b=$(feature_name "$p")
  merged=$(forge pr_list_into merged "$b" 2>/dev/null) && open=$(forge pr_list open 2>/dev/null) && last=$(_ft_trusted_last "$p") && def=$(forge default_branch 2>/dev/null) \
    || { _ig_blocked "cannot read the PRs of $b"; return 1; }
  ! grep -qxF -- "$(_ft_abandoned_marker "$b")" <<<"$last" || { echo "$b is abandoned already"; return 0; }
  own=$(delivery_members "$p" 2>/dev/null) || { _ig_blocked "cannot read the slices of #$p"; return 1; }
  # A branch that is gone, or lacks what merged into it, is abandoned the same way; any other
  # failure of feature_state is a failed read.
  e=$(feature_state "$p" 2>&1) || case $e in *", or abandon it") e='{"state": "open"}' ;; *) _ig_blocked "${e#feature: }"; return 1 ;; esac
  e=$(jq -r .state <<<"$e")
  [ "$e" = open ] || { _ig_blocked "$b is $e: nothing to abandon"; return 1; }
  open=$(jq -r --arg b "$b" 'map(select(.baseRefName == $b or .headRefName == $b) | .url) | join(", ")' <<<"$open")
  [ -z "$open" ] || { _ig_blocked "close or retarget the PRs still open on $b first: $open"; return 1; }
  lost=$(_ft_unnamed "$p" "$merged" any 2>&1) || { _ig_blocked "${lost#feature: }; run it again"; return 1; }
  for s in $({ jq -r '.[].closingIssuesReferences[].number' <<<"$merged"; cut -d' ' -f1 <<<"$lost"; } | sort -nu); do
    grep -qxF -- "$s" <<<"$own" || continue
    j=$(forge issue_json "$s" 2>/dev/null) || { _ig_blocked "cannot read #$s; run it again"; return 1; }
    jq -e '.state == "open" or .state_reason == "completed"' <<<"$j" >/dev/null || continue   # not planned stays so
    # Exit 3: too many hits to tell. Open again is seen and can be undone.
    rc=0; at=$(forge pr_merged_closing "$s" "$def" 2>/dev/null) || rc=$?
    case $rc in 0) [ "$at" = null ] || continue ;; 3) ;; *) _ig_blocked "cannot read the merged PRs of #$s; run it again"; return 1 ;; esac
    _ig_archive "$s" || { _ig_blocked "cannot archive the plan of #$s; run it again"; return 1; }
    [ "$(jq -r .state <<<"$j")" = open ] || forge issue_reopen "$s" || { _ig_blocked "cannot reopen #$s; run it again"; return 1; }
    back="$back #$s"
  done
  f=$(mktemp) || return 1
  # The record comes last: until it is there, the next run does the rest.
  printf 'The feature branch `%s` is abandoned: %s\n\nOpen again, since their code is only there:%s. Slices closed as not planned stay closed. Nothing was deleted; the slices now ship to the default branch. Before one ships again, remove its old `impl/<n>-*` branch.\n\n%s' \
    "$b" "$why" "${back:- none}" "$(_ft_abandoned_marker "$b")" > "$f"
  forge comment issue "$p" "$f" >/dev/null || { rm -f "$f"; _ig_blocked "cannot record it on #$p; run it again"; return 1; }
  rm -f "$f"; echo "abandoned $b; open again:${back:- none}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    feature_start|feature_merge|feature_close|feature_sync|feature_final|feature_reconcile|feature_abandon) "$@" ;;
    *) echo "usage: integration.sh feature_start <prd>|feature_merge <pr-url> <sha> <feature-branch>|feature_close <slice> <pr-url>|feature_sync <prd> <command>|feature_final <prd>|feature_reconcile <issue>|feature_abandon <prd> <reason>" >&2; exit 2 ;;
  esac
fi
