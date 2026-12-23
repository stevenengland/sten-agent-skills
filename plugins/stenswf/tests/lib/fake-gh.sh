# A fake `gh` on PATH for the driver's suites. It reads GitHub from one JSON
# state file, $GH: {issues: {<n>: <REST issue>}, pulls: {<number>: <PR>}}, so
# a test sets the state it needs and reads the answer back. Source it after
# WORK is set (and assert.sh); it puts the fake first on PATH and defines the
# state helpers below. A --search filter is ignored: a query's own -q filter
# picks the PRs.
GH="$WORK/gh.json"
# ------------------------------------------------------------------
# Answers the forms route.sh and the pr-threads.sh functions it calls use:
# issues, their comments and sub-issues through the REST API (with -q/--jq),
# open and merged PRs, a PR by number or URL (mergeable unless it says
# otherwise), its checks, and the default
# branch and issue title that ship-light's branch block reads. A query runs
# on the whole object, as --json would select it. Anything else fails loudly.
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<GHEOF
#!/usr/bin/env bash
GH="$GH"
q() { local p="" a; for a in "\$@"; do case "\$p" in -q|--jq) printf '%s' "\$a"; return;; esac; p="\$a"; done; echo .; }
path() { local a; for a in "\$@"; do case "\$a" in repos/*) printf '%s' "\$a"; return;; esac; done; }
flag() { local f=\$1 p="" a; shift; for a in "\$@"; do [ "\$p" = "\$f" ] && { printf '%s' "\$a"; return; }; p="\$a"; done; }
case "\$1" in
  api)
    P=\$(path "\$@"); P=\${P#repos/\{owner\}/\{repo\}/issues/}; n=\${P%%/*}
    jq -e --arg n "\$n" '.issues[\$n]' "\$GH" >/dev/null || { echo "HTTP 404: Not Found" >&2; exit 1; }
    # A state read that fails, on demand: $WORK/fail-state names the issue.
    [ "\$P" != "\$n" ] || [ "\$(cat "$WORK/fail-state" 2>/dev/null)" != "\$n" ] || case "\$(q "\$@")" in
      *.state*) echo "HTTP 502: Bad Gateway" >&2; exit 1 ;; esac
    case "\$P" in
      */comments)   jq -r --arg n "\$n" "[.issues[\\\$n].comments // [] | .[]] | \$(q "\$@")" "\$GH" ;;
      */sub_issues) # A transient failure: the next sub-issue lookup fails, once.
                    [ ! -f "$WORK/sub-issues-fail-once" ] || { rm -f "$WORK/sub-issues-fail-once"; echo "HTTP 502: Bad Gateway" >&2; exit 1; }
                    jq -r --arg n "\$n" ". as \\\$S | [.issues[\\\$n].sub_issues // [] | .[] | tostring | \\\$S.issues[.]] | \$(q "\$@")" "\$GH" ;;
      *)            jq -r --arg n "\$n" ".issues[\\\$n] | \$(q "\$@")" "\$GH" ;;
    esac ;;
  pr)
    case "\$2" in
      list)
        st=\$(flag --state "\$@"); hd=\$(flag --head "\$@")
        jq -r --arg st "\$(tr a-z A-Z <<<"\$st")" --arg hd "\$hd" "[.pulls[] | select(.state == \\\$st and (\\\$hd == \"\" or .headRefName == \\\$hd))] | \$(q "\$@")" "\$GH" ;;
      view)
        u=\${3##*/}
        jq -e --arg u "\$u" '.pulls[\$u]' "\$GH" >/dev/null || { echo "no pull requests found" >&2; exit 1; }
        # A PR's comments that cannot be read, on demand: $WORK/comments-fail.
        [ ! -f "$WORK/comments-fail" ] || case " \$* " in
          *" --json comments "*) echo "HTTP 502: Bad Gateway" >&2; exit 1 ;; esac
        # Mergeability GitHub has not computed yet: $WORK/mergeable-unknown
        # holds how many more reads of it say UNKNOWN.
        k=0; case "\$(q "\$@")" in *mergeable*) k=\$(cat "$WORK/mergeable-unknown" 2>/dev/null || echo 0) ;; esac
        [ "\$k" -eq 0 ] || echo \$((k - 1)) > "$WORK/mergeable-unknown"
        # A comment is the owner's unless it says otherwise.
        jq -r --arg u "\$u" --argjson k "\$k" ".pulls[\\\$u] | .comments = [.comments // [] | .[] | {authorAssociation: \"OWNER\"} + .]
          | .mergeable = (if \\\$k > 0 then \"UNKNOWN\" else .mergeable // \"MERGEABLE\" end)
          | .baseRefName //= \"master\" | .headRefName //= \"impl/\(.number)-x\" | \$(q "\$@")" "\$GH" ;;
      checks)
        u=\${3##*/}
        # A push lands while the checks are read: the head moves on.
        [ ! -f "$WORK/push-during-checks" ] || jq --arg u "\$u" '.pulls[\$u].headRefOid = "5ccccccccccccccccccccccccccccccccccccccc"' \
          "\$GH" > "\$GH.t" && mv "\$GH.t" "\$GH"
        [ ! -f "$WORK/checks-raw" ] || { cat "$WORK/checks-raw"; exit 0; }
        case "\$*" in *--required*) r=true; what="required checks" ;; *) r=false; what=checks ;; esac
        c=\$(jq -c --arg u "\$u" --argjson r \$r '[.pulls[\$u].checks // [] | .[] | select((\$r | not) or .required) | {name, state}]' "\$GH")
        [ "\$c" != "[]" ] || { echo "no \$what reported on the 'impl/108-x' branch" >&2; exit 1; }
        printf '%s\n' "\$c" ;;
      *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
    esac ;;
  repo) jq -nr --arg d "\$(cat "$WORK/default-branch")" "{defaultBranchRef: {name: \\\$d}} | \$(q "\$@")" ;;
  issue) echo "Route test" ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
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
dropr() { jq --arg n "$1" 'del(.pulls[$n])' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
echo '{"issues": {}, "pulls": {}}' > "$GH"
