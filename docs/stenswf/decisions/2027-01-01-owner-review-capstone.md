# Decision: one owner merge per coordinated PRD (2027-01-01)

Status: **adopted**. Source: issue #165. Builds on
[one PR per slice](2026-12-17-slice-scope-driver.md) and replaces "the driver
never merges" of the [coordinate driver](2026-12-16-coordinate-driver.md) for
one kind of branch.
Rules: [feature branch](../../../plugins/stenswf/references/coordination-route.md#feature-branch).
Refs: `plugins/stenswf/scripts/feature.sh`,
`plugins/stenswf/scripts/integration.sh`,
`plugins/stenswf/scripts/route.sh`,
`plugins/stenswf/scripts/forge/github.sh`.

## Decision

A new PRD of two or more slices that the driver drives ships its slice PRs into
`prd/<N>-integration`. The driver merges each one once it is ready and closes
that slice. One final PR takes the branch to the default branch, and the owner
merges only that one. `ownerReview=slice` keeps one owner merge per slice.

- **The branch on origin records where a PRD ships.** The setting decides only
  how a PRD starts. A resumed run, another clone and a manual shipper then agree
  without a ledger.
- **The setting, read again each time, says who merges.** It is the owner's
  permission, so `ownerReview=slice` takes it back at once, for a PRD under way
  too: the target stays, ready slice PRs are handed back. An invalid value is no
  permission.
- **One rule for the route and the merge.** What the route hands out may be
  replayed later. The merge asks the same function again, with the settled
  verdicts and the questions open by then. A question holds from the moment a
  worker asks it, not from when it is posted.
- **The branch proves whose it is.** Its first commit names the PRD. A branch
  of that name without it, or one that is gone although PRs merged into it,
  stops the work. Falling back to the default branch would deliver half a PRD.
- **Integrated is not delivered.** GitHub closes no issue for a merge outside
  the default branch. The driver closes the slice itself, and another PRD that
  depends on it still waits for the final PR.
- **The merge into the default branch is refused in the forge operation,** not
  only in the instructions, as are another base than the feature branch, another
  head than the reviewed one and a
  pull request that a repository rule holds back. GitHub would let an
  administrator's request pass such a rule.
- **No checks is not the same as no CI.** Workflows limited to the default
  branch do not run for a feature branch. What PRs into the default branch
  have tells the two apart. A review bot's check is not CI: GitHub Actions
  checks count first, then other check runs; commit statuses name no app, so
  when they are the only habit, each is wanted.
- **`ciMode=skip` spares the workers, not the driver's merge.** The owner looks
  at CI before an owner's merge. Nobody does before the driver's.
- **The final PR's review loop is the capstone,** also when it finds nothing.
  A review beside it, with its own findings file and cleanup PR, would ask the
  owner twice.
- **Manual shippers join a feature branch and never start one.** Their users
  merge each slice already; a final merge on top would only delay it.

## Rejected

- **A recorded target in the PRD body or a state file.** Bodies are hashed for
  drift, and a file is not in the next clone.
- **GitHub's auto-merge.** It merges later, at a head and with threads nobody
  has looked at again.
- **Resolving conflicts with the default branch.** They go to the owner.
