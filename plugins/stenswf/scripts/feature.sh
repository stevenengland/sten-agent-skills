#!/usr/bin/env bash
# A PRD's feature branch, read: whether it has one, what merged into it, and
# which branch a slice's PR goes into. Sourced by pr-threads.sh, or run
# `feature.sh <function> <args>`. Nothing here writes but `git fetch`; the
# writes are integration.sh's. Contract: ../references/pr-ci-merge.md#feature-branch.
#
#   feature_state <prd>   the branch as JSON {branch, state, sha, merged, final}:
#                         state none (no branch, no merge, no record that it was
#                         abandoned) | open | delivered (its final PR merged) |
#                         abandoned; merged, the PRs merged into it, newest
#                         first, {number, url, head, merge_sha, merged_at,
#                         closes}; final, its PR into the default branch or null,
#                         {number, url, head, state}; a merged or closed one
#                         from an unrelated branch of that name is not its. Fails, naming why on stderr, when
#                         something cannot be read, when origin has a branch of
#                         that name that no driver started for this PRD, and when
#                         the branch is gone though PRs merged into it, or no
#                         longer holds the merge of one that closes an issue,
#                         when one of them names several of the PRD's slices, or
#                         no longer names the closed one it shipped
#   feature_branch <prd>  the branch's name while it is open, else nothing
#   feature_of <issue>    the same for a slice's PRD, in slice scope
#   slice_base <issue>    the branch the slice's PR goes into: that one, else the
#                         default branch
#   feature_summary <state-json>
#                         what the final PR says about its slices, from an
#                         observation (delivery_state): the closing lines of the
#                         PRD and its request, the slices and their PRs,
#                         what those PRs left open, and what people wrote on them.
#                         Shortened to pr-body.sh's `summary` cap; exit 3, with
#                         the reason on stdout, when it cannot be
#   feedback_open <pr> [<body>]
#                         that feedback, as the final PR lists it, where nobody
#                         has answered its present text: `<key>\t<version>\t<line>`.
#                         Nothing on any other PR. <body>, the PR's, saves a read
#   feedback_handled <pr> <key> <version> <applied|declined|answered> <text>
#                         answer one on the final PR
#
# The branch is found on origin, never recorded: its first commit, which
# integration.sh feature_start makes, carries `Stenswf-Integration: #<prd>`.

_FT_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# Run as a program, it loads pr-threads.sh, which sources this file once more.
_FT_MAIN=""
if [ "${BASH_SOURCE[0]}" = "$0" ] && [ -z "${_FT_LOADING:-}" ]; then _FT_LOADING=1; . "$_FT_HOME/pr-threads.sh" || exit 1; _FT_MAIN=1; fi

feature_name() { printf 'prd/%s-integration\n' "$1"; }
_ft_fail() { echo "feature: $1" >&2; return 1; }

# The issue's `prd_ref`, or nothing.
_ft_prd() {
  local b
  b=$(forge issue_get body "$1" 2>/dev/null) || { _ft_fail "cannot read #$1"; return 1; }
  b=$(get_fm prd_ref /dev/stdin <<<"$b"); printf '%s\n' "${b//\"/}"
}

