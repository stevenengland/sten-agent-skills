# Decision: Tier overrides (2026-12-15)

Status: **adopted**. Source: issue #52. Supersedes the rejected "per-user
tier ceiling" in [2026-12-11-subagent-tiers.md](2026-12-11-subagent-tiers.md).
Rules: [subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md#overrides).

## Decision

**Why owners override.** Only the owner knows their budget, harness and
stakes. Coordinated workers had no stated tier, and the README named vendor
models that go stale. Every role now has a stable id and a tier in existing
terms, and the owner can set any role in plain words or persisted config.

**Why only owner choices are absolute.** An owner who sets a tier means it:
capping below a default or buying depth above the caller must hold, and the
announce line shows any harness fallback. Evidence rules still apply.

**Why one ordered reader.** Precedence is per entry, so a collapsed value
would hide a lower source's roles. `stenswf_config_sources` prints each
source in order; `stenswf_config tiers` refuses.

**Why no coordinator policy.** #53 let a coordinator set a run policy. It no
longer does: a skill's own task-based adjustment covers that need, and a
fourth source added reconciliation cost at every dispatch. The coordinator
only forwards the owner's choices.

## Rejected alternatives

- **Lower-only ceilings** — owners also ask for more depth on one role.
- **Vendor model names in overrides** — tie config to one harness and go stale.
- **A resolver script** — the session's plain words are a source no script reads.
- **Overrides clamped by the rails** — would make an owner choice a suggestion.
- **A worker table in the tier reference** — duplicates the README routing table.
