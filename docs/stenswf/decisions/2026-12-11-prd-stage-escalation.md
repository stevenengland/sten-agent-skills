# Decision: PRD-stage escalation (2026-12-11)

Status: **adopted**.
Source: issue #44.
Refs: `plugins/stenswf/references/decision-escalation.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`,
`plugins/stenswf/tests/interview-lenses.test.sh`.

## Decision

decision-escalation's triggers were written for `plan`, where the issue's ACs
already pin behavior. A PRD has no ACs, and nearly every PRD decision changes
behavior and touches several modules, so in a `prd-from-grill-me` run three
follow-up questions with a verified tiebreaker in the user's earlier answers
were all asked again. An earlier answer also did not count as a pin.

decision-escalation now counts an answer the user gave earlier in the run as
a pin and a tiebreaker for a decision that follows from it, and its
`### At PRD stage` subsection narrows the cross-module trigger to a new module
boundary or an ownership change. This supersedes the interview-lenses record's
invariant that `decision-escalation.md` stays unchanged; it stays the only
easy/heavy definition.

## Consequences

- More PRD questions are decided and listed under `Decided without asking`
  instead of asked.
- The veto on the digest and the final approval are the user's safety net.
- `plan` is unaffected: it already records each ASK answer as an anchor, and
  the PRD-stage reading applies only to `prd-from-grill-me`.
- `tests/interview-lenses.test.sh` checks wiring only. It cannot show that
  fewer questions reach the user.

## Rejected alternatives

- **Keep decision-escalation unchanged and only record answers.** This closes
  the pin gap, but the cross-module trigger stays broad, so #44 is only partly
  fixed.
- **Calibrate in `interview-lenses.md` §4 at `full` depth.** It restates an
  easy/heavy rule outside its single source, which the lens record already
  rejected once because it drifted, and `full` depth also runs in HITL `plan`,
  which this change must not affect.

## Carved invariants

- `decision-escalation.md` stays the only easy/heavy definition.
- No unilateral heavy decision.
- Contradicting a recorded decision or invariant still needs the user.
- Final approval stays a separate checkpoint.