feature_state() {
  local p=${1:?usage: feature_state <prd>} b sha="" merged final=null def state=open gone s n
  b=$(feature_name "$p")
  # The PRs before the tip: one that merges in between is not yet listed,
  # rather than missing from the branch.
  merged=$(forge pr_list_into merged "$b" 2>/dev/null) || { _ft_fail "cannot read the PRs into $b"; return 1; }
  if git remote get-url origin >/dev/null 2>&1; then
    sha=$(git ls-remote --heads origin "refs/heads/$b" 2>/dev/null) || { _ft_fail "cannot read whether origin has $b"; return 1; }
    sha=${sha%%[[:space:]]*}
  fi
  if [ -z "$sha" ] && [ "$merged" = '[]' ]; then
    # Abandoned while empty and deleted since: only the record tells it from a PRD that never had one.
    gone=$(_ft_trusted_last "$p") || { _ft_fail "cannot read the comments of #$p"; return 1; }
    state=none; ! grep -qxF -- "$(_ft_abandoned_marker "$b")" <<<"$gone" || state=abandoned
  else
    def=$(forge default_branch 2>/dev/null) && final=$(forge pr_list all "$b" 2>/dev/null) \
      || { _ft_fail "cannot read the final PR of $b"; return 1; }
    final=$(jq -c --arg d "$def" 'map(select(.baseRefName == $d and (.isCrossRepository | not)))
      | (map(select(.state == "OPEN")) + map(select(.state == "MERGED")) + map(select(.state == "CLOSED")))[]
      | {number, url, headRefOid, state}' <<<"$final") && final=$(_ft_final "$p" "$b" "$final") || return 1   # no body: it may be too long for an argument
    if [ "$(jq -r '.state // ""' <<<"$final")" = MERGED ]; then
      state=delivered
      _ft_delivered "$b" "$(jq -r .number <<<"$final")" "$(jq -r .headRefOid <<<"$final")" "$merged" \
        && merged=$(_ft_credited "$p" "$b" "$merged" "") || return 1
    else
      gone=$(_ft_trusted_last "$p") || { _ft_fail "cannot read the comments of #$p"; return 1; }
      if grep -qxF -- "$(_ft_abandoned_marker "$b")" <<<"$gone"; then state=abandoned
      elif [ -z "$sha" ]; then
        _ft_fail "$b is gone from origin, but $(jq -r 'map("#\(.number)") | join(", ")' <<<"$merged") merged into it: restore the branch, or abandon it"; return 1
      elif ! _ft_started "$p" "$b" "$sha"; then return 1
      else
        gone=$(_ft_lost "$sha" "$merged")
        [ -z "$gone" ] || { _ft_fail "$b no longer holds $gone, merged into it: restore the branch, or abandon it"; return 1; }
        merged=$(_ft_credited "$p" "$b" "$merged" ", or abandon it") && gone=$(_ft_unnamed "$p" "$merged" closed) || return 1
        read -r s n <<<"$gone"
        [ -z "$s" ] || { _ft_fail "#$n, merged into $b, shipped #$s, but its body does not say so: put the line \`Closes #$s\` back in it, as its only closing line, or abandon it"; return 1; }
      fi
    fi
  fi
  jq -nc --arg b "$b" --arg s "$state" --arg sha "$sha" --argjson f "$final" --slurpfile m <(printf '%s' "$merged") '
    {branch: $b, state: $s, sha: (if $sha == "" then null else $sha end),
     merged: [$m[0][] | {number, url, head: .headRefName, merge_sha, merged_at, closes: [.closingIssuesReferences[].number]}],
     final: ($f | if . == null then null else {number, url, head: .headRefOid, state} end)}'
}

# Whether <sha> holds the first commit of <prd>'s feature branch.
_ft_marked() { [ -n "$(git log -1 --format=%H -E --grep="^Stenswf-Integration: #$1\$" "$2" 2>/dev/null)" ]; }

# The PRD's final PR among <prs>, one JSON object per line, or null: an open one
# (feature_state then tests the branch itself), else the first whose head holds the
# branch's first commit. A PR from an earlier branch that only had the name is
# neither a delivery nor in the way of one. The host keeps the head of a PR whose
# branch is gone.
#   _ft_final <prd> <branch> <prs>
_ft_final() {
  local f n h
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ "$(jq -r .state <<<"$f")" != OPEN ]; then
      read -r n h < <(jq -r '"\(.number) \(.headRefOid)"' <<<"$f")
      git cat-file -e "$h^{commit}" 2>/dev/null || git fetch -q origin "refs/pull/$n/head" </dev/null 2>/dev/null
      git cat-file -e "$h^{commit}" 2>/dev/null || { _ft_fail "cannot fetch the head of #$n, a PR from $2"; return 1; }
      _ft_marked "$1" "$h" || continue
    fi
    printf '%s\n' "$f"; return 0
  done <<<"$3"
  echo null
}

# Whether <branch> at <sha> is the one a driver started for <prd>. Fetches it.
_ft_started() {
  git fetch -q origin "+refs/heads/$2:refs/remotes/origin/$2" 2>/dev/null || { _ft_fail "cannot fetch origin/$2"; return 1; }
  _ft_marked "$1" "$3" \
    || _ft_fail "origin has a branch $2 that the driver did not start for #$1: rename or delete it"
}

# <merged-prs-json> with what each PR counts for: the one slice of the PRD that
# its body names. This is the one place that decides it, for every reader of
# `merged`. A body can be edited after the merge: one that names several slices
# proves none of them shipped, and taking them for unshipped would ship one twice,
# so it fails until the body is put right. An issue beside the slice that is none
# of the PRD's is left out.
#   _ft_credited <prd> <branch> <merged-prs-json> <other-way-out>
_ft_credited() {
  local own j
  jq -e 'any(.[]; .closingIssuesReferences | length > 1)' <<<"$3" >/dev/null || { printf '%s\n' "$3"; return 0; }
  own=$(bash "$_FT_HOME/delivery.sh" delivery_members "$1" 2>/dev/null) || { _ft_fail "cannot read the slices of #$1"; return 1; }
  j=$(jq -c --argjson own "$(jq -sc . <<<"$own")" 'map(if .closingIssuesReferences | length > 1
    then .closingIssuesReferences |= map(select(.number | IN($own[]))) else . end)' <<<"$3") || return 1
  own=$(jq -r 'map(select(.closingIssuesReferences | length > 1) | "#\(.number) closes \(.closingIssuesReferences | map("#\(.number)") | join(" and "))") | join(", ")' <<<"$j")
  [ -z "$own" ] || { _ft_fail "$own, merged into $2, but a PR there ships one slice: leave only that one's closing line in its body$4"; return 1; }
  printf '%s\n' "$j"
}

# The PRD's slices that one of <merged-prs-json> shipped though none of them names it
# now, `<slice> <pr>` per line: a body can be edited after the merge, but the record
# feature_close left on the slice, whose last line is the marker, stays. Asked for
# `closed` slices, or also for the open ones (any). One closed by hand has no
# record, one closed as not planned shipped nothing. Once the final PR has merged
# nobody needs to ask. Only a slice that no PR names costs reads of its own.
#   _ft_unnamed <prd> <merged-prs-json> <closed|any>
_ft_unnamed() {
  local own s j said n
  [ "$2" != '[]' ] || return 0
  own=$(bash "$_FT_HOME/delivery.sh" delivery_members "$1" ${3/any/} 2>/dev/null) || { _ft_fail "cannot read the slices of #$1"; return 1; }
  for s in $(grep -vxF -f <(jq -r '.[].closingIssuesReferences[].number' <<<"$2") <<<"$own"); do
    j=$(forge issue_json "$s" 2>/dev/null) || { _ft_fail "cannot read #$s"; return 1; }
    jq -e '.state == "open" or .state_reason == "completed"' <<<"$j" >/dev/null || continue
    said=$(_ft_trusted_last "$s") || { _ft_fail "cannot read the comments of #$s"; return 1; }
    for n in $(jq -r '.[].number' <<<"$2"); do
      ! grep -qxF -- "$(_ft_integrated_marker "$n")" <<<"$said" || { printf '%s %s\n' "$s" "$n"; break; }
    done
  done
}

# The PRs of <merged-prs-json> that close an issue and whose merge <sha> does not
# hold: a PR counts as merged there only while its code is. The one test of it,
# made in feature_state, so that no reader takes a branch that was moved back for
# one that holds the slice, or for a slice not shipped yet.
#   _ft_lost <sha> <merged-prs-json>
_ft_lost() {
  local n m lost=""
  while read -r n m; do
    [ -z "$n" ] || git merge-base --is-ancestor "$m" "$1" 2>/dev/null || lost+="${lost:+, }#$n"
  done < <(jq -r '.[] | select(.closingIssuesReferences != []) | "\(.number) \(.merge_sha)"' <<<"$2")
  printf '%s\n' "$lost"
}

# Whether <branch>'s merged final PR, its head fetched by _ft_final, took all of
# them along. Nothing is left to abandon.
#   _ft_delivered <branch> <final-pr> <its-head> <merged-prs-json>
_ft_delivered() {
  local lost
  lost=$(_ft_lost "$3" "$4")
  [ -z "$lost" ] || _ft_fail "the final PR #$2 did not deliver $lost, merged into $1: bring that code to the default branch, then take the closing keyword out of its body"
}

_ft_abandoned_marker() { printf '<!-- stenswf:feature-abandoned: %s -->\n' "$1"; }
_ft_integrated_marker() { printf '<!-- stenswf:integrated: %s -->\n' "$1"; }

# Whether the open <issue>, `reopened` by its state, was reopened after its PR
# merged at <merged-at>: 0 yes, so somebody wants more from it than that PR; 1
# no, it is only not closed yet; 2 unreadable. The host's history tells, not our
# record on the issue: that one cannot say what came after an interruption. In
# the same second counts as after: held is what the owner can undo.
#   _ft_reopened_since <issue> <merged-at>
_ft_reopened_since() {
  local at
  at=$(forge issue_reopened_at "$1" 2>/dev/null) || return 2
  [ -n "$at" ] && [[ ! $at < $2 ]]
}

# The last line of each comment a trusted author left on <issue>.
_ft_trusted_last() {
  local c
  c=$(forge comments issue "$1" 2>/dev/null) \
    && jq -r '.[] | select(.trusted) | .body | sub("\\s+$"; "") | split("\n") | last // ""' <<<"$c"
}

feature_branch() {
  local s
  s=$(feature_state "${1:?usage: feature_branch <prd>}") || return 1
  jq -r 'select(.state == "open") | .branch' <<<"$s"
}

feature_of() {
  local p scope
  scope=$(stenswf_config prScope) || return 1
  [ "$scope" = slice ] || return 0
  p=$(_ft_prd "${1:?usage: feature_of <issue>}") || return 1
  [ -z "$p" ] || feature_branch "$p"
}

slice_base() {
  local b
  b=$(feature_of "${1:?usage: slice_base <issue>}") || return 1
  if [ -n "$b" ]; then printf '%s\n' "$b"; else forge default_branch; fi
}

# Whether <blocker> lets a slice of <prd> start: 0 yes, 1 no, 2 unreadable. A
# slice of the same PRD counts once its code is on the branch they share, so
# also once it merged there and its issue is not closed yet, and never while that
# branch has lost a merge (feature_state fails). Another PRD's
# slice, or an issue of none, counts once it is closed as completed, unless it
# is only on that PRD's feature branch: it has not reached the default branch.
#   blocker_met <blocker-issue-json> <prd|"">
blocker_met() {
  local n p st here=false closed=false
  n=$(jq -r .number <<<"$1") && p=$(jq -r '.body // ""' <<<"$1" | get_fm prd_ref /dev/stdin) || return 2
  p=${p//\"/}; [ -z "$p" ] || [ "$p" != "${2:-}" ] || here=true
  if jq -e '.state == "closed" and .state_reason == "completed"' <<<"$1" >/dev/null; then closed=true
  elif [ "$here" = false ]; then return 1; fi
  [ -n "$p" ] || return 0
  st=$(feature_state "$p") || return 2
  if jq -e --argjson n "$n" '.state == "open" and any(.merged[].closes[]; . == $n)' <<<"$st" >/dev/null; then [ "$here" = true ]
  else [ "$closed" = true ]; fi
}

# --- what the final PR carries over from the slice PRs --------------------------

FT_START='<!-- stenswf:feature:start -->' FT_END='<!-- stenswf:feature:end -->'

# Why the final PR <pr-json> waits for its owner though its summary, which holds the
# closing lines that are generated, is up to date: outside it, its body closes an
# issue that is neither the PRD nor the request the PRD names now. Else nothing.
#   feature_strays <state-json> <pr-json>
feature_strays() {
  jq -r --argjson p "$(jq -c '.parent | [.number, .request]' <<<"$1")" '[.closingIssuesReferences[].number | select(IN($p[]) | not) | "#\(.)"] | join(" and ")
    | select(. != "") | "it also closes \(.), which is neither PRD #\($p[0]) nor the request it came from: take that closing reference out of the PR\u0027s body"' <<<"$2"
}

# The summary region of a final PR's body (on stdin), less the time it was read.
feature_region() { awk -v s="$FT_START" -v e="$FT_END" '{ sub(/\r$/, "") } $0 == e || /^_Slice pull requests last read: / { exit } on { print } $0 == s { on = 1 }'; }

# jq: a comment's first line, and that line as a code span of at most $n
# characters, in which neither a closing keyword nor a mention works; a number
# that changes with the text; and whether stenswf wrote a text: its last line is the
# marker that the writer ends it with (_marked, _pr_say's callers, park.sh, the
# CI_BLOCKER comment). A reply on a thread may have its disposition marker at the
# end of that line. Anywhere else, in a quotation or in code, a person mentions one.
_FT_JQ='
def line: gsub("<!--[\\s\\S]*?-->"; "") | split("\n") | map(select(test("\\S"))) | (first // "") | gsub("[`\r\t]"; " ") | gsub("^ +| +$"; "")
  | .[:161];
def shown($n): if length > $n then .[:$n - 3] + "..." else . end | "`\(.)`";
def bot_command: gsub("<!--[\\s\\S]*?-->"; "")
  | test("\\A\\s*[@/][a-z0-9_-]+(\\[bot\\])?[ \t]+(((full|incremental)[ \t]+)?(re-?)?review([ \t]+(again|this pr))?|pause|resume|resolve|summary|configuration|help)[.!]?\\s*\\z"; "i");
def generated: .source as $s | .body | sub("\\s+\\z"; "") | split("\n") | last // ""
  | test("^<!-- stenswf[-:].*-->$") or ($s == "inline" and test("^(?!\\s*>| {4}|\\t).*<!-- stenswf-(left-open|reraise|delib): .*-->$"));
def version: reduce explode[] as $c (7; (. * 31 + $c) % 4294967291);
'

# Read from every PR merged into the branch: threads not resolved and live
# unverified claims are carried along. What a trusted person wrote is feedback,
# which the final PR lists by its ID and text version until someone answers it
# there: a comment or a review's text from any time, since nobody else reads it
# before the driver merges, and an inline comment written or changed after the
# merge or in the same second, since the pair handled the earlier ones. stenswf's own texts end in a
# marker and do not count, nor does a comment that only commands a bot. Texts
# have no bound here, so they go to jq on a file, never as an argument.
feature_summary() {
  local st=$1 final done="" n url at s o b t c f pr att="" fb="" slices cap
  final=$(jq -r '.parent.feature.final.number // empty' <<<"$st")
  [ -z "$final" ] || done=$(_feedback_done "$final") || return 1
  while IFS=$'\t' read -r n url at s; do
    [ -n "$n" ] || continue
    o=$(forge pr_conversation "$n") && b=$(forge pr_get body "$n") && t=$(jq -c '.threads[]' <<<"$o") && t=$(_thread_shapes <<<"$t") \
      && c=$(jq -c '[.feedback[] | select(.source == "comment" and .trusted) | .body]' <<<"$o") && c=$(_live_claims "$b" <<<"$c") || return 1
    f=$(jq -c --arg at "$at" "$_FT_JQ"' .feedback | map(select(.trusted and (.source != "inline" or .created_at >= $at or .updated_at >= $at)
      and ((generated or (.body | bot_command)) | not)))' <<<"$o") || return 1
    pr=$(jq -nc --arg n "$n" --arg url "$url" --arg s "$s" '{n: ($n | tonumber), pr: "[PR #\($n)](\($url))", at: "\($s) ([PR #\($n)](\($url)))"}')
    att+=$(jq -cs --argjson pr "$pr" --slurpfile f <(printf '%s' "$f") "$_FT_JQ"' .[] | select(.disposition != "resolved")
      | select("inline-\(.id)" as $k | any($f[0][]; .key == $k) | not)
      | $pr + {what: {"left-open": "left open on purpose", disputed: "left open, disputed", none: "not handled when it merged"}[.disposition],
          text: (.body | line), reason: (.reason | line)}' <<<"$t")$'\n' || return 1
    att+=$(cut -f2- <<<"$c" | jq -cR --argjson pr "$pr" "$_FT_JQ"' select(test("\\S")) | $pr + {what: "not verified", text: line, reason: ""}')$'\n' || return 1
    fb+=$(jq -c --argjson pr "$pr" --rawfile done <(printf '%s' "$done") "$_FT_JQ"' ($done | split("\n") | map(split(" ") | {key: "\(.[0]) \(.[1])", value: .[2]}) | from_entries) as $d
      | .[] | (.body | version) as $v | $pr + {key, v: $v, author, source, url, text: (.body | line), out: $d["\(.key) \($v)"]}' <<<"$f")$'\n' || return 1
  done < <(jq -r '.slices as $all | .parent.feature.merged | sort_by(.number)[] | "\(.number)\t\(.url)\t\(.merged_at)\t\(.closes | map("#\(.)") | join(", "))"' <<<"$st")
  slices=$(jq -r '.slices[] | select(.member) | "- #\(.number): " + (if .integrated_by then "[PR #\(.integrated_by.number)](\(.integrated_by.url))"
    elif .state_reason == "completed" then "closed by hand, no pull request merged here" else "not planned" end)' <<<"$st") \
    && cap=$(bash "$_FT_HOME/../skills/visual-pr/scripts/pr-body.sh" cap summary) || return 1
  jq -nr --argjson cap "$cap" --arg closes "$(jq -r '.parent | .number, .request // empty | "Closes #\(.)"' <<<"$st")" --arg final "$(jq -r '.parent.feature.final.url // empty' <<<"$st")" --rawfile slices <(printf '%s' "$slices") \
    --slurpfile att <(printf '%s' "$att") --slurpfile fb <(printf '%s' "$fb") "$_FT_JQ$_FT_FIT"
}

# jq: the summary in the first of these forms that fits, so the same facts always
# give the same text: whole; what is answered as a number; excerpts of 40
# characters; no excerpts; no link to an item that its key names; then ever
# fewer of the items left open, the rest as a number. What nobody answered stays
# in each, with its key and version: feedback_open reads them here.
_FT_FIT='
def per_pr: group_by(.n) | map("\(length) on \(.[0].pr)") | join(", ");
def left_open($n; $keep): (.[:$keep][] | "- \(.at): \(.what)" + if $n == 0 then "" else
      ": \(.text | shown($n))" + if .reason == "" then "" else ", reason \(.reason | shown($n))" end end),
  (.[$keep:] | select(. != []) | "- \(length) more, left out for length, to be read there: \(per_pr)");
def written($n; $answered; $link): (.[] | select($answered or .out == null)
    | "- [\(if .out then "x" else " " end)] " + (if $n > 0 then "\(.at), \(.author): \(.text | shown($n)) ([\(.source)](\(.url)))"
        elif $link then "[\(.source)](\(.url))" else "#\(.n) \(.source)" end)
      + (if .out then ", \(.out)" else "" end) + " <!-- stenswf-fb: \(.key) \(.v) -->"),
  (if $answered then empty else map(select(.out)) | select(. != []) | "- \(length) more are answered, left out for length: \(per_pr)" end);
def or_none($t): if . == [] then $t else join("\n") end;
($att | length) as $all
| [ [160, true, true, $all], [160, false, true, $all], [40, false, true, $all], [0, false, true, $all], [0, false, false, $all],
    ($all | recurse(if . > 0 then . / 2 | floor else empty end) | select(. < $all) | [0, false, false, .]) ] as $forms
| first($forms[] as [$n, $answered, $link, $keep]
    | "\($closes)\n\n## Slices\n\n\($slices)\n\n## For your attention\n\n\([$att | left_open($n; $keep)] | or_none("Nothing was left open on the slice pull requests."))"
      + "\n\n## Written on the slice pull requests\n\n\([$fb | written($n; $answered; $link)] | or_none("Nothing."))"
    | select(utf8bytelength <= $cap))
  // ("what the final PR has to say about its slice PRs is over \($cap) bytes, with \([$fb[] | select(.out == null)] | length) comments there not answered: delete those that need no answer"
      + (if $final == "" then "" else ", or answer some on \($final) (feedback_handled)" end) | ., ("" | halt_error(3)))
'

# `<key> <version> <outcome>` of each feedback answered on <pr>.
_feedback_done() {
  local l
  l=$(_trusted_last_lines "$1") || return 1
  sed -nE 's/^<!-- stenswf-feedback: ([a-z]+-[0-9]+ [0-9]+ (applied|declined|answered)) -->$/\1/p' <<<"$l"
}

feedback_open() {
  local b done
  : "${1:?usage: feedback_open <pr> [<body>]}"
  if [ $# -gt 1 ]; then b=$2; else b=$(forge pr_get body "$1") || return 1; fi
  b=$(feature_region <<<"$b" | sed -nE 's/^(- .*) <!-- stenswf-fb: ([a-z]+-[0-9]+) ([0-9]+) -->$/\2\t\3\t\1/p')
  [ -n "$b" ] || return 0
  done=$(_feedback_done "$1") || return 1
  awk -F '\t' 'NR == FNR { split($0, d, " "); seen[d[1] " " d[2]]; next } !(($1 " " $2) in seen)' <(printf '%s\n' "$done") <(printf '%s\n' "$b")
}

feedback_handled() {
  local usage='usage: feedback_handled <pr> <key> <version> <applied|declined|answered> <text>'
  [[ "${2:-} ${3:-} ${4:-}" =~ ^(comment|review|inline)-[0-9]+\ [0-9]+\ (applied|declined|answered)$ ]] && [ -n "${5:-}" ] || { echo "$usage" >&2; return 2; }
  printf '%s\n\n<!-- stenswf-feedback: %s %s %s -->' "$5" "$2" "$3" "$4" | forge comment pr "$1" -
}

if [ -n "$_FT_MAIN" ]; then
  case "${1:-}" in
    feature_state|feature_branch|feature_of|slice_base) "$@" ;;
    *) echo "usage: feature.sh feature_state <prd>|feature_branch <prd>|feature_of <issue>|slice_base <issue>" >&2; exit 2 ;;
  esac
fi
