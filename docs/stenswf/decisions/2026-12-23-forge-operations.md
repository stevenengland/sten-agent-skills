# Decision: one forge script with named operations (2026-12-23)

Status: **adopted**. Source: issue #157; owner rulings of 2026-12-23.
Refs: `plugins/stenswf/scripts/forge.sh` (the contract),
`plugins/stenswf/scripts/forge/github.sh`,
`plugins/stenswf/tests/forge.test.sh`.

## Why

Skills and scripts called `gh` at about 70 places, mostly through
subcommands that use GitHub's GraphQL API. A Claude Code cloud session
refuses GraphQL, so a coordinated run stopped at its first worker's comment,
half applied.

Every skill and script now names an operation of `scripts/forge.sh`, and one
backend file alone calls `gh`. A run blocks before its first worker when the
host cannot do what the run needs.

## Owner rulings

- Named operations in one script. The skill or script names the operation,
  and the agent never improvises a command.
- GitLab must be addable later as one backend file, without editing skills.
- No interim quick fix; one PR.

## Defaults the owner may overrule

- **GitHub only for now.** Text that offered `glab` or `tea` is gone: the
  scripts only ever called `gh`.
- **REST everywhere**, not as a fallback: one behaviour, one thing to test.
  Two exceptions, for what REST does not tell: a review thread's resolved
  state, and the login of an app's token.
- **Closing issues come from the PR body.** An issue linked only in GitHub's
  sidebar no longer counts; stenswf always writes `Closes #n`.
- **The preflight blocks** when a needed capability is missing. It only
  reads, so it does not certify writes.

## Rejected alternatives

- **Swap each `gh` subcommand for a REST call in place.** The same mapping
  would live at 70 places, and another host would mean editing all of them.
- **Let the agent choose the command.** Every run would find its own form,
  untested, and the failure would move from a script into a transcript.
- **GraphQL first, REST when it is refused.** Two implementations of every
  read, of which the cloud's would be the one nobody runs locally.
