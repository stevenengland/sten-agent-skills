# Decision: Default tiers (2026-12-22)

Status: **adopted**. Source: owner.
Rules: [subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md);
role rows: the
[README routing table](../../../plugins/stenswf/README.md#recommended-tier-routing).

## Decision

**Why the defaults rose.** The owner chose more effort for planning, shipping,
reviewing and fixing, and `strong` for plan-light.

**Why two roles follow others.** `review-loop` follows `review` because it
does the PR reviews in a coordinated run. `task-implementer` follows `ship` so
a task gets the same effort attended and coordinated.

**Why the caller-effort rule.** A `medium` coordinator lowers a `high` default
instead of ending in `BLOCKED: tier`, as long as `medium` still meets the task
minimum. Model class is never lowered this way.

## Rejected alternatives

- **Leaving the rail unchanged** — a `high` default under a `medium`
  coordinator would have no eligible pair.
- **Defaults that exceed the caller, as an owner choice does** — the rail is
  the cost control; only the owner goes past it.

## Open question

Nothing measured yet shows the quality gain against the added cost.
