# Decision: owner-facing defaults are business intent (2026-12-17)

Status: **adopted**.
Source: issue #122.
Refs: `plugins/stenswf/references/decision-escalation.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/skills/coordinate/SKILL.md`,
`plugins/stenswf/skills/plan-light/SKILL.md`,
`plugins/stenswf/tests/interview-lenses.test.sh`,
`plugins/stenswf/tests/coordination.test.sh`.

## Decision

In a coordinated run, `prd-from-grill-me` settled two owner-facing defaults
itself: what the bare call does, and whether `ship` keeps its automatic
sweep. Both were framed as keeping today's behaviour. A question was tagged
`[business]` only when it asked for required behaviour or a business rule, and
the heavy trigger fires only on a behaviour change. So both became easy
decisions with a codebase analog as tiebreaker. Neither was in the approval's
list of intent values, and the coordinator approved the design. The
acceptance check rejected the delivery on exactly these points. Run B failed
the same way (K25, product defect P3 in
`plugins/stenswf/tests/scenarios/full-prd-runs.md`).

decision-escalation now defines business intent once, in
`### Business intent`. It includes an owner-facing default and automatic
behaviour that the request names or the change rewires, kept or not. Only the
request, the PRD, a recorded decision or delegation, or an owner answer in
this run settles it. Existing behaviour and codebase analogs never do.
Unsettled business intent is a heavy trigger and human-tier. The lens pass
tags it `[business]`, `plan-light` sends it to its ASK/PARK rule, and the
coordinator checks the `Decided without asking` digest for it before it
approves an artifact.

Unattended runs park on it like on any human-tier checkpoint. Attended runs
ask it.

## Consequences

- More owner questions at PRD stage: about one or two per capability PRD,
  asked in the same relay as the other questions.
- An unattended run that meets unsettled business intent parks at the PRD.
- For coordinated runs this narrows the #44 record's assumption that the
  digest veto is the safety net: no human reads the digest there, so business
  intent no longer relies on it.
- The tests check wiring only. They cannot show that a skill now spots an
  owner-facing default.

## Rejected alternatives

- **Only add these values to the approval's intent-value list.** That list
  relies on the skill noticing the value. It failed twice: run B (K25) and
  the coordinated driver run.
- **Only a coordinator check.** The coordinator saw both values in the design
  summary and read them as engineering choices. A check without a definition
  repeats that.
- **Default and flag in unattended runs.** "Conservative" is ambiguous here
  (keep the sweep, or show and never move?), and choosing it breaks
  "availability never changes who decides".
- **Park only that question.** It needs a partial PRD that later slices build
  on, which the workflow does not have.

## Carved invariants

- `decision-escalation.md` stays the only easy/heavy definition, and
  `### Business intent` is the only definition of business intent.
- No unilateral heavy decision.
- Availability changes how a heavy decision is answered, never who decides it.
- A value only code reads stays an engineering choice.
