# Decision: Subagent tiers (2026-12-11)

Status: **adopted**.
Source: PRD #71, slice #75.
Default tiers since changed: [2026-12-22-tier-defaults.md](2026-12-22-tier-defaults.md).

## Decision

**Why the inheritance rule changed.** No stenswf instruction said which model
or effort a subagent should get, and the lens contract said "Do not override
the model." Where the harness lets a subagent inherit its parent's settings, a
caller on a top model at high effort launched every lookup, summary and
mechanical edit at that tier. The line came in with 9ea8764 without a recorded
rationale, and a prior run logged its conflict with a user's cap on subagent
model and effort.

**The fix.** One shared reference owns model class, effort, the rail, the
effective-tier check and the over-the-rails path:
[subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md).
Escalation stays in
[decision-escalation.md](../../../plugins/stenswf/references/decision-escalation.md);
lens verification stays in
[interview-lenses.md](../../../plugins/stenswf/references/interview-lenses.md).
This record keeps only why.

## Rejected alternatives

- **Keep "Do not override the model."** It has no recorded reason and keeps
  every dispatch at the caller's tier.
- **A fixed role-to-model table.** Predictable and easy to test, but it
  over-provisions easy dispatches and under-provisions hard ones.
- **Caller judgment with no guidance.** With nothing written down, callers
  keep their own tier — the current symptom.
- **Model class keyed to authority alone.** Under-provisions diagnosis: a
  root-cause trace decides nothing yet needs strong judgment.
- **An absolute `strong/medium` cap.** Dropped: it came from one user's
  session preference, not a plugin need, and starved deep research, hard
  review and failing diagnosis. Never above the caller remains the cost
  control.
- ~~**A per-user tier ceiling override now.** The starting points already meet
  the logged cap; one may be added later as a lower-only setting outside the repo.~~
  Superseded by [2026-12-15-tier-overrides.md](2026-12-15-tier-overrides.md):
  per-role overrides, in both directions, from #52.

## Open question

Nothing yet shows that a cheaper lens or Explore pass judges as well, and
lenses on tiers of one model family share its errors. Watch early runs for
dispatch counts, effective tiers, escalation rates and rework; the
structural suite (`tests/subagent-tiers.test.sh`) cannot show it.
