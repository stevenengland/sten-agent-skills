#!/usr/bin/env bash
# Behavior tests for the PR-thread plumbing.
#
# Exercises scripts/pr-threads.sh through the forge: a fake `gh` on
# PATH records what each function sends and returns canned responses, so
# the tests observe real behavior without a live GitHub PR. The fake
# keeps its threads in a mutable JSON file, so a reply or a resolve is
# observable by a LATER list call — that round trip is the point, not an
# incidental convenience: the loops converge on what the shared reader
# can see, not on what a writer believed it sent.
#
# Run:  bash plugins/stenswf/tests/pr-threads.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
SCRIPTS="$HERE/../scripts"

# shellcheck source=../scripts/extractors.sh
source "$SCRIPTS/extractors.sh"
# shellcheck source=../scripts/pr-threads.sh
source "$SCRIPTS/pr-threads.sh"

. "$HERE/lib/assert.sh"
assert_ne()      { [ "$2" != "$3" ] && ok "$1" || { fail "$1"; printf '    both were: %s\n' "$2"; }; }

# --- Fake gh harness -------------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
STATE="$WORK/review-decision"     # holds the PR reviewDecision
REPLIED="$WORK/reply-body"        # captures the body add_reply sends
RESOLVED="$WORK/resolved-flag"    # touched when resolve_thread runs
THREADS="$WORK/threads.json"      # the fake PR's mutable thread store
PAGE0="$WORK/page0-calls"         # counts first-page list requests
HEADOID="$WORK/head-oid"          # the PR's headRefOid (remote)
HEADREF="$WORK/head-ref"          # the PR's headRefName
CLOSES="$WORK/closes"             # closingIssuesReferences numbers
AUTHOR="$WORK/pr-author"          # the PR's author login
ME="$WORK/me"                     # the login `gh` is authenticated as
PRCOMMENTS="$WORK/pr-comments"    # top-level PR comment bodies
BRANCH="$WORK/local-branch"       # the working tree's branch
LOCALSHA="$WORK/local-sha"        # the working tree's HEAD
ISSUES="$WORK/issues.json"        # issue number -> {body, state, state_reason, subs}

printf 'REVIEW_REQUIRED' > "$STATE"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n'      > "$HEADOID"
printf 'feature-branch\n' > "$HEADREF"
printf 'feature-branch\n' > "$BRANCH"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n'      > "$LOCALSHA"
printf '121\n'           > "$CLOSES"
printf '0\n'             > "$PAGE0"
printf 'pr-author\n'     > "$AUTHOR"
printf 'reviewer-bot\n'  > "$ME"
: > "$PRCOMMENTS"

# Five threads: reviewer-open, human-open, one already resolved that
# still carries a fingerprint (the dedup set must not forget it), one
# deep enough that its disposition is not in the newest page of replies,
# and one whose body contains a literal `"` (an HTML tag) — the round-trip
# regression from #17 that a TSV-wrapped `tojson` corrupted. An ID is the root
# comment's: 1100 open, 1200 human, 1300 done, 1400 deep, 1500 quote.
cat > "$THREADS" <<'JSON'
[
  {"id":"1100","isResolved":false,"author":"reviewer-bot",
   "body":"null deref here\n\n<!-- stenswf-fp: deadbeef0001 -->","replies":[]},
  {"id":"1200","isResolved":false,"author":"human-dev",
   "body":"prefer a guard clause\n\n<!-- stenswf-fp: deadbeef0002 -->","replies":[]},
  {"id":"1300","isResolved":true,"author":"human",
   "body":"already fixed\n\n<!-- stenswf-fp: deadbeef0003 -->","replies":[]},
  {"id":"1400","isResolved":false,"author":"reviewer-bot",
   "body":"chatty thread\n\n<!-- stenswf-fp: deadbeef0004 -->",
   "replies":["verified: out of scope\n\n<!-- stenswf-left-open: out-of-scope -->",
              "ack","and one more"]},
  {"id":"1500","isResolved":false,"author":"reviewer-bot",
   "body":"see <a href=\"#\">the tag</a>\n\n<!-- stenswf-fp: deadbeef0005 -->","replies":[]}
]
JSON

# A fake git, so branch/HEAD/fetch assertions do not depend on the real
# repository the suite happens to run in.
cat > "$WORK/git" <<GITEOF
#!/usr/bin/env bash
case "\$*" in
  "rev-parse --abbrev-ref HEAD"|"branch --show-current") cat "$BRANCH" ;;
  "ls-remote --exit-code --heads origin "*)   # branches on origin, one per line
    grep -qx -- "\${!#}" "$WORK/remote-heads" 2>/dev/null || exit 2 ;;
  "rev-parse HEAD")              cat "$LOCALSHA" ;;
  "rev-parse --show-toplevel")   mkdir -p "$WORK/top"; echo "$WORK/top" ;;
  "-C "*" check-ignore "*)       exit 0 ;;
  # What the PR ref resolved to. Normally the PR head; the suite can point
  # it elsewhere to stand in for a ref that fetched the wrong commit.
  "rev-parse FETCH_HEAD")        cat "$WORK/fetched" 2>/dev/null || cat "$HEADOID" ;;
  fetch*)
    # Only the PR ref is fetchable — a fork's branch name is not on origin,
    # and this suite must notice if the plumbing goes back to asking for it.
    # The number in it must be a NUMBER: an unnormalised PR URL builds
    # refs/pull/https:/github.com/o/r/pull/77/head, which a real remote
    # rejects and a lenient fake would wave through.
    ref=\${!#}
    case "\$ref" in
      refs/pull/*[!0-9]*/head) echo "fake git: malformed ref: \$ref" >&2; exit 1 ;;
      refs/pull/*/head)        exit 0 ;;
      *) echo "fake git: no such ref: \$ref" >&2; exit 1 ;;
    esac ;;
  "merge-base --is-ancestor "*)
    # <a> <b>: is a an ancestor of b? Order matters. By default the local
    # HEAD is behind the PR head; \$WORK/ahead puts it ahead, and
    # \$WORK/diverged makes neither contain the other.
    a=\$3; b=\$4
    [ "\$a" = "\$b" ] && exit 0
    [ -f "$WORK/diverged" ] && exit 1
    if [ -f "$WORK/ahead" ]; then [ "\$a" = "\$(cat "$HEADOID")" ]; else [ "\$a" = "\$(cat "$LOCALSHA")" ]; fi ;;
  "push -u origin "*)
    [ -f "$WORK/push-fails" ] && exit 1; printf '%s\n' "\$*" >> "$WORK/pushed"
    echo "branch '\${!#}' set up to track 'origin/\${!#}'." ;;   # git prints this to stdout
  "merge --ff-only "*)
    target=\${!#}; printf '%s\n' "\$target" > "$LOCALSHA" ;;
  *) echo "fake git: unhandled: \$*" >&2; exit 3 ;;
esac
GITEOF
chmod +x "$WORK/git"

cat > "$WORK/gh" <<GHEOF
#!/usr/bin/env bash
. "$HERE/lib/gh-api.sh"
STATE="$STATE"; REPLIED="$REPLIED"; RESOLVED="$RESOLVED"
THREADS="$THREADS"; PAGE0="$PAGE0"; HEADOID="$HEADOID"; HEADREF="$HEADREF"
CLOSES="$CLOSES"; WORK="$WORK"; AUTHOR="$AUTHOR"; ME="$ME"
PRCOMMENTS="$PRCOMMENTS"; ISSUES="$ISSUES"
GHEOF
cat >> "$WORK/gh" <<'GHEOF'
# GitHub's REST answers from the files above, and GraphQL's on whether a thread
# is resolved. A list comes two items a page: any correct reader paginates.
gh_api "$@"
n=${P#*/}; n=${n%%/*}
fails() { [ ! -f "$WORK/$1" ] || http 502 "Bad Gateway"; }
pages() { jq -c '. as $a | range(0; ([length, 1] | max); 2) as $o | $a[$o:$o + 2]'; }
edit() { jq "$@" "$THREADS" > "$THREADS.t" && mv "$THREADS.t" "$THREADS"; }
# PR <n>: 90 has a body of its own; another one's closes the issues in $CLOSES.
pull() {
  b=$(sed 's/^/Closes #/' "$CLOSES"; printf x); [ "$1" != 90 ] || b=$(cat "$WORK/pr-body"; printf x)
  jq -n --argjson n "$1" --arg b "${b%x}" --arg h "$(cat "$HEADOID")" --arg ref "$(cat "$HEADREF")" --arg a "$(cat "$AUTHOR")" "$REST_JQ"'
    {number: $n, body: $b, headRefOid: $h, headRefName: $ref, author: $a, baseRefOid: ("5" + "a" * 39)} | rest_pull("main")'
}
# Threads as review comments: a thread's ID is its root's, reply k is ID + k.
# One in this account's pending review shows only there, as on GitHub.
comments() { jq --argjson draft "$1" '[.[] | select(((.review // "") == "PENDING") == $draft) | . as $t | (.id | tonumber) as $id
  | {id: $id, in_reply_to_id: null, body, user: {login: .author}},
    (.replies | to_entries[] | {id: ($id + 1 + .key), in_reply_to_id: $id, body: .value, user: {login: "dev"}})]' "$2"; }
drafts() { [ -f "$WORK/reply-pending" ] || jq -e 'any(.[]; .review == "PENDING")' "$THREADS" >/dev/null; }

case "$METHOD $P" in
  "GET ") echo '{"default_branch": "main", "html_url": "https://github.com/octo-org/octo-repo"}' ;;
  "GET user") jq -Rn --arg l "$(cat "$ME")" '{login: $l}' ;;

  "GET pulls")
    h=$(param head); h=${h#o:}; h=${h//%2F//}
    case $(param state) in
      # The PR of the branch checked out.
      all) if [ -f "$WORK/no-such-pr" ]; then echo '[]'; else pull 77 | jq '[.]'; fi ;;
      closed) fails prlist-fail
        if grep -qxF -- "$h" "$WORK/merged-heads"; then jq -n "$REST_JQ"'[{number: 80, state: "MERGED", mergedAt: "t"} | rest_pull("main")]'; else echo '[]'; fi ;;
      *) fails prlist-fail; jq "$REST_JQ"'map(rest_pull("main"))' "$WORK/open-prs.json" | pages ;;
    esac ;;
  "GET pulls/comments/"*) jq -n '{pull_request_url: "https://api.github.com/repos/o/r/pulls/77"}' ;;
  "GET pulls/"*/comments|"GET pulls/"*/reviews/*/comments)
    case $P in */reviews/900/comments) comments true "$THREADS"; exit ;; */reviews/*) cat "$WORK/last-review"; exit ;; esac
    fails threads-fail
    echo $(($(cat "$PAGE0") + 1)) > "$PAGE0"
    # After the first full sweep, optionally grow the thread list — this
    # is how a "the PR changed while you waited" event is simulated.
    if [ -f "$WORK/mutate-on-next-sweep" ] && [ "$(cat "$PAGE0")" -gt 1 ]; then
      edit '. + [{"id":"1600","isResolved":false,"author":"reviewer-bot","body":"late finding\n\n<!-- stenswf-fp: deadbeef0009 -->","replies":[]}]'
    fi
    comments false "$THREADS" | pages ;;
  "GET pulls/"*/reviews)
    { [ "$(cat "$STATE")" != APPROVED ] || echo '{"id": 800, "state": "APPROVED", "user": {"login": "r"}, "author_association": "MEMBER"}'
      ! drafts || echo '{"id": 900, "state": "PENDING", "user": {"login": "me"}, "author_association": "MEMBER"}'; } | jq -s . ;;
  "POST pulls/"*/reviews)
    if [ "$(param event)" = APPROVE ]; then
      echo "approve $n" >> "$WORK/review-calls"
      # GitHub refuses an approval from the PR's own author.
      [ "$(cat "$ME")" != "$(cat "$AUTHOR")" ] || http 422 "Unprocessable Entity: Can not approve your own pull request"
      printf 'APPROVED' > "$STATE"; echo '{"id": 801, "state": "APPROVED"}'; exit
    fi
    # A whole review in one request. Its threads land on the review it
    # creates, submitted only when the request names an event; without one
    # GitHub leaves it PENDING.
    jq -c . <<<"$INPUT" >> "$WORK/review-requests"
    [ ! -f "$WORK/review-rejects" ] || http 422 "Unprocessable Entity: Line could not be resolved"
    [ ! -f "$WORK/review-null" ] || { echo '{}'; exit; }
    st=$(jq -r 'if .event == "COMMENT" then "COMMENTED" else "PENDING" end' <<<"$INPUT")
    [ ! -f "$WORK/review-pending" ] || st=PENDING
    k=$(jq '[.[] | select(.review)] | length' "$THREADS")
    edit --argjson r "$INPUT" --argjson k "$k" --arg st "$st" '. + [$r.comments | to_entries[]
      | {id: (2000 + 100 * ($k + .key) | tostring), isResolved: false, author: "reviewer-bot", body: .value.body, replies: [], review: $st}]'
    jq '.comments' <<<"$INPUT" > "$WORK/last-review"
    jq -n --arg st "$st" '{id: 901, state: $st}' ;;
  "POST pulls/"*/comments/*/replies)
    id=${P%/replies}; id=${id##*/}; param body > "$REPLIED"
    edit --arg id "$id" --arg b "$(param body)" 'map(if .id == $id then .replies += [$b] else . end)'
    echo '{"id": 1999}' ;;

  # Whether a thread is resolved: GraphQL, or the session's route without it.
  "POST graphql")
    fails resolved-fails
    case $(param query) in
      mutation*) printf 'RESOLVED' > "$RESOLVED"; id=$(param id)
        edit --arg id "${id#PRRT_}" 'map(if .id == $id then .isResolved = true else . end)'
        echo '{"data": {"resolveReviewThread": {"thread": {"isResolved": true}}}}' ;;
      *) jq 'map({id: "PRRT_\(.id)", isResolved, comments: {nodes: [{url: "https://github.com/o/r/pull/77#discussion_r\(.id)"}]}})' "$THREADS" | pages \
           | jq -c '{data: {repository: {pullRequest: {reviewThreads: {pageInfo: {}, nodes: .}}}}}' ;;
    esac ;;
  "GET pulls/"*/ccr/review_threads)
    fails resolved-fails
    jq 'map((.id | tonumber) as $id | {resolved: .isResolved, comment_ids: [range($id; $id + 1 + (.replies | length))]})' "$THREADS" ;;
  "POST pulls/"*/ccr/comments/*/resolve)
    printf 'RESOLVED' > "$RESOLVED"; id=${P%/resolve}
    edit --arg id "${id##*/}" 'map(if .id == $id then .isResolved = true else . end)'; echo '{}' ;;

  "GET pulls/"*)
    # `gh` fails on a reference that names no PR.
    [ ! -f "$WORK/no-such-pr" ] || http 404 "Not Found"
    fails head-read-fails; [ "$n" != 90 ] || fails body-read-fails; fails closes-fail
    pull "$n" ;;
  "PATCH pulls/"*)
    touch "$WORK/edited"; param body > "$WORK/pr-body"
    jq -n --arg n "$n" '{html_url: "https://github.com/o/r/pull/\($n)"}' ;;

  "GET issues/"*/sub_issues)
    fails subs-fail
    jq -c --arg n "$n" '. as $all | (.[$n].subs // []) | map({number: ., html_url: "u", body: "", state: $all[tostring].state,
      state_reason: $all[tostring].state_reason})' "$ISSUES" | pages ;;
  # A PR's comments: comments.<n>.json, else $PRCOMMENTS as posted, where a
  # line that starts with a marker ends a comment.
  "GET issues/"*/comments)
    fails comments-fail; js="$WORK/comments.$n.json"
    if [ -f "$js" ]; then jq .comments "$js"
    else jq -Rs 'reduce split("\n")[] as $l ([""]; if $l | startswith("<!-- stenswf-") then .[-1] += $l | . + [""] else .[-1] += $l + "\n" end)
      | map(select(test("\\S")) | {body: ., authorAssociation: "OWNER"})' "$PRCOMMENTS"; fi \
      | jq --arg me "$(cat "$ME")" "$REST_JQ"'map(.author = (if .viewerDidAuthor then $me else "someone" end) | rest_comment)' | pages ;;
  "POST issues/"*/comments)
    js="$WORK/comments.$n.json"
    if [ -f "$js" ]; then
      jq --arg b "$(param body)" '.comments += [{body: $b, authorAssociation: "NONE", viewerDidAuthor: true}]' "$js" > "$js.t" && mv "$js.t" "$js"
    fi
    { param body; printf '\n\n'; } >> "$PRCOMMENTS"; echo '{"html_url": "u"}' ;;
  "GET issues/"*)
    fails "read-fails-$n"
    jq --arg n "$n" '.[$n] | {number: ($n | tonumber), html_url: "https://github.com/o/r/issues/\($n)", title, body, state, state_reason,
      parent_issue_url: (if .parent then "https://api.github.com/repos/o/r/issues/\(.parent)" else null end)}' "$ISSUES" ;;
  *) echo "fake gh: unhandled: $*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/gh"
