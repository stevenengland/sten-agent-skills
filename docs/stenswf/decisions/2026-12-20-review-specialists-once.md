# Decision: the review specialists skip recorded work (2026-12-20)

Status: **adopted**.
Source: issues #130 and #49.
Supersedes: in the [deepening lens record](2026-10-14-deepening-lens.md),
the PRD-review trigger, the Cost clause, the "Later commits get no
specialist pass" consequence and the invariant "Thermo runs on every
review"; in the [slice-scope driver record](2026-12-17-slice-scope-driver.md),
"each PR gets the full treatment" as far as the specialists go, and "bug
briefs get no capstone" for a bug brief whose delivered slice PRs lack
thermo; the
"full pass only" rule of #103 (commits f3d363d, 02b1705, e11f972).
Refs: `plugins/stenswf/skills/review-loop/SKILL.md`,
`plugins/stenswf/skills/review/slice.md`,
`plugins/stenswf/skills/review/prd.md`,
`plugins/stenswf/skills/review/bug-brief.md`,
`plugins/stenswf/skills/apply/prd.md`,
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

**The guarantee: skip recorded work, retry uncertain work.** A specialist
that the PR's marker records is skipped. When the record cannot be read, or a pass stopped between
its findings and its record, the specialist runs again. Running twice costs
tokens; never running loses the review.

- **The record is a PR comment.** The pass that ran specialists posts a
  plain comment right after its findings: a visible line naming what ran at
  which head with the counts, then a hidden last line
  `<!-- stenswf-specialists: <40-hex head SHA> <names> -->`, `<names>` a
  sorted subset of ~~`deepening rubric thermo`~~.
  Superseded by [2026-12-22-security-specialist.md](2026-12-22-security-specialist.md): `deepening rubric security thermo`. As with the convergence
  marker, a quoted, abbreviated or non-last-line marker never counts. A PR
  comment survives a fresh clone and a replacement worker. Finding
  fingerprints dedup the threads of a retried run.
- **Trigger: a full pass, not yet recorded.** A specialist runs on a full
  pass when no marker on the PR lists it. ~~A delta pass runs none.~~
  Superseded by [2026-12-22-security-specialist.md](2026-12-22-security-specialist.md): a delta pass runs `security` alone, while no marker
  lists it. Update
  branch, a rebase or force-push, a fresh clone, a replacement worker and a
  bug brief's children rerun none that the marker lists.
- **One eligible member set.** A delivery's members are its sub-issues and
  its manifest. The eligible ones are open or closed as completed; slices
  closed as not planned do not count. The loop and the manual slice review
  count this set to decide whether a slice PR defers thermo; the bug-brief
  skills iterate only eligible children and stop with zero.
- **The count is a cost hint; the end decides by evidence.** A slice PR's
  deferral is a prediction: a sibling may later be closed as not planned or
  a slice added. A wrong guess may cost one extra thermo run, never a lost
  one, because the end of every PRD or bug brief reads the specialists
  marker of every delivered slice's PR (`merged_by`) and runs thermo unless
  all list it, or the prior capstone review is fresh. An unreadable marker
  lacks it. Example: slice A's PR deferred thermo while B was open, then B
  was closed as not planned; A's marker lacks thermo, so the end runs it.
- **Which deliveries get a capstone.** A PRD always has one. A bug brief has
  one exactly when that evidence lacks thermo (`delivery.sh capstone_due`):
  once every slice is closed the driver routes the capstone review, then
  `apply`, then the cleanup PR's pair and checks, as for a PRD; the owner
  wanted it in this PR. Otherwise the driver `CLOSE`s the brief once every
  slice has merged, and a slice closed as not planned or by hand leaves the
  close to the owner, as before. Nothing delivered: no capstone.
- **A started capstone stays required.** A bug brief can enter the capstone
  because a marker could not be read; if it later reads thermo, the brief
  stays in the capstone until its review is consumed (`apply` opened the
  cleanup PR, or closed the brief with `DONE:`). It entered once a capstone
  review for it is on disk or its cleanup PR is open
  (`delivery.sh capstone_started`, which `capstone_due` consults). Freshness
  is unchanged: a stale review is reviewed again, never applied.

## Placement

Each delivery unit (a standalone slice, a PRD, a bug brief) gets each
specialist once. "Eligible" counts as above.

