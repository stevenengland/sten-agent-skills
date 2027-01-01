#!/usr/bin/env bash
# The forge: every read and write of issues, pull requests, checks and review
# threads, as named operations. Skills and scripts name the operation; only
# the backend (forge/github.sh) knows the host's CLI and API.
#
#   bash "{plugin}/scripts/forge.sh" <operation> [<arg>...]     from a skill
#   . "{plugin}/scripts/forge.sh"; forge <operation> [<arg>...]  from a script
#
# Contract
#   - The result goes to stdout. A failed read or write exits non-zero with a
#     message on stderr and prints nothing: empty output always means "none".
#     Bad arguments exit 2.
#   - Lists are complete: every page is read, unless a <limit> is given.
#   - <issue> is a number or its URL; <pr> a number, its URL or a branch, by
#     default the current branch's PR. A URL of another repository is refused.
#     <file> is a body or JSON file, `-` for stdin. A thread ID is opaque: pass
#     back the one `threads` printed.
#   - Writes act as `viewer` and print the URL of what they made or changed,
#     where one exists.
#
# Shapes (JSON)
#   issue    {number, url, title, body, state: open|closed, state_reason:
#            completed|not_planned|reopened|null, author, assignees: [login],
#            parent: number|null}
#   comment  {id, url, author, body, created_at, mine, trusted}; oldest first.
#            mine: written by `viewer`; trusted: mine, or by an owner, member
#            or collaborator
#   pr       {number, url, title, body, state: OPEN|CLOSED|MERGED,
#            author, headRefName, headRefOid, baseRefName, baseRefOid,
#            isCrossRepository (the head is in another repository, or gone),
#            merge_sha, merged_at (null until merged),
#            mergeable: MERGEABLE|CONFLICTING|UNKNOWN (UNKNOWN in a list),
#            closingIssuesReferences: [{number}]}
#            Closing issues are those the body names by closing keyword
#            (`Closes #n`) in the same repository, whatever the PR's base: what
#            the PR is about. The host closes them only when it merges into the
#            default branch, so a reader that asks what was delivered checks
#            baseRefName too, as pr_merged_closing does
#   checks   {req: [{name, state}], all: [{name, state, app}]}: the required ones
#            and all that reported; app is the slug of the app whose check
#            run it is, null for a commit status. A required check that has not reported,
#            or not from the app its rule names, is in req as EXPECTED. State
#            is the conclusion once finished, else the run's status, in
#            capitals.
#   feedback {key, source: comment|review|inline, id, url, author, body,
#            created_at, updated_at, mine, trusted}: a conversation comment, a
#            review's own text or an inline comment; key is `<source>-<id>`
#   thread   {id, resolved, comments: [{author, body}]}, one per line
#
# Operations; [<x>] is optional
_FORGE_OPS='
check
default_branch
viewer
issue_json <issue>
issue_get <field> <issue>
issue_list <open|closed|all> <limit>
issue_search <text> [<limit>]
issue_create <title> <file>
issue_edit_body <issue> <file>
issue_close <issue> [<completed|not_planned>]
issue_reopen <issue>
issue_reopened_at <issue>
issue_assign <issue>
issue_unassign <issue>
sub_issues <issue>
sub_issue_add <parent> <child>
comments <issue|pr> <n>
comment <issue|pr> <n> <file>
comment_edit <issue|pr> <n> <comment-id> <file>
comment_delete <issue|pr> <n> <comment-id>
pr_json [<pr>]
pr_get <field> [<pr>]
pr_closes [<pr>]
pr_list <open|closed|merged|all> [<head-branch>]
pr_list_into <open|closed|merged|all> <base-branch> [<limit>]
pr_merged_closing <issue> <base-branch>
pr_create <head> <base> <title> <file>
pr_edit_body <pr> <file>
pr_approve <pr> [<text>]
pr_merge <pr> <head-sha> [<base-branch>]
pr_feedback <pr>
pr_conversation <pr>
pr_review_decision <pr>
pr_checks [<pr>]
pr_checks_wait [<pr>] [required]
required_checks <branch>
pr_failed_logs [<pr>]
threads <pr>
thread_reply <thread-id> <file>
thread_resolve <thread-id>
review_post <pr> <text> <file>
'
# What the less obvious ones do:
#   check               the read-only preflight: one line naming the backend and how it
#                       reads review threads, or `BLOCKED: <what is missing>`
#                       and exit 1. It does not certify that writes work.
#   issue_get, pr_get   one field of the shape, raw; a missing value is empty
#   pr_json, pr_get     exit 3 when the branch has no PR
#   issue_search        issues whose title or body match the words or "phrase"
#   issue_assign        to `viewer`; issue_unassign takes only `viewer` off
#   issue_reopened_at   when it was last reopened, or nothing
#   sub_issues          the parent's sub-issues, a JSON array of issues
#   pr_closes           the closing issues' numbers, one per line
#   pr_merged_closing   the merged PR into <base-branch> that closes <issue>,
#                       {number, url, merge_sha, merged_at}, or `null`; exit 3
#                       when the host lists more candidates than it can search
#   pr_list_into        the PRs into <base-branch>, newest first
#   pr_merge            merge now, a merge commit where the repository allows
#                       one, else a squash, and only while the head is
#                       <head-sha> and, when one is given, the base
#                       <base-branch>; prints the merge commit's SHA. Refuses,
#                       merging nothing: the default branch as the base, a fork's
#                       PR, a draft, a PR the host's rules hold back (an admin's
#                       right to override them is never used), and a
#                       repository that allows only rebase merges
#   pr_feedback         what people wrote on the PR, a JSON array, oldest first;
#                       reviews and comments without text are left out
#   pr_conversation     {feedback, threads}: what pr_feedback prints and what
#                       `threads` prints, as an array, from one read of each
#   required_checks     the checks a PR into <branch> needs, as JSON [{name, app}]:
#                       app, the ID of the one that must report it, or null
#   pr_review_decision  a review summary, not the host's merge decision:
#                       APPROVED or CHANGES_REQUESTED by the latest review of
#                       each owner, member or collaborator, else nothing
#   pr_checks_wait      returns once no check (with `required`: no required
#                       one) is pending; says nothing of how they ended. Exit 3
#                       when a required check never reports
#   pr_failed_logs      the CI log of each failed check, under its name; a log
#                       that cannot be read is named on stderr, exit 1
#   threads             fails with PENDING_REVIEW while `viewer` has a draft
#                       review on the PR: only `viewer` can see its threads
#   thread_reply        prints the reply's ID; refused over a draft review
#   thread_resolve      prints `true`
#   review_post         <file> is [{path, line, body}]; posts one submitted
#                       review and prints `<STATE> <number of threads>`
#
# Another host is another backend file here, defining backend_<operation>
# for each line above.