PATH="$WORK:$PATH"

# --- fingerprint stability (offline) --------------------------------------
# Same finding located at different diff lines fingerprints identically,
# because line number is never an input; a different finding differs.
fp_line10=$(fingerprint "src/foo.js" "function bar" "unchecked null deref")
fp_line42=$(fingerprint "src/foo.js" "function bar" "unchecked null deref")
assert_eq "fingerprint is stable across a line-shifting diff" "$fp_line10" "$fp_line42"
fp_other=$(fingerprint "src/foo.js" "function baz" "unchecked null deref")
assert_ne "fingerprint discriminates distinct findings" "$fp_line10" "$fp_other"
[ "${#fp_line10}" -ge 8 ] && ok "fingerprint is a non-trivial hash" || fail "fingerprint is a non-trivial hash"

# --- cross-cutting finding: one site, one anchor, in any order ------------
# A finding spanning several places is posted once, on the first site by
# path then line, with the sorted symbol list as its anchor. Lines pick the
# site; they never reach the hash, so a line shift or a reordering dedupes.
x1=$(cross_anchor "src/b.sh:40:emit_out" "src/a.sh:90:read_out" "src/a.sh:12:set_out")
x2=$(cross_anchor "src/a.sh:30:set_out" "src/b.sh:7:emit_out" "src/a.sh:95:read_out")
assert_eq "cross_anchor picks the first site by path then line" "$x1" $'src/a.sh\t12\temit_out,read_out,set_out'
assert_eq "cross_anchor's path and anchor survive a reorder and line shift" "$(cut -f1,3 <<<"$x2")" "$(cut -f1,3 <<<"$x1")"

# --- a pass posts its findings as ONE submitted review (#43) ---------------
# A thread created on its own joins the poster's PENDING review, which only
# that account can see. The pass queues its findings and posts them together
# in one review with event COMMENT, so every thread is visible at once.
cp "$THREADS" "$WORK/threads.before-review"
Q="$WORK/findings.jsonl"; : > "$Q"
fp=$(fingerprint "src/foo.js" "function bar" "unchecked null deref")
fp2=$(fingerprint "src/bar.js" "function qux" "missing await")
queue_finding "$Q" "src/foo.js" 10 "$fp" "unchecked null deref"
queue_finding "$Q" "src/bar.js" 4 "$fp2" "missing await"
queue_finding "$Q" "src/foo.js" 30 "$fp" "unchecked null deref"   # same finding, met twice
OUT=$(post_findings 77 "$Q"); RC=$?
assert_eq "post_findings succeeds" "$RC" "0"
assert_eq "a pass with two findings sends one review" "$(wc -l < "$WORK/review-requests" | tr -d ' ')" "1"
REQ=$(cat "$WORK/review-requests")
assert_eq "the review is submitted as a comment" "$(jq -r .event <<<"$REQ")" "COMMENT"
assert_eq "a fingerprint queued twice is posted once" "$(jq -r '.comments | map(.path + ":" + (.line | tostring)) | join(" ")' <<<"$REQ")" "src/foo.js:10 src/bar.js:4"
assert_match "each thread body carries its stenswf-fp marker" "$(jq -r '.comments[0].body' <<<"$REQ")" "<!-- stenswf-fp: $fp -->"
assert_match "each thread body keeps the finding text" "$(jq -r '.comments[1].body' <<<"$REQ")" "missing await"
assert_eq "and is on the reviewed head" "$(jq -r .commit_id <<<"$REQ")" "$(cat "$HEADOID")"
assert_eq "every thread the pass posts is on a submitted review" \
  "$(jq -r '[.[] | select(.review) | .review] | join(",")' "$THREADS")" "COMMENTED,COMMENTED"
assert_eq "post_findings prints each verified fingerprint once, so each claim clears once" "$OUT" "$fp
$fp2"

: > "$WORK/review-requests"; : > "$WORK/empty.jsonl"
OUT=$(post_findings 77 "$WORK/empty.jsonl"); RC=$?
assert_eq "a pass with no findings posts no review" "$RC/$OUT/$(cat "$WORK/review-requests")" "0//"
OUT=$(post_findings 77 "$WORK/no-such-queue.jsonl" 2>/dev/null); RC=$?
assert_eq "a missing queue is an error, not an empty pass" "$RC/$OUT/$(cat "$WORK/review-requests")" "1//"
queue_finding "$WORK/no-such-dir/findings.jsonl" "src/foo.js" 1 "$fp" "x" 2>/dev/null \
  && fail "queue_finding fails when it cannot append" || ok "queue_finding fails when it cannot append"

# A review that stays pending is not posted. Its draft is visible to this
# account only, so it must not count for dedup, clearing or convergence on
# the retry: every read of the threads stops until the owner settles it.
: > "$PRCOMMENTS"
note_unverified 77 "0badf00d0009" "Unverified (environment): draft only — needs a replica set"
: > "$Q"; queue_finding "$Q" "src/foo.js" 11 "0badf00d0009" "draft only"
touch "$WORK/review-pending"
OUT=$(post_findings 77 "$Q" 2>"$WORK/err"); RC=$?
rm -f "$WORK/review-pending"
assert_eq "a review that stays pending is not reported as posted" "$RC/$OUT" "1/"
assert_match "and says so" "$(cat "$WORK/err")" "PENDING"
list_fingerprints 77 >/dev/null 2>"$WORK/err" && fail "the retry's dedup read stops on the draft" \
  || ok "the retry's dedup read stops on the draft"
assert_match "and says how to recover" "$(cat "$WORK/err")" "Submit or discard that review"
clear_unverified 77 "0badf00d0009" 2>/dev/null && fail "the draft does not clear the claim" \
  || ok "the draft does not clear the claim"
assert_eq "the claim stays live" "$(list_unverified 77 | cut -f1)" "0badf00d0009"
converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >/dev/null 2>&1; RC=$?
assert_eq "the reviewer does not converge over the draft" "$RC" "1"
cp "$WORK/threads.before-review" "$THREADS"; : > "$WORK/review-requests"; : > "$PRCOMMENTS"; : > "$WORK/review-calls"

# --- nothing opens a pending review ---------------------------------------
# A lone thread, or a review without an event, leaves a draft that only the
# posting account sees, and blocks that account's next review.
GHB=$(cat "$SCRIPTS/forge/github.sh")
assert_eq "every review the forge posts names an event" \
  "$(grep -cE '"[$]p/reviews" (-f event=APPROVE|--input)' <<<"$GHB"):$(grep -c 'X POST "[$]p/reviews"' <<<"$GHB"):$(grep -c 'event: "COMMENT"' <<<"$GHB")" "2:2:1"
assert_nomatch "and no thread is created on its own" "$GHB" 'X POST "$p/comments"$'

# --- pagination: every thread is returned, not just the first page --------
# The fake serves two comments per page. A reader that stops at one
# sees only the first ones and reports false convergence over the rest.
listing=$(list_threads 77)
assert_eq "list_threads pages past the first page" "$(printf '%s\n' "$listing" | grep -c .)" "5"
assert_match "list_threads reaches a thread on the second page" "$listing" "1300"

# --- list_open_threads returns node-id + author + body --------------------
listing=$(list_open_threads 77)
assert_match "list_open_threads returns the open thread node-id" "$listing" "1100"
assert_match "list_open_threads returns the thread author"       "$listing" "reviewer-bot"
assert_match "list_open_threads surfaces the fingerprint body"   "$listing" "stenswf-fp: deadbeef0001"
assert_nomatch "list_open_threads excludes resolved threads"     "$listing" "1300"

# --- named thread filters -------------------------------------------------
ids_of() { cut -f1 | sort | tr '\n' ' '; }
assert_eq "list_unmarked_threads lists threads with no disposition" \
  "$(list_unmarked_threads 77 | ids_of)" "1100 1200 1500 "
assert_eq "list_left_open_threads lists left-open threads with a fingerprint" \
  "$(list_left_open_threads 77 | ids_of)" "1400 "
cp "$THREADS" "$WORK/threads.saved"
jq '. + [{"id":"1800","isResolved":false,"author":"human-dev","body":"no marker",
  "replies":["verified: intended\n\n<!-- stenswf-left-open: intended -->"]}]' \
  "$WORK/threads.saved" > "$THREADS"
assert_nomatch "list_left_open_threads skips a thread without a fingerprint" \
  "$(list_left_open_threads 77)" "1800"
jq --arg b $'<!-- a marker -->\n\n**High** — subject line\n```diff\n-long\n+diff\n```' '. + [{"id":"1801","isResolved":false,"author":"human-dev","body":$b,
  "replies":["checked\n\n<!-- stenswf-left-open: by design, D4 -->","thanks"]},
  {"id":"1802","isResolved":false,"author":"human-dev","body":("x" * 300),"replies":[]}]' "$WORK/threads.saved" > "$THREADS"
assert_eq "open_thread_summary gives the disposition, its reason and the subject, no body" \
  "$(open_thread_summary 77 | grep '^1801')" $'1801\thuman-dev\tleft-open\tby design, D4\t**High** — subject line'
assert_eq "a long subject is cut, and no reason is an empty column" "$(open_thread_summary 77 | grep '^1802')" \
  $'1802\thuman-dev\tnone\t\t'"$(printf 'x%.0s' $(seq 120))"
assert_eq "it lists the open threads, all and only" "$(open_thread_summary 77 | cut -f1)" "$(list_open_threads 77 | cut -f1)"
cp "$WORK/threads.saved" "$THREADS"

# --- a body with a literal quote does not corrupt the listing (#17) --------
# `tojson | @tsv` double-escaped a `"` in the body, so a single HTML-quoting
# thread made every list_* call fail its downstream jq parse. The listing
# must survive it and still surface the thread whole.
assert_match "list_open_threads survives a quote in a thread body" "$listing" "1500"
assert_match "a quoted body's fingerprint is still surfaced"       "$listing" "stenswf-fp: deadbeef0005"
assert_match "a quoted body round-trips intact"                    "$listing" 'href='

# --- list surfaces open threads regardless of author ----------------------
# The implementer must act on every open thread, including human-authored
# ones — not just the paired reviewer's (PRD #12, D3/D7).
assert_match "list_open_threads surfaces a human-authored open thread" "$listing" "human-dev"

# --- dedup set spans resolved threads -------------------------------------
# A finding the implementer already fixed and resolved must still suppress
# a repost, so the fingerprint set is drawn from ALL threads.
fps=$(list_fingerprints 77)
assert_match "list_fingerprints includes an open thread's fingerprint"     "$fps" "deadbeef0001"
assert_match "list_fingerprints includes a RESOLVED thread's fingerprint"  "$fps" "deadbeef0003"

# --- disposition: an untouched open thread is not handled -----------------
disp_of() { list_threads 77 | awk -F'\t' -v id="$1" '$1==id{print $4}'; }
assert_eq "an untouched open thread has no disposition" "$(disp_of 1200)" "none"

# --- a disposition older than the newest comment page is still found ------
# 1400's left-open reply sits behind newer chatter, on a later page.
assert_eq "a left-open marker behind a full comment page is still seen" "$(disp_of 1400)" "left-open"

# Whether a thread is resolved is a second read, and it must fail LOUDLY.
# Swallowed, it turns a handled thread into disposition `none` — the implementer would re-verify and re-reply to
# a thread it had already answered, and the reviewer would never converge.
: > "$WORK/resolved-fails"
list_threads 77 >/dev/null 2>&1 \
  && fail "a failed read of the resolved flags aborts the listing" \
  || ok "a failed read of the resolved flags aborts the listing"
for f in list_unmarked_threads list_left_open_threads; do
  "$f" 77 >/dev/null 2>&1 && fail "$f fails when the read fails" || ok "$f fails when the read fails"
done
rm -f "$WORK/resolved-fails"

# --- submit_approval / read_review_decision -------------------------------
assert_eq "review decision starts un-approved" "$(read_review_decision 77)" ""
submit_approval 77 "nothing more to say"
assert_eq "submit_approval flips the review decision to APPROVED" "$(read_review_decision 77)" "APPROVED"

# --- convergence when reviewer and author are ONE identity ----------------
# GitHub refuses an approval from the PR's own author, which is the normal
# case when one person runs both harnesses. Without a fallback the
# reviewer's stop condition could never be met and both loops would run to
# their cap forever.
printf 'REVIEW_REQUIRED' > "$STATE"; : > "$PRCOMMENTS"
printf 'pr-author\n' > "$ME"          # reviewer IS the author
assert_can_approve 77 && fail "assert_can_approve refuses the PR author" || ok "assert_can_approve refuses the PR author"
signal_convergence 77 "reviewer loop: nothing more to say"
assert_eq "a formal approval is not attempted" "$(read_review_decision 77)" ""
assert_match "convergence falls back to a marker comment" "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->"
# A marker is not an approval. Reporting it as one would tell the user the
# PR is reviewed while branch protection and every human still see it isn't.
assert_eq "a marker reads as converged, not approved" "$(read_convergence 77)" "converged"

