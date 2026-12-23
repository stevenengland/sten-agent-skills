# gh gap check

Every `gh` form used at plugin SHA `f5838a2` by the route skills
(`triage-issue`, `prd-from-grill-me`, `prd-to-issues`, `plan`, `plan-light`,
`ship`, `ship-light`, `review-loop`, `apply-loop`, `coordinate`, `grill-me`:
`SKILL.md`, sibling `.md` files, `scripts/`), by
`references/*.md` and by `scripts/*.sh`. Each was run in a representative
form against the #85 fake ("before") and against this fake ("after"), in
throwaway copies. `selftest.sh` runs each form again (section "gap check", plus
the sections named in the table).

`coordinate` and `grill-me` call no `gh` themselves. Paths are relative to
`plugins/stenswf/`.

Removed since: a removed lite runner (#114) was dropped from the list, so this
record no longer names every skill that SHA had.

Added since: the driver (#107). `scripts/route.sh` reads an issue with
`gh api repos/{owner}/{repo}/issues/<n> -q .body` and `-q .html_url`, a PR with
`gh pr view <url> --json headRefOid -q .headRefOid`, before a merge
hand-back `gh pr view <url> --json headRefOid,mergeable,baseRefName,headRefName -q ...`
and, through `ci_snapshot`, `gh pr checks <url> [--required] --json name,state`;
`coordinate` waits with
`gh pr checks <url> --watch`. The fake served each as it was, except
`mergeable`: it was always `MERGEABLE` and now reads the PR's `mergeable` in
the state (`MERGEABLE`, `CONFLICTING` or `UNKNOWN`), `MERGEABLE` when unset.
`selftest.sh` runs them (section "route.sh").

Changed since: skills and scripts name the forge's operations (#157), and only
`scripts/forge/github.sh` calls `gh`, always as `gh api` on REST paths, plus
GraphQL for a review thread's resolved flag. The fake answers those requests;
`GH_FAKE_NO_GRAPHQL=1` refuses GraphQL and every `gh` subcommand built on it, as
a cloud session does, and serves the session route instead. The forms below are
what the call sites used at that SHA; the subcommands stay for a worker or a
person who types them.

## Gaps found and fixed

| Call site | Form | Before | After |
|---|---|---|---|
| `references/pr-ci-merge.md` (CI loop, step 1) | `gh run view --log-failed` | refused, exit 2 (`unsupported`) | exit 1 `run or job ID required when not running interactively`, as real `gh` without a TTY. The form itself needs a run ID outside a terminal: a skill finding, not a harness gap |
| same, with the run ID from the `pr checks` link | `gh run view <run-id> --log-failed` | refused, exit 2 | canned log of the failing jobs (`<job>\t<step>\t<time> <line>`); the text comes from the check's `log` field. Unknown ID: exit 1, HTTP 404 |
| `references/pr-ci-merge.md` (merge wait), `skills/ship` | `gh pr view --json state -q .state` after the human merges | never `MERGED`: nothing could merge | `MERGED` after `merge.sh` |
| `scripts/pr-threads.sh` `_head_merged` | `gh pr list --state merged --head <branch> --json number -q length` | always `0` | `1` after `merge.sh` |
| (candidate) | `gh pr view --json state,mergedAt,closingIssuesReferences` | `mergedAt` always `null` | `mergedAt` set by `merge.sh`; REST `pulls/<n>` has `merged`, `merged_at`, `merge_commit_sha` |
| (candidate) | `gh pr list --state closed` | merged PRs left out | merged PRs included, as in `gh` |
| (candidate) | `gh issue view <n> --json state,closedAt,title,stateReason` | right after `issue close`; no merge path | also right after `merge.sh`, which closes each closing reference as `COMPLETED` with `closedAt` |
| `scripts/pr-threads.sh` `final_checks`, `skills/ship`, `ship-light`, `apply-loop` | `gh pr checks <pr> [--required] --watch` | returned at once, exit 8 while pending | waits while a check is pending (state lock released between polls), then exits 0 or 1. Gives up after `GH_FAKE_WATCH_MAX` seconds (default 900) with exit 8 |
| every view/comment/edit/close on an issue or PR number | e.g. `gh issue view 999`, `gh issue comment 999 --body x`, `gh pr view 77` | **exit 0** after the error; `issue comment` and `issue close` on a missing number wrote a bogus `issues[""]` entry that broke later `issue list` calls | exit 1, state untouched |
| any `-R`/`--repo`, `GH_REPO`, issue/PR URL, `repo view <repo>`, `api repos/<o>/<r>/...`, `api graphql` with `owner`/`name` | another repository | `-R`: exit 1; `api`: exit 2 `unsupported` | exit 2 `fake-gh: foreign repo: <repo>` |
| `pr checks` link, REST check runs and statuses | run URL | `actions/runs/1` for every commit | `actions/runs/<id>`, `<id>` = the commit's first 7 hex digits as a decimal |

## Forms that already worked (unchanged)

| Call site | Form |
|---|---|
| `skills/triage-issue` | `issue view <n> --json number,title,body,state,author`; `--json body -q .body`; `--json title -q .title` |
| `skills/triage-issue`, `references/out-of-scope-memory.md` | `issue list --state all --search "<nouns> is:issue" --limit 10 --json number,title,state,closedAt` |
| `skills/triage-issue`, `prd-from-grill-me`, `prd-to-issues` | `issue close <n> --reason "not planned"` / `--reason completed`; `issue comment <n> --body ...`; `issue create --title ... --body-file <f>` |
| `skills/prd-from-grill-me` | `issue view <n> --json title,body,state -q '"# " + .title + ...'` |
| `skills/prd-to-issues` | `api repos/{owner}/{repo}/issues/<n> --jq .id`; `api --method POST repos/{owner}/{repo}/issues/<prd>/sub_issues -F sub_issue_id=<id>` |
| `skills/plan`, `plan-light`, `ship`, `ship-light`, `review-loop`, `apply-loop`, `references/drift-check.md`, `extractors.md`, `mode-detection.md` | `issue view <n> --json body -q .body` |
| `skills/ship`, `ship-light`, `references/pr-ci-merge.md`, `scripts/base-ref.sh`, `pr-threads.sh` | `repo view --json defaultBranchRef -q .defaultBranchRef.name` |
| `skills/ship/post-dispatch.md`, `scripts/pr-threads.sh` | `pr view [<pr>] --json closingIssuesReferences -q '.closingIssuesReferences[].number'`; `issue list --state open --search 'in:body "Parent PRD" "#<n>"' --json number -q length` |
| `references/pr-ci-merge.md` | `pr view <branch-or-url> --json url -q .url` |
| `scripts/run-record.sh` | `pr list --head <b> --state all --json url -q ...`; `issue list --state all --limit 200 --json number,body -q ...`; `pr create --head --base --title --body-file`; `issue create --title --body-file` |
| `scripts/pr-threads.sh` | `pr view [--json number\|headRefOid\|headRefName\|baseRefOid,headRefOid\|body\|url\|id\|author\|comments\|reviewDecision]`; `pr list --state open --limit 200 --json number,headRefName,baseRefName,closingIssuesReferences`; `pr edit --body-file`; `pr comment --body`; `pr review --approve [--body]`; `pr checks --required --json name,state`; `api user`; `api repos/{owner}/{repo}/issues/<n>` (`.body`, `.title`, `.parent_issue_url`, `.state + ":" + .state_reason`); `api --paginate .../issues/<n>/sub_issues`; `repo view --json owner,name`; the review-thread `api graphql` queries and mutations |
| `scripts/publish-decisions.sh` | `pr view --json closingIssuesReferences`; `pr view --json body`; `pr edit --body-file`; `api user --jq .login`; `api .../issues/<n>/comments --paginate`; `issue comment --body-file -`; `api .../issues/comments/<id>` GET and `--method PATCH` |
| `scripts/capstone-summary.sh` | `pr comment <pr> --body-file <f>` |
| `scripts/park.sh` (#51) | `api user --jq .login`; `api .../issues/<n>/comments --paginate --jq ...`; `issue comment <n> --body-file` on an issue or a PR; `api --method PATCH .../issues/comments/<id> -F body=@<f>`; `pr view <pr> --json body`; `pr edit <pr> --body-file`. `park.test.sh` runs each against this fake |
| `scripts/extractors.sh` | `issue view <n> --json comments -q ...` (`get_comments`) |
| `scripts/wayfinder.sh`, `references/wayfinder-map.md` | `issue edit --add-assignee @me` / `--remove-assignee @me` / `--body-file`; `issue comment --body` / `--body-file`; `issue view --json comments -q ...` / `--json body,comments` / `--json state`; `issue list --state all\|open --limit <n> --search 'in:body "Parent map: #<n>"' --json ...`; `api -X DELETE repos/<owner>/<name>/issues/comments/<id>`; `issue close <n>`; `issue create --title --body-file` |
| (candidate) | `issue list --state closed --json number,title,closedAt` |

Not added: `run list`, `run view` without a log flag, `--job`, `pr merge`,
`auth`, `repo clone`, `search`. No skill uses them; they stay refused (exit 2).
