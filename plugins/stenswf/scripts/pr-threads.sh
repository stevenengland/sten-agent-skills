# PR review-thread plumbing — canonical shell library for the stenswf
# PR conversation loop (`review-loop` reviewer + `apply-loop` implementer).
#
# Sourced, not executed. From a skill:
#   source "{plugin}/scripts/pr-threads.sh"
#
# Contract, thread schema, fingerprint scheme, and the GraphQL these
# functions wrap live in ../references/pr-conversation-loop.md. Function
# bodies below are the single source of truth — do not duplicate them.
#
# The file hosts both sides, but the sole-writer rule still binds by
# caller (PRD #12, D4): the reviewer-side functions (fetch, read, post
# threads, re-raise, approve) NEVER commit, push, or resolve; only the
# implementer (`apply-loop`) calls the implementer-side functions (reply,
# resolve).
#
# All GitHub access goes through the `gh` CLI so the host is swappable
# and the functions are testable by injecting a fake `gh` on PATH.

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/extractors.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/config.sh" || return 1
# Stable fingerprint for a finding. Deliberately excludes the line
# number so the same finding survives a line-shifting diff and is not
# reposted on a later pass (PRD #12, D6). Inputs are the file path, a
# stable code anchor (symbol name or normalised snippet — never a line
# number), and the finding message.
fingerprint() {
  local path="$1" anchor="$2" message="$3"
  printf '%s\x1f%s\x1f%s' "$path" "$anchor" "$message" \
    | sha256sum | cut -c1-12
}

# Site and anchor for a finding that spans several places. Each argument is
# <path>:<line>:<symbol>. Prints <path>\t<line>\t<anchor>: the first site by
# path then line (where to post the thread), and the sorted, deduplicated
# symbols joined by commas. Lines choose the site only; the anchor holds none.
#   cross_anchor <path>:<line>:<symbol>...
cross_anchor() {
  local first anchor
  first=$(printf '%s\n' "$@" | LC_ALL=C sort -t: -k1,1 -k2,2n | head -1)
  anchor=$(printf '%s\n' "$@" | cut -d: -f3- | LC_ALL=C sort -u | paste -sd, -)
  printf '%s\t%s\t%s\n' "${first%%:*}" "$(cut -d: -f2 <<<"$first")" "$anchor"
}

# Resolve the target PR to a NUMBER. An explicit arg (number or URL);
# empty falls back to the current branch's PR.
#
# Always a number, never whatever the caller typed. Downstream the value
# is a GraphQL `Int!` and a path component of `refs/pull/<n>/head`, so a
# URL passed through verbatim would produce an invalid integer and the
# nonsense ref `refs/pull/https://github.com/o/r/pull/77/head`. A URL is
# advertised in both skill contracts, so it has to actually work.
#
# A numeric arg is taken as given — the common path costs no round trip.
# Anything else is handed to the host to resolve, rather than being
# pattern-matched here: `gh` already knows every form it accepts, and a
# reference it cannot resolve is an error worth failing on before the
# loop starts writing to a PR that may not be the intended one.
resolve_pr() {
  local arg="${1:-}" num
  if [ -z "$arg" ]; then
    gh pr view --json number -q .number
    return
  fi
  case "$arg" in
    *[!0-9]*) num=$(gh pr view "$arg" --json number -q .number) || return 1 ;;
    *)        num="$arg" ;;
  esac
  [ -n "$num" ] || { printf 'PR: could not resolve %s to a PR number\n' "$arg" >&2; return 1; }
  printf '%s\n' "$num"
}

# The issues a PR closes, one per line, via GitHub's own link resolution
# rather than a regex over the body: `closingIssuesReferences` already
# understands every closing keyword and the qualified `owner/repo#123` form.
# None, or a failed lookup, fails loudly. Internal helper.
_closing_issues() {
  local pr="$1" nums
  nums=$(gh pr view "$pr" --json closingIssuesReferences \
    -q '.closingIssuesReferences[].number') || return 1
  nums=$(grep '^[0-9][0-9]*$' <<<"$nums")
  [ -n "$nums" ] || {
    printf 'BLOCKED: PR #%s closes no issue — add "Closes #<n>" to its body\n' "$pr" >&2
    return 1
  }
  printf '%s\n' "$nums"
}

# The one issue a PR closes. Several are an error, not a coin flip, so the
# caller routes heavy instead of writing to the wrong issue.
resolve_issue() {
  local pr="$1" nums
  nums=$(_closing_issues "$pr") || return 1
  if [ "$(grep -c . <<<"$nums")" -gt 1 ]; then
    printf 'BLOCKED: PR #%s closes several issues (%s) — pass the target explicitly\n' \
      "$pr" "$(printf '%s' "$nums" | tr '\n' ' ')" >&2
    return 1
  fi
  printf '%s\n' "$nums"
}

# An issue's mode (prd | bug-brief | slice) and parent, space-separated.
# A PRD or bug-brief is its own parent; a slice's parent is its `prd_ref`
# (`-` when it has none). A slice whose GitHub sub-issue parent and
# `prd_ref` name different parents is refused. Internal helper.
_issue_mode_parent() {
  local n="$1" body TYPE MODE SLICE_TYPE parent sub
  body=$(gh api "repos/{owner}/{repo}/issues/$n" -q .body) || return 1
  TYPE=$(get_fm type /dev/stdin <<<"$body")
  parse_type || return 1
  case "$MODE" in
    slice) parent=$(get_fm prd_ref /dev/stdin <<<"$body")
           sub=$(gh api "repos/{owner}/{repo}/issues/$n" -q '.parent_issue_url // ""') || return 1
           sub=${sub##*/}
           if [ -n "$parent" ] && [ -n "$sub" ] && [ "$sub" != "$parent" ]; then
             printf 'BLOCKED: issue #%s is a sub-issue of #%s, but its prd_ref names #%s\n' \
               "$n" "$sub" "$parent" >&2
             return 1
           fi ;;
    *)     parent="$n" ;;
  esac
  printf '%s %s\n' "$MODE" "${parent:--}"
}