# Convergence is a statement about a REVISION. Once the implementer pushes,
# an older signal must stop counting — or a fix no reviewer has seen reads
# as approval of itself.
printf '5ccccccccccccccccccccccccccccccccccccccc' > "$HEADOID"
assert_eq "a signal from an earlier head reads as pending" "$(read_convergence 77)" "pending"
# Only the marker line signal_convergence writes counts, not a quote of it.
printf 'Example: `<!-- stenswf-converged: %s -->`\n\n' "$(cat "$HEADOID")" >> "$PRCOMMENTS"
assert_eq "a quoted head marker leaves read_convergence pending" "$(read_convergence 77)" "pending"
signal_convergence 77 "reviewer loop: nothing more to say"
assert_eq "re-signalling covers the new head" "$(read_convergence 77)" "converged"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' > "$HEADOID"

printf 'reviewer-bot\n' > "$ME"; : > "$PRCOMMENTS"; printf 'REVIEW_REQUIRED' > "$STATE"
assert_can_approve 77 && ok "assert_can_approve allows a distinct identity" || fail "assert_can_approve allows a distinct identity"
assert_eq "an un-approved PR reads as pending" "$(read_convergence 77)" "pending"
signal_convergence 77 "reviewer loop: nothing more to say"
assert_eq "a distinct identity approves formally" "$(read_review_decision 77)" "APPROVED"
assert_eq "a formal approval reads as approved" "$(read_convergence 77)" "approved"
# The SHA marker rides along with the approval so freshness has ONE rule:
# a GitHub approval otherwise survives new commits unless the repository
# happens to dismiss stale reviews, and the protocol must not depend on
# that setting.
assert_match "the approval is pinned to the head it approved" \
  "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->"
printf '5ccccccccccccccccccccccccccccccccccccccc' > "$HEADOID"
assert_eq "an approval does not carry to a newer head" "$(read_convergence 77)" "pending"

# The reviewer signals about the commit it READ, which is not necessarily
# the head by the time it finishes — the implementer may have pushed mid-pass.
: > "$PRCOMMENTS"
signal_convergence 77 "reviewer loop: nothing more to say" "5ddddddddddddddddddddddddddddddddddddddd"
assert_match "the marker names the reviewed commit, not the current head" \
  "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5ddddddddddddddddddddddddddddddddddddddd -->"
assert_eq "and a head the reviewer never read stays pending" "$(read_convergence 77)" "pending"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' > "$HEADOID"

# Comments that cannot be read are not "no marker yet". A loop told
# `pending` would wait out a convergence it never saw, so read_convergence
# fails instead, printing no verdict, and _converged_on tells the two apart.
printf 'pr-author\n' > "$ME"; : > "$PRCOMMENTS"; printf 'REVIEW_REQUIRED' > "$STATE"
signal_convergence 77 "reviewer loop: nothing more to say"
touch "$WORK/comments-fail"
OUT=$(read_convergence 77 2>"$WORK/convergence-err"); RC=$?
_converged_on 77 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; RC_ON=$?
rm -f "$WORK/comments-fail"
assert_eq "unreadable comments: read_convergence fails" "$RC" "1"
assert_eq "unreadable comments: read_convergence prints no verdict, not pending" "$OUT" ""
assert_match "unreadable comments: read_convergence names the failed read" \
  "$(cat "$WORK/convergence-err")" "could not read the comments of PR 77"
assert_eq "unreadable comments: _converged_on returns 2" "$RC_ON" "2"
_converged_on 77 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; RC_ON=$?
assert_eq "a marker for the head: _converged_on returns 0" "$RC_ON" "0"
assert_eq "readable again: the marker reads as converged" "$(read_convergence 77)" "converged"
: > "$PRCOMMENTS"
_converged_on 77 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; RC_ON=$?
assert_eq "no marker: _converged_on returns 1" "$RC_ON" "1"
assert_eq "readable comments with no marker still read as pending" "$(read_convergence 77)" "pending"

# --- convergence without approval: claims that still need a human ---------
# A claim the reviewer could not prove (references/review-proof.md) is not a
# finding, but the PR must not look reviewed while it stands. --no-approve
# converges the loop and withholds the approval, even from an identity that
# could give one.
printf 'reviewer-bot\n' > "$ME"; : > "$PRCOMMENTS"; printf 'REVIEW_REQUIRED' > "$STATE"
assert_eq "no claims recorded yet" "$(list_unverified 77)" ""
note_unverified 77 "abc123def456" "Unverified (environment): stale read under failover — needs a replica set"
note_unverified 77 "abc123def456" "Unverified (environment): stale read under failover — needs a replica set"
assert_eq "a claim is recorded once per fingerprint" \
  "$(grep -c 'stenswf-unverified: abc123def456' "$PRCOMMENTS")" "1"
assert_eq "list_unverified prints the fingerprint and the claim" "$(list_unverified 77)" \
  "$(printf 'abc123def456\tUnverified (environment): stale read under failover — needs a replica set')"
signal_convergence --no-approve 77 "reviewer loop: nothing more to say, but not approved.

## Needs a human
- Unverified (environment): stale read under failover — needs a replica set" "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
assert_eq "--no-approve submits no approval, even for an identity that may approve" \
  "$(read_review_decision 77)" ""
assert_match "--no-approve still posts the marker for the reviewed head" \
  "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->"
assert_match "the marker comment lists the claims under Needs a human" \
  "$(cat "$PRCOMMENTS")" "## Needs a human"
assert_eq "the implementer reads converged, not approved" "$(read_convergence 77)" "converged"
printf 'REVIEW_REQUIRED' > "$STATE"; : > "$PRCOMMENTS"

# --- clearing: only live claims need a human ----------------------------
# A later pass that proves a claim clears its note; a human dismisses one by
# deleting its comment. Either way it stops withholding approval.
CLAIM="Unverified (environment): stale read under failover — needs a replica set"
: > "$PRCOMMENTS"
note_unverified 77 "fedcba654321" "Unverified (environment): cache race — needs two nodes"
clear_unverified 77 "fedcba654321"
assert_eq "clear_unverified keeps a claim no thread on the PR carries" \
  "$(list_unverified 77 | cut -f1)" "fedcba654321"
: > "$PRCOMMENTS"
# From here on the PR carries the (already resolved) finding thread that
# proved abc123def456, so clearing that claim is allowed.
jq '. + [{"id":"1700","isResolved":true,"author":"reviewer-bot",
          "body":"proven stale read\n\n<!-- stenswf-fp: abc123def456 -->","replies":[]}]' \
  "$THREADS" > "$THREADS.t" && mv "$THREADS.t" "$THREADS"
note_unverified 77 "abc123def456" "$CLAIM"
clear_unverified 77 "abc123def456"
assert_match "clear_unverified posts the cleared marker under the same fingerprint" \
  "$(cat "$PRCOMMENTS")" "<!-- stenswf-unverified-cleared: abc123def456 -->"
assert_eq "a cleared claim disappears from the list" "$(list_unverified 77)" ""
clear_unverified 77 "abc123def456"
assert_eq "clearing a claim that is not live posts nothing" \
  "$(grep -c 'stenswf-unverified-cleared' "$PRCOMMENTS")" "1"
note_unverified 77 "abc123def456" "$CLAIM"
assert_eq "a claim noted again after clearing is live again" "$(list_unverified 77)" \
  "$(printf 'abc123def456\t%s' "$CLAIM")"
: > "$PRCOMMENTS"
note_unverified 77 "abc123def456" "$CLAIM"
note_unverified 77 "fedcba654321" "Unverified (environment): cache race — needs two nodes"
grep -v -e 'stale read under failover' -e 'stenswf-unverified: abc123def456' "$PRCOMMENTS" > "$WORK/c.t" \
  && mv "$WORK/c.t" "$PRCOMMENTS"                # a human deleted the first note
assert_eq "a deleted note disappears from the list" "$(list_unverified 77 | cut -f1)" "fedcba654321"

# A failed comment read must never read as "no claims" — that is approval.
: > "$PRCOMMENTS"; touch "$WORK/comments-fail"
note_unverified 77 "abc123def456" "$CLAIM" 2>/dev/null \
  && fail "note_unverified fails when the comments cannot be read" \
  || ok "note_unverified fails when the comments cannot be read"
clear_unverified 77 "abc123def456" 2>/dev/null \
  && fail "clear_unverified fails when the comments cannot be read" \
  || ok "clear_unverified fails when the comments cannot be read"
assert_eq "neither posts on a failed read" "$(cat "$PRCOMMENTS")" ""
rm -f "$WORK/comments-fail"

# --- converge_or_hold: the reviewer's stop decision ------------------------
# Run with every thread handled and distinct reviewer and author identities,
# so the only thing between the pass and an approval is the claims read.
cp "$THREADS" "$WORK/threads.saved"
jq 'map(.isResolved = true)' "$WORK/threads.saved" > "$THREADS"
printf 'reviewer-bot\n' > "$ME"; printf 'pr-author\n' > "$AUTHOR"
reset_converge() { : > "$PRCOMMENTS"; : > "$WORK/review-calls"; printf 'REVIEW_REQUIRED' > "$STATE"; }

reset_converge
note_unverified 77 "abc123def456" "$CLAIM"
touch "$WORK/comments-fail"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 2>"$WORK/err"); RC=$?
rm -f "$WORK/comments-fail"
assert_eq "a failed comments read returns non-zero" "$RC" "1"
assert_match "and says the read failed" "$(cat "$WORK/err")" "could not read the unverified claims"
assert_nomatch "a failed comments read submits no approval" "$(cat "$WORK/review-calls")" "approve"
assert_nomatch "a failed comments read posts no convergence marker" \
  "$(cat "$PRCOMMENTS")" "stenswf-converged"
assert_eq "the PR stays un-approved" "$(read_review_decision 77)" ""

reset_converge
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
assert_eq "with no claims it converges" "$RC" "0"
assert_eq "with no claims it takes the approval route" "$OUT" "approved-route"
assert_match "with no claims a distinct identity approves" "$(cat "$WORK/review-calls")" "approve"
assert_match "and pins the marker to the reviewed head" "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->"

reset_converge
note_unverified 77 "abc123def456" "$CLAIM"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
assert_eq "with a live claim it still converges" "$RC" "0"
assert_eq "with a live claim it reports the hold" "$OUT" "needs-human 1"
assert_nomatch "with a live claim it submits no approval" "$(cat "$WORK/review-calls")" "approve"
assert_match "the marker lists the claim under Needs a human" "$(cat "$PRCOMMENTS")" "## Needs a human
- $CLAIM"
assert_match "the --no-approve marker names the reviewed head" "$(cat "$PRCOMMENTS")" "<!-- stenswf-converged: 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb -->"

clear_unverified 77 "abc123def456"; : > "$WORK/review-calls"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
assert_eq "once the only claim is cleared it approves" "$OUT/$RC" "approved-route/0"
assert_match "the approval is submitted" "$(cat "$WORK/review-calls")" "approve"

# A thread GitHub rejects must not clear the claim it was meant to prove.
# Zero open threads, one live claim, distinct identities: the documented
# post-then-clear sequence keeps the claim live and the PR unapproved.
REJ="Unverified (environment): lost write on failover — needs a replica set"
for mode in review-rejects review-null; do
  reset_converge
  note_unverified 77 "0badf00d0001" "$REJ"
  touch "$WORK/$mode"
  : > "$Q"; queue_finding "$Q" "src/store.js" 12 "0badf00d0001" "lost write on failover"
  OUT=$(post_findings 77 "$Q" 2>"$WORK/err"); RC=$?
  rm -f "$WORK/$mode"
  assert_eq "$mode: post_findings fails" "$RC" "1"
  assert_eq "$mode: post_findings prints no fingerprint" "$OUT" ""
  [ "$mode" = review-null ] || assert_match "$mode: publication is unconfirmed, never called rejected" "$(cat "$WORK/err")" "could not confirm that the review was published"
  [ "$mode" = review-rejects ] || assert_match "$mode: the state and the count are reported" "$(cat "$WORK/err")" "the review is incomplete: state null, 1 of 1 threads"
  clear_unverified 77 "0badf00d0001"
  assert_eq "$mode: a clear without a thread leaves the claim live" \
    "$(list_unverified 77 | cut -f1)" "0badf00d0001"
  OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
  assert_eq "$mode: the next zero-finding pass holds for a human" "$OUT/$RC" "needs-human 1/0"
  assert_nomatch "$mode: and submits no approval" "$(cat "$WORK/review-calls")" "approve"
done

# Posted, but the clear was lost (a crash, a failed read): the next pass finds
# the fingerprint already on the PR and retries the clear before it skips.
reset_converge
note_unverified 77 "0badf00d0002" "$REJ"
: > "$Q"; queue_finding "$Q" "src/store.js" 12 "0badf00d0002" "lost write on failover"
OUT=$(post_findings 77 "$Q"); RC=$?
assert_eq "a posted finding prints its fingerprint" "$RC/$OUT" "0/0badf00d0002"
assert_eq "the claim stays live until it is cleared" "$(list_unverified 77 | cut -f1)" "0badf00d0002"
assert_match "the fingerprint is on the PR, so the next pass skips the finding" \
  "$(list_fingerprints 77)" "0badf00d0002"
clear_unverified 77 "0badf00d0002"
assert_eq "the next pass's retried clear releases the claim" "$(list_unverified 77)" ""
jq 'map(.isResolved = true)' "$THREADS" > "$THREADS.t" && mv "$THREADS.t" "$THREADS"   # implementer fixed it
: > "$WORK/review-calls"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
assert_eq "then the loop converges on the approval route" "$OUT/$RC" "approved-route/0"

