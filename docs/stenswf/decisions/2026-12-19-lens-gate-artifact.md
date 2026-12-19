# Decision: the lens gate writes a file dispatch needs (2026-12-19)

Status: **adopted**.
Source: issue #128.
Supersedes: the "depth is a ceiling" decision of PRD #71 / issue #76.
Refs: `plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/scripts/lens-prompt.sh`,
`plugins/stenswf/skills/plan/SKILL.md`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`,
`plugins/stenswf/tests/interview-lenses.test.sh`.

## Decision

In a `prd-from-grill-me` run (stenswf 0.30.0) the agent skipped the lens
pass's gate. All 14 drafted questions went to all three lenses: about 270K
subagent tokens, with several questions already settled by analogs the
orientation had named. Nothing failed, so nothing showed the skip. The gate
was pure judgement with no output, the caller's "at `full` depth" read as
"launch all three", and the gate sat above drafting in the file although it
runs after it.

The gate now produces the file that dispatch cannot do without:

- Drafting writes `questions.md`; the gate writes `gate.md`, one line per
  drafted question: `Q<n> settled — <convention|anchor|analog> (<evidence>)`
  or `Q<n> heavy → <lens> (<angle>)[, …]`, with the question's `[business]`
  tag.
- `scripts/lens-prompt.sh gate <dir>` checks it: exactly one line per drafted
  question, no settled `[business]` question, a known tiebreaker kind, and
  each angle one the routing table gives to that lens. It prints the
  `Gate:` summary line, which the caller shows before the first dispatch.
- `lens-prompt.sh <lens> <subject> <dir>` runs the same check, then fills the
  prompt with only that lens's routed questions, and exits 3 for a lens with
  none. No lens prompt exists without a valid gate.
- Callers pass no lens depth. A lens runs only when the gate routes a question
  to it, and each routed lens names the angle that justifies it. The rule that
  sent an unroutable question to every allowed lens is gone: a question with
  no angle in the table is redrafted.
- The gate is `## 2. Gate`, between drafting and dispatch; the later sections
  moved down by one so the file reads in run order.
- An uncoordinated run keeps its inputs and `gate.md` in a fresh
  `.stenswf/<N>/lens.XXXXXX/` (`.stenswf/.prd-from-grill-me/` before a PRD
  issue exists) as the run's record. A coordinated run uses the site's
  dispatch directory under TMPDIR, as before.

## Consequences

- A skipped gate is now visible: no prompt can be assembled, and a run without
  the `Gate:` line stands out in the transcript and in review.
- Retiring the ceiling trades a fixed budget for relevance. The ceiling
  bounded spend; routing measures relevance, so it does not replace the cap.
  The [2026-10-16 interview-lenses record](2026-10-16-interview-lenses.md)
  (and #71/D3, carrying #41/D5) budgeted one dispatch for an abbreviated (AFK
  or spike) `plan` run; such a run can now launch up to three. The owner chose
  relevance over a fixed budget: a lens whose angle bears on a question should
  research it whatever the slice type, and the excluded-lens fallback left such
  questions under-researched with no valid gate line. Every dispatch now
  carries a stated angle and shows in the `Gate:` line, so the spend can be
  inspected.
- When checking lens cost on real runs, include AFK and spike runs, which no
  longer have a cap.
- "Most runs dispatch zero to two lenses" is an expectation to check on real
  runs, not a measured fact. Check it there: repeated all-lens routing, the
  share of questions settled via orientation, and cost by run type.
- `plan`'s Interview depth (AFK, HITL, spike) keeps sizing the interview; it
  no longer names lenses.
- Lens directories build up under `.stenswf/`. Nothing in stenswf cleans
  `.stenswf/` today, and these stay small.
- The tests prove the check and the wiring. They cannot prove that an agent
  routes well, only that it cannot dispatch without routing.
- Other judgement steps that leave no trace (pre-finalize reflections, the
  step-back in `prd-from-grill-me`, the `ship` seam reflection) are left for a
  follow-up issue that applies this pattern case by case.

## Rejected alternatives

- **`gate.md` alone, carrying the question text.** A question dropped before
  the gate could not be detected; `questions.md` from drafting is the list the
  gate is checked against.
- **Annotating `questions.md` in place.** One file, but edited in place, and
  the script would strip gate lines before sending questions to lenses.
- **TMPDIR for uncoordinated runs.** No other process needs the files there,
  and the gate is worth keeping as an audit record of what was dispatched and
  why.
- **A fixed `.stenswf/<N>/lens/`.** A `gate.md` left by an earlier run would
  satisfy the check.
- **Keep the ceiling, renamed "lens ceiling".** It would have kept the spend
  bound, but also the excluded-lens case, which has no valid gate line and
  leaves a question its relevant lens never researches. The owner put
  relevance ahead of a fixed budget and made the spend visible instead.
- **Number the gate `1a`.** Avoids renumbering but leaves the structure
  patched.

## Carved invariants

- `decision-escalation.md` stays the only easy/heavy definition; the gate
  hands each question to its classifier.
- The gate never decides a `[business]` question.
- Each lens is dispatched at most once per run.
- Lens verdicts never land under `.stenswf/`; only the gate and its inputs do.
- `interview-lenses.md` stays the single source of the lens blocks and the
  routing table; the script reads both from it.
