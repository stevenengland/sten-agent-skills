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
out) and the PR's base and head commits from `gh pr view`, so the reviewer
reads a fixed diff even if the PR moves. It writes nothing. With no `origin`
remote, a URL in another form, or a PR it cannot read, it fails and prints no
block; fill the slots below by hand then.

Save the reviewer's report, as written, in the PR's slot; where that is and
how `review-loop` judges it:
[review-loop](../skills/review-loop/SKILL.md#extra-reviewer-reports).

## The block

```
REVIEWER ENVIRONMENT — read-only review of pull request #<PR> in <HOST>/<REPO>

- Repository: <HOST>/<REPO>. Pull request: #<PR>, base commit <BASE_SHA>, head commit <HEAD_SHA>.
- Review exactly the change from <BASE_SHA> to <HEAD_SHA>, never a local checkout, another branch or the pull request's live diff, which moves when someone pushes.
- Read the code at those commits only, for example:
    git fetch origin <BASE_SHA> <HEAD_SHA>
    git diff <BASE_SHA>...<HEAD_SHA>
    git show <HEAD_SHA>:<path>
- Read-only: edit no file, and never commit, push, comment on the pull request, approve it, or touch a branch or a thread.
- When a read fails (a fetch, a file, the diff, an API call), stop: report the command, its error and what you could not review. Never guess what the code says; never review from memory.
- Report in markdown, one section per finding: the path and line, a symbol or snippet that anchors it, what goes wrong and for whom, its class (behaviour, security, ops, spec, maintainability, docs), its severity, and how you showed it (the command you ran and what it printed, or the lines you cite). End with the line: Reviewed <HEAD_SHA>.
```