# --- a check still to be run: the shipper's claim (#165) ---------------------
# It stands in the PR's body, which exists with the PR, so no crash after
# opening it loses the claim. PR 90 has a body of its own.
reset_converge
PC=$(pending_check 12 "rotates  on a device" "a phone"); PFP=$(sed -n 's/^<!-- stenswf-unverified: \(.*\) -->$/\1/p' <<<"$PC")
PTEXT="Unverified (environment): pending check: rotates on a device — needs a phone"
assert_eq "pending_check prints the claim and its marker" "$PC" "$PTEXT"$'\n'"<!-- stenswf-unverified: $PFP -->"
assert_ne "the same check on another slice is another claim" "$PC" "$(pending_check 13 "rotates on a device" "a phone")"
(pending_check 12 "rotates" "" >/dev/null 2>&1) && fail "a check that does not say what it needs is refused" || ok "a check that does not say what it needs is refused"
printf 'Why: x\r\n\r\n## Validation\r\n- suite: 4 passed\r\n\r\n%s\r\n\r\nCloses #12\r\n' "${PC/$'\n'/$'\r\n'}" > "$WORK/pr-body"
assert_eq "the PR's body alone makes it live, saved with CRLF too" "$(list_unverified 90)" "$PFP"$'\t'"$PTEXT"
note_pending 90 12 "rotates on a device" "a phone"
assert_eq "noting what is live posts nothing" "$(cat "$PRCOMMENTS")" ""
_pr_say 90 "$PC" >/dev/null
assert_eq "in the body and in a comment: once" "$(list_unverified 90)" "$PFP"$'\t'"$PTEXT"
: > "$PRCOMMENTS"; cp "$WORK/pr-body" "$WORK/body.saved"
printf 'It ends in `<!-- stenswf-unverified: abc1 -->`.\n\n<!-- stenswf-unverified: abc2 -->\n\nUnverified (environment): see above\n' > "$WORK/pr-body"
assert_eq "a marker that the body only mentions is no claim" "$(list_unverified 90)" ""
cp "$WORK/body.saved" "$WORK/pr-body"; touch "$WORK/body-read-fails"
converge_or_hold 90 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >/dev/null 2>&1; RC=$?
rm -f "$WORK/body-read-fails"
assert_eq "a body that cannot be read is not 'no claims'" "$RC:$(cat "$PRCOMMENTS" "$WORK/review-calls")" "1:"
OUT=$(converge_or_hold 90 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
assert_eq "it withholds the approval" "$OUT:$(cat "$WORK/review-calls")" "needs-human 1:"
assert_match "and is listed for the human" "$(cat "$PRCOMMENTS")" "## Needs a human
- $PTEXT"
# A finding on the same spot proves something about the code, not the check.
cp "$THREADS" "$WORK/threads.pending"
jq --arg fp "$PFP" '. + [{"id":"1800","isResolved":true,"author":"reviewer-bot","body":"x\n\n<!-- stenswf-fp: \($fp) -->","replies":[]}]' "$THREADS" > "$THREADS.t" && mv "$THREADS.t" "$THREADS"
clear_unverified 90 "$PFP"; RC=$?
assert_eq "a review pass never clears it, not even with a thread of that fingerprint" "$RC:$(list_unverified 90 | cut -f1)" "0:$PFP"
cp "$WORK/threads.pending" "$THREADS"
check_verified 90 "$PFP" " " 2>/dev/null; RC=$?
assert_eq "cleared only with a result" "$RC:$(list_unverified 90 | cut -f1)" "2:$PFP"
check_verified 90 "$PFP" "turned it on a Pixel 8 at 5bbbbbb: the menu follows"
assert_eq "run, with its result: cleared, though the body still has the lines" "$?:$(list_unverified 90)" "0:"
assert_match "the result is on the PR" "$(cat "$PRCOMMENTS")" "Verified: turned it on a Pixel 8 at 5bbbbbb: the menu follows"
check_verified 90 "$PFP" "again" 2>"$WORK/err"; RC=$?
assert_eq "what is no live claim is not reported as cleared" "$RC:$(cat "$WORK/err")" "1:check_verified: $PFP is no live claim on PR 90"
: > "$WORK/review-calls"
assert_eq "then the reviewer approves" "$(converge_or_hold 90 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")" "approved-route"
note_pending 90 12 "rotates on a device" "a phone"
assert_eq "a later commit made it stale: live again" "$(list_unverified 90 | cut -f1)" "$PFP"
echo "Closes #12" > "$WORK/pr-body"; : > "$PRCOMMENTS"
assert_eq "the owner takes its lines out of the body: dismissed" "$(list_unverified 90)" ""
rm -f "$WORK/pr-body"

reset_converge
cp "$WORK/threads.saved" "$THREADS"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); RC=$?
assert_eq "unhandled threads hold convergence" "$RC/$OUT" "2/unhandled 3"
assert_eq "and nothing is posted" "$(cat "$PRCOMMENTS")$(cat "$WORK/review-calls")" ""

jq 'map(.isResolved = true)' "$WORK/threads.saved" > "$THREADS"
touch "$WORK/threads-fail"
OUT=$(converge_or_hold 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 2>/dev/null); RC=$?
rm -f "$WORK/threads-fail"
assert_eq "a failed thread read returns non-zero" "$RC" "1"
assert_eq "and posts nothing" "$(cat "$PRCOMMENTS")$(cat "$WORK/review-calls")" ""
list_threads 77 >/dev/null 2>&1 && ok "list_threads reads when GitHub answers" || fail "list_threads reads when GitHub answers"
touch "$WORK/threads-fail"
list_threads 77 >/dev/null 2>&1 && fail "list_threads fails when the thread query fails" \
  || ok "list_threads fails when the thread query fails"
rm -f "$WORK/threads-fail"
cp "$WORK/threads.saved" "$THREADS"; reset_converge

# --- remote head synchronisation ------------------------------------------
# The loops wake on the REMOTE head moving; a pass that then reads a stale
# working tree reviews the very commit it already reviewed.
assert_eq "fetch_pr_head reports the PR's remote head" "$(fetch_pr_head 77)" "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
assert_pr_synced 77 2>/dev/null && ok "assert_pr_synced passes when local matches the PR head" || fail "assert_pr_synced passes when local matches the PR head"
printf 'sha-newer\n' > "$HEADOID"
assert_pr_synced 77 2>/dev/null && fail "assert_pr_synced refuses a stale working tree" || ok "assert_pr_synced refuses a stale working tree"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$HEADOID"

# A PR opened from a fork has its branch on the fork, not on origin — and a
# same-named branch on origin fetches cleanly while pointing at a different
# commit, which is the failure that looks like success. The PR ref names the
# PR itself, and what it resolved to is checked against headRefOid.
printf 'sha-somewhere-else\n' > "$WORK/fetched"
fetch_pr_head 77 >/dev/null 2>&1 \
  && fail "fetch_pr_head refuses a ref that resolved to another commit" \
  || ok "fetch_pr_head refuses a ref that resolved to another commit"
rm -f "$WORK/fetched"

# --- sync_to_pr_head: re-established every pass ---------------------------
# The implementer waits between passes precisely because someone else may
# push. Checking once at startup proves only that the tree was current then.
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$LOCALSHA"; printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$HEADOID"
sync_to_pr_head 77 >/dev/null 2>&1 \
  && ok "sync_to_pr_head is a no-op when already current" \
  || fail "sync_to_pr_head is a no-op when already current"

printf 'sha-pushed-by-a-human\n' > "$HEADOID"
sync_to_pr_head 77 >/dev/null 2>&1 \
  && ok "sync_to_pr_head fast-forwards onto a head someone else pushed" \
  || fail "sync_to_pr_head fast-forwards onto a head someone else pushed"
assert_eq "the working tree is now the PR head" "$(git rev-parse HEAD)" "sha-pushed-by-a-human"

# Ahead is the applier's normal state between its commits and the single
# end-of-pass push. A pass restarted after an interruption keeps them.
: > "$WORK/ahead"; printf 'sha-unpushed-fix\n' > "$LOCALSHA"
OUT=$(sync_to_pr_head 77 2>&1); RC=$?
assert_eq "sync_to_pr_head keeps local commits ahead of the PR head" "$RC" "0"
assert_match "and says so" "$OUT" "ahead of PR head sha-pushed-by-a-human"
assert_eq "the working tree keeps its unpushed commits" "$(git rev-parse HEAD)" "sha-unpushed-fix"
rm -f "$WORK/ahead"; printf 'sha-pushed-by-a-human\n' > "$LOCALSHA"

# Diverged means this harness and someone else have both committed. How
# those reconcile is a merge decision, not something a sync step makes on
# its way into an edit.
: > "$WORK/diverged"; printf 'sha-divergent\n' > "$HEADOID"
sync_to_pr_head 77 >/dev/null 2>&1 \
  && fail "sync_to_pr_head refuses to reconcile a diverged branch" \
  || ok "sync_to_pr_head refuses to reconcile a diverged branch"
assert_eq "and leaves the tree exactly where it was" "$(git rev-parse HEAD)" "sha-pushed-by-a-human"
rm -f "$WORK/diverged"

# It fast-forwards whatever is checked out, so it first checks the checkout
# is on the PR's head branch (#126 review, finding 1): another branch would
# be moved onto the PR's head.
printf 'impl/99-other\n' > "$BRANCH"; printf 'sha-newer-push\n' > "$HEADOID"
OUT=$(sync_to_pr_head 77 2>&1); RC=$?
assert_eq "sync_to_pr_head on another branch than the PR's: refused" "$RC" "1"
assert_match "naming both" "$OUT" "BLOCKED: on branch impl/99-other but PR #77 targets feature-branch"
assert_eq "and moves nothing" "$(git rev-parse HEAD)" "sha-pushed-by-a-human"
printf 'feature-branch\n' > "$BRANCH"
printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$LOCALSHA"; printf '5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$HEADOID"

# --- resolve_pr: explicit arg vs current-branch default -------------------
assert_eq "resolve_pr passes an explicit PR number through" "$(resolve_pr 55)" "55"
assert_eq "resolve_pr defaults to the current branch's PR" "$(resolve_pr "")" "77"

# A URL is advertised by both skill contracts, so it has to survive into the
# place the value is actually USED: a path component
# of `refs/pull/<n>/head`. Passed through verbatim it would build the ref
# `refs/pull/https://github.com/octo-org/octo-repo/pull/77/head`.
assert_eq "resolve_pr normalises a PR URL to its number" \
  "$(resolve_pr https://github.com/octo-org/octo-repo/pull/77)" "77"
assert_eq "a normalised URL is usable where a number is required" \
  "$(fetch_pr_head "$(resolve_pr https://github.com/octo-org/octo-repo/pull/77)")" "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

: > "$WORK/no-such-pr"
resolve_pr https://github.com/octo-org/octo-repo/pull/9999 >/dev/null 2>&1 \
  && fail "resolve_pr fails on a reference that names no PR" \
  || ok "resolve_pr fails on a reference that names no PR"
rm -f "$WORK/no-such-pr"

# --- resolve_issue: GitHub's own link resolution, and loud on ambiguity ---
assert_eq "resolve_issue returns the PR's linked issue" "$(resolve_issue 77)" "121"
printf '' > "$CLOSES"
resolve_issue 77 >/dev/null 2>&1 && fail "resolve_issue fails when no issue is linked" || ok "resolve_issue fails when no issue is linked"
printf '121\n122\n' > "$CLOSES"
resolve_issue 77 >/dev/null 2>&1 && fail "resolve_issue fails on several linked issues" || ok "resolve_issue fails on several linked issues"
printf '121\n' > "$CLOSES"

# --- pr_context: one PR context for both loops ----------------------------
fm() { printf '<!-- stenswf:v1\ntype: %s\nprd_ref: %s\n-->\nbody' "$1" "$2"; }
jq -n --arg prd "$(fm PRD '')" --arg bb "$(fm bug-brief '')" \
  --arg s53 "$(fm 'slice — AFK' 53)" --arg s60 "$(fm 'slice — AFK' 60)" --arg s63 "$(fm 'slice — AFK' 63)" \
  --arg loose "$(fm 'slice — AFK' '')" '{
  "53": {body: $prd, state: "open", subs: [54, 55, 56, 57, 58]},
  "54": {body: $s53, state: "open"}, "55": {body: $s53, state: "open"},
  "56": {body: $s53, state: "closed", state_reason: "completed"},
  "57": {body: $s53, state: "closed", state_reason: "not_planned"},
  "58": {body: $s53, state: "open"},
  "60": {body: $bb, state: "open", subs: [61, 62]},
  "61": {body: $s60, state: "open"}, "62": {body: $s60, state: "open"},
  "63": {body: $prd, state: "open", title: "Unlinked"}, "64": {body: $s63, state: "open"},
  "121": {body: $loose, state: "open"}
}' > "$ISSUES"
ctx() { pr_context 77 2>"$WORK/ctx.err"; }
printf '54\n55\n' > "$CLOSES"
assert_eq "pr_context resolves the shared PRD parent, SHAs and scope" \
  "$(ctx | jq -c '[.base, .head, .parent, .mode, .target, .in_scope]')" \
  '["5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",53,"prd",53,[54,55]]'
assert_eq "pr_context reports every slice's delivery status" \
  "$(ctx | jq -c '[.slices[] | "\(.number):\(.status)"]')" \
  '["54:proposed","55:proposed","56:delivered","57:abandoned","58:not-in-pr"]'
printf '53\n54\n55\n' > "$CLOSES"
assert_eq "closing the PRD itself keeps it as the parent" \
  "$(ctx | jq -c '[.parent, .mode, .in_scope]')" '[53,"prd",[53,54,55]]'
printf '61\n62\n' > "$CLOSES"
assert_eq "a bug-brief parent selects bug-brief mode" "$(ctx | jq -r .mode)" "bug-brief"

printf '54\n55\n' > "$CLOSES"
assert_eq "STENSWF_LOOP_TARGET may name a closed slice and keeps prd mode" \
  "$(STENSWF_LOOP_TARGET=55 ctx | jq -c '[.target, .mode, .parent]')" '[55,"prd",53]'
printf '61\n62\n' > "$CLOSES"
assert_eq "a bug-brief child as target keeps bug-brief mode" \
  "$(STENSWF_LOOP_TARGET=61 ctx | jq -c '[.target, .mode]')" '[61,"bug-brief"]'
printf '54\n' > "$CLOSES"
assert_eq "a single slice's parent as target keeps slice mode" \
  "$(STENSWF_LOOP_TARGET=53 ctx | jq -c '[.target, .mode]')" '[53,"slice"]'
printf '54\n55\n' > "$CLOSES"
assert_eq "STENSWF_LOOP_TARGET may name the shared parent" "$(STENSWF_LOOP_TARGET=53 ctx | jq -r .target)" "53"
STENSWF_LOOP_TARGET=58 ctx >/dev/null && fail "STENSWF_LOOP_TARGET outside the PR fails" || ok "STENSWF_LOOP_TARGET outside the PR fails"
assert_match "and names the allowed set" "$(cat "$WORK/ctx.err")" "allowed: 54 55 53"
assert_eq "a logging STENSWF_ISSUE is not a loop target" "$(STENSWF_ISSUE=58 ctx | jq -r .target)" "53"

printf '54\n61\n' > "$CLOSES"
ctx >/dev/null && fail "different parents fail" || ok "different parents fail"
assert_match "with ROUTE_HEAVY naming issues and parents" "$(cat "$WORK/ctx.err")" \
  "BLOCKED: PR #77 closes issues of different parents (issue→parent: #54→53 #61→60)"

printf '121\n' > "$CLOSES"
assert_eq "a single closed issue resolves as today" \
  "$(ctx | jq -c '[.target, .mode, .parent, .in_scope]')" '[121,"slice",null,[121]]'
assert_eq "and resolve_issue still agrees" "$(resolve_issue 77)" "121"

# --- prd_target: the branch and PR a slice ships on with prScope=prd -------
# Issues as above, plus titles; PRD 53 has open slices 54, 55, 58.
jq '."53".title = "One PR per PRD!"' "$ISSUES" > "$ISSUES.t" && mv "$ISSUES.t" "$ISSUES"
tgt() { prd_target "$1" 2>"$WORK/tgt.err"; }
# openpr <number> <head> <base> <closes...>: one open PR, appended to the list.
openpr() { local n=$1 h=$2 b=$3; shift 3
  jq --argjson n "$n" --arg h "$h" --arg b "$b" --args '. + [{number: $n, headRefName: $h, baseRefName: $b,
    closingIssuesReferences: [$ARGS.positional[] | {number: tonumber}]}]' "$@" < "$WORK/open-prs.json" > "$WORK/open-prs.t" \
    && mv "$WORK/open-prs.t" "$WORK/open-prs.json"; }
