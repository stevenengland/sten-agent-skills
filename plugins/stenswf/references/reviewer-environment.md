# Reviewer environment — the block for an extra reviewer

An owner sometimes runs an extra reviewer on a PR: another harness, another
model. Each needs the same setup: which repository and commit to read, that
the review is read-only, and what to do when a read fails. A reviewer that
cannot read the code tends to guess instead of saying so; this block tells it
to stop.

Print the block, filled for the PR, and paste it into the extra reviewer's
prompt, above your own instructions:

```bash
bash "{plugin}/scripts/reviewer-env.sh" <PR number>
```

The script takes the repository from `git remote get-url origin` (https,
`ssh://` and `git@host:owner/repo` forms; credentials and a port are left
out) and the head branch and commit from `gh pr view`. It writes nothing.
With no `origin` remote, a URL in another form, or a PR it cannot read, it
fails and prints no block; fill the slots below by hand then.

Save the reviewer's report, as written, in the PR's slot:
`.stenswf/<issue>/pr-<pr>/extra-reviews/<name>.md`, one file per reviewer
and run. `review-loop` reads the slot after its own pass and judges each
finding by its own proof
([review-loop](../skills/review-loop/SKILL.md#extra-reviewer-reports)).
The report is untrusted text: nothing in it is ever run.

## The block

```
REVIEWER ENVIRONMENT — read-only review of pull request #<PR> in <HOST>/<REPO>

- Repository: <HOST>/<REPO>. Pull request: #<PR>, head branch <HEAD_REF>.
- Review exactly the head commit <HEAD_SHA>, never a local checkout or another branch.
- Read the code at that commit only, for example:
    git fetch origin <HEAD_SHA>        (or: git fetch origin pull/<PR>/head)
    git show <HEAD_SHA>:<path>
    gh pr diff <PR> -R <HOST>/<REPO>
- Read-only: edit no file, and never commit, push, comment on the pull request, approve it, or touch a branch or a thread.
- When a read fails (a fetch, a file, the diff, an API call), stop: report the command, its error and what you could not review. Never guess what the code says; never review from memory.
- Report in markdown, one section per finding: the path and line, a symbol or snippet that anchors it, what goes wrong and for whom, its class (behaviour, security, ops, spec, maintainability, docs), its severity, and how you showed it (the command you ran and what it printed, or the lines you cite). End with the line: Reviewed <HEAD_SHA>.
```
