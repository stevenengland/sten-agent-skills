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
  "evidence": "/tmp/ci-fail-123-cycle2.log:42"
}
```

## Categories (fixed)

| Category | Meaning |
|---|---|
| `contract_violation` | Front-matter or body shape didn't match schema. |
| `ambiguous_instruction` | AC or convention allowed two plausible reads. |
| `missing_artifact` | Expected file (concept.md, conventions.md, …) absent. |
| `tool_failure` | External tool exit != 0 (gh, git, jq, CI). |
| `user_override` | User chose `(c)ontinue` on drift, or rejected rubberduck. |
| `behavior_change_override` | Re-detection at `plan`, `ship` pre-dispatch, subagent pre-test, or rubberduck disagreed with the manifest's AC tag. Evidence: `<ac> <old>\u2192<new> <reason>`, where `<old>` and `<new>` are each `behavior` or `structural`. See [behavior-change-signal.md](behavior-change-signal.md). |
| `env_blocked` | A reviewer could not prove a suspicion because the environment lacked something it needs, after provisioning and faking the boundary. Evidence: `<claim> — needs <X>`. See [review-proof.md](review-proof.md#when-the-environment-blocks-a-proof). |

## Write path

Via the canonical wrapper:

```bash
bash ../../scripts/log-issue.sh <category> "<summary>" [evidence]
```

See [../scripts/log-issue.sh](../scripts/log-issue.sh).

## Boundary ping (user-facing)

At workflow-skill exit, one line with the count of this session's entries:
[feedback-session.md](feedback-session.md#at-session-exit-boundary-ping).

## Who must log

The 8 workflow skills: `prd-from-grill-me`, `prd-to-issues`, `plan`,
`plan-light`, `ship`, `ship-light`, `review`, `apply`. Craft skills
(`brevity`, `tdd`, `clean-code`, `lint-escape`, `architecture`,
`bootstrap`) do not log — their friction surfaces in the caller.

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
- A review proof the environment blocks → `env_blocked`.

Routine "happy path" operations do not log. Logging on every dispatch
turns the log into noise and defeats its purpose.