printf 'main\n' > "$BRANCH"; echo '[]' > "$WORK/open-prs.json"; : > "$WORK/remote-heads"; : > "$WORK/merged-heads"
assert_eq "the first slice of a PRD opens a PR on impl/<PRD>-<slug>" \
  "$(tgt 54)" '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":null,"closes":[54]}'
assert_eq "a slice with no prd_ref keeps slice scope (no output)" "$(tgt 121)" ""
cp "$ISSUES" "$ISSUES.saved"
jq '."53".title = "Archive stale folders with --archive flag and more"' "$ISSUES.saved" > "$ISSUES"
assert_eq "the PRD branch slug comes from branch-slug.sh: whole words, one dash" \
  "$(tgt 54 | jq -r .branch)" "impl/53-archive-stale-folders-with-archive-flag"
mv "$ISSUES.saved" "$ISSUES"

openpr 90 impl/53-one-pr-per-prd main 54; openpr 91 impl/530-x main 54
openpr 92 impl/53-elsewhere main 121; openpr 93 impl/53-release release 54
assert_eq "a later slice reuses the PRD's open PR and adds itself" \
  "$(tgt 55)" '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[55]}'
echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-one-pr-per-prd main 54 55
assert_eq "the last open slice also closes the PRD" \
  "$(tgt 58)" '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[58,53]}'
assert_eq "a slice already in the PR adds nothing" "$(tgt 55 | jq -c .closes)" '[]'

openpr 94 impl/53-one-pr-per-prd-2 main 56
tgt 55 >/dev/null && fail "two open PRs of one PRD are refused" || ok "two open PRs of one PRD are refused"
assert_match "as ambiguous, naming both" "$(cat "$WORK/tgt.err")" "BLOCKED: PRD #53 has several open PRs (#90 #94)"
touch "$WORK/prlist-fail"
tgt 55 >/dev/null && fail "a failed PR lookup is an error, not no PR" || ok "a failed PR lookup is an error, not no PR"
rm "$WORK/prlist-fail"
echo '[]' > "$WORK/open-prs.json"; openpr 95 impl/53-mixed main 54 61
tgt 55 >/dev/null && fail "a PRD PR that also closes another parent's issue is refused" \
  || ok "a PRD PR that also closes another parent's issue is refused"
assert_match "with the same message as pr_context, plus the incoming slice" "$(cat "$WORK/tgt.err")" \
  "BLOCKED: PR #95 closes issues of different parents (issue→parent: #54→53 #61→60 #55→53)"

# The incoming slice joins the PR only when it shares the closed issues' parent.
cp "$ISSUES" "$ISSUES.saved"
jq '."65" = {body: ."61".body, state: "open"} | ."53".subs += [65]' "$ISSUES.saved" > "$ISSUES"
echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-one-pr-per-prd main 65
tgt 55 >/dev/null && fail "an incoming slice of another parent than the PR's issues is refused" \
  || ok "an incoming slice of another parent than the PR's issues is refused"
assert_match "naming both parents" "$(cat "$WORK/tgt.err")" "#65→60 #55→53"
# A sub-issue parent that contradicts prd_ref is a conflict, not a choice.
jq '."55".parent = 60' "$ISSUES.saved" > "$ISSUES"
echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-one-pr-per-prd main 54
tgt 55 >/dev/null && fail "a slice whose sub-issue parent differs from its prd_ref is refused" \
  || ok "a slice whose sub-issue parent differs from its prd_ref is refused"
assert_match "naming both parents" "$(cat "$WORK/tgt.err")" \
  "BLOCKED: issue #55 is a sub-issue of #60, but its prd_ref names #53"
echo '[]' > "$WORK/open-prs.json"
tgt 55 >/dev/null && fail "and refused for the first slice too" || ok "and refused for the first slice too"
printf '54\n55\n' > "$CLOSES"
ctx >/dev/null && fail "pr_context refuses the same conflict" || ok "pr_context refuses the same conflict"
jq '."55".parent = 53' "$ISSUES.saved" > "$ISSUES"
openpr 90 impl/53-one-pr-per-prd main 54
assert_eq "a sub-issue parent matching prd_ref still passes" \
  "$(tgt 55)" '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[55]}'
mv "$ISSUES.saved" "$ISSUES"; printf '121\n' > "$CLOSES"

echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-one-pr-per-prd main 54 101 102 103 104 105 106 107 108 109
tgt 55 >/dev/null && fail "an eleventh closing reference is refused" || ok "an eleventh closing reference is refused"
assert_match "naming the merge and the rollover branch" "$(cat "$WORK/tgt.err")" \
  "PR #90 already closes 10 issues; GitHub links at most ten — merge it, then the next slice opens the next free impl/53-one-pr-per-prd-<k>"
echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-old-runs main 54 101 102 103 104 105 106 107 108 109
tgt 55 >/dev/null
assert_match "a PR opened under an older title names the same rollover" "$(cat "$WORK/tgt.err")" \
  "then the next slice opens the next free impl/53-one-pr-per-prd-<k>"
echo '[]' > "$WORK/open-prs.json"; openpr 90 impl/53-one-pr-per-prd main 54 55 101 102 103 104 105 106 107
tgt 58 >/dev/null && fail "the last slice needs room for the PRD as well" || ok "the last slice needs room for the PRD as well"

echo '[]' > "$WORK/open-prs.json"; printf 'impl/53-one-pr-per-prd\nimpl/53-one-pr-per-prd-2\n' > "$WORK/remote-heads"
assert_eq "after a merge the next slice rolls over to the first free -<k>" \
  "$(tgt 55 | jq -r .branch)" "impl/53-one-pr-per-prd-3"
: > "$WORK/remote-heads"; printf 'impl/53-one-pr-per-prd\n' > "$WORK/merged-heads"
printf 'impl/53-one-pr-per-prd\n' > "$BRANCH"
assert_eq "still checked out on a merged, deleted branch, the next slice rolls over" \
  "$(tgt 55 | jq -r .branch)" "impl/53-one-pr-per-prd-2"
: > "$WORK/merged-heads"

printf 'impl/60-other\n' > "$BRANCH"
tgt 54 >/dev/null && fail "another PRD's branch is refused" || ok "another PRD's branch is refused"
assert_match "naming both PRDs" "$(cat "$WORK/tgt.err")" "slice #54 belongs to PRD #53, but impl/60-other belongs to PRD #60"
printf 'impl/53-anything\n' > "$BRANCH"
assert_eq "ownership comes from prd_ref, not the branch name" "$(tgt 55 | jq -r .branch)" "impl/53-anything"
printf 'main\n' > "$BRANCH"; echo '[]' > "$WORK/open-prs.json"
assert_eq "a slice never closes a PRD that has no sub-issues" "$(tgt 64 | jq -c .closes)" '[64]'
printf '64\n' > "$CLOSES"
assert_eq "pr_context reports a parent without sub-issues as slices unknown" "$(ctx | jq -c .slices)" "null"
touch "$WORK/subs-fail"
tgt 55 >/dev/null && fail "prd_target fails when sub-issues cannot be read" || ok "prd_target fails when sub-issues cannot be read"
ctx >/dev/null && fail "pr_context fails when sub-issues cannot be read" || ok "pr_context fails when sub-issues cannot be read"
rm "$WORK/subs-fail"
# A failed issue read is an error, not "no prd_ref" or an empty branch slug,
# also without pipefail: the skills run this script without it.
for o in -o +o; do
  touch "$WORK/read-fails-54"
  out=$(set "$o" pipefail; tgt 54); rc=$?
  assert_eq "prd_target fails when the slice cannot be read (set $o pipefail)" "$rc:$out" "1:"
  rm "$WORK/read-fails-54"; touch "$WORK/read-fails-53"
  out=$(set "$o" pipefail; tgt 54); rc=$?
  assert_eq "prd_target fails when the PRD's title cannot be read (set $o pipefail)" "$rc:$out" "1:"
  rm "$WORK/read-fails-53"
done
printf 'feature-branch\n' > "$BRANCH"; printf '121\n' > "$CLOSES"
EV="$WORK/evidence.md"; printf 'ran it\n' > "$EV"
printf 'Why.\n\nCloses #54\n' > "$WORK/pr-body"
closed=$(printf 'Why.\n\nCloses #54\n\n<!-- stenswf:evidence:55:start -->\n## Evidence — #55\n\nran it\n<!-- stenswf:evidence:55:end -->\nCloses #55\nCloses #53')
prd_pr_close 90 55 "$EV" 55 53 >/dev/null
assert_eq "prd_pr_close appends the slice's evidence and a Closes line per issue" "$(cat "$WORK/pr-body")" "$closed"
prd_pr_close 90 55 "$EV" 55 53 >/dev/null
assert_eq "a retry duplicates neither the evidence nor the Closes lines" "$(cat "$WORK/pr-body")" "$closed"
printf 'ran it again\n' > "$EV"; prd_pr_close 90 55 "$EV" 55 53 >/dev/null
assert_eq "a retry with new evidence replaces the slice's section in place" \
  "$(cat "$WORK/pr-body")" "${closed/ran it/ran it again}"
printf 'Why.\n\nCloses #54\nCloses #55\n' > "$WORK/pr-body"; prd_pr_close 90 55 "$EV" 55 >/dev/null
assert_eq "an evidence-only retry still appends the missing evidence" "$(cat "$WORK/pr-body")" \
  "$(printf 'Why.\n\nCloses #54\nCloses #55\n\n<!-- stenswf:evidence:55:start -->\n## Evidence — #55\n\nran it again\n<!-- stenswf:evidence:55:end -->')"
# Evidence carrying its own `##` headings is one marked block, replaced whole.
printf 'Why.\n\nCloses #54\n' > "$WORK/pr-body"
printf 'other run\n' > "$EV"; prd_pr_close 90 58 "$EV" 58 >/dev/null
printf 'old run\n\n## Validation\n\nold result\n' > "$EV"; prd_pr_close 90 55 "$EV" 55 >/dev/null
printf 'new run\n\n## Validation\n\nnew result\n' > "$EV"; prd_pr_close 90 55 "$EV" 55 >/dev/null
assert_eq "a retry replaces exactly the slice's marked block, headings and all" "$(cat "$WORK/pr-body")" \
  "$(printf 'Why.\n\nCloses #54\n\n<!-- stenswf:evidence:58:start -->\n## Evidence — #58\n\nother run\n<!-- stenswf:evidence:58:end -->\nCloses #58\n\n<!-- stenswf:evidence:55:start -->\n## Evidence — #55\n\nnew run\n\n## Validation\n\nnew result\n<!-- stenswf:evidence:55:end -->\nCloses #55')"
printf 'Why.\n\n<!-- stenswf:evidence:55:start -->\n## Evidence — #55\n\nCloses #54\n' > "$WORK/pr-body"
rm -f "$WORK/edited"
prd_pr_close 90 55 "$EV" 55 2>/dev/null && fail "an evidence block without its end marker is refused" \
  || ok "an evidence block without its end marker is refused"
[ ! -e "$WORK/edited" ] && ok "without editing the PR" || fail "without editing the PR"
touch "$WORK/body-read-fails"; rm -f "$WORK/edited"; before=$(cat "$WORK/pr-body")
prd_pr_close 90 58 "$EV" 58 2>/dev/null && fail "prd_pr_close fails when the body cannot be read" || ok "prd_pr_close fails when the body cannot be read"
[ ! -e "$WORK/edited" ] && ok "and never edits the PR, despite evidence to add" || fail "and never edits the PR, despite evidence to add"
assert_eq "so the PR body stays untouched" "$(cat "$WORK/pr-body")" "$before"
rm "$WORK/body-read-fails"; : > "$WORK/pr-body"
prd_pr_close 90 58 "$EV" 58 2>/dev/null && fail "an empty body read is refused" || ok "an empty body read is refused"
[ ! -e "$WORK/edited" ] && ok "before any edit" || fail "before any edit"

# Evidence is capped (visual-pr's pr-body.sh check), and the check runs
# before the body is read: an oversize section is refused with nothing sent.
sized() { { head -c "$(( $2 - 1 ))" /dev/zero | tr '\0' 'x'; echo; } > "$1"; }   # sized <file> <bytes>
printf 'Why.\n\nCloses #54\n' > "$WORK/pr-body"; before=$(cat "$WORK/pr-body")
sized "$EV" 2501; rm -f "$WORK/edited"; touch "$WORK/body-read-fails"
ERR=$(prd_pr_close 90 55 "$EV" 55 2>&1 >/dev/null) && fail "oversize evidence is refused" || ok "oversize evidence is refused"
assert_match "naming the section and its size" "$ERR" "pr-body: evidence is 2501 bytes; the cap is 2500"
[ ! -e "$WORK/edited" ] && ok "before the body is read or edited" || fail "before the body is read or edited"
assert_eq "so the PR body stays unchanged" "$(cat "$WORK/pr-body")" "$before"
rm "$WORK/body-read-fails"

# Budget: a PRD-scope PR shipping ten slices, every agent-written section at
# its cap, stays at half of GitHub's 65,536-character limit. A PRD-scope PR
# carries no decisions block, so these sections are the whole body.
PRBODY_SH="$SCRIPTS/../skills/visual-pr/scripts/pr-body.sh"
sized "$WORK/region-cap.md" 5000; sized "$EV" 2500
bash "$PRBODY_SH" compose --out "$WORK/first-body.md" --region "$WORK/region-cap.md" \
  --closing "$(for n in $(seq 201 210); do printf 'Closes #%s\n' "$n"; done)" --evidence "$EV"
cp "$WORK/first-body.md" "$WORK/pr-body"
for n in $(seq 202 210); do prd_pr_close 90 "$n" "$EV" "$n" >/dev/null; done
N=$(wc -c < "$WORK/pr-body" | tr -d ' ')
assert_eq "all nine later slices added their evidence" "$(grep -c '^## Evidence — #2[01][0-9]$' "$WORK/pr-body")" "9"
[ "$N" -le 32768 ] && ok "a ten-slice PRD-scope body at every cap stays within 32 KiB ($N bytes)" \
  || fail "a ten-slice PRD-scope body at every cap stays within 32 KiB ($N bytes)"
printf 'ran it\n' > "$EV"


# --- the PRD-scope procedure: scope, checkout, push, merge wait -----------
# prd_scope is prd_target behind the prScope switch; slice scope prints nothing.
printf 'main\n' > "$BRANCH"; echo '[]' > "$WORK/open-prs.json"
assert_eq "slice scope (the default) has no PRD target" "$(STENSWF_PR_SCOPE='' prd_scope 54)" ""
assert_eq "prScope=prd resolves the slice's PRD target" \
  "$(STENSWF_PR_SCOPE=prd prd_scope 54 | jq -c .)" '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":null,"closes":[54]}'
