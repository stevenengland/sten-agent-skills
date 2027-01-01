# Decision: the sweep takes reviewed trees (2026-12-22)

Status: **adopted**, [amended](#amendment-165) for slices of an open PRD.
Source: issue #123. Supersedes the ruling "The general sweep keeps skipping
trees holding `review/`" and the rejected "Let the sweep take `review/`
trees" in [2026-12-22-own-tree-archive.md](2026-12-22-own-tree-archive.md).
Refs: `plugins/stenswf/scripts/archive-closed.sh`,
`plugins/stenswf/scripts/delivery.sh`,
`plugins/stenswf/references/pr-ci-merge.md`,
`plugins/stenswf/skills/apply/prd.md`,
`plugins/stenswf/tests/delivery.test.sh`.

## Decision

**Why the sweep takes them now.** Only `apply` and `ship` archive a tree
holding `review/`, by name, and only when they wait for the merge. A
coordinated cleanup PR (`apply` never waits), `apply-loop` PRD mode and a
slice whose merge no run waited for left their reviewed trees live until
someone ran `archive-closed.sh <n>` by hand.

**The rule** is owned by
[Archive](../../../plugins/stenswf/references/pr-ci-merge.md#archive).
`delivery_merged_by` in `delivery.sh` stays the one owner of "merged". The
default branch is GitHub's, not a cached `origin/HEAD`, which can be stale.

**Why it keeps on doubt.** A tree the sweep takes too early loses a review
or an apply that still needs it; one it keeps costs a line on stderr.

**The merge-wait race.** The merge closes the issue before the waiting run
wakes, so a sweep from another run may take the tree first. `apply` therefore
writes its wrap-up before the wait and needs no tree after it.

## Owner rulings

- The sweep takes a `review/` tree once its issue is closed and a merged PR
  into the default branch closes it, and keeps it on any doubt.
- `apply` writes its wrap-up comment before the merge wait and posts it after.
  This supersedes the ruling "Read the archived state" (fall back to the
  archived `apply-state.json`), which needed a lookup, a copy and a retry.

## Plan review

These came from the plan review, not from the owner.

- A review written after the merge holds the tree until its apply is
  finished: a bug brief's children are reviewed only once every slice merged,
  and their `apply` needs `review/slice.md`.
- Times are file times: the review file against `mergedAt`, never commit
  ancestry, which a squash merge breaks, and `apply-state.json` against the
  review file, so a re-review after an apply counts as unfinished.
- `ship` Phase 5 has the same race: it reads the manifest after the merge
  wait, and a sweep may have taken the tree. Accepted; no fallback.

## Rejected alternatives

- **Keep skipping `review/` trees.** Leaves the trees above live for good.
- **Take every closed `review/` tree.** Slice-mode `apply` closes the issue
  before its PR merges, and a cleanup PR may still be open.
- **Read `apply-state.json` after the merge wait.** A sweep during the wait
  would stop the wrap-up after the PR merged.
- **Match the review's finding IDs against `apply-state.json`.** `apply`
  enters every ID when it creates the file, so its time says the same.

## Amendment (#165)

**A closed slice's tree stays while its PRD or bug brief is open**, reviewed or
not. With a feature branch the driver closes slices in the middle of the run, and
a later slice reused the device-check scripts of an earlier one: the sweep had
moved them. A bug brief's slices close one by one in the same way, so the rule
asks for the `prd_ref` alone. An unreadable PRD keeps the tree, on stderr. Once the PRD is
closed, the rules above decide. The sweep reads each PRD once.

**`spent` marks a kept plan as done with.** Archiving also had a second effect: a
slice reopened later had no plan, and was planned anew. The sweep therefore
writes the file `spent` at the moment when it would have archived the tree before,
so exactly the plans that were out of reach stay out of reach.

Rejected:

- **Ask the host whether the slice was reopened.** One more request for each open
  slice on every route, and the answer does not say whether a plan is newer.
- **Archive, and let readers look in `.archive/`.** A plan names paths; every
  script and command that uses one would need the lookup.
- **Keep only the files a later slice names.** Nobody knows them before that slice
  is planned.
