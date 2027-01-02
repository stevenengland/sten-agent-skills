# A fake `gh` on PATH for the driver's suites. It reads GitHub from one JSON
# state file, $GH: {issues: {<n>: <REST issue>}, pulls: {<number>: <PR>}}, a PR
# in the forge's own shape plus its comments and checks, so a test sets the
# state it needs and reads the answer back. Source it after WORK and HERE are
# set (and assert.sh); it puts the fake first on PATH and defines the state
# helpers below.
GH="$WORK/gh.json"
# ------------------------------------------------------------------
# Answers the REST requests the forge makes for route.sh and the pr-threads.sh
# functions it calls. A search returns every merged PR: the caller filters.
# Anything else fails loudly. FAKE_NO_GRAPHQL refuses GraphQL (lib/gh-api.sh).
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<GHEOF
#!/usr/bin/env bash
WORK="$WORK"; GH="$GH"
. "$HERE/lib/gh-api.sh"
GHEOF
cat >> "$WORK/bin/gh" <<'GHEOF'
gh_api "$@"
# The preflight's probe; without GraphQL it asks for the session route.
# Else it asks which threads of one PR are resolved.
if [ "$METHOD $P" = "POST graphql" ]; then
  [ -n "$(param pr)" ] || { echo '{"data": {"repository": {"pullRequests": {"nodes": []}}}}'; exit 0; }
  jq -c --arg n "$(param pr)" '{data: {repository: {pullRequest: {reviewThreads: {pageInfo: {}, nodes: [.pulls[$n].threads // [] | .[]
    | {id: "T\(.id)", isResolved: (.resolved // false), comments: {nodes: [{url: "u#discussion_r\(.id)"}]}}]}}}}}' "$GH"; exit 0
fi
case "$METHOD $P" in "POST issues/"*/comments) echo '{"html_url": "u"}'; exit 0 ;; esac
[ "$METHOD" = GET ] || { echo "fake gh: unhandled: $*" >&2; exit 3; }
n=${P#*/}; n=${n%%/*}
# from <jq>: the answer, 404 when it is null (an issue or PR the state lacks).
from() { jq -e --arg n "$n" --arg d "$(<"$WORK/default-branch")" "$REST_JQ $1" "$GH" || http 404 "Not Found"; }
# The PR whose checks are asked for by SHA and base: the last one read.
last_pull() { n=$(<"$WORK/last-pull"); }
case $P in
  '') from '{default_branch: $d, html_url: "https://github.com/o/r"}' ;;
  user) echo '{"login": "me"}' ;;
  search/issues) from '[.pulls[] | select(.state == "MERGED") | rest_pull($d)] | .[:100] | {total_count: length, items: .}' ;;
  pulls)
    case $(param page) in ''|1) ;; *) echo '[]'; exit 0 ;; esac   # all of them are on the first page
    st=$(param state); hd=$(param head); hd=${hd#o:}; hd=${hd//%2F//}
    n=$hd; from "[.pulls[] | rest_pull(\$d) | . as \$p | select((\"$st\" == \"all\" or .state == \"$st\") and (\$n == \"\" or .head.ref == \$n) and (\"$(param base)\" | . == \"\" or . == \$p.base.ref))]" ;;
  # A PR's review threads, [{id, resolved, comments: [{body, author}]}], as
  # review comments: reply k's ID is the thread's + k. $WORK/threads-fail: a
  # failed read.
  pulls/*/comments)
    [ ! -f "$WORK/threads-fail" ] || http 502 "Bad Gateway"
    from '.pulls[$n] | values | [.threads // [] | .[] | .id as $t | .comments | to_entries[]
      | {id: ($t + .key), in_reply_to_id: (if .key == 0 then null else $t end)} + (.value | rest_comment | del(.id))]' ;;
  pulls/*/reviews) from '.pulls[$n] | values | .reviews // []' ;;
  pulls/*)
    echo "$n" > "$WORK/last-pull"
    # Mergeability GitHub has not computed yet: $WORK/mergeable-unknown
    # holds how many more reads of a PR do not say.
    k=0; [ ! -f "$WORK/mergeable-unknown" ] || k=$(<"$WORK/mergeable-unknown")
    [ "$k" -eq 0 ] || echo $((k - 1)) > "$WORK/mergeable-unknown"
    from ".pulls[\$n] | values | rest_pull(\$d) | if $k > 0 then .mergeable = null else . end" ;;
  branches/*) last_pull; from '.pulls[$n].checks // [] | rest_required' ;;
  rules/branches/*) echo '[]' ;;
  commits/*/status) echo '{"statuses": []}' ;;
  commits/*/check-runs)
    last_pull
    # A push lands while the checks are read: the head moves on.
    [ ! -f "$WORK/push-during-checks" ] || { jq --arg u "$n" '.pulls[$u].headRefOid = "5ccccccccccccccccccccccccccccccccccccccc"' \
      "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
    [ ! -f "$WORK/checks-raw" ] || { cat "$WORK/checks-raw"; exit 0; }
    from '.pulls[$n].checks // [] | rest_checks' ;;
  issues/*/comments)
    # A PR's comments that cannot be read, on demand: $WORK/comments-fail.
    [ ! -f "$WORK/comments-fail" ] || ! jq -e --arg n "$n" '.pulls[$n]' "$GH" >/dev/null || http 502 "Bad Gateway"
    from '.pulls[$n] // .issues[$n] | values | [.comments // [] | .[] | rest_comment]' ;;
  issues/*/sub_issues)
    # A transient failure: the next sub-issue lookup fails, once.
    [ ! -f "$WORK/sub-issues-fail-once" ] || { rm -f "$WORK/sub-issues-fail-once"; http 502 "Bad Gateway"; }
    from '. as $S | .issues[$n] | values | [.sub_issues // [] | .[] | tostring | $S.issues[.]]' ;;
  issues/*)
    # A read that fails, on demand: $WORK/fail-state holds `<issue> [<k>]`, its
    # <k>th read (the first by default) from now on failing, once.
    if read -r fn k 2>/dev/null < "$WORK/fail-state" && [ "$fn" = "$n" ]; then
      echo "$n $((${k:-1} - 1))" > "$WORK/fail-state"; [ "${k:-1}" -ne 1 ] || http 502 "Bad Gateway"
    fi
    from '.issues[$n]' ;;
  *) echo "fake gh: unhandled: $*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/bin/gh"
PATH="$WORK/bin:$PATH"
echo master > "$WORK/default-branch"

# issue <n> <type> <lite> <prd> [<extra front-matter line>]: a slice (or any
# typed issue) in the state, open, its parent <prd>.
issue() {
  local body
  body=$(printf '<!-- stenswf:v1\ntype: %s\nlite_eligible: %s\nprd_ref: %s\n%s-->\n\n## Acceptance criteria\n\n- [ ] (behavior) it works.\n' \
    "$2" "$3" "$4" "${5:+$5$'\n'}")
  jq --arg n "$1" --arg b "$body" --argjson p "$4" '.issues[$n] = {number: ($n | tonumber), title: ("Issue " + $n),
    body: $b, state: "open", state_reason: null, html_url: ("https://github.com/o/r/issues/" + $n),
    parent_issue_url: ("https://api.github.com/repos/o/r/issues/" + ($p | tostring))}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
}
# prd <n> [<type>]: a PRD (or bug brief) with no slices yet.
prd() {
  jq --arg n "$1" --arg b "$(printf '<!-- stenswf:v1\ntype: %s\nclass: capability\n-->\n\n## Problem Statement\n' "${2:-PRD}")" \
    '.issues[$n] = {number: ($n | tonumber), title: "Dark mode", body: $b, state: "open", state_reason: null,
    html_url: ("https://github.com/o/r/issues/" + $n), sub_issues: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
}
# raw <n> [<comment>]: an issue with no front-matter, optionally commented.
raw() {
  jq --arg n "$1" --arg c "${2:-}" '.issues[$n] = {number: ($n | tonumber), title: "A request", body: "a raw request",
    state: "open", state_reason: null, html_url: ("https://github.com/o/r/issues/" + $n),
    comments: (if $c == "" then [] else [{body: $c}] end)}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
}
# set_issue <n> <jq assignment>: change one issue.
set_issue() { jq --arg n "$1" ".issues[\$n] |= ($2)" "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
# slicepr <pr> <slice> <head>: the slice's own open PR, closing that slice only.
slicepr() { jq --arg n "$1" --argjson s "$2" --arg h "$3" '.pulls[$n] = {number: ($n | tonumber),
  url: ("https://github.com/o/r/pull/" + $n), state: "OPEN", headRefName: "impl/\($s)-x", baseRefName: "master",
  headRefOid: $h, closingIssuesReferences: [{number: $s}], comments: [], checks: []}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
# mergedpr <pr> <slice> <merge-sha>: the merged PR that closed the slice, which
# is closed as completed with it.
mergedpr() { jq --arg n "$1" --argjson s "$2" --arg m "$3" '.pulls[$n] = {number: ($n | tonumber),
  url: ("https://github.com/o/r/pull/" + $n), state: "MERGED", headRefName: "impl/\($s)-x", baseRefName: "master",
  headRefOid: $m, mergeCommit: {oid: $m}, mergedAt: "2026-06-01T00:00:00Z", closingIssuesReferences: [{number: $s}], comments: [], checks: []}
  | .issues[$s | tostring] |= (.state = "closed" | .state_reason = "completed")' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
# marked <pr> <names>: the PR's one comment is a specialists marker listing
# <names> (note_specialists' shape).
marked() { jq --arg n "$1" --arg m "$2" '.pulls[$n].comments = [{body: ("Specialists ran.\n\n<!-- stenswf-specialists: " + ("5e" * 20) + " " + $m + " -->")}]' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
# threads <pr> <json>: the PR's review threads (see pulls/*/comments above).
threads() { jq --arg n "$1" --argjson t "$2" '.pulls[$n].threads = $t' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
dropr() { jq --arg n "$1" 'del(.pulls[$n])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
echo '{"issues": {}, "pulls": {}}' > "$GH"
