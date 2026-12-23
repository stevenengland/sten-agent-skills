# Reviewer environment — the block for an extra reviewer

An owner sometimes runs an extra reviewer on a PR: another harness, another
model. Each needs the same setup: which repository and commit to read, that
the review is read-only, and what to do when a read fails. A reviewer that
cannot read the code tends to guess instead of saying so; this block tells it
to stop.

Fill the slots from the PR, and paste the block into the extra reviewer's
prompt, above your own instructions. GitHub gives every value:
`<HOST>/<REPO>` is `url` without `https://` and `/pull/<PR>`. Pinning the
base and head commits gives the reviewer a fixed diff even if the PR moves:

```bash
gh api "repos/{owner}/{repo}/pulls/<PR number>" --jq '{url: .html_url, head: .head.sha, base: .base.sha}'
```

Save the reviewer's report, as written, in
`.stenswf/<any>/pr-<PR>/extra-reviews/<name>.md`; how `review-loop` reads it:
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
- Without git: `gh api "repos/<REPO>/compare/<BASE_SHA>...<HEAD_SHA>" -H "Accept: application/vnd.github.diff"` and `gh api "repos/<REPO>/contents/<path>?ref=<HEAD_SHA>" -H "Accept: application/vnd.github.raw"`. Stop only when neither way works.
- Read-only: edit no file, and never commit, push, comment on the pull request, approve it, or touch a branch or a thread.
- When a read fails both ways, stop: report each command, its error and what you could not review. Never guess what the code says; never review from memory.
- Report in markdown, one section per finding: the path and line, a symbol or snippet that anchors it, what goes wrong and for whom, its class (behaviour, security, ops, spec, maintainability, docs), its severity, and how you showed it (the command you ran and what it printed, or the lines you cite). End with the line: Reviewed <HEAD_SHA>.
```
