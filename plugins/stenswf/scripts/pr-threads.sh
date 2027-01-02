# PR review-thread plumbing — canonical shell library for the stenswf
# PR conversation loop (`review-loop` reviewer + `apply-loop` implementer).
#
# Sourced, not executed. From a skill:
#   source "{plugin}/scripts/pr-threads.sh"
#
# Contract, thread schema and fingerprint scheme live in
# ../references/pr-conversation-loop.md. Function bodies below are the single
# source of truth — do not duplicate them.
#
# The file hosts both sides, but the sole-writer rule still binds by
# caller (PRD #12, D4): the reviewer-side functions (fetch, read, post
# threads, re-raise, approve) NEVER commit, push, or resolve; only the
# implementer (`apply-loop`) calls the implementer-side functions (reply,
# resolve).
#
# All forge access goes through forge.sh, which extractors.sh sources: the
# host is swappable, and its shapes are the ones read here.

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/extractors.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/config.sh" || return 1
. "$(dirname -- "${BASH_SOURCE[0]}")/feature.sh" || return 1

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

# Resolve the target PR to a NUMBER. An explicit arg (number, URL or branch);
# empty falls back to the current branch's PR.
#
# Always a number, never whatever the caller typed: downstream the value is a
# path component of `refs/pull/<n>/head`. A numeric arg is taken as given — the
# common path costs no round trip. Anything else is the forge's to resolve, and
# a reference it cannot resolve is an error worth failing on before the loop
# starts writing to a PR that may not be the intended one.
resolve_pr() {
  local num="${1:-}"
  [[ $num =~ ^[0-9]+$ ]] || num=$(forge pr_get number "$num") \
    || { printf 'PR: could not resolve %s to a PR number\n' "${1:-the current branch}" >&2; return 1; }
  printf '%s\n' "$num"
}

# The issues a PR closes, one per line. None, or a failed lookup, fails
# loudly. Internal helper.
_closing_issues() {
  local pr="$1" nums
  nums=$(forge pr_closes "$pr") || return 1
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
  local n="$1" j body TYPE MODE SLICE_TYPE parent sub
  j=$(forge issue_json "$n") && body=$(jq -r .body <<<"$j") || return 1
  TYPE=$(get_fm type /dev/stdin <<<"$body")
  parse_type || return 1
  case "$MODE" in
    slice) parent=$(get_fm prd_ref /dev/stdin <<<"$body")
           sub=$(jq -r '.parent // empty' <<<"$j")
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

