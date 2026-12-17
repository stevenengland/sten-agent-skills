#!/usr/bin/env bash
# Post a PARK write-up where the owner will read it, without growing the PR body.
#
# A parked decision's write-up
# (references/decision-escalation.md#park--heavy-decision-no-answer-obtainable)
# goes in a comment of its own, never into the PR body: GitHub refuses a body
# over 65,536 characters, and a run that parks several decisions would keep
# growing it. On a PR the body gets one short line per park, linking it.
#
# Usage:
#   park.sh post <issue|pr> <n> <key> <write-up>   # the comment's URL on stdout
#   park.sh clear <pr> <key>                       # drop <key>'s line from the body
#
# <key> is the parked anchor's ID, `<issue>/D<n>`.
#
# post   refuses a write-up over its cap (`pr-body.sh check park`) before any
#        gh call. Then it upserts our comment carrying
#        `<!-- stenswf:park:<key> -->` on <n>, issue or PR, editing it in place
#        on a rerun. On a PR it also upserts <key>'s line in the body's
#        `## Parked` block: `- ⚠ <decision> — [write-up](<url>)`, <decision>
#        being the write-up's first `Decision:` line, with `(+N more)` when it
#        parks several. The issue body is never edited: drift-check hashes it.
# clear  removes <key>'s line once the decision is answered, and the block
#        with its last line. The comment stays: it is the record.
#
# A failed read stops before any write: a blind post would duplicate the
# comment, and a body rebuilt from a failed read would lose the PR's text.
set -eu

HOME_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PR_BODY="$HOME_DIR/../skills/visual-pr/scripts/pr-body.sh"
START='<!-- stenswf:parks:start -->'
END='<!-- stenswf:parks:end -->'

usage() {
  echo "usage: park.sh post <issue|pr> <n> <key> <write-up> | clear <pr> <key>" >&2
  exit 2
}

number() { case $1 in ''|*[!0-9]*) usage ;; esac; }
key()    { [[ $1 =~ ^[0-9]+/D[0-9]+$ ]] || { echo "park: key '$1' is not <issue>/D<n>" >&2; exit 2; }; }
marker() { printf '<!-- stenswf:park:%s -->' "$1"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# headline <write-up>: the first Decision, and how many more it parks. The
# values come from pr-body.sh, so the line shows what `check park` measured.
headline() {
  bash "$PR_BODY" decisions "$1" | awk '
    NR == 1 { d = $0 } END { if (NR > 1) d = d " (+" NR - 1 " more)"; print d }'
}

# comment <n> <key> <write-up>: upsert our marked comment on <n>; print its URL.
# It runs in a command substitution, where errexit does not reach: every
# failure returns explicitly.
comment() {
  local n=$1 m me filter list last
  m=$(marker "$2")
  # Only our own comment: a human quoting the marker is never overwritten.
  # Without the login no author can be confirmed, so nothing is posted.
  me=$(gh api user --jq .login) && [ -n "$me" ] \
    || { echo "park: cannot read the gh login; nothing posted" >&2; return 1; }
  filter='.[] | select(.body | contains("'"$m"'")) | select(.user.login == "'"$me"'")'
  filter="$filter"' | "\(.id) \(.html_url)"'
  list=$(gh api "repos/{owner}/{repo}/issues/$n/comments" --paginate --jq "$filter") \
    || { echo "park: cannot list the comments on #$n; nothing posted" >&2; return 1; }
  { cat "$3"; printf '\n%s\n' "$m"; } > "$TMP/comment.md"
  last=$(printf '%s\n' "$list" | grep . | tail -n 1 || true)
  if [ -z "$last" ]; then
    gh issue comment "$n" --body-file "$TMP/comment.md"
  else
    gh api --method PATCH "repos/{owner}/{repo}/issues/comments/${last%% *}" \
      -F body=@"$TMP/comment.md" >/dev/null \
      || { echo "park: cannot edit comment ${last%% *} on #$n" >&2; return 1; }
    printf '%s\n' "${last#* }"
  fi
}

# body_line <pr> <key> [<line>]: set <key>'s line in the parks block, or drop
# it without a line. Edits the PR only when the body changes.
body_line() {
  local pr=$1
  # Only a body that decodes to a string is rebuilt: a missing body or a
  # broken read would leave the parks block alone to replace the PR's text.
  gh pr view "$pr" --json body > "$TMP/pr.json" \
    && jq -j 'if (.body | type) == "string" then .body else error("no body") end' \
         "$TMP/pr.json" > "$TMP/raw" 2>/dev/null \
    || { echo "park: cannot read PR $pr; its body is left alone" >&2; exit 1; }
  tr -d '\r' < "$TMP/raw" > "$TMP/body"
  S=$START E=$END M=$(marker "$2") L=${3:-} awk '
    BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"]; m = ENVIRON["M"]; L = ENVIRON["L"] }
    { line[NR] = $0; if ($0 == s && !bs) bs = NR; else if ($0 == e && bs && !be) be = NR }
    END {
      if (bs && !be) { print "park: the PR body has a parks start marker with no end" > "/dev/stderr"; exit 1 }
      k = 0
      if (bs) for (i = bs + 1; i < be; i++) {
        if (line[i] !~ /^- /) continue
        if (index(line[i], m)) { if (L != "" && !done) { kept[++k] = L; done = 1 } }
        else kept[++k] = line[i]
      }
      if (L != "" && !done) kept[++k] = L
      last = bs ? bs - 1 : NR
      if (!bs || !k) while (last > 0 && line[last] ~ /^[[:space:]]*$/) last--
      for (i = 1; i <= last; i++) print line[i]
      if (k) {
        if (!bs && last) print ""
        print s; print "## Parked"; print ""
        for (i = 1; i <= k; i++) print kept[i]
        print e
      }
      if (bs) for (i = be + 1; i <= NR; i++) print line[i]
    }' "$TMP/body" > "$TMP/new" || exit 1
  # The read body may lack a final newline; only a change in content counts.
  [ "$(cat "$TMP/body")" = "$(cat "$TMP/new")" ] || gh pr edit "$pr" --body-file "$TMP/new" >/dev/null
}

post() {
  [ $# -eq 4 ] || usage
  local kind=$1 n=$2 k=$3 f=$4 url
  case $kind in issue|pr) ;; *) usage ;; esac
  number "$n"; key "$k"
  bash "$PR_BODY" check park "$f" || exit 1
  url=$(comment "$n" "$k" "$f")
  [ -n "$url" ] || { echo "park: no comment URL for #$n" >&2; exit 1; }
  [ "$kind" = issue ] || body_line "$n" "$k" "- ⚠ $(headline "$f") — [write-up]($url) $(marker "$k")"
  printf '%s\n' "$url"
}

clear_line() {
  [ $# -eq 2 ] || usage
  number "$1"; key "$2"
  body_line "$1" "$2"
}

CMD=${1:-}
shift || true
case $CMD in
  post)  post "$@" ;;
  clear) clear_line "$@" ;;
  *)     usage ;;
esac
