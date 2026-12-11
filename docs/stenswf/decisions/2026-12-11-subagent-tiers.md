# Decision: Subagent tiers (2026-12-11)

Status: **adopted**.
Source: PRD #71, slice #75.
Refs: `plugins/stenswf/references/subagent-tiers.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/tests/subagent-tiers.test.sh`.

## Decision

**Root cause.** No stenswf instruction said which model or effort a subagent
should get, and the lens contract said "Do not override the model." Where the
harness lets a subagent inherit its parent's settings, a caller on a top model
at high effort launched every lookup, summary and mechanical edit at that
tier. The line came in with 9ea8764 without a recorded rationale, and a prior
run logged its conflict with a user's cap on subagent model and effort.

**The fix.** One shared reference,
[subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md),
owns model class and effort for every dispatch; this record keeps only why.
The lens contract's model line is replaced by a pointer to it, and the lens
pass is the first dispatch point that uses it.

## Consequences

- **Same-family tiers still share errors.** Lenses on different tiers of one
  model family are no more independent than lenses on one model. The lens
  contract now says "one model family"; consensus stays no tiebreaker, and
  the caller's verification (§3) remains the guard against a weaker verdict
  from a cheaper tier.
- **Quality at lower tiers is unmeasured.** Nothing yet shows that a cheaper
  lens or Explore pass judges as well. Watch early runs for dispatch counts,
  effective tiers and rework; that is a review-time check.
- **What the tests cannot show.** `tests/subagent-tiers.test.sh` checks the
  reference's structure and the links at dispatch points. It cannot show that
  callers pick sensible tiers.
- **Harness fallback.** Where the harness cannot choose a tier, subagents
  inherit the caller's settings, as before; the announce line records the
  effective tier.

## Rejected alternatives

- **Keep "Do not override the model."** It has no recorded reason and keeps
  every dispatch at the caller's tier.
- **A fixed role-to-model table.** Predictable and easy to test, but it
  over-provisions easy dispatches and under-provisions hard ones.
- **Caller judgment with no guidance.** With nothing written down, callers
  keep their own tier — the current symptom.
- **Model class keyed to authority alone.** Under-provisions diagnosis: a
  root-cause trace decides nothing yet needs strong judgment.
- **A per-user tier ceiling override now.** The defaults already meet the
  logged cap; one may be added later as a lower-only setting outside the repo.

## Carved invariants

- `decision-escalation.md` remains the only easy/heavy definition; the tier
  reference links it and restates none of its rules.
- Skill text names only tier classes and efforts; vendor model names appear
  only in the reference's single example row.
- A subagent never runs above its caller's model or effort, nor above
  `strong/medium`, and never below the work's need.
- Lens consensus is never a tiebreaker.