# The given issues less the request a PRD among them came from (its
# `request_ref`): the PR that delivers the PRD closes it too, but is not about
# it. A lone issue costs no read.
#   _without_requests <issue>...
_without_requests() {
  local n b drop=""
  if [ $# -gt 1 ]; then
    for n in "$@"; do
      b=$(forge issue_get body "$n") || return 1
      [ "$(get_fm type /dev/stdin <<<"$b")" != PRD ] || drop+=$(get_fm request_ref /dev/stdin <<<"$b")$'\n'
    done
  fi
  printf '%s\n' "$@" | grep -vxF -f <(printf '%s' "$drop" | awk NF)
}

# The PR's one context, {pr, base, head, target, mode, parent, in_scope,
# slices}, per ../references/pr-conversation-loop.md#pr-context. A PRD's
# final PR (../references/pr-ci-merge.md#feature-branch) adds `final: true`.
#   pr_context <pr>
pr_context() {
  local pr="$1" nums count base head from target mode parent mp refs slices="[]" final=""
  nums=$(_closing_issues "$pr") && refs=$(_pr_refs "$pr") && nums=$(_without_requests $nums) || return 1
  read -r base head from <<<"$refs"
  [[ ! $from =~ ^prd/([0-9]+)-integration$ ]] || [ "$nums" != "${BASH_REMATCH[1]}" ] || final=1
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
  if [ -n "$parent" ]; then
    slices=$(forge sub_issues "$parent") || return 1
    slices=$(jq -c --argjson scope "$(printf '%s\n' $nums | jq -sc .)" '
          if . == [] then null else map({number, status: (
            if .state == "closed" then
              (if .state_reason == "not_planned" then "abandoned" else "delivered" end)
            elif (.number as $n | $scope | index($n)) then "proposed"
            else "not-in-pr" end)}) end' <<<"$slices") || return 1
  fi
  jq -nc --argjson pr "$pr" --arg base "$base" --arg head "$head" --arg final "$final" \
    --argjson target "$target" --arg mode "$mode" --arg parent "$parent" \
    --argjson scope "$(printf '%s\n' $nums | jq -sc .)" --argjson slices "$slices" \
    '{pr: $pr, base: $base, head: $head, target: $target, mode: $mode,
      parent: ($parent | if . == "" then null else tonumber end),
      in_scope: $scope, slices: $slices} + if $final == "" then {} else {final: true} end'
}

# The branch and PR a slice ships on with prScope=prd, {prd, branch, pr,
# closes}, per ../references/pr-ci-merge.md#prd-scope; nothing without a prd_ref.
# Every read is captured before it is parsed: piped straight into a parser,
# a failed read would leave an empty value and, without pipefail, no error.
#   prd_target <slice>
prd_target() {
  local n="$1" body title prd cur base def prs cands pr="" head="" have="" subs left br="" k=2 closes rc feat
  body=$(forge issue_get body "$n") || return 1
  prd=$(get_fm prd_ref /dev/stdin <<<"$body")
  [ -n "$prd" ] || return 0
  _issue_mode_parent "$n" >/dev/null || return 1
  cur=$(git branch --show-current)
  if [[ "$cur" =~ ^impl/([0-9]+)- ]] && [ "${BASH_REMATCH[1]}" != "$prd" ]; then
    printf 'BLOCKED: slice #%s belongs to PRD #%s, but %s belongs to PRD #%s\n' \
      "$n" "$prd" "$cur" "${BASH_REMATCH[1]}" >&2
    return 1
  fi
  feat=$(feature_branch "$prd") || return 1
  [ -z "$feat" ] || { printf 'BLOCKED: PRD #%s ships into %s; finish it with prScope=slice\n' "$prd" "$feat" >&2; return 1; }
  title=$(forge issue_get title "$prd") || return 1
  base="impl/$prd-$(bash "$(dirname -- "${BASH_SOURCE[0]}")/branch-slug.sh" <<<"$title")" || return 1
  subs=$(_sub_issues "$prd") || return 1
  def=$(forge default_branch) || return 1
  prs=$(forge pr_list open) || return 1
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
  local j
  j=$(forge sub_issues "$1") && jq -r '.[] | "\(.number) \(.state)"' <<<"$j"
}

# last_slice_hint <prd> <slice> [<pr>]: print the capstone-review prompt when
# no open sub-issue of <prd> is left outside the PR's closing references (PR
# default: the current branch's), per ../references/pr-ci-merge.md#last-slice-of-a-prd.
# A slice left prints nothing. A PR whose closing references include <prd>
# delivers the PRD (PRD scope): no capstone, so nothing is printed. Membership
# must be known: a failed lookup, a PRD without sub-issues or a <slice> missing
# from them prints a diagnostic on stderr instead, and returns 1. No PRD (empty
# or null), nothing to check. A PR into the PRD's feature branch delivers
# nothing yet: its last slice points to the driver, which opens the final PR. A
# base that cannot be read is a diagnostic too, which names neither command.
last_slice_hint() {
  local prd=$1 slice=$2 pr=${3:-} subs in left url base
  case $prd in ''|null) return 0 ;; esac
  in=$(forge pr_closes "$pr") \
    || { _slices_unknown "$prd" "the PR's closing references could not be read"; return 1; }
  ! grep -qxF -- "$prd" <<<"$in" || return 0
  subs=$(_sub_issues "$prd") || { _slices_unknown "$prd" "its sub-issues could not be read"; return 1; }
  [ -n "$subs" ] || { _slices_unknown "$prd" "it has no sub-issues"; return 1; }
  awk '{ print $1 }' <<<"$subs" | grep -x -- "$slice" >/dev/null \
    || { _slices_unknown "$prd" "slice #$slice is not among its sub-issues"; return 1; }
  left=$(awk '$2 == "open" { print $1 }' <<<"$subs" | grep -vxF -f <(printf '%s\n' $in))
  [ -z "$left" ] || return 0
  url=$(forge pr_get url "$pr") || url="the PR"
  base=$(forge pr_get baseRefName "$pr" 2>/dev/null) || {
    printf 'PRD #%s has no slice left to ship, but the branch its PR goes into could not be read, so what delivers the PRD is unknown: look at the base of %s.\n' "$prd" "$url" >&2
    return 1; }
  if [ "$base" = "$(feature_name "$prd")" ]; then
    printf 'PRD #%s has no slice left to ship. Once %s is merged, run /stenswf:coordinate %s: it opens the one PR that delivers the PRD.\n' "$prd" "$url" "$prd"
    return 0
  fi
  printf 'PRD #%s has no slice left to ship. Once %s is merged, run /stenswf:review %s.\n' "$prd" "$url" "$prd"
}