STENSWF_PR_SCOPE=bogus prd_scope 54 2>/dev/null && fail "an invalid prScope fails" || ok "an invalid prScope fails"

# blockers_unmet: a blocker is met when closed as completed or, with
# prScope=prd, already closed by the open PR of the slice's PRD.
assert_eq "a blocker closed as completed is met; open or not-planned ones are not" \
  "$(blockers_unmet 55 56 57 54 | paste -sd' ' -)" "57 54"
assert_eq "no blockers, nothing unmet" "$(blockers_unmet 55)" ""
openpr 90 impl/53-one-pr-per-prd main 54
assert_eq "in slice scope an open blocker on the PRD's PR is still unmet" "$(blockers_unmet 55 54)" "54"
printf 'Why.\n\nCloses #54\n' > "$WORK/pr-body"
assert_eq "with prScope=prd a blocker the PRD's open PR closes is met" \
  "$(STENSWF_PR_SCOPE=prd blockers_unmet 55 54 58 | paste -sd' ' -)" "58"
touch "$WORK/prlist-fail"
STENSWF_PR_SCOPE=prd blockers_unmet 55 54 >/dev/null 2>&1 && fail "a failed PR lookup fails blockers_unmet" \
  || ok "a failed PR lookup fails blockers_unmet"
rm "$WORK/prlist-fail"; echo '[]' > "$WORK/open-prs.json"; printf '121\n' > "$CLOSES"

# prd_push joins an open PR; without one it leaves opening the PR to the caller.
: > "$WORK/pushed"; printf 'Why.\n\nCloses #54\n' > "$WORK/pr-body"; printf 'impl/53-one-pr-per-prd\n' > "$BRANCH"
assert_eq "with no open PR, prd_push pushes nothing and prints nothing" \
  "$(prd_push '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":null,"closes":[54]}' 54 "$EV"):$(cat "$WORK/pushed")" ":"
URL=$(prd_push '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[55,53]}' 55 "$EV" 2>/dev/null)
assert_eq "with an open PR, prd_push pushes the branch and prints only the PR's URL" \
  "$(cat "$WORK/pushed")|$URL" "push -u origin impl/53-one-pr-per-prd|https://github.com/o/r/pull/90"
assert_eq "and closes the slice's issues on it" "$(grep -c '^Closes #5[35]$' "$WORK/pr-body")" "2"
# In a run, the push and the body edit are effects recorded through run_effect.
RUN=$(bash "$HERE/../scripts/run-record.sh" run_start ship-light)
prd_push '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[55]}' 55 "$EV" "$RUN" >/dev/null 2>&1
assert_eq "in a run, prd_push records its push and body edit as applied effects" \
  "$(grep -c "^applied: $RUN/C[12] effect$" "$WORK/top/.stenswf/_runs/$RUN/state.md")" "2"
touch "$WORK/push-fails"; : > "$WORK/edited.flag"; rm -f "$WORK/edited"
prd_push '{"prd":53,"branch":"impl/53-one-pr-per-prd","pr":90,"closes":[58]}' 58 "$EV" >/dev/null 2>&1 \
  && fail "a failed push fails prd_push" || ok "a failed push fails prd_push"
[ ! -e "$WORK/edited" ] && ok "before the PR is edited" || fail "before the PR is edited"
rm "$WORK/push-fails"; printf 'feature-branch\n' > "$BRANCH"

# prd_waits: only the PR that closes the PRD, or closes ten issues, waits.
T53='{"prd":53,"branch":"impl/53-x","pr":90,"closes":[58,53]}'
printf '54\n55\n' > "$CLOSES"; prd_waits "$T53" && fail "a PR that leaves the PRD open does not wait" || ok "a PR that leaves the PRD open does not wait"
printf '54\n53\n' > "$CLOSES"; prd_waits "$T53" && ok "the PR that closes the PRD waits" || fail "the PR that closes the PRD waits"
seq 101 110 > "$CLOSES"; prd_waits "$T53" && ok "a PR closing ten issues waits" || fail "a PR closing ten issues waits"
printf '121\n' > "$CLOSES"

# last_slice_hint: the capstone-review prompt once no open slice of the PRD is
# left outside the PR (#86 K4). Unknown membership is never "none left".
# PRD 53: slices 54, 55, 58 open; 56 delivered; 57 abandoned.
lsh() { last_slice_hint "$@" 2>"$WORK/lsh.err"; }
REC="PRD #53 has no slice left to ship. Once https://github.com/o/r/pull/91 is merged, run /stenswf:review 53."
printf '54\n55\n' > "$CLOSES"
assert_eq "a remaining open sibling: no recommendation" "$(lsh 53 55 91; echo "rc=$?")" "rc=0"
assert_eq "and no diagnostic" "$(cat "$WORK/lsh.err")" ""
printf '54\n55\n58\n' > "$CLOSES"
assert_eq "every open sibling in the PR (closed ones, delivered or abandoned, aside): the recommendation" \
  "$(lsh 53 58 91)" "$REC"
printf '54\n55\n58\n53\n' > "$CLOSES"
assert_eq "a PR that also closes the PRD delivers it: no recommendation" "$(lsh 53 58 91; echo "rc=$?")" "rc=0"
assert_eq "and no diagnostic" "$(cat "$WORK/lsh.err")" ""
touch "$WORK/subs-fail"
assert_eq "a PR that closes the PRD needs no sub-issue lookup" "$(lsh 53 58 91; echo "rc=$?"; cat "$WORK/lsh.err")" "rc=0"
rm "$WORK/subs-fail"
touch "$WORK/subs-fail"; printf '54\n55\n58\n' > "$CLOSES"
assert_eq "a failed sub-issue lookup: no recommendation, status 1" "$(lsh 53 58 91; echo "rc=$?")" "rc=1"
assert_match "and a diagnostic instead" "$(cat "$WORK/lsh.err")" \
  "PRD #53: cannot tell whether a slice is left (its sub-issues could not be read); not prompting its review"
rm "$WORK/subs-fail"
touch "$WORK/closes-fail"
assert_eq "a failed closing-reference lookup: no recommendation, status 1" "$(lsh 53 58 91; echo "rc=$?")" "rc=1"
assert_match "and a diagnostic" "$(cat "$WORK/lsh.err")" "the PR's closing references could not be read"
rm "$WORK/closes-fail"
printf '64\n' > "$CLOSES"
assert_eq "a PRD without sub-issues: no recommendation, status 1" "$(lsh 63 64 91; echo "rc=$?")" "rc=1"
assert_match "since its slices are unknown" "$(cat "$WORK/lsh.err")" "PRD #63: cannot tell whether a slice is left (it has no sub-issues)"
printf '54\n55\n58\n121\n' > "$CLOSES"
assert_eq "a slice missing from the PRD's sub-issues: no recommendation, status 1" "$(lsh 53 121 91; echo "rc=$?")" "rc=1"
assert_match "since the list is incomplete" "$(cat "$WORK/lsh.err")" "slice #121 is not among its sub-issues"
assert_eq "no PRD: nothing to check" "$(lsh '' 121 91; lsh null 121 91; echo "rc=$?")" "rc=0"
# The branch the PR goes into decides which command delivers the PRD.
printf '54\n55\n58\n' > "$CLOSES"
# lsh_into <base|"">: the hint for a PR into it; "" fails the read.
lsh_into() { local B=$1; ( eval "real_$(declare -f forge)"; forge() { if [ "$1 $2" != "pr_get baseRefName" ]; then real_forge "$@"; elif [ -n "$B" ]; then echo "$B"; else return 1; fi; }; lsh 53 58 91; echo "rc=$?" ); }
assert_match "a PR into the feature branch: the driver" "$(lsh_into prd/53-integration)" "run /stenswf:coordinate 53"
assert_eq "a PR into the default branch: the review" "$(lsh_into main)" "$REC"$'\n'"rc=0"
assert_eq "a target that cannot be read: no recommendation, status 1" "$(lsh_into "")" "rc=1"
assert_match "and a diagnostic" "$(cat "$WORK/lsh.err")" "PRD #53 has no slice left to ship, but the branch its PR goes into could not be read"
assert_nomatch "which names neither command" "$(cat "$WORK/lsh.err")" "/stenswf:"
printf '121\n' > "$CLOSES"

