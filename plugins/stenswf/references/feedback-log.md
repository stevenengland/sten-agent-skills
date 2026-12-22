# stenswf feedback log

Every lifecycle skill logs workflow friction to a shared append-only
log. Readers (you, future improvement passes) grep it for patterns.

## Where

```
.stenswf/_feedback/<YYYY-MM-DD>.jsonl
```

Excluded per-clone by the `.stenswf/` rule in `.git/info/exclude` (see `bootstrap`).

## Schema (one JSON object per line)

```json
{
  "ts": "2026-04-24T10:23:11Z",
  "skill": "ship-light",
  "phase": "ci-loop",
  "issue": 123,
  "category": "tool_failure",
  "summary": "CI cap reached after 2 cycles on flaky lint",
  "evidence": "/tmp/ci-fail-123-cycle2.log:42",
  "trace": "coordinate-20260424T101500Z"
}
```

`trace` is there only when `STENSWF_TRACE` is set: in a driver run, the
driver's run ID ([feedback-session.md](feedback-session.md#during-the-session-logging)).
`log-issue.sh --trace <id>` prints that run's entries.

## Categories (fixed)

| Category | Meaning |
|---|---|
| `contract_violation` | Front-matter or body shape didn't match schema. |
| `ambiguous_instruction` | AC or convention allowed two plausible reads. |
| `missing_artifact` | Expected file (concept.md, conventions.md, …) absent. |
| `tool_failure` | External tool exit != 0 (gh, git, jq, CI). |
| `user_override` | User chose `(c)ontinue` on drift, or rejected rubberduck. |
| `behavior_change_override` | Re-detection at `plan`, `ship` pre-dispatch, subagent pre-test, or rubberduck disagreed with the manifest's AC tag. Evidence: `<ac> <old>\u2192<new> <reason>`, where `<old>` and `<new>` are each `behavior` or `structural`. See [behavior-change-signal.md](behavior-change-signal.md). |

## Write path

Via the canonical wrapper, with the
[feedback identity](paths.md#feedback-identity) on its command:

```bash
STENSWF_SKILL=<skill> STENSWF_ISSUE=<issue> \
  bash "{plugin}/scripts/log-issue.sh" <category> "<summary>" [evidence]
```

See [../scripts/log-issue.sh](../scripts/log-issue.sh).

## Boundary ping (user-facing)

At workflow-skill exit, one line with the count of this session's entries:
[feedback-session.md](feedback-session.md#at-session-exit-boundary-ping).

## Who must log

Every skill that logs per [feedback-session.md](feedback-session.md):
`triage-issue`, `prd-from-grill-me`, `prd-to-issues`, `plan`, `plan-light`,
`ship`, `ship-light`, `review`, `apply`, `review-loop`, `apply-loop`,
`coordinate`, `deliberate`, `deliberate-peer`, `wayfinder`,
`improve-codebase-architecture`.

Craft skills
(`brevity`, `tdd`, `clean-code`, `lint-escape`, `architecture`,
`bootstrap`) do not log — their friction surfaces in the caller.

## Coordinator friction

`coordinate` logs these events on the worker's issue; as the driver, under
its run's trace:

```bash
RUN=<driver run ID>
STENSWF_SKILL=coordinate STENSWF_ISSUE=<issue> STENSWF_TRACE="${RUN:-}" \
  bash "{plugin}/scripts/log-issue.sh" <category> "<summary>" "<evidence>"
```

| Event | Category | Evidence |
|---|---|---|
| A worker replaced | `tool_failure` | its heartbeat file |
| A subagent-request item written as `<name>.failed` | `tool_failure` | that file |
| A worker over its cap | `tool_failure` | its heartbeat file |
| A malformed envelope | `contract_violation` | its last line, quoted |
| A final output without a terminal line or `NEXT_STEP` | `contract_violation` | its last line, quoted |
| A worker tier below human-tier content | `contract_violation` | the checkpoint ID |
| The owner overriding a relayed recommendation | `user_override` | the checkpoint ID |
| A skill run without an expected [evidence line](reasoning-effects.md#evidence-line) (driver only; [`route_next`](coordination-route.md#terminal-lines) logs it, never log it yourself) | `contract_violation` | the envelope file; the summary names the skill and the prefix |

## What qualifies as "notable"

- Front-matter missing or unparseable → `contract_violation`.
- Untagged AC on a slice / bug-brief body → `contract_violation`.
- Expected plan artifact absent → `missing_artifact`.
- `gh`/`git`/`jq` exits non-zero and blocks progress → `tool_failure`.
- User took the `(c)ontinue` branch on drift → `user_override`.
- Skill aborted with `ROUTE_HEAVY` → `ambiguous_instruction`.
- Re-detection re-tagged an AC against the manifest →
  `behavior_change_override`.
- CI cap reached → `tool_failure`.

Routine "happy path" operations do not log. Logging on every dispatch
turns the log into noise and defeats its purpose.