| Where | Deepening | Rubric | Security | Thermo | Why |
| --- | --- | --- | --- | --- | --- |
| Standalone slice PR | once | once | once | once | It is the unit's end |
| Slice PR, one eligible slice | once | once | once | once | It is the unit's end |
| Slice PR, two or more eligible | once | once | once | skipped, names the capstone | Deepening and the rubric judge a slice's design while it can still change cheaply, reading the merged code of earlier slices; thermo runs once at the end |
| PRD-scope PR (`prScope=prd`) | once | once | once | once | One PR is both the slices and the end; no capstone is routed, as before |
| Capstone (see above) | none | none | none | over the whole delivered patch, unless every delivered slice PR's marker lists it | Deepening and the rubric ran per slice; Axis 3 keeps its own coherence check |
| Cleanup PR | none | none | none | none | The capstone ran them |

~~The table had no Security column.~~ Superseded by [2026-12-22-security-specialist.md](2026-12-22-security-specialist.md): the Security
column comes from that record.

Deepening keeps its `DEEPEN_HIT` gate, security its `SECURE_HIT` gate
([2026-12-22-security-specialist.md](2026-12-22-security-specialist.md)). Manual `/stenswf:review <slice>`
follows the same rows and says when it defers thermo.

**No separate thermo record.** The review XML holds no record of whether
thermo ran: by the owner's choice, this change adds no state. A fresh prior
capstone review (`capstone_fresh`: for this parent, from its
`prd_base_sha`, reviewed at a commit holding every merged slice PR) stands
in for coverage, since that review ran thermo unless every delivered slice
PR's marker listed it. A later review over the same delivered slices skips
thermo. When the delivery changed, thermo runs again over the whole
delivered patch (`$PRD_BASE..$REVIEW_SHA`); the ordinary axes keep the
delta since the last review.

Invariants:

- Thermo covers each delivery unit at its end; recorded coverage is
  skipped, uncertain coverage is retried.
- Deepening and the rubric run on each slice PR and PRD-scope PR unless its
  marker records them.
- Review never interviews the user.
- `review-loop` never converges while a deliberation is open.

## Consequences

- **Fewer strong subagent runs.** A PRD with ten slices went from ten
  slice-PR thermo runs, the capstone's and the cleanup PR's to one. A
  bug-brief PR no longer runs thermo once per child.
- **Thermo sees the unit late.** A problem slice 1 introduces reaches
  thermo only after every slice has merged, and is fixed in the cleanup PR.
  Plan-time `codebase-design` and per-slice deepening keep this rare.
- **A full pass after Update branch or a rebase reruns no specialist.** This
  reverses #103's stance (e11f972), which treated a base-merge pass that
  skipped thermo as a bug. Commits after the marker are seen by the five
  perspectives only, as the deepening lens record accepted for later
  passes.
- **A large capstone diff** leans on the tier escalation in
  [subagent-tiers.md](../../../plugins/stenswf/references/subagent-tiers.md#matrix):
  a large diff with subtle cross-module effects goes to `strong/high`.
- **PRs mid-loop at upgrade** have no marker and are past their first pass.
  Their next full pass runs what no marker lists.
- **A slice merged without a review loop gets no deepening or rubric.** The
  capstone no longer runs them and does not check that they ran; slice PRs
  run them in their review loop, and nothing says when one was skipped.
  Before this change the capstone caught that case. The owner keeps the
  decision to drop them at the capstone; this records the gap.

## Rejected alternatives

- **Every pass.** Multiplies the most expensive dispatches by the number of
  fix-up rounds.
- **Keep the full-pass rule.** Reruns every specialist after each Update
  branch or rebase, which #49 and #130 asked to stop.
- **A local cache only.** Breaks "the pass must be correct with the cache
  deleted": a fresh clone or a replacement worker would run them again.
- **Infer it from the threads.** A run with zero findings leaves no thread.
- **The marker in the review body.** Needs a second reader, and a pass with
  zero findings would have to post an empty review.
- **All three at the PRD end.** Deepening and the rubric would only feed the
  cleanup PR.
- **Deepening at both the slice and the capstone.** Reads the same modules
  twice.
- **A bug-brief capstone always, even for one slice.** Adds a review step to
  almost every bug fix.
- **The bug-brief capstone as a follow-up issue.** The owner wanted one PR.
- **Count every member at the end**, closed as not planned included. Still a
  prediction: a slice added after an earlier slice PR ran thermo breaks it.
- **The last open slice runs thermo before its merge.** Still decides from
  sibling state, and GitHub accepts review threads only on lines in the
  PR's diff, so findings in earlier merged slices could not be posted.
