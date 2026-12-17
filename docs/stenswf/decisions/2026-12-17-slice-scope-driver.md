# Decision: the driver ships one PR per slice (2026-12-17)

Status: **adopted**. Source: issue #126. Builds on the
[coordinate driver](2026-12-16-coordinate-driver.md).
Rules: [coordination-route.md](../../../plugins/stenswf/references/coordination-route.md#slice-scope).
Refs: `plugins/stenswf/scripts/route.sh`,
`plugins/stenswf/scripts/run-record.sh`,
`plugins/stenswf/skills/coordinate/SKILL.md`.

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
merge check. Only what an envelope alone can tell is stored: a capped loop,
a spent CI budget, and in `final-only` the writer's own checks. The route
asks the driver to record those (`SETTLE`), keyed by the PR's head, and the
driver clears them at the start of each invocation, so a re-run after
`capped` starts a fresh pair and a new head makes a record stale.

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
- **The driver closes a bug brief** once every slice of it has merged: bug
  briefs get no capstone.
- **Slice entry drives that slice only.** Entry on a PRD, a bug brief or a
  request that became one drives every slice.
- **The brief pins the resolved scope**, and an invalid value stops the
  driver at its first step.
- **The run closes at each `merge` or `done` hand-back**; any other kind
  leaves it open for the re-run.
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
