#!/usr/bin/env bash
# The forge: every read and write of issues, pull requests, checks and review
# threads, as named operations. Skills and scripts name the operation; only
# the backend (forge/github.sh) knows the host's CLI and API.
#
#   bash "{plugin}/scripts/forge.sh" <operation> [<arg>...]     from a skill
#   . "{plugin}/scripts/forge.sh"; forge_<operation> [<arg>...]  from a script
#
# Contract
#   - The result goes to stdout. A failed read or write exits non-zero with a
#     message on stderr and prints nothing: empty output always means "none".
#     Bad arguments exit 2.
#   - Lists are complete: every page is read, unless a <limit> is given.
#   - <issue> is a number or its URL; <pr> a number, its URL or a branch, by
#     default the current branch's PR. <file> is a body or JSON file, `-` for
#     stdin. A thread ID is opaque: pass back the one `threads` printed.
#   - Writes act as `viewer` and print the URL of what they made or changed,
#     where one exists.
#
# Shapes (JSON)
#   issue    {number, url, title, body, state: open|closed, state_reason:
#            completed|not_planned|reopened|null, author, assignees: [login],
#            labels: [name], parent: number|null}
#   comment  {id, url, author, body, created_at, mine, trusted}; oldest first.
#            mine: written by `viewer` (null when the host will not say who
#            that is); trusted: mine, or by an owner, member or collaborator
#   pr       {number, url, title, body, state: OPEN|CLOSED|MERGED, isDraft,
#            author, headRefName, headRefOid, baseRefName, baseRefOid,
#            mergeable: MERGEABLE|CONFLICTING|UNKNOWN (UNKNOWN in a list),
#            closingIssuesReferences: [{number}]}
#            Closing issues are those the body closes by keyword (`Closes #n`)
#            in the same repository, for a PR into the default branch only.
#   checks   {req: [{name, state}], all: [{name, state}]}: the required ones
#            and all that reported. A required check that has not reported is
#            in req as EXPECTED. State is the conclusion once finished, else
#            the run's status, in capitals.
#   thread   {id, resolved, comments: [{author, body}]}, one per line
#
# Operations; [<x>] is optional
_FORGE_OPS='
check
default_branch
viewer
issue_json <issue>
issue_get <field> <issue>
issue_list <open|closed|all> [<limit>]
issue_search <text> [<limit>]
issue_create <title> <file> [<label>...]
issue_edit_body <issue> <file>
issue_close <issue> [<completed|not_planned>]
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
pr_merged_closing <issue> <base-branch>
pr_create <head> <base> <title> <file>
pr_edit_body <pr> <file>
pr_approve <pr> [<text>]
pr_review_decision <pr>
pr_checks [<pr>]
pr_checks_wait [<pr>] [required]
pr_failed_logs [<pr>]
threads <pr>
thread_reply <thread-id> <file>
thread_resolve <thread-id>
review_post <pr> <text> <file>
'
# What the less obvious ones do:
#   check               the preflight: one line naming the backend and how it
#                       reads review threads, or `BLOCKED: <what is missing>`
#                       and exit 1. Writes nothing.
#   issue_get, pr_get   one field of the shape, raw; a missing value is empty
#   issue_search        issues whose title or body match the words or "phrase"
#   issue_assign        to `viewer`; issue_unassign takes only `viewer` off
#   sub_issues          the parent's sub-issues, a JSON array of issues
#   pr_closes           the closing issues' numbers, one per line
#   pr_merged_closing   the merged PR into <base-branch> that closes <issue>,
#                       {number, url, merge_sha, merged_at}, or `null`; exit 3
#                       when the host lists more candidates than it can search
#   pr_review_decision  APPROVED or CHANGES_REQUESTED by the latest review of
#                       each owner, member or collaborator, else nothing
#   pr_checks_wait      returns once no check (with `required`: no required
#                       one) is pending; says nothing of how they ended. Exit 1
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

! declare -F forge_check >/dev/null || return 0 2>/dev/null
_FORGE_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$_FORGE_HOME/forge/github.sh" || return 1 2>/dev/null || exit 1

# _forge <operation> [<arg>...]: check the arguments against _FORGE_OPS, then
# run the backend's operation.
_forge() {
  local op=$1 sig p min=0 max=0 i=0 names; shift
  [[ $op =~ ^[a-z_]+$ && $_FORGE_OPS =~ $'\n'("$op"( [^$'\n']*)?)$'\n' ]] || {
    printf 'forge: unknown operation %s; one of:%s' "$op" "$_FORGE_OPS" >&2; return 2; }
  sig=${BASH_REMATCH[1]}
  read -ra names <<<"${sig#"$op"}"
  for p in ${names[@]+"${names[@]}"}; do
    case $p in '['*) ;; *) min=$((min + 1)) ;; esac
    case $p in *...*) max=99 ;; *) max=$((max + 1)) ;; esac
  done
  [ $# -ge "$min" ] && [ $# -le "$max" ] || { echo "usage: forge.sh $sig" >&2; return 2; }
  for p in "$@"; do
    case ${names[$i]:-} in
      '<file>') [ "$p" = - ] || [ -r "$p" ] || { echo "forge: $op: cannot read $p" >&2; return 2; } ;;
      '['*) ;;
      *) [ -n "$p" ] || { echo "forge: $op: ${names[$i]} is empty; usage: forge.sh $sig" >&2; return 2; } ;;
    esac
    i=$((i + 1))
  done
  "backend_$op" "$@"
}

while read -r _forge_op _; do
  [ -z "$_forge_op" ] || eval "forge_$_forge_op() { _forge $_forge_op \"\$@\"; }"
done <<<"$_FORGE_OPS"
unset _forge_op

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  . "$_FORGE_HOME/repo-root.sh" || exit 1
  _forge "${1:-(none)}" "${@:2}"
fi
