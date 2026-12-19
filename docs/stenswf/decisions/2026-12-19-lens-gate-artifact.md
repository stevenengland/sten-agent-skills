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

- Drafting writes `questions.md`, where a question may carry the `[business]`
  tag; the gate writes `gate.md`, one line per drafted question:
  `Q<n> settled — <convention|anchor|analog> (<evidence>)` or
  `Q<n> heavy (<trigger>[, …]) → <angle>[, …]`. Gate lines carry no
  `[business]` tag; the script reads it from `questions.md`.
- A trigger is a token from the trigger table in the gate section, each naming
  one of decision-escalation's heavy triggers (`irreversible`,
  `no-tiebreaker`, `contract`, `cross-module`, `business-intent`), plus
  `uncertain: <what>`, last, when the classifier defaulted to heavy on
  uncertainty. An angle is a token from the routing table, which gives its
  lens; the line names no lens.
- `scripts/lens-prompt.sh gate <dir>` checks it: exactly one line per drafted
  question and none for an undrafted one; a settled line has a known
  tiebreaker kind and evidence, and is never a `[business]` question; a heavy
  line has at least one known trigger, `business-intent` exactly when
  `questions.md` tags the question `[business]`, an `uncertain:` with text
  and in last place, and at least one angle, each in the routing table; no
  gate line carries the `[business]` tag. It prints the `Gate:` summary line,
  which the caller shows before the first dispatch.
- `lens-prompt.sh <lens> <subject> <dir>` runs the same check, prints the same
  `Gate:` line on stderr, then fills the prompt with only that lens's routed
  questions, and exits 3 for a lens with none. Lens mode also prints the
  `Gate:` line on exit 3, so every call that passes the check shows it. No
  lens prompt exists without a valid gate.
- A heavy line names its trigger because a lens name records which lens, not
  why orientation did not settle the question: a gate that routed all 14
  questions to all three lenses passed the check. Now a skipped
  classification has to be written down as a false reason, one per question,
  which a reviewer can check against the evidence. It still cannot prove good
  judgement: a plausible trigger passes.
- Callers pass no lens depth. A lens runs only when the gate routes a question
  to it through an angle. The rule that sent an unroutable question to every
  allowed lens is gone. When no other angle fits — typically a `[business]`
  question only the owner can answer — route it to `prior-art`: the Precedent
  lens checks for an applicable recorded decision; verify it under §4 and
  classify it under §5; if the intent stays unresolved, ask the owner or park
  the question. There is no third gate outcome.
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
- **Lens names in heavy lines.** The earlier format, which named each lens
  with its angle. Redundant with the angle table, which already gives the
  lens, and it records no reason the question is heavy.
- **Free-text trigger.** A free reason would let `heavy (x)` pass; tokens tied
  to decision-escalation's heavy triggers make the script check the reason
  names a real trigger.
- **One command that writes prompt files.** Left to #127, which owns how lens
  prompts are handed off; lens mode only adds the `Gate:` line on stderr.
- **An explicit owner/unresolved gate outcome.** It adds a state, a counter
  and a way to skip research. Without it, an owner-only question costs at most
  one Precedent dispatch. Revisit if real runs show Precedent dispatched only
  for such questions.

## Carved invariants

- `decision-escalation.md` stays the only easy/heavy definition; the gate
  hands each question to its classifier.
- The gate never decides a `[business]` question.
- Each lens is dispatched at most once per run.
- Lens verdicts never land under `.stenswf/`; only the gate and its inputs do.
- `interview-lenses.md` stays the single source of the lens blocks and the
  routing table; the script reads both from it.
