# Decision: the driver ships one PR per slice (2026-12-17)

Status: **adopted**. Source: issue #126. Builds on the
[coordinate driver](2026-12-16-coordinate-driver.md).
Rules: [coordination-route.md](../../../plugins/stenswf/references/coordination-route.md#slice-scope).
Refs: `plugins/stenswf/scripts/route.sh`,
`plugins/stenswf/scripts/delivery.sh`,
`plugins/stenswf/scripts/writer-checkout.sh`,
`plugins/stenswf/scripts/run-record.sh`,
`plugins/stenswf/skills/coordinate/SKILL.md`.
Revised after review: [below](#revision-after-review).

## Decision

`/stenswf:coordinate <issue>` now honours `prScope` like every other skill:
env, the clone's git config, the global git config, then the default,
`slice`. It resolves the setting once per invocation and names it in every
brief. It no longer injects `STENSWF_PR_SCOPE=prd`, and the router no longer
refuses a PRD with several slices in slice scope.

In slice scope each slice ships on its own branch and PR, and each PR gets
the full treatment: the loop pair until it converges, the checks, and the
merge check. PRD scope (`prScope=prd`) is the manual override and keeps
today's one PR per PRD unchanged.
For the review specialists, the full treatment is superseded by
[2026-12-20-review-specialists-once.md](2026-12-20-review-specialists-once.md):
deepening and the rubric run once per slice PR, thermo once at the end of
the PRD or bug brief.

**Why one invocation hands back once.** A blocker counts as met only once
it is closed as completed, which means merged, and the merge is the
owner's. So one run ships and converges every slice that can start now,
one at a time, then hands back. The owner merges and re-runs the same
command; the next run goes on, and its planners read the merged code. Each
run is short and never stalls silently on a merge it cannot make.

**Why depth first.** An open slice PR that still needs its pair or its
checks comes before a new shipper. Each PR is finished before the next
starts, so a hand-back always reports converged PRs, and the single git
writer rule holds.

**Why verdicts are derived, with one exception.** Each slice PR's verdict
comes from GitHub on every call: converged on its head, the checks, the
merge check. Only what an envelope alone can tell is stored: a capped loop
and a spent CI budget. The route asks the driver to record those
(`SETTLE`), keyed by the SHA the envelope names, and the driver clears them
at the start of each invocation, so a re-run after `capped` starts a fresh
pair and a new head makes a record stale. A `final-only` verification is
evidence, kept outside the run ([revision](#revision-after-review)).

**Why the router writes nothing.** Closing a bug brief is the driver's
effect, recorded in its run (`CLOSE`), as parks are. The router stays
stateless and re-entrant: after the close it routes the same issue again
and sees it closed.

## Owner answers

- **Dependent slices: ship what is ready, then hand back.** No stacked
  branches, no polling for merges.
- **One hand-back per invocation, per-PR list.** `HANDBACK <kind>
  <PRD-url>`, then one block per slice PR and what waits, and one friction
  report.
- **Mixed results: keep going, the worst kind wins.** A blocked or capped
  slice PR stops only itself and the slices that wait for it. The kind is
  the most urgent across the PRD: `parked`, `blocked`, `capped`, `merge`,
  `done`.
- **The PRD capstone is routed** once every slice is closed: `review`, then
  `apply`. Its cleanup PR gets the pair and the checks like any PR.
- **A clean capstone hands back `done`**, a new kind: `apply` closed the PRD
  with no PR. `stopped` stays reserved for abnormal ends.
- ~~**The driver closes a bug brief** once every slice of it has merged: bug
  briefs get no capstone.~~
  Superseded by [2026-12-20-review-specialists-once.md](2026-12-20-review-specialists-once.md): this holds for a bug brief whose delivered
  slice PRs' markers all list thermo; any other gets a capstone like a PRD's
  (`capstone_due`).
- **Slice entry drives that slice only.** Entry on a PRD, a bug brief or a
  request that became one drives every slice.
- **The brief pins the resolved scope**, and an invalid value stops the
  driver at its first step.
- **The run closes at each `merge` or `done` hand-back**, once its summary
  is written ([revised](#revision-after-review)); any other kind leaves it
  open for the re-run.
- **PRD scope stays as it is**: whole-PRD routing and resume, ship batches,
  the friction report, PR body caps and decision blocks. It still never
  routes the capstone.

## Rejected alternatives

- **Stacked branches**, each dependent slice's PR on its blocker's branch.
  Every merge would force a retarget and a re-review of the stack, and the
  owner would merge in an order the driver chose.
- **Waiting for merges inside one run.** A run that polls for the owner's
  merge stalls silently when nobody merges, which unattended runs must not.
- **A hand-back per slice PR.** The owner would re-run the driver once per
  PR even when several are ready together.
- **Storing every verdict in the run.** A stored copy drifts whenever the
  owner pushes, merges or closes by hand; derived verdicts cannot.

## Revision after review

The review of PR #129 found the design right and the implementation
stopping too early: the coordinator conflated the scope of orchestration
with the scope of delivery. One PR per PRD was built into checkout,
dependencies, review, completion and recovery, so a second heavy slice
failed on the first slice's branch, a planner could read code from before
its blocker merged, the capstone could review the last slice's branch, a
slice-only run could close the PRD's run, green final-only evidence was
lost each invocation, and PR identity had several definitions. The owner
approved this rework; every owner answer above still holds.

**Delivery is its own concept.** Three responsibilities now have one owner
each:

- *Delivery discovery*, `scripts/delivery.sh`: members (sub-issues and
  manifest slices), each slice's state, blockers, plans, HITL and branch,
  and one definition of each PR: a slice PR, the PRD-scope PR, the cleanup
  PR, and the merged PR that closed a slice. `delivery_state` prints one
  observation; a read that fails fails it whole. The review and apply gates
  read members there too.
- *Routing policy*, `scripts/route.sh`: it reads that observation once per
  call and decides from it, for both scopes, with one survey; the
  hand-back's report comes from the same observation
  (`STENSWF_ROUTE_REPORT`).
- *Execution*, the driver and `scripts/writer-checkout.sh`: each git
  writer's `DISPATCH` step names its branch (`@<branch>`), and the driver
  checks it out safely before the writer starts; the brief carries
  `Branch:`, which the worker checks.

**Three decisions revised, and why.**

- *Shared run identity → a goal per run.* A run records what it drives: a
  parent, or one slice for a slice entry in slice scope. `route_run` finds
  only a run with the same goal, so a slice-only invocation never resumes
  or closes the PRD's run. Parks are read from every driver run, open or
  closed: the worker's pending checkpoint is the truth, not the run's
  openness.
- *Clear every settled record → split by lifetime.* Spent budgets
  (`LOOP_CAPPED`, `CI_BLOCKER`, now carrying the SHA that spent it) stay
  invocation-scoped run records. A final-only verification is evidence for
  a head and `ciMode`, kept under `.stenswf/_checks/` by whoever runs
  `final_checks_save`; when it is missing the route emits `VERIFY` and the
  driver regenerates it. A green PR is never left blocked for want of it.
  One that did not pass decides for its invocation only: the next one
  verifies that head again, as a deferred check may have succeeded since.
- *Close the run before the report → after it.* The summary reads the run
  and the route's report, so the run closes only once the summary is
  written.

**Freshness and completion.** A new planner run fetches the default
branch before it pins its read SHA, and the driver fetches it at each
invocation; explicit read refs and a resumed run's SHA are left alone. The
capstone review pins a freshly fetched default branch, and its result
counts only while it covers every merged slice PR (`capstone_fresh`);
`apply` checks again before it closes a PRD. A bug brief closes only when
each slice has the merged PR that closed it; dependencies still count a
slice closed as completed as met.

**Rejected:** a workflow engine, a database, or a stored copy of GitHub's
state. Every call still reads GitHub again; the only things kept are what
no read can recover (spent budgets, kept verification, parks).