_slices_unknown() {
  printf 'PRD #%s: cannot tell whether a slice is left (%s); not prompting its review. Run /stenswf:review %s once every slice has shipped.\n' \
    "$1" "$2" "$1" >&2
}

# Whether a merged PR has <branch> as its head: 0 yes, 1 no, 2 lookup failed.
_head_merged() {
  local c
  c=$(forge pr_list merged "$1") || return 2
  [ "$c" != '[]' ]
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
  body=$(forge pr_get body "$pr") || return 1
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
  forge pr_edit_body "$pr" "$f"; local rc=$?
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
# open PR of the slice's PRD (prd_scope already checks it shares the parent);
# on a PRD's feature branch, as blocker_met says.
blockers_unmet() {
  local n=$1 t pr in="" b j p rc; shift
  [ $# -gt 0 ] || return 0
  t=$(prd_scope "$n") || return 1
  pr=$(jq -r '.pr // empty' <<<"${t:-null}") || return 1
  [ -z "$pr" ] || in=$(_closing_issues "$pr") || return 1
  p=$(_ft_prd "$n") || return 1
  for b; do
    ! grep -qx -- "$b" <<<"$in" || continue
    j=$(forge issue_json "$b") || return 1
    rc=0; blocker_met "$j" "$p" || rc=$?
    case $rc in 0) ;; 1) printf '%s\n' "$b" ;; *) return 1 ;; esac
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
# only it: git and forge output goes to stderr. Without one, print nothing: the
# caller opens the PR.
prd_push() {
  local pr eff
  eff="$(dirname -- "${BASH_SOURCE[0]}")/run-record.sh"
  pr=$(jq -r '.pr // empty' <<<"$1") || return 1
  [ -n "$pr" ] || return 0
  bash "$eff" run_effect "${4:--}" push "$(git branch --show-current)" >&2 || return 1
  # shellcheck disable=SC2046  # one argument per closing issue
  bash "$eff" run_effect "${4:--}" prd_pr_close "$pr" "$2" "$3" $(jq -r '.closes[]' <<<"$1") >&2 || return 1
  forge pr_get url "$pr"
}

# prd_waits <target>: 0 when the current branch's PR waits for merge, because
# it closes the PRD or ten issues; any other slice's PR does not.
prd_waits() {
  local prd n
  prd=$(jq -r .prd <<<"$1") || return 1
  n=$(forge pr_closes) || return 1
  [ "$(grep -c . <<<"$n")" -ge 10 ] || grep -qx -- "$prd" <<<"$n"
}