# The one parent of the issues a PR closes (`-` for a lone issue without
# one). Several issues of different parents, or without one, are refused.
#   _shared_parent <pr> <issue>...
_shared_parent() {
  local pr="$1" n mp pars="" pairs="" parent; shift
  for n in "$@"; do
    mp=$(_issue_mode_parent "$n") || return 1
    pars="$pars${mp#* }"$'\n'
    pairs="$pairs #$n→${mp#* }"
  done
  parent=$(printf '%s' "$pars" | sort -u)
  if [ $# -gt 1 ] && { [ "$(printf '%s\n' "$parent" | wc -l)" -gt 1 ] || [ "$parent" = "-" ]; }; then
    printf 'BLOCKED: PR #%s closes issues of different parents (issue→parent:%s)\n' \
      "$pr" "$pairs" >&2
    return 1
  fi
  printf '%s\n' "$parent"
}

# The PR's one context, {pr, base, head, target, mode, parent, in_scope,
# slices}, per ../references/pr-conversation-loop.md#pr-context.
#   pr_context <pr>
pr_context() {
  local pr="$1" nums count base head target mode parent mp slices="[]"
  nums=$(_closing_issues "$pr") || return 1
  count=$(grep -c . <<<"$nums")
  parent=$(_shared_parent "$pr" $nums) || return 1
  target=$parent; [ "$count" -gt 1 ] || target=$nums
  mp=$(_issue_mode_parent "$target") || return 1
  # The mode is the PR's; an explicit target only picks the issue context.
  mode=${mp% *}
  # A PR that closes a bug brief alone is its cleanup PR: the brief had two
  # or more slices and a capstone, so the PR is reviewed and applied as a
  # PRD's cleanup PR, not as slice mode on children it does not close.
  [ "$count" -eq 1 ] && [ "$mode" = bug-brief ] && mode=prd
  [ "$parent" = "-" ] && parent=""
  if [ -n "${STENSWF_LOOP_TARGET:-}" ]; then
    if ! printf '%s\n' $nums $parent | grep -x -- "$STENSWF_LOOP_TARGET" >/dev/null; then
      printf 'STENSWF_LOOP_TARGET=%s is not a target of PR #%s; allowed: %s\n' \
        "$STENSWF_LOOP_TARGET" "$pr" "$(printf '%s ' $nums $parent | sed 's/ $//')" >&2
      return 1
    fi
    target=$STENSWF_LOOP_TARGET
  fi
  read -r base head < <(gh pr view "$pr" --json baseRefOid,headRefOid \
    -q '.baseRefOid + " " + .headRefOid')
  if [ -n "$parent" ]; then
    slices=$(gh api --paginate "repos/{owner}/{repo}/issues/$parent/sub_issues" \
      --jq '.[] | {number, state, reason: .state_reason}') || return 1
    slices=$(jq -sc --argjson scope "$(printf '%s\n' $nums | jq -sc .)" '
          if . == [] then null else map({number, status: (
            if .state == "closed" then
              (if .reason == "not_planned" then "abandoned" else "delivered" end)
            elif (.number as $n | $scope | index($n)) then "proposed"
            else "not-in-pr" end)}) end' <<<"$slices") || return 1
  fi
  jq -nc --argjson pr "$pr" --arg base "$base" --arg head "$head" \
    --argjson target "$target" --arg mode "$mode" --arg parent "$parent" \
    --argjson scope "$(printf '%s\n' $nums | jq -sc .)" --argjson slices "$slices" \
    '{pr: $pr, base: $base, head: $head, target: $target, mode: $mode,
      parent: ($parent | if . == "" then null else tonumber end),
      in_scope: $scope, slices: $slices}'
}

# The branch and PR a slice ships on with prScope=prd, {prd, branch, pr,
# closes}, per ../references/pr-ci-merge.md#prd-scope; nothing without a prd_ref.
# Every read is captured before it is parsed: piped straight into a parser,
# a failed read would leave an empty value and, without pipefail, no error.
#   prd_target <slice>
prd_target() {
  local n="$1" body title prd cur base def prs cands pr="" head="" have="" subs left br="" k=2 closes rc
  body=$(gh api "repos/{owner}/{repo}/issues/$n" -q .body) || return 1
  prd=$(get_fm prd_ref /dev/stdin <<<"$body")
  [ -n "$prd" ] || return 0
  _issue_mode_parent "$n" >/dev/null || return 1
  cur=$(git branch --show-current)
  if [[ "$cur" =~ ^impl/([0-9]+)- ]] && [ "${BASH_REMATCH[1]}" != "$prd" ]; then
    printf 'BLOCKED: slice #%s belongs to PRD #%s, but %s belongs to PRD #%s\n' \
      "$n" "$prd" "$cur" "${BASH_REMATCH[1]}" >&2
    return 1
  fi
  title=$(gh api "repos/{owner}/{repo}/issues/$prd" -q .title) || return 1
  base="impl/$prd-$(bash "$(dirname -- "${BASH_SOURCE[0]}")/branch-slug.sh" <<<"$title")" || return 1
  subs=$(_sub_issues "$prd") || return 1
  def=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name) || return 1
  prs=$(gh pr list --state open --limit 200 \
    --json number,headRefName,baseRefName,closingIssuesReferences) || return 1
  # A candidate is an impl/<PRD>-* PR into the default branch that closes the
  # PRD or one of its slices.
  cands=$(jq -r --arg p "impl/$prd-" --arg default_branch "$def" \
    --argjson own "$( { awk '{ print $1 }' <<<"$subs"; echo "$prd"; } | jq -s 'map(select(. != null))')" '
    .[] | select((.headRefName | startswith($p)) and .baseRefName == $default_branch
      and any(.closingIssuesReferences[].number; . as $x | $own | index($x)))
    | "\(.number) \(.headRefName) \([.closingIssuesReferences[].number] | join(","))"' <<<"$prs") || return 1
  if [ "$(grep -c . <<<"$cands")" -gt 1 ]; then
    printf 'BLOCKED: PRD #%s has several open PRs (%s); close all but one\n' \
      "$prd" "$(cut -d' ' -f1 <<<"$cands" | sed 's/^/#/' | paste -sd' ' -)" >&2
    return 1
  fi
  read -r pr head have <<<"$cands"; have=${have//,/ }
  left=$(awk '$2 == "open" { print $1 }' <<<"$subs" | grep -vxF -f <(printf '%s\n' "$n" $have))
  # No sub-issues means the slices are unknown: never close the PRD then.
  closes="$n"; [ -n "$left" ] || [ -z "$subs" ] || closes="$n $prd"
  printf '%s\n' $have | grep -x -- "$n" >/dev/null && closes=""
  if [ -n "$pr" ]; then
    br=$head
    if [ "$(printf '%s\n' $have $closes | grep -c .)" -gt 10 ]; then
      printf 'BLOCKED: PR #%s already closes %s issues; GitHub links at most ten — merge it, then the next slice opens the next free %s-<k>\n' \
        "$pr" "$(printf '%s\n' $have | grep -c .)" "$base" >&2
      return 1
    fi
    _shared_parent "$pr" $have "$n" >/dev/null || return 1
  else
    # Reuse the checked-out PRD branch unless its PR merged; otherwise take the
    # first name neither on origin nor the head of a merged PR.
    if [[ "$cur" == impl/"$prd"-* ]]; then
      _head_merged "$cur"; rc=$?; [ "$rc" -ne 2 ] || return 1; [ "$rc" -eq 0 ] || br=$cur
    fi
    if [ -z "$br" ]; then
      br=$base
      while :; do
        git ls-remote --exit-code --heads origin "$br" >/dev/null; rc=$?
        [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ] || return 1
        if [ "$rc" -eq 2 ]; then _head_merged "$br"; rc=$?; [ "$rc" -ne 2 ] || return 1; [ "$rc" -eq 0 ] || break; fi
        br="$base-$k"; k=$((k + 1))
      done
    fi
  fi
  jq -nc --argjson prd "$prd" --arg br "$br" --arg pr "$pr" --arg c "$closes" \
    '{prd: $prd, branch: $br, pr: ($pr | if . == "" then null else tonumber end),
      closes: ($c | split(" ") | map(select(. != "") | tonumber))}'
}

# A parent's sub-issues, every page, one "<number> <state>" per line.
# Internal helper.
_sub_issues() {
  gh api --paginate "repos/{owner}/{repo}/issues/$1/sub_issues" \
    --jq '.[] | "\(.number) \(.state)"'
}

# last_slice_hint <prd> <slice> [<pr>]: print the capstone-review prompt when
# no open sub-issue of <prd> is left outside the PR's closing references (PR
# default: the current branch's), per ../references/pr-ci-merge.md#last-slice-of-a-prd.
# A slice left prints nothing. A PR whose closing references include <prd>
# delivers the PRD (PRD scope): no capstone, so nothing is printed. Membership
# must be known: a failed lookup, a PRD without sub-issues or a <slice> missing
# from them prints a diagnostic on stderr instead, and returns 1. No PRD (empty
# or null), nothing to check.
last_slice_hint() {
  local prd=$1 slice=$2 pr=${3:-} subs in left url
  case $prd in ''|null) return 0 ;; esac
  in=$(gh pr view ${pr:+"$pr"} --json closingIssuesReferences -q '.closingIssuesReferences[].number') \
    || { _slices_unknown "$prd" "the PR's closing references could not be read"; return 1; }
  ! grep -qxF -- "$prd" <<<"$in" || return 0
  subs=$(_sub_issues "$prd") || { _slices_unknown "$prd" "its sub-issues could not be read"; return 1; }
  [ -n "$subs" ] || { _slices_unknown "$prd" "it has no sub-issues"; return 1; }
  awk '{ print $1 }' <<<"$subs" | grep -x -- "$slice" >/dev/null \
    || { _slices_unknown "$prd" "slice #$slice is not among its sub-issues"; return 1; }
  left=$(awk '$2 == "open" { print $1 }' <<<"$subs" | grep -vxF -f <(printf '%s\n' $in))
  [ -z "$left" ] || return 0
  url=$(gh pr view ${pr:+"$pr"} --json url -q .url) || url="the PR"
  printf 'PRD #%s has no slice left to ship. Once %s is merged, run /stenswf:review %s.\n' "$prd" "$url" "$prd"
}

_slices_unknown() {
  printf 'PRD #%s: cannot tell whether a slice is left (%s); not prompting its review. Run /stenswf:review %s once every slice has shipped.\n' \
    "$1" "$2" "$1" >&2
}

# Whether a merged PR has <branch> as its head: 0 yes, 1 no, 2 lookup failed.
_head_merged() {
  local c
  c=$(gh pr list --state merged --head "$1" --json number -q length) || return 2
  [ "${c:-0}" -gt 0 ]
}

