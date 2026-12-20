# Decision: the review specialists run once per PR (2026-12-20)

Status: **adopted**.
Source: issues #130 and #49.
Supersedes: in the [deepening lens record](2026-10-14-deepening-lens.md),
the PRD-review trigger, the Cost clause, the "Later commits get no
specialist pass" consequence and the invariant "Thermo runs on every
review"; in the [slice-scope driver record](2026-12-17-slice-scope-driver.md),
"each PR gets the full treatment" as far as the specialists go, and "bug
briefs get no capstone" for a bug brief with two or more slices; the
"full pass only" rule of #103 (commits f3d363d, 02b1705, e11f972).
Refs: `plugins/stenswf/skills/review-loop/SKILL.md`,
`plugins/stenswf/skills/review/slice.md`,
`plugins/stenswf/skills/review/prd.md`,
`plugins/stenswf/skills/review/bug-brief.md`,
`plugins/stenswf/skills/apply/bug-brief.md`,
`plugins/stenswf/scripts/pr-threads.sh`,
`plugins/stenswf/scripts/route.sh`,
`plugins/stenswf/scripts/delivery.sh`,
`plugins/stenswf/references/coordination-route.md`,
`plugins/stenswf/references/review-proof.md`,
`plugins/stenswf/references/thermo-subagent.md`,
`plugins/stenswf/references/bug-brief-class.md`.

## Decision

The owner asked twice for thermo to run once per review: #49 ("Review
loops shall call out to thermo only once not per iteration") and #130.
#103 turned "first pass only" into "full pass only", and a full pass comes
back after GitHub's Update branch, a rebase or force-push, and a restart in
a fresh clone. A bug-brief PR ran slice review once per child, each with
its own thermo over the same range. In slice scope every slice PR ran
thermo, deepening and the review rubric (the specialists), the PRD capstone
ran thermo and deepening again over the whole PRD, and the cleanup PR's
loop ran them a third time.

- **Once per PR.** Within one PR each specialist runs at most once. Update
  branch, a rebase or force-push, a fresh clone, a replacement worker and a
  bug brief's children never rerun one.
- **The record is a PR comment.** The pass that ran specialists posts a
  plain comment right after its findings: a visible line naming what ran at
  which head with the counts, then a hidden last line
  `<!-- stenswf-specialists: <40-hex head SHA> <names> -->`, `<names>` a
  sorted subset of `deepening rubric thermo`. As with the convergence
  marker, a quoted, abbreviated or non-last-line marker never counts. A
  crash between the findings and the marker reruns the specialists once;
  finding fingerprints dedup the threads. When the comments cannot be read,
  the pass runs them and says so: at least once wins over at most once.
- **Trigger: a full pass, not yet listed.** A specialist runs on a full pass
  when no marker on the PR lists it. A delta pass runs none. A PR's first
  pass is always full, so each runs exactly once.
- **Placement by delivery unit** (a standalone slice, a PRD, a bug brief):
  - Deepening and the rubric run once on each slice PR; deepening keeps its
    `DEEPEN_HIT` gate.
  - Thermo runs once, at the end of the unit. A standalone slice runs it on
    its PR. A PRD or bug brief with one slice runs it on that slice PR; the
    capstone checks that PR's marker and runs thermo only if it is missing.
    With two or more slices the slice PRs skip thermo with a line naming the
    capstone, and the capstone runs it over the whole delivered diff.
    Slices closed as not planned do not count.
  - PRD scope (`prScope=prd`) has one PR, which is both the slices and the
    end: it runs all three once. No capstone is routed, as before.
  - For two or more slices the capstone drops deepening and the rubric:
    they ran per slice. Axis 3 keeps its own coherence check.
  - The cleanup PR runs no specialists: the capstone ran them.
- **Manual review follows the same rule.** `/stenswf:review <slice>` on a
  slice of a PRD or bug brief with two or more slices defers thermo to the
  capstone and says so.
- **Bug briefs with two or more slices get a capstone** like a PRD's: once
  every slice is closed the driver routes the capstone review, then `apply`,
  then the cleanup PR's pair and checks. A bug brief with one slice keeps
  the driver's `CLOSE` once the slice has merged.

## Owner answers

- **Once per PR**, for thermo, deepening and the rubric alike.
- **A history rewrite never reruns them.**
- **The record lives on the PR as a comment**, so a fresh clone or a
  replacement worker finds it.
- **Full pass, no marker** decides when a specialist runs.
- **Thermo at the end, deepening and the rubric per slice.** If a PRD has
  ten slices, thermo runs once for the PRD; with one slice there is no need
  for another review.
- **The capstone drops deepening** for two or more slices.
- **Manual slice review defers too.**
- **Bug briefs get a capstone only with two or more slices**, built in the
  same PR as this change.
- **A new record** for the reversal, with notes in the records it reverses.

## Consequences

- **Fewer strong subagent runs.** A PRD with ten slices went from ten
  slice-PR thermo runs, the capstone's and the cleanup PR's to one. A
  bug-brief PR no longer runs thermo once per child.
- **Thermo sees the unit late.** A structural or code-quality problem
  introduced by slice 1 reaches thermo only after every slice has merged,
  and is fixed in the cleanup PR. Plan-time `codebase-design` and per-slice
  deepening keep this rare.
- **A full pass after Update branch or a rebase reruns no specialist.** This
  reverses #103's stance (e11f972), which treated a base-merge pass that
  skipped thermo as a bug. Commits after the marker are seen by the five
  perspectives only, as the deepening lens record accepted for later
  passes.
- **A large capstone diff** leans on the tier escalation in
  [subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md#matrix):
  a large diff with subtle cross-module effects goes to `strong/high`.
- **PRs mid-loop at upgrade** have no marker and are past their first pass.
  They keep the old behaviour until their next full pass, which runs what
  no marker lists.

## Rejected alternatives

- **Every pass.** Multiplies the most expensive dispatches by the number of
  fix-up rounds.
- **Keep the full-pass rule.** Reruns every specialist after each Update
  branch or rebase, which is what #49 and #130 asked to stop.
- **A local cache only.** Breaks "the pass must be correct with the cache
  deleted": a fresh clone or a replacement worker would run them again.
- **Infer it from the threads.** A run with zero findings leaves no thread,
  so nothing would show it ran.
- **The marker in the review body.** Needs a second reader, and a pass with
  zero findings would have to post an empty review.
- **All three at the PRD end.** Deepening and the rubric judge each slice's
  design while it can still change cheaply; at the end they would only feed
  the cleanup PR.
- **Deepening at both the slice and the capstone.** The same modules read
  twice; each slice's deepening already reads the merged code of earlier
  slices.
- **A bug-brief capstone always, even for one slice.** Adds a review step to
  almost every bug fix.
- **The bug-brief capstone as a follow-up issue.** The owner wanted one PR.

## Carved invariants

- Thermo runs exactly once per delivery unit, at its end.
- Deepening and the rubric run once per PR that is a slice PR or a
  PRD-scope PR.
- Review never interviews the user.
- `review-loop` never converges while a deliberation is open.