# Guard the sole-writer rule at the filesystem level: refuse to act when
# the working tree is not on the PR's head branch, so a mis-targeted
# session fails here instead of committing fixes to the wrong branch.
assert_pr_branch() {
  local pr="$1" want have
  want=$(forge pr_get headRefName "$pr")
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

# Every review thread on a PR as one compact JSON object per line:
#   {id, resolved, author, fp, marker, disposition, reason, replies, body}
# `marker` is the kind of the thread's LATEST stenswf marker (`left-open`,
# `reraise`, `delib`, or empty) in its replies, however many came after it, and
# `disposition` follows from it: resolved | left-open | disputed | none — the
# "handled" test from the contract, computed once here so no caller re-derives
# it. The fingerprint and body are the root comment's.
#
# Fails, with PENDING_REVIEW on stderr, over this account's unsubmitted
# review: used for dedup, clearing or convergence, a draft would pass for a
# posted finding (#43).
_threads_json() {
  local t
  t=$(forge threads "$1") && _thread_shapes <<<"$t"
}

# The forge's threads, on stdin, as those objects.
_thread_shapes() {
  # One compact JSON object per line (NDJSON), not a TSV row wrapping the
  # object in a JSON *string*: `tojson | @tsv` double-escapes a body's
  # backslashes (#17).
  jq -c --arg re "$_MARKER_RE" "$_DISPOSITION_JQ"'
    .comments as $c | {
      id, resolved, author: $c[0].author,
      fp: ([$c[0].body | scan("<!-- stenswf-fp: ([0-9a-f]+) -->")] | flatten | first // ""),
      marker: ([$c[1:][].body | scan($re) | .[0]] | last // ""),
      reason: ([$c[1:][].body | scan("<!-- stenswf-left-open: (.*?) -->") | .[0]] | last // ""),
      replies: ($c[1:] | length),
      body: $c[0].body
    } | disposition'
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
#   <thread-id>\t<resolved>\t<author>\t<disposition>\t<fingerprint>\t<first-comment-body>
list_threads() { _thread_rows "$1" true; }

# The same TSV restricted to open (unresolved) threads.
list_open_threads() { _thread_rows "$1" '.resolved == false'; }

# The open threads in short, for a hand-back: no bodies, which can hold whole
# diffs, but the reason a thread was left open. The subject is the first line
# of text of its first comment, cut at 120 characters.
#   <thread-id>\t<author>\t<disposition>\t<reason>\t<subject>
open_thread_summary() {
  local j; j=$(_threads_json "$1") || return 1
  printf '%s\n' "$j" | jq -r 'select(.resolved == false)
    | [.id, .author, .disposition, .reason,
       ([.body | split("\n")[] | select(test("[^\\s]") and (test("^\\s*<!--") | not))] | first // "" | .[:120])]
    | @tsv'
}

# Open threads with no disposition marker (`none`) — the implementer's
# first-pass work list. Disputed threads are not in it.
list_unmarked_threads() { _thread_rows "$1" '.disposition == "none"'; }

# Threads the implementer left open (disposition `left-open`) that carry a
# fingerprint — the ones the reviewer may re-raise.
list_left_open_threads() { _thread_rows "$1" '.disposition == "left-open" and .fp != ""'; }

# Every fingerprint present on the PR, one per line, **including resolved
# threads**. This is the reviewer's dedup set: a finding the implementer
# already fixed and resolved must still suppress a repost, so this
# deliberately does not filter on `resolved`.
list_fingerprints() {
  local j; j=$(_threads_json "$1") || return 1
  printf '%s\n' "$j" | jq -r 'select(.fp != "") | .fp'
}

# IDs of open threads whose latest marker is the reviewer's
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
# when posting or reading back fails, or the review is not submitted with
# every thread: a caller must never treat a finding as posted when no visible
# thread carries it.
#   post_findings <pr> <queue>
post_findings() {
  local pr="$1" queue="$2" uniq n out st count seen fp
  [ -f "$queue" ] || { echo "post_findings: no findings queue at $queue" >&2; return 1; }
  uniq=$(jq -sc 'reduce .[] as $f ([]; if any(.[]; .fp == $f.fp) then . else . + [$f] end)' "$queue") \
    || { echo "post_findings: unreadable findings queue $queue" >&2; return 1; }
  n=$(jq length <<<"$uniq")
  [ "$n" -gt 0 ] || return 0
  out=$(forge review_post "$pr" "$(_marked "review-loop: new findings on this pass." stenswf-review)" - <<<"$uniq") \
    || { echo "post_findings: could not confirm that the review was published with its $n threads" >&2; return 1; }
  read -r st count <<<"$out"
  [ "$st" = COMMENTED ] && [ "$count" = "$n" ] || {
    echo "post_findings: the review is incomplete: state ${st:-none}, ${count:-0} of $n threads" >&2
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
  forge pr_approve "$1" "$(_marked "${2:-}" stenswf-review)"
}

# The PR's review summary: APPROVED, CHANGES_REQUESTED or empty. It is not
# GitHub's merge decision; convergence rests on the SHA marker.
read_review_decision() {
  forge pr_review_decision "$1"
}

# Can the current identity formally approve this PR? GitHub refuses an
# approval from the PR's own author (422), and two harnesses run by
# one person share one credential — so for the ordinary single-user setup
# the answer is no. Returns 0 when approval is possible.
assert_can_approve() {
  local pr="$1" me author
  me=$(forge viewer 2>/dev/null)
  author=$(forge pr_get author "$pr")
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
  [ -n "$sha" ] || sha=$(forge pr_get headRefOid "$pr") || return 1
  [ -n "$sha" ] || { echo "CONVERGE: no head SHA for PR $pr" >&2; return 1; }
  if [ "$approve" = 1 ] && assert_can_approve "$pr"; then
    submit_approval "$pr" "$body" || return 1
  fi
  _pr_say "$pr" "$body

$(_converged_marker "$sha")"
}

# <text> ending in a marker of its own. Every text stenswf posts on a PR has
# one: a PRD's final PR carries along what has none, as a person's
# (feature_summary).
_marked() { printf '%s\n\n<!-- %s -->' "$1" "$2"; }

# The cap summary comment of either loop (LOOP_CAPPED).
#   note_capped <pr> <text>
note_capped() { _pr_say "$1" "$(_marked "$2" stenswf-capped)"; }

# Post <text> as a comment on the PR.
_pr_say() { printf '%s' "$2" | forge comment pr "$1" -; }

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

# The PR's comments a trusted author wrote, as a JSON array of bodies: this
# account (a loop's bot has no role), or an owner, member or collaborator.
# Anyone else on a public repo could forge a marker.
_trusted_bodies() {
  local j
  j=$(forge comments pr "$1") && jq -c 'map(select(.trusted) | .body)' <<<"$j"
}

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
  _pr_say "$pr" "$claim

<!-- stenswf-unverified: $fp -->"
}

# A later pass proved a recorded claim: it is now a finding thread, so the
# note stops counting. Posts `<!-- stenswf-unverified-cleared: <fp> -->`
# under the same fingerprint, only while the claim is live AND a review
# thread with that fingerprint exists, so a thread GitHub rejected can never
# release the hold on approval. A no-op otherwise, so a pass may call it
# again for a thread an earlier pass posted but failed to clear. Never clears a
# pending check (pending_check): check_verified does. Fails, posting nothing, when the PR's comments or threads cannot be read.
#   clear_unverified <pr> <fingerprint>
clear_unverified() {
  local pr="$1" fp="$2" live fps
  live=$(_read_or_fail list_unverified "$pr") || return 1
  # A pending check is its shipper's: a finding beside it is no run of that check.
  grep -F "$fp"$'\t' <<<"$live" | grep -vF "$_PENDING" >/dev/null || return 0
  # Only a thread that exists on the PR may release the hold on approval.
  fps=$(_read_or_fail list_fingerprints "$pr") || return 1
  printf '%s\n' "$fps" | grep -xF "$fp" >/dev/null || return 0
  _pr_say "$pr" "Proven on a later pass; now a finding thread.

<!-- stenswf-unverified-cleared: $fp -->"
}

# A verification that is still to be run when a PR opens: a device check, a manual
# check, whatever this environment cannot do. Prints it as a claim, two lines,
# which the shipper puts into the PR's body (pr-evidence.md): so it is there from
# the moment the PR exists, and a slice never merges without it.
#   pending_check <issue> <check> <what-it-needs>
_PENDING='Unverified (environment): pending check: '
pending_check() {
  local what needs t
  what=$(tr -s '[:space:]' ' ' <<<"${2:-}" | sed 's/^ //; s/ $//'); needs=$(tr -s '[:space:]' ' ' <<<"${3:-}" | sed 's/^ //; s/ $//')
  [ -n "${1:-}" ] && [ -n "$what" ] && [ -n "$needs" ] || { echo "usage: pending_check <issue> <check> <what-it-needs>" >&2; return 2; }
  t="$_PENDING$what — needs $needs"
  printf '%s\n<!-- stenswf-unverified: %s -->\n' "$t" "$(fingerprint "#$1" pending "$t")"
}

# The same on a PR that is open, as a comment, for a check that a later commit
# made stale: run or cleared before, it is live again.
#   note_pending <pr> <issue> <check> <what-it-needs>
note_pending() {
  local c
  c=$(pending_check "${2:-}" "${3:-}" "${4:-}") || return 1
  note_unverified "$1" "$(sed -n 's/^<!-- .*: \(.*\) -->$/\1/p' <<<"$c")" "${c%%$'\n'*}"
}

# The verification behind a live claim was run and passed: say how and with what
# result, and clear it. The one way besides the owner's hand to clear a pending
# check. Fails, posting nothing, without a result, when <fp> is no live claim of
# the PR, or when the PR cannot be read.
#   check_verified <pr> <fingerprint> <result>
check_verified() {
  local usage='usage: check_verified <pr> <fingerprint> <result>' live
  [ -n "${1:-}" ] && [ -n "${2:-}" ] && [[ ${3:-} =~ [^[:space:]] ]] || { echo "$usage" >&2; return 2; }
  live=$(_read_or_fail list_unverified "$1") || return 1
  cut -f1 <<<"$live" | grep -xF -- "$2" >/dev/null || { echo "check_verified: $2 is no live claim on PR $1" >&2; return 1; }
  _pr_say "$1" "Verified: $3

<!-- stenswf-unverified-cleared: $2 -->"
}

# Print each LIVE claim in the PR's body and its trusted comments as `<fp>\t<claim-line>`, the
# claim being the line that starts `Unverified (environment):` before the
# marker. Live means noted, not cleared since, and its text still there: a human dismisses
# a claim by deleting the comment, or its two lines in the body. The body is read
# first and the comments in order, so a claim in both counts once, and one
# noted again after clearing is live again. A body can only add a claim, so
# whose it is does not matter. Non-zero when a read fails.
#   list_unverified <pr>
list_unverified() {
  local bodies b
  bodies=$(_trusted_bodies "$1") && b=$(forge pr_get body "$1") && _live_claims "$b" <<<"$bodies"
}

# Those of a PR's body and, on stdin, a JSON array of its comments' bodies. In the
# PR's body only the two lines pending_check prints count, so no quoted marker does.
#   _live_claims <pr-body>
_live_claims() {
  { awk '{ sub(/\r$/, "") } /^<!-- stenswf-unverified: [0-9a-f]+ -->$/ && claim != "" { print claim; print }
      { claim = /^Unverified \(environment\):/ ? $0 : "" }' <<<"$1"; jq -r '.[]'; } | awk '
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

# list_unverified, and on a PRD's final PR also the live claims of each slice PR
# merged into its branch, naming that PR: what nobody could verify there is
# delivered here. Read from the slice PRs, not from the summary, so clearing a
# claim where it was noted releases it here too.
#   _claims_carried <pr>
_claims_carried() {
  local out b m n url c
  out=$(list_unverified "$1") && b=$(forge pr_get headRefName "$1") || return 1
  if [[ $b =~ ^prd/[0-9]+-integration$ ]]; then
    m=$(forge pr_list_into merged "$b") && m=$(jq -r 'sort_by(.number)[] | "\(.number) \(.url)"' <<<"$m") || return 1
    while read -r n url; do
      [ -n "$n" ] || continue
      c=$(list_unverified "$n") || return 1
      out+=$(sed "/./s|\$| ([PR #$n]($url))|; 1s/^/\n/" <<<"$c")
    done <<<"$m"
  fi
  awk NF <<<"$out"
}

# The `## Needs a human` section listing every live claim, inherited ones
# included (_claims_carried), or nothing when there is none. Retries a failed
# read once, then returns non-zero.
#   needs_a_human <pr>
needs_a_human() {
  local live
  live=$(_read_or_fail _claims_carried "$1") || return 1
  [ -n "$live" ] || return 0
  printf '## Needs a human\n'
  printf '%s\n' "$live" | cut -f2- | sed 's/^/- /'
}

# How many of the PR's threads are not handled, disposition `none` or
# `disputed`; on a PRD's final PR also the feedback on its slice PRs nobody
# has answered yet (feature.sh feedback_open). The one test of the reviewer's
# stop (converge_or_hold) and of the driver's route, which asks again once the pair has converged: a thread
# can arrive at an unmoved head. Retries a failed read once, then returns
# non-zero.
#   unhandled_count <pr>
unhandled_count() {
  local rows fb
  rows=$(_read_or_fail list_threads "$1") && fb=$(_read_or_fail feedback_open "$1") || return 1
  { printf '%s\n' "$rows"; sed '/./s/.*/\t\t\tnone/' <<<"$fb"; } | awk -F'\t' '$4 == "none" || $4 == "disputed" { n++ } END { print n + 0 }'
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
  local pr="$1" sha="$2" open needs
  [ -n "$sha" ] || { echo "CONVERGE: no head SHA for PR $pr" >&2; return 1; }
  open=$(unhandled_count "$pr") \
    || { echo "CONVERGE: could not read the review threads of PR $pr; nothing posted" >&2; return 1; }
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
  local bodies
  bodies=$(_read_or_fail _trusted_bodies "$1") || return 1
  jq -r '.[] | sub("\\s+$"; "") | split("\n") | last // ""' <<<"$bodies"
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
#   converged  — converged by marker only; the review decision is unchanged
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
  sha=$(forge pr_get headRefOid "$pr") \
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
  _pr_say "$pr" "$line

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
#   - A PRD's final PR (ctx.final) gets, on its full pass, security and, by the
#     evidence capstone_specialists asks for, thermo: the whole feature is
#     reviewed there, and the slice PRs, which ran the others, deferred it.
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
  local ctx="$1" scope="$2" prscope due ran pr p closes all open waits dl cleanup="" final
  prscope=$(stenswf_config prScope) || return 1
  dl="$(dirname -- "${BASH_SOURCE[0]}")/delivery.sh"
  p=$(jq -r '.parent // empty' <<<"$ctx") || return 1
  closes=$(jq -r '.parent as $p | if $p != null and any(.in_scope[]; . == $p) then "yes" else "no" end' <<<"$ctx") || return 1
  final=$(jq -r '.final // empty' <<<"$ctx") || return 1
  if [ -z "$final" ] && [ "$prscope" = slice ] && [ "$(jq -c '[.parent] == .in_scope' <<<"$ctx")" = true ]; then
    if all=$(bash "$dl" delivery_members "$p") && open=$(bash "$dl" delivery_members "$p" open); then
      [ -z "$all" ] || [ -n "$open" ] || cleanup=yes
    else
      printf 'specialists_due: could not read the slices of #%s; not treated as the cleanup PR\n' "$p" >&2
    fi
  fi
  due="deepening rubric security thermo"
  if [ "$scope" != full ] || [ -n "$cleanup" ]; then
    due=security
  elif [ -n "$final" ]; then
    if ! all=$(forge pr_list_into merged "$(feature_name "$p")"); then
      printf 'specialists_due: could not read the slice PRs of #%s; thermo stays due\n' "$p" >&2; all='[]'
    fi
    # shellcheck disable=SC2046  # one argument per PR
    due="security $(capstone_specialists $(jq -r '.[].number' <<<"$all"))"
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

# A PR's base and head SHAs and its head branch, from one read. Internal helper.
_pr_refs() {
  local j
  j=$(forge pr_json "$1") && jq -r '.baseRefOid + " " + .headRefOid + " " + .headRefName' <<<"$j"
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
  refs=$(_pr_refs "$pr") || return 1
  read -r base oid _ <<<"$refs"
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
# and reply counts — and, with a PRD's final PR's <body>, over the feedback it
# lists and nobody has answered: an answer is a comment, not a thread. Cheap
# change detector for `wait_for_change`; never printed on its own. Only such a
# body costs another read. Fails when a read does.
#   _thread_digest <pr> [<body>]
_thread_digest() {
  local t fb
  t=$(_threads_json "$1") && fb=$(feedback_open "$1" "${2:-}") || return 1
  { jq -r '[.id, (.resolved | tostring), .disposition, (.replies | tostring)] | @tsv' <<<"$t"; cut -f1,2 <<<"$fb"; } \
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
# check. And it reports `threads-changed` at once when nothing is unhandled as it
# starts: the answer came after the count that sent it here (converge_or_hold),
# so no later change is to be expected. Prints one line:
#   head-advanced <sha> | threads-changed | timeout
#   wait_for_implementer <pr> <since-sha> [timeout-seconds] [interval-seconds]
wait_for_implementer() {
  _wait_for_pr no-marker "$@"
}

#   _wait_for_pr marker|no-marker <pr> <since-sha> [timeout] [interval]
_wait_for_pr() {
  local marker="$1" pr="$2" since="$3" timeout="${4:-600}" interval="${5:-20}"
  local deadline base j body="" head digest open=""
  deadline=$(( $(date +%s) + timeout ))
  j=$(forge pr_json "$pr") && body=$(jq -r .body <<<"$j") || j=""
  base=$(_thread_digest "$pr" "$body")
  # After the digest: what is answered in between shows in one of the two.
  [ "$marker" = marker ] || open=$(unhandled_count "$pr" 2>/dev/null) || open=""
  while :; do
    if head=$(jq -r '.headRefOid // empty' <<<"$j") && [ -n "$head" ]; then
      if [ "$head" != "$since" ]; then
        printf 'head-advanced %s\n' "$head"
        return 0
      fi
      if [ "$marker" = marker ] && _converged_on "$pr" "$since"; then
        printf 'converged %s\n' "$since"
        return 0
      fi
    fi
    digest=$(_thread_digest "$pr" "$body") || digest=$base
    if [ "$digest" != "$base" ] || [ "$open" = 0 ]; then
      printf 'threads-changed\n'
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      printf 'timeout\n'
      return 0
    fi
    sleep "$interval"
    j=$(forge pr_json "$pr") && body=$(jq -r .body <<<"$j") || j=""
  done
}

# jq definitions every reader of check states shares.
CI_JQ_DEFS=$FORGE_CHECK_JQ'
  def uniq: reduce .[] as $x ([]; if index([$x]) then . else . + [$x] end);
  def failed: .state | IN("FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE");
  def pending: .state | IN("PENDING", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED", "EXPECTED");
  def unconfirmed: map(select(.state != "SUCCESS") | "\(.name): \(.state | ascii_downcase)") | uniq | join(", ");'

# One read of a PR's checks, made between two reads of its head that must
# both name <sha>, so checks from a newer head never count for <sha>. Never
# watches. Prints `{"req": [...], "all": [...]}`, each a list of {name, state}
# (0), or the outcome line `ci-discarded <sha> head moved to <new>` (2) or
# `ci-unknown <sha> <reason>` (3): a failed read.
#   ci_snapshot <pr> <sha>
ci_snapshot() {
  local pr="$1" sha="$2" err cur all="" why=""
  err=$(mktemp) || { printf 'ci-unknown %s cannot create a temporary file\n' "$sha"; return 3; }
  cur=$(forge pr_get headRefOid "$pr" 2>"$err") || why=$(head -n1 "$err")
  if [ -z "$why" ] && [ "$cur" = "$sha" ]; then
    all=$(forge pr_checks "$pr" 2>"$err") || why=$(head -n1 "$err")
    cur=$(forge pr_get headRefOid "$pr" 2>"$err") || why=${why:-$(head -n1 "$err")}
  fi
  rm -f "$err"
  if [ -n "$cur" ] && [ "$cur" != "$sha" ]; then
    printf 'ci-discarded %s head moved to %s\n' "$sha" "$cur"; return 2
  fi
  [ -z "$why" ] || { printf 'ci-unknown %s %s\n' "$sha" "$why"; return 3; }
  printf '%s\n' "$all"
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
  if [ $# -gt 0 ]; then forge pr_checks_wait "$pr"; else forge pr_checks_wait "$pr" required; fi >/dev/null 2>&1
  snap=$(ci_snapshot "$pr" "$sha"); rc=$?
  [ "$rc" -eq 0 ] || { printf '%s\n' "$snap"; return "$rc"; }
  out=$(jq -rn --argjson s "$snap" "$CI_JQ_DEFS"'
    ($s.req + [$ARGS.positional[] as $n | [$s.all[] | select(.name == $n)]
      | if . == [] then {name: $n, state: "MISSING"} else .[] end]) as $c
    | if $c == [] then "5"
      elif any($c[]; failed) then "1 " + ([$c[] | select(failed) | .name] | uniq | join(", "))
      elif ($c | unconfirmed) != "" then "4 " + ($c | unconfirmed)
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

# Post a reply to an existing review thread, keyed on its ID. The
# body may reference the fixing commit SHA (a verified-valid finding that
# was fixed), carry a `<!-- stenswf-left-open: <reason> -->` marker (a
# finding left open after verification), or a `<!-- stenswf-delib: <id> -->`
# marker (a disputed thread taken into a peer deliberation). Prints the new
# comment's id.
#   add_reply <thread-id> <body>
add_reply() {
  printf '%s' "$2" | forge thread_reply "$1" -
}

# Mark a review thread resolved, once its finding is fixed and pushed.
# Prints `true`.
#   resolve_thread <thread-id>
resolve_thread() {
  forge thread_resolve "$1"
}