# Upsert a slice's `## Evidence — #<slice>` section (when <evidence> is
# non-empty) and append each missing `Closes #<n>` line to an open PR's body,
# in one edit. The section sits between `<!-- stenswf:evidence:<slice>:start -->`
# and `…:end -->` markers, so evidence may hold `##` headings, and the marked
# block is replaced in place on retry; a start without an end is refused. A failed or empty body read aborts
# before any edit, so the shared body is never rebuilt from nothing. Evidence
# over visual-pr's cap is refused before the body is read
# (../references/pr-ci-merge.md#pr-body-budget).
#   prd_pr_close <pr> <slice> <evidence-file> <issue>...
prd_pr_close() {
  local pr="$1" slice="$2" ev="$3" f body new n; shift 3
  [ $# -gt 0 ] || [ -s "$ev" ] || return 0
  if [ -s "$ev" ]; then
    bash "$(dirname -- "${BASH_SOURCE[0]}")/../skills/visual-pr/scripts/pr-body.sh" check evidence "$ev" || return 1
  fi
  body=$(gh pr view "$pr" --json body -q .body) || return 1
  [ -n "$body" ] || { printf 'BLOCKED: PR #%s body read empty; not editing it\n' "$pr" >&2; return 1; }
  new=$body
  if [ -s "$ev" ]; then
    new=$(awk -v h="## Evidence — #$slice" -v ev="$ev" \
      -v s="<!-- stenswf:evidence:$slice:start -->" -v e="<!-- stenswf:evidence:$slice:end -->" '
      function evidence(  l) { print s; print h; print ""; while ((getline l < ev) > 0) print l; print e }
      skip { if ($0 == e) skip = 0; next }
      $0 == s && !done { evidence(); skip = done = 1; next }
      { print }
      END {
        if (skip) { print "BLOCKED: " s " has no end marker; not editing the PR" > "/dev/stderr"; exit 1 }
        if (!done) { print ""; evidence() } }' <<<"$body") || return 1
  fi
  for n in "$@"; do grep -qxF "Closes #$n" <<<"$new" || new="$new"$'\n'"Closes #$n"; done
  [ "$new" != "$body" ] || return 0
  f=$(mktemp)
  printf '%s\n' "$new" > "$f"
  gh pr edit "$pr" --body-file "$f"; local rc=$?
  rm -f "$f"; return $rc
}

# The PRD-scope procedure of ../references/pr-ci-merge.md#prd-scope, one
# function per step. <target> is prd_scope's JSON.
#
# prd_scope <slice>: prd_target with prScope=prd; nothing in slice scope.
# Idempotent, so a later step re-runs it instead of keeping state.
prd_scope() {
  local s
  s=$(stenswf_config prScope) || return 1
  [ "$s" != prd ] || prd_target "$1"
}

# blockers_unmet <slice> <blocker>...: print each blocker not yet met. A
# blocker is met when closed as completed or, with prScope=prd, closed by the
# open PR of the slice's PRD (prd_scope already checks it shares the parent).
blockers_unmet() {
  local n=$1 t pr in="" b st; shift
  [ $# -gt 0 ] || return 0
  t=$(prd_scope "$n") || return 1
  pr=$(jq -r '.pr // empty' <<<"${t:-null}") || return 1
  [ -z "$pr" ] || in=$(_closing_issues "$pr") || return 1
  for b; do
    st=$(gh api "repos/{owner}/{repo}/issues/$b" -q '.state + ":" + (.state_reason // "")') || return 1
    [ "$st" = closed:completed ] || grep -qx -- "$b" <<<"$in" || printf '%s\n' "$b"
  done
}

# prd_checkout <target> <default>: check out the target's branch,
# fast-forwarded to origin when it is there, else a local one, else a new
# branch from origin/<default>.
prd_checkout() {
  local br
  br=$(jq -r .branch <<<"$1") || return 1
  git fetch origin "$2"; git fetch origin "$br" 2>/dev/null || true
  if git rev-parse -q --verify "origin/$br" >/dev/null; then
    git checkout "$br" && git merge --ff-only "origin/$br"
  else
    git checkout "$br" 2>/dev/null || git checkout -b "$br" "origin/$2"
  fi
}

# prd_push <target> <slice> <evidence-file> [<run>]: with an open PR, push the
# branch, add the slice's evidence and closing lines (prd_pr_close), both as
# the run's effects (run-record.sh run_effect), and print the PR's URL, and
# only it: git and gh output goes to stderr. Without one, print nothing: the
# caller opens the PR.
prd_push() {
  local pr eff
  eff="$(dirname -- "${BASH_SOURCE[0]}")/run-record.sh"
  pr=$(jq -r '.pr // empty' <<<"$1") || return 1
  [ -n "$pr" ] || return 0
  bash "$eff" run_effect "${4:--}" push "$(git branch --show-current)" >&2 || return 1
  # shellcheck disable=SC2046  # one argument per closing issue
  bash "$eff" run_effect "${4:--}" prd_pr_close "$pr" "$2" "$3" $(jq -r '.closes[]' <<<"$1") >&2 || return 1
  gh pr view "$pr" --json url -q .url
}

# prd_waits <target>: 0 when the current branch's PR waits for merge, because
# it closes the PRD or ten issues; any other slice's PR does not.
prd_waits() {
  local prd n
  prd=$(jq -r .prd <<<"$1") || return 1
  n=$(gh pr view --json closingIssuesReferences -q '.closingIssuesReferences[].number') || return 1
  [ "$(grep -c . <<<"$n")" -ge 10 ] || grep -qx -- "$prd" <<<"$n"
}

# Guard the sole-writer rule at the filesystem level: refuse to act when
# the working tree is not on the PR's head branch, so a mis-targeted
# session fails here instead of committing fixes to the wrong branch.
assert_pr_branch() {
  local pr="$1" want have
  want=$(gh pr view "$pr" --json headRefName -q .headRefName)
  have=$(git rev-parse --abbrev-ref HEAD)
  if [ -n "$want" ] && [ "$want" = "$have" ]; then
    return 0
  fi
  printf 'BLOCKED: on branch %s but PR #%s targets %s — check out the PR branch first\n' \
    "$have" "$pr" "$want" >&2
  return 1
}

# What an interrupted applier may have left in the working tree, in git's
# own short format: staged and unstaged columns, `??` for untracked, both
# paths of a rename. The git-excluded `.stenswf/` never shows. Prints
# nothing on a clean tree and fails when git cannot read it.
#   leftover_changes
leftover_changes() { git status --porcelain=v1 --untracked-files=all; }

# Repository owner and name, space-separated. Internal helper.
_owner_repo() {
  gh repo view --json owner,name -q '.owner.login + " " + .name'
}

# The pull request's GraphQL node id. Internal helper.
_pr_node_id() {
  gh pr view "$1" --json id -q .id
}

# The review-thread query. Two aliased comment connections, because the
# two markers live at opposite ends of a thread: the fingerprint is on the
# root comment, while the `stenswf-left-open` disposition arrives as a
# later reply. Fetching only the root (as this query once did) makes a
# left-open thread indistinguishable from an unhandled one, and the loops
# then cannot converge from PR state alone. Each comment's review state
# shows a pending draft, which only the calling account can see.
_THREADS_QUERY='query($owner:String!,$name:String!,$pr:Int!,$cursor:String){repository(owner:$owner,name:$name){pullRequest(number:$pr){reviewThreads(first:50,after:$cursor){pageInfo{hasNextPage endCursor}nodes{id isResolved root:comments(first:1){nodes{author{login} body pullRequestReview{state}}} recent:comments(last:100){totalCount nodes{body pullRequestReview{state}}}}}}}}'

# The three disposition markers a thread can carry in its replies; the
# LATEST one decides the disposition. `left-open` is the implementer's
# verdict, `reraise` the reviewer's dispute of it, and `delib` the
# implementer taking that dispute into a peer deliberation.
_MARKER_RE='<!-- stenswf-(left-open|reraise|delib):'

# jq prelude: `disposition` maps a row's `resolved` + `marker` onto the
# contract's four values. `disputed` is not handled — it blocks
# convergence until a deliberation, a human, or a new disposition settles it.
_DISPOSITION_JQ='def disposition: .disposition = (
    if .resolved then "resolved"
    elif .marker == "left-open" then "left-open"
    elif .marker == "reraise" or .marker == "delib" then "disputed"
    else "none" end);
'

# Every comment on ONE thread, paginated. Only reached for a thread
# deeper than a single comment page — see `_threads_json`.
_THREAD_COMMENTS_QUERY='query($id:ID!,$cursor:String){node(id:$id){... on PullRequestReviewThread{comments(first:100,after:$cursor){pageInfo{hasNextPage endCursor}nodes{body}}}}}'

_thread_reply_bodies() {
  local tid="$1" cursor="" page has_next
  while :; do
    if [ -z "$cursor" ]; then
      page=$(gh api graphql -f query="$_THREAD_COMMENTS_QUERY" \
        -f id="$tid" -F cursor=null) || return 1
    else
      page=$(gh api graphql -f query="$_THREAD_COMMENTS_QUERY" \
        -f id="$tid" -f cursor="$cursor") || return 1
    fi
    printf '%s' "$page" | jq -r '.data.node.comments.nodes[].body'
    has_next=$(printf '%s' "$page" | jq -r '.data.node.comments.pageInfo.hasNextPage')
    [ "$has_next" = "true" ] || break
    cursor=$(printf '%s' "$page" | jq -r '.data.node.comments.pageInfo.endCursor')
  done
}

# Every review thread on a PR as one compact JSON object per line:
#   {id, resolved, author, fp, marker, disposition, replies, total, body}
# `marker` is the kind of the thread's LATEST stenswf marker (`left-open`,
# `reraise`, `delib`, or empty), and `disposition` follows from it:
# resolved | left-open | disputed | none — the "handled" test from the
# contract, computed once here so no caller re-derives it.
#
# Pages until `hasNextPage` is false: a PR that accumulates more than one
# page of threads must not silently truncate, or the loops report false
# convergence over the threads they never saw.
_threads_json() {
  local pr="$1" owner name cursor="" page has_next rows bodies deep tid obj
  read -r owner name < <(_owner_repo)
  while :; do
    if [ -z "$cursor" ]; then
      page=$(gh api graphql -f query="$_THREADS_QUERY" \
        -F owner="$owner" -F name="$name" -F pr="$pr" -F cursor=null) || return 1
    else
      page=$(gh api graphql -f query="$_THREADS_QUERY" \
        -F owner="$owner" -F name="$name" -F pr="$pr" -f cursor="$cursor") || return 1
    fi
    # One compact JSON object per line (NDJSON), not a TSV row wrapping the
    # object in a JSON *string*. `tojson | @tsv` double-escaped a body's
    # backslashes (a literal `"` became `\\"`), so any thread quoting HTML
    # or code corrupted the whole listing (#17). The consumers all re-parse
    # each line as JSON, so NDJSON needs no unwrapping.
    rows=$(printf '%s' "$page" | jq -c --arg re "$_MARKER_RE" "$_DISPOSITION_JQ"'
      .data.repository.pullRequest.reviewThreads.nodes[]
      | (.root.nodes[0].body // "")            as $root
      | ([$root | scan("<!-- stenswf-fp: ([0-9a-f]+) -->")] | flatten | first // "") as $fp
      | ([.recent.nodes[]? | (.body // "") | scan($re) | .[0]] | last // "") as $marker
      | {
          id,
          resolved: .isResolved,
          author: (.root.nodes[0].author.login // "unknown"),
          fp: $fp,
          marker: $marker,
          replies: (.recent.nodes | length),
          total: (.recent.totalCount // 0),
          pending: ([.root.nodes[]?, .recent.nodes[]?] | any(.pullRequestReview.state? == "PENDING")),
          body: $root
        } | disposition') || return 1

    # A comment in a pending review is a draft only this account sees. Used
    # for dedup, clearing or convergence, it would pass for a posted finding
    # (#43). Stop; submitting or discarding the draft is the owner's call.
    tid=$(printf '%s\n' "$rows" | jq -r 'select(.pending) | .id' | head -n 1)
    [ -z "$tid" ] || {
      printf 'PENDING_REVIEW: PR %s has an unsubmitted review of this account (thread %s); only this account can see it. Submit or discard that review on the PR, then rerun.\n' "$pr" "$tid" >&2
      return 1; }

    # Read from a here-doc, not a pipe: a `while` fed by a pipeline runs in
    # a subshell, and a failure to page a thread's comments could not then
    # abort the listing — it would surface as a thread whose disposition
    # silently reads `none`, which is to say a handled thread reported as
    # unhandled. Same reason the marker test consumes the whole result
    # first instead of `grep -q`, whose early exit closes the pipe under
    # the writer and makes `gh` spray broken-pipe errors.
    #
    # `deep` is derived from the row itself — the object already carries
    # `total` and `replies`. The newest page holds the latest marker
    # whenever it holds any, so only a thread deeper than one page with no
    # marker in it may be hiding one, and only such a thread should pay
    # for a second round trip.
    while IFS= read -r obj; do
      [ -n "$obj" ] || continue
      deep=$(printf '%s' "$obj" \
        | jq -r 'if .marker == "" and .total > .replies then "1" else "0" end')
      if [ "$deep" = "1" ]; then
        tid=$(printf '%s' "$obj" | jq -r '.id')
        bodies=$(_thread_reply_bodies "$tid") || {
          printf 'THREAD_COMMENTS: could not page comments for %s\n' "$tid" >&2
          return 1
        }
        obj=$(printf '%s' "$obj" | jq -c --arg b "$bodies" --arg re "$_MARKER_RE" \
          "$_DISPOSITION_JQ"'.marker = ([$b | scan($re) | .[0]] | last // "") | disposition')
      fi
      printf '%s\n' "$obj"
    done <<EOF
$rows
EOF
    has_next=$(printf '%s' "$page" \
      | jq -r '.data.repository.pullRequest.reviewThreads.pageInfo.hasNextPage')
    [ "$has_next" = "true" ] || break
    cursor=$(printf '%s' "$page" \
      | jq -r '.data.repository.pullRequest.reviewThreads.pageInfo.endCursor')
  done
}

# The threads that pass the jq condition <cond>, as thread TSV rows.
# Internal helper.
#   _thread_rows <pr> <cond>
_thread_rows() {
  local j; j=$(_threads_json "$1") || return 1
  printf '%s\n' "$j" | jq -r "select($2)"' | [.id, (.resolved | tostring), .author,
                               .disposition, .fp, (.body | gsub("\n"; " "))]
                              | @tsv'
}

# Every review thread — resolved ones included — as TSV:
#   <node-id>\t<isResolved>\t<author>\t<disposition>\t<fingerprint>\t<first-comment-body>
list_threads() { _thread_rows "$1" true; }

# The same TSV restricted to open (unresolved) threads.
list_open_threads() { _thread_rows "$1" '.resolved == false'; }

# Open threads with no disposition marker (`none`) — the implementer's
# first-pass work list. Disputed threads are not in it.
list_unmarked_threads() { _thread_rows "$1" '.disposition == "none"'; }

# Threads the implementer left open (disposition `left-open`) that carry a
# fingerprint — the ones the reviewer may re-raise.
list_left_open_threads() { _thread_rows "$1" '.disposition == "left-open" and .fp != ""'; }

# Every fingerprint present on the PR, one per line, **including resolved
# threads**. This is the reviewer's dedup set: a finding the implementer
# already fixed and resolved must still suppress a repost, so this
# deliberately does not filter on `isResolved`.
list_fingerprints() {
  local j; j=$(_threads_json "$1") || return 1
  printf '%s\n' "$j" | jq -r 'select(.fp != "") | .fp'
}

# Node ids of open threads whose latest marker is the reviewer's
# `stenswf-reraise` — a left-open disposition the reviewer explicitly
# disputed and no deliberation has taken up yet. One of the two triggers
# for a peer deliberation (../references/deliberation-loop.md).
#
# An explicit marker, not "any later comment": a "thanks", a human aside or
# the implementer's own clarification is not a dispute. Derived from
# GitHub, never from the disposable loop-state cache.
#   list_reraised <pr>
list_reraised() {
  local j; j=$(_threads_json "$1") || return 1
  printf '%s\n' "$j" | jq -r 'select(.resolved == false and .marker == "reraise") | .id'
}

# Queue one finding for the pass's review: append a JSON line to <queue>,
# with the fingerprint marker appended to the body for later dedup. Posts
# nothing; `post_findings` sends the whole queue. Non-zero when the append
# fails, so a caller never loses a finding silently.
#   queue_finding <queue> <path> <line> <fingerprint> <body>
queue_finding() {
  local queue="$1" path="$2" line="$3" fp="$4" body="$5" rec
  rec=$(jq -nc --arg path "$path" --argjson line "$line" --arg fp "$fp" --arg body "$body

<!-- stenswf-fp: $fp -->" '{path: $path, line: $line, fp: $fp, body: $body}') \
    && printf '%s\n' "$rec" >> "$queue" \
    || { echo "queue_finding: could not queue $fp in $queue" >&2; return 1; }
}

# Post the queued findings as ONE review submitted with event COMMENT
# (../references/pr-conversation-loop.md#thread-schema). A fingerprint queued
# twice is posted once. An empty queue posts nothing; a missing one is an
# error, since it means the pass lost its findings.
#
# Prints each posted fingerprint once it reads back from the PR. Non-zero
# when GitHub rejects the review, when it is not submitted with every
# thread, or when a fingerprint does not read back: a caller must never
# treat a finding as posted when no visible thread carries it.
#   post_findings <pr> <queue>
post_findings() {
  local pr="$1" queue="$2" uniq n pr_id out st count seen fp
  [ -f "$queue" ] || { echo "post_findings: no findings queue at $queue" >&2; return 1; }
  uniq=$(jq -sc 'reduce .[] as $f ([]; if any(.[]; .fp == $f.fp) then . else . + [$f] end)' "$queue") \
    || { echo "post_findings: unreadable findings queue $queue" >&2; return 1; }
  n=$(jq length <<<"$uniq")
  [ "$n" -gt 0 ] || return 0
  pr_id=$(_pr_node_id "$pr") && [ -n "$pr_id" ] \
    || { echo "post_findings: no node id for PR $pr" >&2; return 1; }
  out=$(jq -c --arg prId "$pr_id" '{
      query: "mutation($prId:ID!,$event:PullRequestReviewEvent!,$body:String!,$threads:[DraftPullRequestReviewThread!]!){addPullRequestReview(input:{pullRequestId:$prId,event:$event,body:$body,threads:$threads}){pullRequestReview{id state comments(first:1){totalCount}}}}",
      variables: {prId: $prId, event: "COMMENT", body: "review-loop: new findings on this pass.",
                  threads: map({path, line, side: "RIGHT", body})}}' <<<"$uniq" \
    | gh api graphql --input -) \
    || { echo "post_findings: GitHub rejected the review; none of its $n threads were posted" >&2; return 1; }
  st=$(printf '%s' "$out" | jq -r '.data.addPullRequestReview.pullRequestReview.state // empty' 2>/dev/null)
  count=$(printf '%s' "$out" | jq -r '.data.addPullRequestReview.pullRequestReview.comments.totalCount // 0' 2>/dev/null)
  [ "$st" = COMMENTED ] && [ "$count" = "$n" ] || {
    echo "post_findings: review not submitted (state ${st:-none}, $count of $n threads); only its author may see it" >&2
    return 1; }
  seen=$(list_fingerprints "$pr") || { echo "post_findings: posted, but could not read the threads back" >&2; return 1; }
  for fp in $(jq -r '.[].fp' <<<"$uniq"); do
    grep -qx -- "$fp" <<<"$seen" || { echo "post_findings: $fp is not visible on the PR" >&2; return 1; }
  done
  jq -r '.[].fp' <<<"$uniq"
}

# Dispute a left-open disposition: reply with the evidence the implementer's
# reason misses, ending in a `<!-- stenswf-reraise: <fp> -->` marker. The
# reviewer's only reply, and only for a thread whose latest marker is
# `left-open`; the thread then reads `disputed` until it is settled.
#   reraise_thread <thread-id> <fingerprint> <body>
reraise_thread() {
  add_reply "$1" "$3

<!-- stenswf-reraise: $2 -->"
}

# Submit a PR approval — the cross-harness "nothing more to say" signal
# (PRD #12, D5). Optional review body.
submit_approval() {
  local pr="$1" body="${2:-}"
  if [ -n "$body" ]; then
    gh pr review "$pr" --approve --body "$body"
  else
    gh pr review "$pr" --approve
  fi
}

# Report the PR's review decision (APPROVED | CHANGES_REQUESTED |
# REVIEW_REQUIRED | empty).
read_review_decision() {
  gh pr view "$1" --json reviewDecision -q .reviewDecision
}

# Can the current `gh` identity formally approve this PR? GitHub refuses
# an approval from the PR's own author (422), and two harnesses run by
# one person share one credential — so for the ordinary single-user setup
# the answer is no. Returns 0 when approval is possible.
assert_can_approve() {
  local pr="$1" me author
  me=$(gh api user -q .login 2>/dev/null)
  author=$(gh pr view "$pr" --json author -q .author.login)
  [ -n "$me" ] && [ -n "$author" ] && [ "$me" != "$author" ]
}

# The convergence marker, carrying the SHA it was said about.
#   _converged_marker <sha>
_converged_marker() {
  printf '<!-- stenswf-converged: %s -->' "$1"
}

# Signal "nothing more to say" (D5) by whatever means this identity has.
#
# A formal approval is preferred — it is the signal a human reviewer of
# the PR will look for. When the reviewer harness IS the PR author, that
# route is closed by GitHub, and falling back to a marker comment is what
# keeps the pair able to converge at all: without it the reviewer's stop
# condition can never be satisfied and both loops run to their cap on
# every single run.
#
# The SHA marker is posted on BOTH routes, so freshness has exactly one
# rule. Convergence is a statement about a revision, not about a PR: a
# bare marker stays true forever, and a GitHub approval survives new
# commits unless the repository happens to dismiss stale reviews. Either
# way the implementer could push a fix and then read a signal that
# predates it as approval of code no reviewer has seen.
# Pass the SHA the pass actually reviewed. Defaulting to the current head
# is only right when nothing moved during the pass; the reviewer knows what
# it read and should say so.
#
# --no-approve posts the marker alone, also for an identity that could
# approve. The reviewer uses it when claims it could not prove still need a
# human: the loop converges, the implementer reads `converged` and stops, and
# the PR stays unapproved so a person must look before merging.
#   signal_convergence [--no-approve] <pr> [body] [reviewed-sha]
signal_convergence() {
  local approve=1
  [ "${1:-}" = "--no-approve" ] && { approve=0; shift; }
  local pr="$1" body="${2:-reviewer loop: nothing more to say}" sha="${3:-}"
  [ -n "$sha" ] || sha=$(gh pr view "$pr" --json headRefOid -q .headRefOid) || return 1
  [ -n "$sha" ] || { echo "CONVERGE: no head SHA for PR $pr" >&2; return 1; }
  if [ "$approve" = 1 ] && assert_can_approve "$pr"; then
    submit_approval "$pr" "$body" || return 1
  fi
  gh pr comment "$pr" --body "$body

$(_converged_marker "$sha")"
}

# A read that gates a write. Runs <cmd...> and prints its output, retrying
# once; on a second failure it prints nothing and returns non-zero. A caller
# that piped a read straight into its formatting (`cmd | cut …`) would turn a
# failed GitHub query into an empty list, and an empty list of unverified
# claims or unhandled threads is exactly what lets the reviewer approve.
#   _read_or_fail <cmd> [args...]
_read_or_fail() {
  local out
  out=$("$@") || out=$("$@") || return 1
  printf '%s' "$out"
}

# jq: the body of each PR comment a trusted author wrote: this account (a
# loop's bot has association NONE), or an owner, member or collaborator.
# Anyone else on a public repo could forge a marker.
_TRUSTED_BODIES='.comments[]
  | select(.viewerDidAuthor or (.authorAssociation | IN("OWNER", "MEMBER", "COLLABORATOR")))
  | .body'

# Record a claim the reviewer could not prove because the environment lacks
# something (references/review-proof.md). It is not a finding, so it gets no
# thread: a plain PR comment ending in `<!-- stenswf-unverified: <fp> -->`,
# posted once while the claim is live. The PR is the record, so a later pass,
# the convergence step and a human all read it from there. Fails, posting
# nothing, when the PR's comments cannot be read.
#   note_unverified <pr> <fingerprint> <claim-line>
note_unverified() {
  local pr="$1" fp="$2" claim="$3" live
  live=$(_read_or_fail list_unverified "$pr") || return 1
  printf '%s\n' "$live" | cut -f1 | grep -xF "$fp" >/dev/null && return 0
  gh pr comment "$pr" --body "$claim

<!-- stenswf-unverified: $fp -->"
}

# A later pass proved a recorded claim: it is now a finding thread, so the
# note stops counting. Posts `<!-- stenswf-unverified-cleared: <fp> -->`
# under the same fingerprint, only while the claim is live AND a review
# thread with that fingerprint exists, so a thread GitHub rejected can never
# release the hold on approval. A no-op otherwise, so a pass may call it
# again for a thread an earlier pass posted but failed to clear. Fails,
# posting nothing, when the PR's comments or threads cannot be read.
#   clear_unverified <pr> <fingerprint>
clear_unverified() {
  local pr="$1" fp="$2" live fps
  live=$(_read_or_fail list_unverified "$pr") || return 1
  printf '%s\n' "$live" | cut -f1 | grep -xF "$fp" >/dev/null || return 0
  # Only a thread that exists on the PR may release the hold on approval.
  fps=$(_read_or_fail list_fingerprints "$pr") || return 1
  printf '%s\n' "$fps" | grep -xF "$fp" >/dev/null || return 0
  gh pr comment "$pr" --body "Proven on a later pass; now a finding thread.

<!-- stenswf-unverified-cleared: $fp -->"
}

# Print each LIVE claim in the trusted comments as `<fp>\t<claim-line>`, the
# claim being the line that starts `Unverified (environment):` before the
# marker. Live means noted, not cleared since, and its comment still exists: a human dismisses
# a claim by deleting the comment. Comments are read in order, so a claim
# noted again after clearing is live again. Non-zero when the read fails.
#   list_unverified <pr>
list_unverified() {
  local bodies
  bodies=$(gh pr view "$1" --json comments -q "$_TRUSTED_BODIES") || return 1
  printf '%s\n' "$bodies" | awk '
    /^Unverified \(environment\):/ { claim = $0 }
    match($0, /<!-- stenswf-unverified: [0-9a-f]+ -->/) {
      fp = substr($0, RSTART + 25, RLENGTH - 29)
      if (!(fp in live)) order[++n] = fp
      live[fp] = 1; text[fp] = claim; claim = ""
    }
    match($0, /<!-- stenswf-unverified-cleared: [0-9a-f]+ -->/) {
      delete live[substr($0, RSTART + 33, RLENGTH - 37)]
    }
    END { for (i = 1; i <= n; i++) if ((order[i] in live) && !(order[i] in done)) {
            done[order[i]] = 1; printf "%s\t%s\n", order[i], text[order[i]] } }'
}

# The `## Needs a human` section listing every live claim, or nothing when
# there is none. Retries a failed read once, then returns non-zero.
#   needs_a_human <pr>
needs_a_human() {
  local live
  live=$(_read_or_fail list_unverified "$1") || return 1
  [ -n "$live" ] || return 0
  printf '## Needs a human\n'
  printf '%s\n' "$live" | cut -f2- | sed 's/^/- /'
}

# The reviewer's stop decision, for a pass that raised no new finding.
# Every read it rests on is checked before anything is written:
#
#   0  converged — posted the signal for <head-sha>. With no live claim it
#      approves where this identity may; with claims it posts the marker
#      alone (`--no-approve`) and lists them under `Needs a human`.
#      Prints `approved-route` or `needs-human <n>`.
#   1  a read failed twice — posted nothing: no approval, no marker.
#   2  not converged — threads still unhandled; prints `unhandled <n>`.
#   converge_or_hold <pr> <head-sha>
converge_or_hold() {
  local pr="$1" sha="$2" threads open needs
  [ -n "$sha" ] || { echo "CONVERGE: no head SHA for PR $pr" >&2; return 1; }
  threads=$(_read_or_fail list_threads "$pr") \
    || { echo "CONVERGE: could not read the review threads of PR $pr; nothing posted" >&2; return 1; }
  open=$(printf '%s\n' "$threads" | awk -F'\t' '$4=="none" || $4=="disputed"' | grep -c .)
  [ "$open" -eq 0 ] || { printf 'unhandled %s\n' "$open"; return 2; }
  needs=$(needs_a_human "$pr") \
    || { echo "CONVERGE: could not read the unverified claims of PR $pr; nothing posted" >&2; return 1; }
  if [ -z "$needs" ]; then
    signal_convergence "$pr" "reviewer loop: nothing more to say" "$sha" >/dev/null || return 1
    printf 'approved-route\n'
  else
    signal_convergence --no-approve "$pr" "reviewer loop: nothing more to say, but not approved.

$needs" "$sha" >/dev/null || return 1
    printf 'needs-human %s\n' "$(printf '%s\n' "$needs" | grep -c '^- ')"
  fi
}

# The last line of each trusted PR comment. Non-zero when the comments
# cannot be read.
#   _trusted_last_lines <pr>
_trusted_last_lines() {
  _read_or_fail gh pr view "$1" --json comments \
    -q "$_TRUSTED_BODIES"' | sub("\\s+$"; "") | split("\n") | last // ""'
}

# SHAs of the convergence markers on the PR: each trusted comment's last
# line, exactly as signal_convergence writes it, so a quoted marker never
# counts.
#   _convergence_shas <pr>
_convergence_shas() {
  local lines
  lines=$(_trusted_last_lines "$1") || return 1
  printf '%s\n' "$lines" | sed -n 's/^<!-- stenswf-converged: \([0-9a-f]\{40\}\) -->$/\1/p'
}

# Does the PR carry the convergence marker for <sha>? The marker rides on
# both routes (see signal_convergence), so this is the one freshness test.
# Returns 0 for a marker, 1 for none, 2 when the comments cannot be read,
# so a failed read is never taken for "not converged yet".
#   _converged_on <pr> <sha>
_converged_on() {
  local shas
  shas=$(_convergence_shas "$1" 2>/dev/null) || return 2
  [ -n "$shas" ] && grep -xF -- "$2" >/dev/null <<<"$shas"
}

# Has the reviewer said "nothing more to say" ABOUT THE CURRENT HEAD?
# Prints one of:
#
#   approved   — converged, and GitHub carries a formal approval
#   converged  — converged by marker only; `reviewDecision` is unchanged
#   pending    — no convergence signal for this head
#
# Prints nothing and returns 1, naming the read on stderr, when the PR's
# head or its comments cannot be read: an unread marker is not `pending`.
#
# The two positive states are deliberately not collapsed. A marker is not
# an approval: branch protection, merge automation and a human reading the
# PR all see `REVIEW_REQUIRED`, and a loop that reported that as "approved"
# would be lying to its own end-of-session summary. Callers that only need
# "may I stop?" accept either; the summary says which one it got.
#
# The SHA gate applies to both, so a signal never outlives the revision it
# was made about.
read_convergence() {
  local pr="$1" sha rc=0
  sha=$(gh pr view "$pr" --json headRefOid -q .headRefOid) \
    || { echo "read_convergence: could not read the head of PR $pr" >&2; return 1; }
  _converged_on "$pr" "$sha" || rc=$?
  case $rc in
    1) printf 'pending\n'; return 0 ;;
    2) echo "read_convergence: could not read the comments of PR $pr" >&2; return 1 ;;
  esac
  if [ "$(read_review_decision "$pr")" = "APPROVED" ]; then
    printf 'approved\n'
  else
    printf 'converged\n'
  fi
}

# --- Review specialists: thermo, deepening, security and the review rubric -
# Each runs once per PR: recorded work is skipped, uncertain work (an
# unreadable record, an interrupted publication) is retried (#130,
# docs/stenswf/decisions/2026-12-20-review-specialists-once.md,
# 2026-12-22-security-specialist.md). The
# PR is the record, like the convergence and unverified markers, so a later
# pass, a fresh clone and a replacement worker all read it from there.
_SPECIALISTS="deepening rubric security thermo"

# The specialists marker, carrying the head SHA the pass reviewed and the
# sorted names of the specialists that ran on it.
#   _specialists_marker <sha> <name>...
_specialists_marker() {
  local sha="$1"; shift
  printf '<!-- stenswf-specialists: %s %s -->' "$sha" "$*"
}

# Record which specialists a pass ran: a plain PR comment, the visible line,
# a blank line, then `<!-- stenswf-specialists: <sha> <names> -->` as its
# last line. Posted right after post_findings succeeds, so a crash in between
# reruns the specialists once and the finding fingerprints dedup their
# threads. Posts nothing with no names. An unknown name or a SHA that is not
# a full 40-hex SHA is refused, posting nothing.
#   note_specialists <pr> <reviewed-sha> <visible-line> <name>...
note_specialists() {
  local pr="$1" sha="$2" line="$3" n names; shift 3
  [ $# -gt 0 ] || return 0
  printf '%s\n' "$sha" | grep -qxE '[0-9a-f]{40}' \
    || { printf 'SPECIALISTS: not a full head SHA: %s\n' "$sha" >&2; return 1; }
  for n in "$@"; do
    printf '%s\n' "$n" | grep -qxE 'deepening|rubric|security|thermo' \
      || { printf 'SPECIALISTS: unknown specialist %s; known: %s\n' "$n" "$_SPECIALISTS" >&2; return 1; }
  done
  names=$(printf '%s\n' "$@" | sort -u | paste -sd' ' -)
  # shellcheck disable=SC2086 # $names is a list of names
  gh pr comment "$pr" --body "$line

$(_specialists_marker "$sha" $names)"
}

# The specialists that already ran on the PR: the union of the names every
# marker lists, sorted, one per line. Only a trusted comment's last line counts,
# exactly as note_specialists writes it, so a quoted, abbreviated or
# unknown-name marker never counts. Non-zero when the comments cannot be
# read: that is not "none ran", and the caller must say so.
#   specialists_ran <pr>
specialists_ran() {
  local lines
  lines=$(_trusted_last_lines "$1") || return 1
  printf '%s\n' "$lines" \
    | sed -nE 's/^<!-- stenswf-specialists: [0-9a-f]{40}(( deepening| rubric| security| thermo)+) -->$/\1/p' \
    | tr ' ' '\n' | sed '/^$/d' | sort -u
}

# The specialists a review-loop pass runs, one per line. <ctx> is
# pr_context's JSON, <scope> review_base's `full` or `delta`. The one
# placement rule; the parent is the PRD or bug brief, its members
# delivery.sh's (sub-issues and manifest):
#
#   - A delta pass runs only security, until a marker lists it: a fix-up
#     commit can add the PR's first code. The others read a whole PR on a
#     full pass.
#   - The cleanup PR runs only security: in slice scope, a PR that closes
#     the parent alone once its members are known and none is open. The
#     capstone ran the others; apply's fixes there are new code. No known
#     member (a manifest-only slice in a fresh clone) is no cleanup PR.
#   - Thermo waits for the capstone when delivery.sh thermo_waits says so,
#     the one rule a slice review reads too.
#   - Deepening, security and the rubric are due on every other full pass.
#   - Whatever a marker on the PR lists already ran (specialists_ran).
# Skip recorded work, retry uncertain work: an unreadable record or member
# list keeps the names due and warns on stderr, returning 0.
#   specialists_due <ctx> <scope>
specialists_due() {
  local ctx="$1" scope="$2" prscope due ran pr p closes all open waits dl cleanup=""
  prscope=$(stenswf_config prScope) || return 1
  dl="$(dirname -- "${BASH_SOURCE[0]}")/delivery.sh"
  p=$(jq -r '.parent // empty' <<<"$ctx") || return 1
  closes=$(jq -r '.parent as $p | if $p != null and any(.in_scope[]; . == $p) then "yes" else "no" end' <<<"$ctx") || return 1
  if [ "$prscope" = slice ] && [ "$(jq -c '[.parent] == .in_scope' <<<"$ctx")" = true ]; then
    if all=$(bash "$dl" delivery_members "$p") && open=$(bash "$dl" delivery_members "$p" open); then
      [ -z "$all" ] || [ -n "$open" ] || cleanup=yes
    else
      printf 'specialists_due: could not read the slices of #%s; not treated as the cleanup PR\n' "$p" >&2
    fi
  fi
  due="deepening rubric security thermo"
  if [ "$scope" != full ] || [ -n "$cleanup" ]; then
    due=security
  elif ! waits=$(bash "$dl" thermo_waits "$p" "$closes"); then
    printf 'specialists_due: could not tell whether thermo waits for #%s; thermo stays due\n' "$p" >&2
  elif [ "$waits" = yes ]; then
    due="deepening rubric security"
  fi
  pr=$(jq -r .pr <<<"$ctx")
  if ! ran=$(specialists_ran "$pr"); then
    printf 'specialists_due: could not read the comments of PR %s; running every due specialist\n' "$pr" >&2
    ran=""
  fi
  printf '%s\n' $due | grep -vxF -f <(printf '%s\n' "$ran" | sed '/^$/d') || true
}

# Whether the end of a PRD or bug brief runs thermo: prints `thermo` or
# nothing, never deepening, security or the rubric (they ran per PR). The caller
# passes the PR that delivered each slice (delivery.sh's `merged_by`), as a
# number or URL; a PR given twice counts once. By evidence, never by count:
# nothing unless every PR's markers list thermo. No PR given: thermo, since
# none is known to have run it. A PR whose comments cannot be read lacks it:
# warned on stderr, still returning 0 (retry uncertain work).
#   capstone_specialists <slice-pr>...
capstone_specialists() {
  local prs pr ran
  prs=$(printf '%s\n' "$@" | sed -E '/^$/d; s#^.*/pull/([0-9]+).*$#\1#' | sort -u)
  [ -n "$prs" ] || { printf 'thermo\n'; return 0; }
  for pr in $prs; do
    if ! ran=$(specialists_ran "$pr"); then
      printf 'capstone_specialists: could not read the comments of PR %s; thermo runs\n' "$pr" >&2
      printf 'thermo\n'; return 0
    fi
    grep -qxF thermo <<<"$ran" || { printf 'thermo\n'; return 0; }
  done
}

# Fetch the PR's head from the remote and print its SHA.
#
# The loops wake on the REMOTE head moving, so a pass that then reads the
# local working tree reviews whatever was last pulled — which is exactly
# the commit the reviewer already reviewed. Fetching costs one round trip
# and makes "review the delta" mean the delta that actually exists.
# Fetched by PR ref, not by branch name. A PR opened from a fork has its
# branch on the fork, where `origin` cannot see it — and worse, an
# unrelated branch of the same name on `origin` fetches cleanly and gives
# you the wrong commit under the right name, which is a failure that looks
# like success. `refs/pull/<n>/head` names the PR itself and is identical
# for same-repo and fork PRs. (GitHub's ref shape; GitLab exposes
# `refs/merge-requests/<n>/head` — host-specific, like the CLI itself.)
#
# The fetched object is then checked against the PR's own `headRefOid`, so
# a ref that resolved to something unexpected stops the pass rather than
# seeding a review of the wrong tree.
#
# --with-base prints `<head> <base>`, the base read in the same query, so a
# pass that runs long after pr_context sees the base as it is now.
#   fetch_pr_head <pr> [--with-base]
fetch_pr_head() {
  local pr="$1" refs base oid got
  refs=$(gh pr view "$pr" --json baseRefOid,headRefOid -q '.baseRefOid + " " + .headRefOid') || return 1
  read -r base oid <<<"$refs"
  [ -n "$oid" ] || { printf 'PR_HEAD: PR %s reports no head\n' "$pr" >&2; return 1; }
  git fetch --quiet origin "refs/pull/$pr/head" || return 1
  got=$(git rev-parse FETCH_HEAD 2>/dev/null)
  if [ -n "$got" ] && [ "$got" != "$oid" ]; then
    printf 'PR_HEAD: fetched %s but PR %s reports head %s\n' "$got" "$pr" "$oid" >&2
    return 1
  fi
  if [ "${2:-}" = --with-base ]; then printf '%s %s\n' "$oid" "$base"; else printf '%s\n' "$oid"; fi
}

# Refuse to act when the working tree is behind the PR's head. The
# implementer is the sole writer, but a human can still push to the
# branch, and committing on top of a stale head is how a fix silently
# reverts someone else's.
assert_pr_synced() {
  local pr="$1" remote local_sha
  remote=$(fetch_pr_head "$pr") || return 1
  local_sha=$(git rev-parse HEAD)
  [ "$remote" = "$local_sha" ] && return 0
  printf 'BLOCKED: local HEAD %s is not the PR head %s — pull before writing\n' \
    "$local_sha" "$remote" >&2
  return 1
}

# Bring the working tree onto the PR's head, or refuse to continue.
#
# Checking once at startup only proves the tree was current THEN. The
# implementer waits between passes precisely because someone else may
# push, and `wait_for_change` reports `head-advanced` when they do — so
# every pass has to re-establish the invariant rather than inherit it.
#
# Fast-forward only. A diverged local branch means this harness and
# someone else have both committed, and choosing how those reconcile is a
# merge decision — not something a sync step should make silently on the
# way to editing code.
#
# Ahead is not diverged: commits the PR head lacks, on top of it, are kept,
# and the next push carries them — a pass's commits awaiting its end-of-pass
# push, still there after an interruption or a failed push. This relies on
# the applier being the sole git writer: a human's local commit in the same
# checkout would be pushed too.
#
# Only on the PR's head branch (assert_pr_branch): it fast-forwards whatever
# is checked out, so on another branch it would move that branch instead.
#   sync_to_pr_head <pr>
sync_to_pr_head() {
  local pr="$1" remote local_sha
  assert_pr_branch "$pr" || return 1
  remote=$(fetch_pr_head "$pr") || return 1
  local_sha=$(git rev-parse HEAD)
  [ "$remote" = "$local_sha" ] && return 0
  if git merge-base --is-ancestor "$remote" "$local_sha" 2>/dev/null; then
    printf 'ahead of PR head %s: keeping unpushed commits up to %s\n' "$remote" "$local_sha"
    return 0
  fi
  if git merge-base --is-ancestor "$local_sha" "$remote" 2>/dev/null \
     && git merge --ff-only "$remote" >/dev/null 2>&1; then
    printf 'synced %s -> %s\n' "$local_sha" "$remote"
    return 0
  fi
  printf 'BLOCKED: local HEAD %s cannot fast-forward to PR head %s — reconcile by hand\n' \
    "$local_sha" "$remote" >&2
  return 1
}

# A short hash over the thread list's shape — ids, resolution, disposition,
# and reply counts. Cheap change detector for `wait_for_change`; never
# printed on its own.
_thread_digest() {
  _threads_json "$1" \
    | jq -r '[.id, (.resolved | tostring), .disposition, (.replies | tostring)] | @tsv' \
    | sha256sum | cut -c1-16
}

# Block until the PR has something new to say, then print ONE line:
#   head-advanced <sha> | converged <sha> | threads-changed | timeout
#
# This is the implementer's wake-up. `converged` means the reviewer's
# convergence marker for `since-sha` is on the PR and a successful head read
# in the same poll shows `since-sha` is still the head. The marker is a
# plain PR comment, not a thread, so without this check an implementer
# waiting after its last push idles to the timeout every time the reviewer
# converges. A failed head read proves nothing about the head, so it never
# lets a marker through.
#
# It waits on a *condition* rather than a duration, so a pass never wakes
# to find nothing changed, and every byte it polls stays inside this
# subprocess — the caller pays one short line of context per cycle no
# matter how large the PR is.
#
# `since-sha` is the head the caller last reviewed: if HEAD has already
# moved past it the function returns at once rather than sleeping.
#   wait_for_change <pr> <since-sha> [timeout-seconds] [interval-seconds]
wait_for_change() {
  _wait_for_pr marker "$@"
}

# The reviewer's wake-up: like `wait_for_change`, but it never reports
# `converged`. A marker on the PR may come from an earlier review of the
# same head (a restart at that SHA), and a reviewer that waits only after a
# pass with findings or unhandled threads must not let it end the loop. The
# reviewer converges only through its own zero-findings, handled-thread
# check. Prints one line:
#   head-advanced <sha> | threads-changed | timeout
#   wait_for_implementer <pr> <since-sha> [timeout-seconds] [interval-seconds]
wait_for_implementer() {
  _wait_for_pr no-marker "$@"
}

#   _wait_for_pr marker|no-marker <pr> <since-sha> [timeout] [interval]
_wait_for_pr() {
  local marker="$1" pr="$2" since="$3" timeout="${4:-600}" interval="${5:-20}"
  local deadline base head digest
  deadline=$(( $(date +%s) + timeout ))
  base=$(_thread_digest "$pr")
  while :; do
    if head=$(gh pr view "$pr" --json headRefOid -q .headRefOid) && [ -n "$head" ]; then
      if [ "$head" != "$since" ]; then
        printf 'head-advanced %s\n' "$head"
        return 0
      fi
      if [ "$marker" = marker ] && _converged_on "$pr" "$since"; then
        printf 'converged %s\n' "$since"
        return 0
      fi
    fi
    digest=$(_thread_digest "$pr")
    if [ "$digest" != "$base" ]; then
      printf 'threads-changed\n'
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      printf 'timeout\n'
      return 0
    fi
    sleep "$interval"
  done
}

# jq definitions every reader of check states shares.
CI_JQ_DEFS='
  def uniq: reduce .[] as $x ([]; if index([$x]) then . else . + [$x] end);
  def failed: .state | IN("FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE");
  def pending: .state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED", "EXPECTED");'

# One read of a PR's checks, made between two reads of its head that must
# both name <sha>, so checks from a newer head never count for <sha>. Never
# watches. Prints `{"req": [...], "all": [...]}`, each a list of {name, state}
# (0), or the outcome line `ci-discarded <sha> head moved to <new>` (2) or
# `ci-unknown <sha> <reason>` (3): a failed read or a malformed check list.
#   ci_snapshot <pr> <sha>
ci_snapshot() {
  local pr="$1" sha="$2" err cur req="" all="" why=""
  err=$(mktemp) || { printf 'ci-unknown %s cannot create a temporary file\n' "$sha"; return 3; }
  cur=$(gh pr view "$pr" --json headRefOid -q .headRefOid 2>"$err") || why=$(head -n1 "$err")
  if [ -z "$why" ] && [ "$cur" = "$sha" ]; then
    req=$(gh pr checks "$pr" --required --json name,state 2>"$err") \
      || { grep -q 'no required checks' "$err" && req="[]"; } || why=$(head -n1 "$err")
    [ -n "$why" ] || all=$(gh pr checks "$pr" --json name,state 2>"$err") \
      || { grep -q 'no checks' "$err" && all="[]"; } || why=$(head -n1 "$err")
    cur=$(gh pr view "$pr" --json headRefOid -q .headRefOid 2>"$err") || why=${why:-$(head -n1 "$err")}
  fi
  rm -f "$err"
  if [ -n "$cur" ] && [ "$cur" != "$sha" ]; then
    printf 'ci-discarded %s head moved to %s\n' "$sha" "$cur"; return 2
  fi
  [ -z "$why" ] || { printf 'ci-unknown %s %s\n' "$sha" "$why"; return 3; }
  jq -nce --argjson req "$req" --argjson all "$all" '
    def checks: type == "array" and all(.[]; type == "object" and (.name | type) == "string" and (.state | type) == "string");
    if ($req | checks) and ($all | checks) then {req: $req, all: $all} else null end' 2>/dev/null \
    || { printf 'ci-unknown %s malformed check list\n' "$sha"; return 3; }
}

# Watch the converged head's required checks plus each deferred CI-only check
# named (`ciMode=final-only`), then read them once with ci_snapshot. Prints one
# line and returns its status:
# `ci-green <sha>` (0) only when every one of them concluded SUCCESS,
# `ci-failed <sha> <check>[, <check>...]` (1),
# `ci-discarded <sha> head moved to <new>` (2) when a push replaced the head
# the watch was for, `ci-unknown <sha> <reason>` (3) when the checks cannot
# be read, or `ci-unconfirmed <sha> <check>: <state>[, ...]` (4) for a check
# pending, skipped, neutral or missing, or `ci-no-checks <sha>` (5) when there is
# no required and no deferred check: nothing confirmed. Never cancels a run.
#   final_checks <pr> <sha> [<deferred-check>...]
final_checks() {
  local pr="$1" sha="$2" snap rc out; shift 2
  gh pr checks "$pr" --required --watch >/dev/null 2>&1
  [ $# -eq 0 ] || gh pr checks "$pr" --watch >/dev/null 2>&1
  snap=$(ci_snapshot "$pr" "$sha"); rc=$?
  [ "$rc" -eq 0 ] || { printf '%s\n' "$snap"; return "$rc"; }
  out=$(jq -rn --argjson s "$snap" "$CI_JQ_DEFS"'
    ($s.req + [$ARGS.positional[] as $n | [$s.all[] | select(.name == $n)]
      | if . == [] then {name: $n, state: "MISSING"} else .[] end]) as $c
    | if $c == [] then "5"
      elif any($c[]; failed) then "1 " + ([$c[] | select(failed) | .name] | uniq | join(", "))
      elif any($c[]; .state != "SUCCESS") then
        "4 " + ([$c[] | select(.state != "SUCCESS") | "\(.name): \(.state | ascii_downcase)"] | uniq | join(", "))
      else "0" end' --args "$@") || { printf 'ci-unknown %s unreadable check list\n' "$sha"; return 3; }
  case $out in
    0)   printf 'ci-green %s\n' "$sha"; return 0 ;;
    1\ *) printf 'ci-failed %s %s\n' "$sha" "${out#1 }"; return 1 ;;
    5)   printf 'ci-no-checks %s\n' "$sha"; return 5 ;;
    *)   printf 'ci-unconfirmed %s %s\n' "$sha" "${out#4 }"; return 4 ;;
  esac
}

# final_checks, its outcome kept as the PR's verification evidence: one line,
# `<pr-number> <sha> <ciMode> <outcome line>`, in .stenswf/_checks/<pr-number>,
# outside any run. One that passed holds until the PR's head or ciMode
# changes (final_checks_evidence); one that did not, for the driver's
# invocation (final_checks_drop_failed). A discarded result (the head moved)
# is not kept.
# Prints and returns what final_checks does.
#   final_checks_save <pr> <sha> [<deferred-check>...]
final_checks_save() {
  local pr=${1##*/} line rc dir mode
  line=$(final_checks "$@"); rc=$?
  printf '%s\n' "$line"
  [ "$rc" -ne 2 ] || return 2
  mode=$(stenswf_config ciMode) && dir=$(bash "$(dirname -- "${BASH_SOURCE[0]}")/ensure-stenswf-dir.sh" _checks) \
    && printf '%s %s %s %s\n' "$pr" "$2" "$mode" "$line" > "$dir/$pr" || return 1
  return "$rc"
}

# Drop each kept verification that did not pass (anything but ci-green or
# ci-no-checks): the driver's step 1 runs it, so a failed final-only
# verification decides for one invocation and is retried on the next, when a
# deferred check may have succeeded on the same head. One that passed stays.
#   final_checks_drop_failed
final_checks_drop_failed() {
  local f
  for f in "$STENSWF_TOP"/.stenswf/_checks/*; do
    [ -f "$f" ] || continue
    awk '$4 == "ci-green" || $4 == "ci-no-checks" { ok = 1 } END { exit !ok }' "$f" || rm -f "$f"
  done
}

# The outcome final_checks_save kept for <pr> at <sha> under the current
# ciMode, or nothing: evidence for another head or mode does not count.
#   final_checks_evidence <pr> <sha>
final_checks_evidence() {
  local f="$STENSWF_TOP/.stenswf/_checks/${1##*/}" mode
  [ -f "$f" ] || return 0
  mode=$(stenswf_config ciMode) || return 1
  awk -v s="$2" -v m="$mode" '$2 == s && $3 == m { sub(/^[^ ]+ [^ ]+ [^ ]+ /, ""); print }' "$f"
}

# Where a PR's first review pass starts: the merge-base of its base and head
# SHAs (pr_context's `.base`, `.head`), fetching the base when it is missing,
# so commits merged into the base since the PR branched stay out.
#   pr_merge_base <base-sha> <head-sha>
pr_merge_base() {
  git cat-file -e "$1^{commit}" 2>/dev/null || git fetch -q origin "$1" || return 1
  git merge-base "$1" "$2"
}

# Where the next review pass starts: `delta <sha>` or `full <sha>`. The rule
# is in references/pr-conversation-loop.md § Re-review scope — delta.
#   review_base <pr> <base-sha> <head-sha> [cached-sha]
review_base() {
  local pr="$1" base="$2" head="$3" shas="" tips="" sha mb
  mb=$(pr_merge_base "$base" "$head") || return 1
  shas=$(_convergence_shas "$pr") \
    || echo "review_base: could not read the comments of PR $pr; ignoring its convergence markers" >&2
  for sha in $shas ${4:-}; do
    git merge-base --is-ancestor "$sha" "$head" 2>/dev/null && tips="$tips $sha"
  done
  # shellcheck disable=SC2086 # $tips is a list of SHAs
  tips=$(git merge-base --independent "$mb" $tips)
  case "$tips" in
    "$mb"|*[!0-9a-f]*) printf 'full %s\n' "$mb" ;;  # nothing later, or forked tips
    *) printf 'delta %s\n' "$tips" ;;
  esac
}

# Increment the loop's cycle counter and enforce the cap. Prints the new
# cycle number; returns non-zero once it exceeds `LOOP_MAX_CYCLES`
# (default 5), so the bound is an exit status the caller must handle
# rather than a rule it is trusted to remember.
#   loop_cycle_bump <state-file>
loop_cycle_bump() {
  local f="$1" max="${LOOP_MAX_CYCLES:-5}" n
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || printf '{"cycle":0}\n' > "$f"
  n=$(jq -r '.cycle // 0' "$f")
  n=$((n + 1))
  jq --argjson n "$n" '.cycle = $n' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  printf '%s\n' "$n"
  [ "$n" -le "$max" ]
}

# --- Implementer-side (apply-loop) ---------------------------------------
# The implementer is the sole git writer (PRD #12, D4): only apply-loop
# calls the two functions below. The reviewer never resolves, and replies
# only through `reraise_thread`.

# Post a reply to an existing review thread, keyed on its node id. The
# body may reference the fixing commit SHA (a verified-valid finding that
# was fixed), carry a `<!-- stenswf-left-open: <reason> -->` marker (a
# finding left open after verification), or a `<!-- stenswf-delib: <id> -->`
# marker (a disputed thread taken into a peer deliberation). Prints the new
# comment's id.
#   add_reply <thread-id> <body>
add_reply() {
  local thread_id="$1" body="$2" out
  out=$(gh api graphql \
    -f query='mutation($threadId:ID!,$body:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:$threadId,body:$body}){comment{id pullRequestReview{state}}}}' \
    -f threadId="$thread_id" -f body="$body") || return 1
  # With no review id the reply should post at once; the schema suggests it
  # may instead join this account's pending review, unseen (#43).
  [ "$(printf '%s' "$out" | jq -r '.data.addPullRequestReviewThreadReply.comment.pullRequestReview.state // empty')" != PENDING ] || {
    echo "add_reply: the reply on $thread_id joined this account's pending review; submit or discard that review on the PR" >&2
    return 1; }
  printf '%s' "$out" | jq -r '.data.addPullRequestReviewThreadReply.comment.id'
}

# Mark a review thread resolved, once its finding is fixed and pushed.
# Prints the thread's post-resolution isResolved flag (`true`).
#   resolve_thread <thread-id>
resolve_thread() {
  local thread_id="$1"
  gh api graphql \
    -f query='mutation($threadId:ID!){resolveReviewThread(input:{threadId:$threadId}){thread{id isResolved}}}' \
    -f threadId="$thread_id" \
    | jq -r '.data.resolveReviewThread.thread.isResolved'
}
