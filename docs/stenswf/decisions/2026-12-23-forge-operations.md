# Decision: one forge script with named operations (2026-12-23)

Status: **adopted**. Source: issue #157; owner rulings of 2026-12-23.
Refs: `plugins/stenswf/scripts/forge.sh`,
`plugins/stenswf/scripts/forge/github.sh`,
`plugins/stenswf/scripts/pr-threads.sh`,
`plugins/stenswf/skills/coordinate/SKILL.md`,
`plugins/stenswf/tests/forge.test.sh`.

## Decision

Skills and scripts called `gh` at about 70 places, mostly through
subcommands that use GitHub's GraphQL API. A Claude Code cloud session
refuses GraphQL, so a coordinated run stopped at its first worker's comment,
half applied.

Every skill and script now names an operation of `scripts/forge.sh`
(`issue_get body 12`, `pr_checks`, `thread_resolve`). The operations, their
arguments and the shapes they print are one contract, in that script's
header. `scripts/forge/github.sh` implements them and is the only file that
calls `gh`; a test fails when another one does.

The backend uses GitHub's REST API everywhere. REST cannot say whether a
review thread is resolved, nor resolve one. For those two alone the backend
uses GraphQL, or, where the host refuses GraphQL, the session's own route.
The host's answer decides, never an environment variable, and only a refusal
does: a GraphQL request that merely failed is an error.

`coordinate` runs `forge.sh check` before it starts a run or a worker. It
prints `BLOCKED:` with the missing capability, and writes nothing.

## Owner rulings

- Named operations in one script. The skill or script names the operation,
  and the agent never improvises a command.
- GitLab must be addable later as one backend file, without editing skills.
- No interim quick fix; one PR.

## Defaults the owner may overrule

- **GitHub only for now.** Text that offered `glab` or `tea` is gone: the
  scripts only ever called `gh`.
- **REST everywhere**, not as a fallback: one behaviour, one thing to test.
- **Closing issues come from the PR body**, by GitHub's documented keywords,
  for a PR into the default branch. An issue linked only in GitHub's sidebar
  no longer counts; stenswf always writes `Closes #n`.
- **The preflight blocks** when a needed capability is missing.

## What follows from it

- A review thread's ID is its root comment's ID. A fix commit's
  `Stenswf-Thread:` trailer from before names the old ID, so an applier
  interrupted across the upgrade verifies that thread again.
- A required check that has not reported is `EXPECTED`, and counts as
  pending. Waiting for it ends after ten minutes with nothing else pending,
  naming it.
- Two workflows may have a job of the same name. Runs are told apart by their
  workflow and event, so a passing one never hides a failing one.
- Finding the merged PR that closed an issue uses GitHub's search, which
  allows 30 requests a minute.

## Rejected alternatives

- **Swap each `gh` subcommand for a REST call in place.** The same mapping
  would live at 70 places, and another host would mean editing all of them.
- **Let the agent choose the command.** Every run would find its own form,
  untested, and the failure would move from a script into a transcript.
- **GraphQL first, REST when it is refused.** Two implementations of every
  read, of which the cloud's would be the one nobody runs locally.
