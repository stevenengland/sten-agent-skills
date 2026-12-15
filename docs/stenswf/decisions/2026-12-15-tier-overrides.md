# Decision: Tier overrides (2026-12-15)

Status: **adopted**.
Source: issue #52.
Refs: `plugins/stenswf/references/subagent-tiers.md`,
`plugins/stenswf/references/coordination.md`,
`plugins/stenswf/skills/coordinate/SKILL.md`,
`plugins/stenswf/README.md`.
Supersedes: the rejected alternative "A per-user tier ceiling override now"
in [2026-12-11-subagent-tiers.md](2026-12-11-subagent-tiers.md).

## Decision

**Why owners need overrides.** Starting points pick a reasonable tier per
role, but only the owner knows their budget, their harness and how much a
run matters. In orchestration mode the coordinator had no stated tier for
the skill workers it dispatched: the README routed skills by vendor model
name, and a request item's `model:` field was free text. Nothing let the
owner say "this role, this tier" for one run or for every run.

**The fix.** Every role has a stable id, worker roles included (the skill's
name). An override is `role=class/effort` entries, read per entry from the
owner's sources (the session, `STENSWF_TIERS`, the clone's git config and the
global one), then the coordinator's own policy, then the starting point.
The rules live in
[subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md#overrides);
this record keeps only why.

**Why the existing terms.** Tier, class and effort already separate skill
text from the harness. Model and CLI names go out of date and differ per
harness, so the README routing table now shows tiers, and a request item
carries `tier: <class>/<effort>`, not a model hint.

**Why only the owner's choices are absolute.** An owner who sets a tier
means it. If the
task-minimum rule, the batch rule or the never-above-the-caller rail could
move an overridden role, the owner could not cap cost below a starting
point, or buy depth above the caller, and could not predict what runs. The
harness may still force or refuse a value; the announce line then shows the
fallback, so the gap stays visible. A coordinator's policy is another
agent's judgment, not the owner's, so it ranks below every owner source,
fills only the roles they leave unset, and obeys every normal rule; the brief
carries it on its own line so a worker can tell the two apart. An override
changes the tier, never what counts as evidence: a negative from below
`strong` still needs its `strong` check, or it stays inconclusive.

**Why per entry, not one collapsed value, and one ordered reader.** A global default such as
`*=standard/medium` must not hide a clone's single-role entry, and a session
instruction for one role must not erase the rest. So the first source that
names the role, or has a `*`, wins for that role alone. One reader prints
every persisted source in order, and the single-value reader refuses the key,
so no caller gets a collapsed value by accident. In the session, the owner's
latest instruction wins for every role it covers, as a person would expect.

**Why plain words count.** The owner should be able to say "run everything
at fast/low" without writing a file. A coordinator passes that on as a
`Model policy:` line, so a worker in its own session sees it.

## Rejected alternatives

- **Lower-only ceilings.** The 2026-12-11 note expected a cap. Owners also
  ask for more depth on single roles, such as a review at `strong/high`.
- **Vendor model names in overrides.** They tie configuration to one harness
  and go stale; the harness examples table maps classes to models instead.
- **A resolver script.** The sources include the session's plain words,
  which a script cannot read; the rule stays prose for the agent, and the
  script only lists the persisted sources in order.
- **A second worker table in the tier reference.** Two tables drift; the
  README routing table is the only one.
- **Overrides bound by the rails.** Silent clamping would make an override
  a suggestion and hide why a run cost what it did.

## Open question

An absolute override can dispatch a role below what its task needs. Watch
runs with overrides for rework and escalations; the structural suite
(`tests/subagent-tiers.test.sh`) cannot show it.