# prd_checkout, with real git: fast-forward a branch on origin, reuse a local
# one, else branch from origin/<default>.
(
  PATH=${PATH#"$WORK:"}; G="$WORK/co"; mkdir -p "$G"; cd "$G" || exit 1
  c() { git commit -q --allow-empty -m "$1"; }
  git init -q --bare origin.git && git clone -q origin.git dev 2>/dev/null && cd dev
  c A; git push -q origin HEAD:main 2>/dev/null; git checkout -q -b impl/53-x; c S1; git push -q origin impl/53-x 2>/dev/null
  git clone -q "$G/origin.git" "$G/me" 2>/dev/null
  c S2; git push -q origin impl/53-x 2>/dev/null; cd "$G/me" && git checkout -q main
  prd_checkout '{"branch":"impl/53-x"}' main >/dev/null 2>&1 || echo "checkout failed"
  echo "remote: $(git branch --show-current) $(git log -1 --format=%s)"
  git checkout -q main; prd_checkout '{"branch":"impl/53-new"}' main >/dev/null 2>&1 || echo "checkout failed"
  echo "new: $(git branch --show-current) $(git log -1 --format=%s)"
  c L; git checkout -q main; prd_checkout '{"branch":"impl/53-new"}' main >/dev/null 2>&1 || echo "checkout failed"
  echo "local: $(git branch --show-current) $(git log -1 --format=%s)"
) > "$WORK/co.out" 2>&1
assert_eq "prd_checkout fast-forwards to origin, branches from the default, reuses a local branch" \
  "$(cat "$WORK/co.out")" "$(printf 'remote: impl/53-x S2\nnew: impl/53-new A\nlocal: impl/53-new L')"

# --- assert_pr_branch guards the sole writer ------------------------------
assert_pr_branch 77 >/dev/null 2>&1 && ok "assert_pr_branch passes on the PR's branch" || fail "assert_pr_branch passes on the PR's branch"
printf 'some-other-branch\n' > "$HEADREF"
assert_pr_branch 77 >/dev/null 2>&1 && fail "assert_pr_branch refuses a mismatched branch" || ok "assert_pr_branch refuses a mismatched branch"
printf 'feature-branch\n' > "$HEADREF"

# --- leftover_changes: what an interrupted applier left in the tree -------
# Real git: a clean tree prints nothing, a rename shows both paths, and a
# tree git cannot read fails rather than looking clean.
(
  PATH=${PATH#"$WORK:"}; G="$WORK/lo"; mkdir -p "$G"; cd "$G" || exit 1
  git init -q . && git config user.email t@t && git config user.name t
  printf 'o\n' > old.sh && git add . && git commit -q -m base
  echo "clean: [$(leftover_changes)] rc=$?"
  git mv old.sh new.sh
  leftover_changes
  printf 'garbage' > .git/index
  leftover_changes >/dev/null 2>&1 || echo "unreadable: failed"
) > "$WORK/lo.out" 2>&1
assert_eq "leftover_changes: clean is empty, a rename shows both paths, an unreadable tree fails" \
  "$(cat "$WORK/lo.out")" \
  "$(printf 'clean: [] rc=0\nR  old.sh -> new.sh\nunreadable: failed')"

# --- linked-issue mode drives slice-vs-PRD dispatch -----------------------
prd_body="$WORK/issue-prd.md"
printf '<!-- stenswf:v1\ntype: PRD\n-->\n' > "$prd_body"
TYPE=$(get_fm type "$prd_body"); parse_type; assert_eq "PRD front-matter selects prd mode" "$MODE" "prd"
slice_body="$WORK/issue-slice.md"
printf '<!-- stenswf:v1\ntype: slice — AFK\n-->\n' > "$slice_body"
TYPE=$(get_fm type "$slice_body"); parse_type; assert_eq "slice front-matter selects slice mode" "$MODE" "slice"

# --- loop_cycle_bump is the concrete LOOP_MAX_CYCLES counter --------------
CYCLE="$WORK/loop-state.json"
assert_eq "loop_cycle_bump starts at 1"   "$(LOOP_MAX_CYCLES=2 loop_cycle_bump "$CYCLE")" "1"
assert_eq "loop_cycle_bump increments"    "$(LOOP_MAX_CYCLES=2 loop_cycle_bump "$CYCLE")" "2"
LOOP_MAX_CYCLES=2 loop_cycle_bump "$CYCLE" >/dev/null && fail "loop_cycle_bump fails past the cap" || ok "loop_cycle_bump fails past the cap"
assert_eq "loop_cycle_bump persists the count" "$(jq -r .cycle "$CYCLE")" "3"

# The two loops share an issue, so only the role in the path keeps their
# counters apart. Same-file bumps would co-mingle and trip the cap early.
IMPL="$WORK/251/loop-state.implementer.json"
REVW="$WORK/251/loop-state.reviewer.json"
LOOP_MAX_CYCLES=5 loop_cycle_bump "$IMPL" >/dev/null
LOOP_MAX_CYCLES=5 loop_cycle_bump "$REVW" >/dev/null
LOOP_MAX_CYCLES=5 loop_cycle_bump "$REVW" >/dev/null
assert_eq "reviewer bumps do not advance the implementer counter" "$(jq -r .cycle "$IMPL")" "1"
assert_eq "each role counts only its own cycles"                  "$(jq -r .cycle "$REVW")" "2"

# --- wake-up: waits on a condition, and says which one fired --------------
# timeout 0 keeps the suite fast: each case resolves on its first poll.
assert_eq "wait_for_change reports an advanced HEAD" \
  "$(wait_for_change 77 "5eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" 0 1)" "head-advanced 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
assert_eq "wait_for_change times out when nothing moved" \
  "$(wait_for_change 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "timeout"
printf '0\n' > "$PAGE0"; touch "$WORK/mutate-on-next-sweep"
assert_eq "wait_for_change notices a new thread" \
  "$(wait_for_change 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "threads-changed"
rm -f "$WORK/mutate-on-next-sweep"
# The reviewer converges with a plain PR comment, not a thread. An implementer
# that waits only on the head and the threads idles to its timeout after every
# converged review (#86 K1).
: > "$PRCOMMENTS"
signal_convergence 77 "reviewer loop: nothing more to say" "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >/dev/null
assert_eq "wait_for_change wakes on the convergence marker for the head" \
  "$(wait_for_change 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "converged 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
: > "$PRCOMMENTS"
signal_convergence 77 "reviewer loop: nothing more to say" "sha-older" >/dev/null
assert_eq "a marker for another head does not wake it" \
  "$(wait_for_change 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "timeout"
: > "$PRCOMMENTS"
# A failed head read proves nothing about the head: a marker for the SHA the
# caller last saw must not be read as convergence on the current head.
signal_convergence 77 "reviewer loop: nothing more to say" "sha-old" >/dev/null
touch "$WORK/head-read-fails"
assert_eq "a failed head read does not accept an old marker" \
  "$(wait_for_change 77 "sha-old" 0 1)" "timeout"
rm -f "$WORK/head-read-fails"
: > "$PRCOMMENTS"
# The reviewer's own wait never ends on a marker: a convergence left by an
# earlier review of the same head (a restart at that SHA) must not end a
# pass that found something. It wakes on the head or the threads only.
signal_convergence 77 "reviewer loop: nothing more to say" "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >/dev/null
assert_eq "wait_for_implementer ignores a convergence marker for the head" \
  "$(wait_for_implementer 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "timeout"
printf '0\n' > "$PAGE0"; touch "$WORK/mutate-on-next-sweep"
assert_eq "wait_for_implementer reports a new thread on a converged head (same-head restart)" \
  "$(wait_for_implementer 77 "5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" 0 1)" "threads-changed"
rm -f "$WORK/mutate-on-next-sweep"
# The answer came between the count that sent the reviewer here (converge_or_hold, 2)
# and the wait's first look: it must not become what the wait compares with.
cp "$THREADS" "$WORK/threads.before-wait"; H77=5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; : > "$PRCOMMENTS"
WOPEN=$(unhandled_count 77)
assert_eq "work is open: the reviewer's stop decision holds" "$(converge_or_hold 77 "$H77"; echo "rc $?")" "unhandled $WOPEN"$'\n'"rc 2"
assert_eq "…and it waits" "$(wait_for_implementer 77 "$H77" 0 1)" "timeout"
while IFS=$'\t' read -r t _ _ d _; do [ "$d" != none ] && [ "$d" != disputed ] || add_reply "$t" "no: <!-- stenswf-left-open: house style -->" >/dev/null; done < <(list_threads 77)
assert_eq "all answered before its first look: it returns at once" "$(unhandled_count 77):$(sleep() { echo slept; exit; }; wait_for_implementer 77 "$H77" 600 1)" "0:threads-changed"
assert_eq "…while the implementer, who waits for the reviewer, goes on waiting" "$(wait_for_change 77 "$H77" 0 1)" "timeout"
touch "$WORK/threads-fail"
assert_eq "threads that cannot be read are not 'nothing open'" "$(wait_for_implementer 77 "$H77" 0 1 2>/dev/null)" "timeout"
rm -f "$WORK/threads-fail"; cp "$WORK/threads.before-wait" "$THREADS"
assert_eq "wait_for_implementer reports an advanced HEAD" \
  "$(wait_for_implementer 77 "5eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" 0 1)" "head-advanced 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
: > "$PRCOMMENTS"

# --- add_reply posts a reply body (e.g. the fixing commit SHA) ------------
add_reply 1100 "fixed in abc1234" >/dev/null
assert_match "add_reply posts the given reply body" "$(cat "$REPLIED")" "fixed in abc1234"

# A reply joins the account's pending review when one exists, and then only
# that account sees it (#43). It must not count as posted.
cp "$THREADS" "$WORK/threads.before-reply"
touch "$WORK/reply-pending"
OUT=$(add_reply 1100 "fixed in def5678" 2>"$WORK/err"); RC=$?
rm -f "$WORK/reply-pending"
assert_eq "a reply that would land in a pending review is not reported as posted" "$RC/$OUT" "1/"
assert_nomatch "nor sent" "$(cat "$REPLIED")" "def5678"
assert_match "and says so" "$(cat "$WORK/err")" "unsubmitted review"
cp "$WORK/threads.before-reply" "$THREADS"

# --- a left-open reply must be OBSERVABLE, not merely sent ----------------
# The disposition arrives as a LATER reply, so a reader that fetches only
# a thread's root comment cannot tell a disputed-but-handled thread from
# an ignored one — and the loops never converge.
add_reply 1200 "verified: intended behavior

<!-- stenswf-left-open: intended-behavior -->" >/dev/null
assert_match "add_reply carries a left-open marker" "$(cat "$REPLIED")" "<!-- stenswf-left-open: intended-behavior -->"
assert_eq "a left-open reply is visible to a later list" "$(disp_of 1200)" "left-open"
assert_nomatch "a plain reply does not mark a thread handled" "$(disp_of 1100)" "left-open"

# --- a dispute is an explicit marker, and the LATEST marker decides ---------
# Any comment after a left-open used to read as the reviewer re-raising it,
# so a "thanks" opened a peer deliberation.
add_reply 1200 "thanks, makes sense" >/dev/null
assert_eq "a plain follow-up leaves a left-open thread left-open" "$(disp_of 1200)" "left-open"
assert_nomatch "a plain follow-up is not a re-raise" "$(list_reraised 77)" "1200"
assert_nomatch "chatter after a deep left-open is not a re-raise" "$(list_reraised 77)" "1400"

reraise_thread 1200 deadbeef0002 "the guard is still missing at src/a.ts:42" >/dev/null
assert_match "reraise_thread carries the re-raise marker" "$(cat "$REPLIED")" "<!-- stenswf-reraise: deadbeef0002 -->"
assert_eq "a re-raised thread is disputed, not handled" "$(disp_of 1200)" "disputed"
assert_match "list_reraised reports it" "$(list_reraised 77)" "1200"
assert_nomatch "a disputed thread leaves the unmarked work list" "$(list_unmarked_threads 77)" "1200"

add_reply 1200 "Opened peer deliberation 7f3a1c.

<!-- stenswf-delib: 7f3a1c -->" >/dev/null
assert_eq "a thread in deliberation stays disputed" "$(disp_of 1200)" "disputed"
assert_nomatch "a thread already in deliberation is not re-listed" "$(list_reraised 77)" "1200"

add_reply 1200 "Deliberated: intended behavior.

<!-- stenswf-left-open: delib#121-7f3a1c intended-behavior -->" >/dev/null
assert_eq "a new left-open settles the dispute" "$(disp_of 1200)" "left-open"

# The latest marker can sit behind a full page of chatter, too.
reraise_thread 1400 deadbeef0004 "out of scope is wrong: the caller is in this PR" >/dev/null
add_reply 1400 "ack" >/dev/null; add_reply 1400 "and one more" >/dev/null
assert_eq "a re-raise behind a full comment page is still the latest marker" "$(disp_of 1400)" "disputed"
assert_match "and the deep re-raise is listed" "$(list_reraised 77)" "1400"

# --- wiring: the reviewer will not converge over a dispute ----------------
RL=$(cat "$HERE/../skills/review-loop/SKILL.md")
assert_match "review-loop converges only through converge_or_hold" "$RL" 'converge_or_hold "$PR" "$HEAD_SHA"'
cp "$THREADS" "$WORK/threads.now"; jq 'map(select(.id == "1400"))' "$WORK/threads.now" > "$THREADS"
assert_eq "converge_or_hold counts a disputed thread as unhandled" "$(converge_or_hold 77 "$(cat "$HEADOID")"):$?" "unhandled 1:2"
cp "$WORK/threads.now" "$THREADS"
assert_match "review-loop stops when post_findings fails, before any clear" "$RL" \
  '|| <stop: the review was not posted, so its claims stay live'
assert_match "review-loop posts the pass's findings as one review" "$RL" 'post_findings "$PR" "$FINDINGS"'
assert_nomatch "review-loop no longer posts threads one by one" "$RL" "add_thread"
assert_match "review-loop retries the clear for a thread already on the PR" "$RL" \
  'Before skipping, run
   `clear_unverified "$PR" "$fp"'
assert_match "clear_unverified checks for a thread carrying the fingerprint" \
  "$(declare -f clear_unverified)" 'list_fingerprints'
assert_match "review-loop re-raises through the plumbing" "$RL" "reraise_thread"

# --- resolve_thread marks the thread resolved -----------------------------
assert_eq "resolve_thread reports the thread resolved" "$(resolve_thread 1100)" "true"
[ -f "$RESOLVED" ] && ok "resolve_thread resolved it on GitHub" || fail "resolve_thread resolved it on GitHub"
assert_eq "a resolved thread is visible to a later list" "$(disp_of 1100)" "resolved"
assert_nomatch "list_open_threads drops the newly resolved thread" "$(list_open_threads 77)" "1100"
assert_match "its fingerprint survives in the dedup set" "$(list_fingerprints 77)" "deadbeef0001"

# --- pr_merge_base: the first pass starts where the PR branched ----------
# Real git: D and E land on the default branch after the PR branched at B, and
# this clone fetched before they did, so the base commit is not local yet.
(
  PATH=${PATH#"$WORK:"}; G="$WORK/mb"; mkdir -p "$G"; cd "$G" || exit 1
  c() { git commit -q --allow-empty -m "$1"; }
  git init -q --bare origin.git && git clone -q origin.git dev 2>/dev/null && cd dev
  c A; c B; git push -q origin HEAD:main 2>/dev/null; git checkout -q -b feat; c F; c G; git push -q origin feat 2>/dev/null
  git clone -q "$G/origin.git" "$G/rev" 2>/dev/null
  git checkout -q main; c D; c E; git push -q origin main 2>/dev/null
  BASE=$(git rev-parse main) HEAD_SHA=$(git rev-parse feat); cd "$G/rev"
  MB=$(pr_merge_base "$BASE" "$HEAD_SHA") || { echo "pr_merge_base failed"; exit 1; }
  git log --format=%s "$MB..$HEAD_SHA" | tr '\n' ' '
) > "$WORK/mb.out" 2>&1
assert_eq "the first-pass range holds the PR's commits, not D and E merged since" "$(cat "$WORK/mb.out")" "G F "

# --- review_base: where each pass starts (#103) ----------------------------
# Real git for the ancestry, the fake gh for the PR's comments. The PR
# branched at B; G was reviewed and converged on, then H and I landed. X is a
# head that a force-push rewrote away: on the remote, never an ancestor.
mkdir -p "$WORK/ghonly" && ln -sf "$WORK/gh" "$WORK/ghonly/gh"
(
  PATH="$WORK/ghonly:${PATH#"$WORK:"}"; G="$WORK/rb"; mkdir -p "$G"; cd "$G" || exit 1
  c() { git commit -q --allow-empty -m "$1"; git rev-parse HEAD; }
  git init -q dev && cd dev
  c A >/dev/null; B=$(c B); git branch -q main
  git checkout -q -b gone; X=$(c X); git checkout -q main
  git checkout -q -b feat; F=$(c F); Gs=$(c G); H=$(c H); I=$(c I)
  mark() { : > "$PRCOMMENTS"; for s in "$@"; do
    printf 'reviewer loop: nothing more to say\n\n<!-- stenswf-converged: %s -->\n\n' "$s" >> "$PRCOMMENTS"; done; }
  name() { sed "s/$B/B/; s/$F/F/; s/$Gs/G/; s/$H/H/; s/$I/I/; s/$X/X/"; }
  rb() { review_base 77 main "$I" "$@" | name; }
  mark;              echo "none: $(rb)"
  mark "$Gs";        echo "marker: $(rb)"
                     echo "marker, empty cache: $(rb "")"
  mark "$Gs";        echo "cache later: $(rb "$H")"
  mark "$H";         echo "marker later: $(rb "$F")"
  mark "$Gs" "$H";   echo "several: $(rb)"
  mark "$H" "$Gs";   echo "several, older last: $(rb)"
  mark "$Gs" "$X";   echo "newest rewritten: $(rb)"
  mark "$X";         echo "rewritten: $(rb)"
  mark;              echo "cache rewritten: $(rb "$X")"
  mark "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"; echo "unknown sha: $(rb)"
  mark "$Gs"; touch "$WORK/comments-fail"; echo "unreadable: $(rb "$F" 2>/dev/null)"
  rm -f "$WORK/comments-fail"
  mark "$Gs";        echo "cache equals marker: $(rb "$Gs")"
  # Only the line signal_convergence writes counts: the whole line, a full SHA.
  printf 'see <!-- stenswf-converged: %s --> above\n\n' "$I" > "$PRCOMMENTS"
                     echo "quoted in text: $(rb)"
  mark "$(git rev-parse --short=7 "$I")"; echo "abbreviated: $(rb)"
  : > "$PRCOMMENTS"; signal_convergence --no-approve 77 "nothing more" "$I" >/dev/null
                     echo "genuine: $(rb)"
  # Forked tips: R→A→C and R→Y, head M merges C and Y. A tie is a full pass,
  # whatever the order of the comments.
  git checkout -q -b fork "$B"; R=$(c R); Am=$(c Am); C=$(c C)
  git checkout -q -b side "$R"; Y=$(c Y); git checkout -q fork
  git merge -q --no-edit side; M=$(git rev-parse HEAD)
  rf() { review_base 77 main "$M" "$@" | sed "s/$B/B/; s/$C/C/; s/$Y/Y/; s/$M/M/"; }
  mark "$Am" "$Y";   echo "forked: $(rf)"
  mark "$Am" "$Y";   echo "forked, cache past one: $(rf "$C")"
  mark "$Y" "$Am";   echo "forked reversed, cache past one: $(rf "$C")"
  mark "$Am" "$Y";   echo "forked, cache past both: $(rf "$M")"
  # Base merged in after convergence (GitHub's Update branch): main B→D→E,
  # the PR converged on G, then merged main. <marker>..<head> is main's work.
  git checkout -q -b upstream "$B"; c D >/dev/null; E=$(c E)
  git checkout -q -b updated "$Gs"; git merge -q --no-edit upstream; U=$(git rev-parse HEAD)
  mark "$Gs";        echo "base merged in: $(review_base 77 upstream "$U" | sed "s/$E/E/; s/$Gs/G/")"
) > "$WORK/rb.out" 2>&1
: > "$PRCOMMENTS"
rbl() { grep "^$1: " "$WORK/rb.out" | sed "s/^$1: //"; }
assert_eq "no marker, no cache: a full pass from the merge-base" "$(rbl none)" "full B"
assert_eq "a converged ancestor makes a delta pass" "$(rbl marker)" "delta G"
assert_eq "an empty cached SHA counts as no cache" "$(rbl 'marker, empty cache')" "delta G"
assert_eq "a cache later than the marker wins" "$(rbl 'cache later')" "delta H"
assert_eq "a marker later than the cache wins" "$(rbl 'marker later')" "delta H"
assert_eq "of several markers, the newest ancestor wins" "$(rbl several)" "delta H"
assert_eq "comment order does not decide which marker is newest" "$(rbl 'several, older last')" "delta H"
assert_eq "a newer marker for a rewritten head is skipped" "$(rbl 'newest rewritten')" "delta G"
assert_eq "rewritten history makes a full pass" "$(rbl rewritten)" "full B"
assert_eq "a rewritten cache makes a full pass" "$(rbl 'cache rewritten')" "full B"
assert_eq "a marker for a commit this clone lacks is skipped" "$(rbl 'unknown sha')" "full B"
assert_eq "unreadable comments fall back to the cache" "$(rbl unreadable)" "delta F"
assert_eq "a cache equal to the marker is one tip" "$(rbl 'cache equals marker')" "delta G"
assert_eq "a marker quoted inside text is not a marker" "$(rbl 'quoted in text')" "full B"
assert_eq "a marker with an abbreviated SHA is not a marker" "$(rbl abbreviated)" "full B"
assert_eq "the marker line signal_convergence writes counts" "$(rbl genuine)" "delta I"
assert_eq "two forked markers make a full pass" "$(rbl forked)" "full B"
assert_eq "a cache past only one forked marker makes a full pass" "$(rbl 'forked, cache past one')" "full B"
assert_eq "marker order does not change a tie" "$(rbl 'forked reversed, cache past one')" "full B"
assert_eq "a cache past every forked marker is the one tip" "$(rbl 'forked, cache past both')" "delta M"
assert_eq "a base merged in after the marker makes a full pass" "$(rbl 'base merged in')" "full E"
assert_match "review-loop takes its base from review_base" "$RL" 'review_base "$PR"'

# --- Review specialists: once per PR (#130) --------------------------------
# PRs 90-93 keep their comments as JSON, each with its author's role.
SHA1=5ccccccccccccccccccccccccccccccccccccccc
nojs() { printf '{"comments":[]}\n' > "$WORK/comments.$1.json"; }
said() { # <pr> <body> [<association>]: a comment by someone else, by default the owner
  jq -c --arg b "$2" --arg a "${3:-OWNER}" '.comments += [{body: $b, authorAssociation: $a, viewerDidAuthor: false}]' \
  "$WORK/comments.$1.json" > "$WORK/c.t" \
  && mv "$WORK/c.t" "$WORK/comments.$1.json"; }
ran() { specialists_ran "$1" | paste -sd' ' -; }

nojs 90
assert_eq "no marker: nothing ran" "$(ran 90)" ""
note_specialists 90 "$SHA1" "Specialists ran at $SHA1: thermo 2, deepening 0." thermo deepening
assert_eq "note_specialists posts the visible line, a blank line and the sorted marker" \
  "$(jq -r '.comments[0].body' "$WORK/comments.90.json")" \
  "Specialists ran at $SHA1: thermo 2, deepening 0.

<!-- stenswf-specialists: $SHA1 deepening thermo -->"
assert_eq "specialists_ran lists what the marker names" "$(ran 90)" "deepening thermo"
note_specialists 90 "$SHA1" "Specialists ran: rubric, security." security rubric thermo
assert_eq "specialists_ran is the sorted, unique union over every marker" "$(ran 90)" "deepening rubric security thermo"
note_specialists 90 "$SHA1" "nothing ran"; RC=$?
assert_eq "no names: note_specialists returns 0" "$RC" "0"
assert_eq "and posts nothing" "$(jq '.comments | length' "$WORK/comments.90.json")" "2"
note_specialists 90 "$SHA1" "x" thermo lint 2>"$WORK/err" && fail "an unknown name is refused" \
  || ok "an unknown name is refused"
assert_match "and named" "$(cat "$WORK/err")" "unknown specialist lint"
note_specialists 90 "$SHA1" "x" "rubric thermo" 2>/dev/null && fail "two names in one word are refused" \
  || ok "two names in one word are refused"
note_specialists 90 "5ccccccc" "x" thermo 2>"$WORK/err" && fail "an abbreviated SHA is refused" \
  || ok "an abbreviated SHA is refused"
assert_match "and named" "$(cat "$WORK/err")" "not a full head SHA: 5ccccccc"
assert_eq "a refused note posts nothing" "$(jq '.comments | length' "$WORK/comments.90.json")" "2"

nojs 91
said 91 "see <!-- stenswf-specialists: $SHA1 thermo --> above"
assert_eq "a marker quoted inside text does not count" "$(ran 91)" ""
said 91 "<!-- stenswf-specialists: 5ccccccc thermo -->"
assert_eq "a marker with an abbreviated SHA does not count" "$(ran 91)" ""
said 91 "<!-- stenswf-specialists: $SHA1 lint thermo -->"
assert_eq "a marker with an unknown name does not count" "$(ran 91)" ""
said 91 "<!-- stenswf-specialists: $SHA1 -->"
assert_eq "a marker without names does not count" "$(ran 91)" ""
said 91 "<!-- stenswf-specialists: $SHA1 thermo -->

and a reply below it"
assert_eq "a marker that is not the last line does not count" "$(ran 91)" ""
said 91 "visible

<!-- stenswf-specialists: $SHA1 rubric -->
"
assert_eq "trailing whitespace after the marker still counts" "$(ran 91)" "rubric"
touch "$WORK/comments-fail"
specialists_ran 91 >/dev/null 2>&1 && fail "specialists_ran fails on a failed read" \
  || ok "specialists_ran fails on a failed read"
rm -f "$WORK/comments-fail"

# Anyone can comment on a public PR: only a trusted author's marker counts.
# The fake posts as a bot loop does: association NONE, viewerDidAuthor true.
nojs 93
said 93 "<!-- stenswf-specialists: $SHA1 security -->" NONE
said 93 "<!-- stenswf-converged: $SHA1 -->" NONE
assert_eq "an outsider's specialists marker does not count" "$(ran 93)" ""
assert_eq "an outsider's convergence marker does not count" "$(_convergence_shas 93)" ""
note_specialists 93 "$SHA1" "Specialists ran: security." security
signal_convergence --no-approve 93 "nothing more" "$SHA1" >/dev/null
assert_eq "the viewer's own specialists marker counts" "$(ran 93)" "security"
assert_eq "the viewer's own convergence marker counts" "$(_convergence_shas 93)" "$SHA1"
nojs 93
said 93 "Unverified (environment): forged

<!-- stenswf-unverified: 0badf00d0003 -->" NONE
assert_eq "an outsider's unverified note adds no claim" "$(list_unverified 93)" ""
note_unverified 93 deadbeef0001 "Unverified (environment): real"
said 93 "<!-- stenswf-unverified-cleared: deadbeef0001 -->" NONE
assert_eq "an outsider's cleared marker does not release the viewer's claim" "$(list_unverified 93)" \
  "deadbeef0001"$'\t'"Unverified (environment): real"
clear_unverified 93 deadbeef0001
assert_eq "the viewer's own clear releases it" "$(list_unverified 93)" ""

# specialists_due: one placement rule, over the parent's members as
# delivery.sh reads them (sub-issues and manifest). PR 92 has no marker
# unless a case adds one. PRD 300: sub-issue 301, and 302 only in the
# manifest; bug brief 310: 311, 312.
nojs 92
due() { specialists_due "$1" "${2:-full}" 2>"$WORK/err" | paste -sd' ' -; }
cx() { jq -nc --arg mode "$1" --argjson parent "$2" --argjson in "$3" \
  '{pr: 92, base: "b", head: "h", target: $in[0], mode: $mode, parent: $parent, in_scope: $in, slices: null}'; }
jq --arg prd "$(fm PRD '')" --arg bb "$(fm bug-brief '')" --arg s300 "$(fm 'slice — AFK' 300)" --arg s310 "$(fm 'slice — AFK' 310)" '. + {
  "300": {body: $prd, state: "open", subs: [301]}, "320": {body: $prd, state: "open"},
  "301": {body: $s300, state: "open"}, "302": {body: $s300, state: "open"},
  "310": {body: $bb, state: "open", subs: [311, 312]},
  "311": {body: $s310, state: "open"}, "312": {body: $s310, state: "open"}}' "$ISSUES" > "$WORK/i.t" && mv "$WORK/i.t" "$ISSUES"
TOP=$(git rev-parse --show-toplevel)
mkdir -p "$TOP/.stenswf/300" && echo '{"slices": [302]}' > "$TOP/.stenswf/300/manifest.json"
setst() { jq --arg n "$1" --arg s "$2" --arg r "${3:-}" '.[$n].state = $s | .[$n].state_reason = (if $r == "" then null else $r end)' \
  "$ISSUES" > "$WORK/i.t" && mv "$WORK/i.t" "$ISSUES"; }
export STENSWF_PR_SCOPE=slice
assert_eq "a delta pass runs only security, while no marker lists it" "$(due "$(cx slice null '[121]')" delta)" "security"
assert_eq "a standalone slice runs all four" "$(due "$(cx slice null '[121]')")" "deepening rubric security thermo"
assert_eq "a slice of a PRD whose second slice only its manifest lists: thermo waits for the capstone" \
  "$(due "$(cx slice 300 '[301]')")" "deepening rubric security"
setst 302 closed not_planned
assert_eq "that slice closed as not planned: one slice, thermo stays" "$(due "$(cx slice 300 '[301]')")" "deepening rubric security thermo"
setst 302 open
assert_eq "a bug-brief PR closing two children leaves thermo to the capstone" \
  "$(due "$(cx bug-brief 310 '[311,312]')")" "deepening rubric security"
assert_eq "a PR that closes the parent with its slices runs all four" \
  "$(due "$(cx prd 310 '[310,311,312]')")" "deepening rubric security thermo"
assert_eq "a PR closing the parent alone while a manifest-only slice is open is no cleanup PR" \
  "$(due "$(cx prd 300 '[300]')")" "deepening rubric security thermo"
setst 301 closed completed; setst 302 closed completed
assert_eq "the cleanup PR runs only security: apply wrote new code there" "$(due "$(cx prd 300 '[300]')")" "security"
assert_eq "…on a delta pass too" "$(due "$(cx prd 300 '[300]')" delta)" "security"
said 92 "<!-- stenswf-specialists: $SHA1 security -->"
assert_eq "…and none once a marker lists it" "$(due "$(cx prd 300 '[300]')")" ""
nojs 92
assert_eq "a PR closing a parent without known slices is no cleanup PR" "$(due "$(cx prd 320 '[320]')")" "deepening rubric security thermo"
touch "$WORK/subs-fail"
assert_eq "members unread: no cleanup PR assumed, thermo stays due" "$(due "$(cx prd 300 '[300]')")" "deepening rubric security thermo"
assert_match "and says so" "$(cat "$WORK/err")" "could not read the slices of #300"
assert_eq "…and for a slice PR, thermo stays due" "$(due "$(cx slice 310 '[311]')")" "deepening rubric security thermo"
assert_match "and says so" "$(cat "$WORK/err")" "could not tell whether thermo waits for #310; thermo stays due"
rm -f "$WORK/subs-fail"
setst 301 open; setst 302 open
STENSWF_PR_SCOPE=prd
assert_eq "in PRD scope thermo never waits: no capstone is routed" "$(due "$(cx slice 300 '[301]')")" "deepening rubric security thermo"
setst 301 closed completed; setst 302 closed completed
assert_eq "in PRD scope there is no cleanup PR" "$(due "$(cx prd 300 '[300]')")" "deepening rubric security thermo"
STENSWF_PR_SCOPE=slice
said 92 "Specialists ran.

<!-- stenswf-specialists: $SHA1 thermo -->"
assert_eq "what a marker lists is not due again" "$(due "$(cx slice null '[121]')")" "deepening rubric security"
said 92 "Specialists ran.

<!-- stenswf-specialists: $SHA1 deepening rubric -->"
assert_eq "a marker from before security, or from a docs-only pass, leaves security due" \
  "$(due "$(cx slice null '[121]')")" "security"
assert_eq "…on a delta pass too" "$(due "$(cx slice null '[121]')" delta)" "security"
said 92 "Specialists ran.

<!-- stenswf-specialists: $SHA1 security -->"
assert_eq "once all four ran, a full pass runs none" "$(due "$(cx slice null '[121]')")" ""
assert_eq "and a delta pass none" "$(due "$(cx slice null '[121]')" delta)" ""
touch "$WORK/comments-fail"
OUT=$(specialists_due "$(cx bug-brief 310 '[311,312]')" full 2>"$WORK/err"); RC=$?
rm -f "$WORK/comments-fail"
assert_eq "an unreadable record still returns 0" "$RC" "0"
assert_eq "and leaves every name due by the other rules" "$(printf '%s' "$OUT" | paste -sd' ' -)" "deepening rubric security"
assert_match "and warns" "$(cat "$WORK/err")" "could not read the comments of PR 92; running every due specialist"
STENSWF_PR_SCOPE=bogus specialists_due "$(cx slice null '[121]')" full >/dev/null 2>&1 \
  && fail "an invalid prScope fails" || ok "an invalid prScope fails"
rm -rf "$TOP/.stenswf/300"

# The rule matches what pr_context really reports (PR 77 reads $PRCOMMENTS).
: > "$PRCOMMENTS"
jq --arg bb "$(fm bug-brief '')" --arg s80 "$(fm 'slice — AFK' 80)" '. + {
  "80": {body: $bb, state: "open", subs: [81, 82]},
  "81": {body: $s80, state: "closed", state_reason: "completed"},
  "82": {body: $s80, state: "closed", state_reason: "completed"}}' "$ISSUES" > "$WORK/i.t" && mv "$WORK/i.t" "$ISSUES"
printf '80\n' > "$CLOSES"
assert_eq "a PR closing a bug brief alone is its cleanup PR, in prd mode" \
  "$(pr_context 77 | jq -c '[.mode, .target, .parent, .in_scope]')" '["prd",80,80,[80]]'
assert_eq "and runs only security" "$(due "$(pr_context 77)")" "security"
unset STENSWF_PR_SCOPE

# capstone_specialists: the end of the delivery decides by evidence, never by count.
nojs 93; said 93 "Specialists ran.

<!-- stenswf-specialists: $SHA1 deepening rubric thermo -->"
nojs 94; said 94 "Specialists ran.

<!-- stenswf-specialists: $SHA1 deepening rubric -->"
nojs 95; said 95 "Specialists ran.

<!-- stenswf-specialists: $SHA1 thermo -->"
assert_eq "no delivering PR known: the capstone runs thermo" "$(capstone_specialists)" "thermo"
assert_eq "one PR that ran thermo: the capstone runs none" "$(capstone_specialists 93)" ""
assert_eq "one PR that deferred thermo: the capstone runs it" "$(capstone_specialists 94)" "thermo"
assert_eq "a PR given as number and URL counts once" \
  "$(capstone_specialists 93 https://github.com/o/r/pull/93)" ""
assert_eq "every PR lists thermo: the capstone runs none" "$(capstone_specialists 93 95)" ""
assert_eq "one PR lacks thermo: the capstone runs it" "$(capstone_specialists 93 94 95)" "thermo"
touch "$WORK/comments-fail"
OUT=$(capstone_specialists 93 2>"$WORK/err"); RC=$?
assert_eq "an unreadable marker counts as lacking thermo" "$OUT" "thermo"
assert_eq "and still succeeds" "$RC" "0"
rm -f "$WORK/comments-fail"
assert_match "and says so" "$(cat "$WORK/err")" "could not read the comments of PR 93"

# --- summary ---------------------------------------------------------------
# macOS ships bash 3.2: no associative arrays in the scripts.
assert_eq "no script needs bash 4 associative arrays" \
  "$(grep -rlE '(local|declare|typeset) +-[a-zA-Z]*A' "$SCRIPTS" "$HERE/../skills" --include='*.sh')" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