# jq, for every reader of check states: whether a check, {name, app_id}, is the one
# that <r>, {name, app}, requires.
FORGE_CHECK_JQ='def meets($r): .name == $r.name and ($r.app == null or .app_id == $r.app);'

! declare -F forge >/dev/null || return 0 2>/dev/null
_FORGE_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$_FORGE_HOME/forge/github.sh" || return 1 2>/dev/null || exit 1

# forge <operation> [<arg>...]: check the arguments against _FORGE_OPS, then
# run the backend's operation.
forge() {
  local op=$1 sig n p i names; shift
  [[ $op =~ ^[a-z_]+$ && $_FORGE_OPS =~ $'\n'("$op"( [^$'\n']*)?)$'\n' ]] || {
    printf 'forge: unknown operation %s; one of:%s' "$op" "$_FORGE_OPS" >&2; return 2; }
  sig=${BASH_REMATCH[1]}
  read -ra names <<<"${sig#"$op"}"
  for ((i = 0; i < ${#names[@]} || i < $#; i++)); do
    n=${names[$i]:-} p=${*:i+1:1}
    case $n in
      '['*) ;;
      '<file>') [ "$p" = - ] || [ -r "$p" ] || { echo "forge: $op: cannot read ${p:-<file>}; usage: forge.sh $sig" >&2; return 2; } ;;
      *) [ -n "$n" ] && [ -n "$p" ] || { echo "usage: forge.sh $sig${n:+; $n is missing or empty}" >&2; return 2; } ;;
    esac
  done
  "backend_$op" "$@"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  . "$_FORGE_HOME/repo-root.sh" || exit 1
  forge "${1:-(none)}" "${@:2}"
fi
