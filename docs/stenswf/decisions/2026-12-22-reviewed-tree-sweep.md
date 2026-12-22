# Decision: the sweep takes reviewed trees (2026-12-22)

Status: **adopted**.
Source: issue #123. Supersedes the ruling "The general sweep keeps skipping
trees holding `review/`" and the rejected "Let the sweep take `review/`
trees" in [2026-12-22-own-tree-archive.md](2026-12-22-own-tree-archive.md).
Refs: `plugins/stenswf/scripts/archive-closed.sh`,
`plugins/stenswf/scripts/delivery.sh`,
`plugins/stenswf/scripts/publish-decisions.sh`,
`plugins/stenswf/references/pr-ci-merge.md`,
`plugins/stenswf/skills/apply/prd.md`,
`plugins/stenswf/tests/delivery.test.sh`.

## Decision

**Why the sweep takes them now.** Only `apply` and `ship` archive a tree
holding `review/`, by name, and only when they wait for the merge. A
coordinated cleanup PR (`apply` never waits), `apply-loop` PRD mode and a
slice whose merge no run waited for left their reviewed trees live until
someone ran `archive-closed.sh <n>` by hand.

**The rule.** The sweep takes a closed tree holding `review/` once a merged
PR into the default branch closes its issue. `delivery_merged_by` in
`delivery.sh` stays the one owner of "merged". GitHub's default branch (not a
cached `origin/HEAD`) is read once per sweep, and only when such a tree exists. Rules:
[Archive](../../../plugins/stenswf/references/pr-ci-merge.md#archive).

**Why it keeps on doubt.** A tree the sweep takes too early loses a review
or an apply that still needs it; one it keeps costs a line on stderr. Each
kept line says why, and either when a later sweep takes it (its PR merges,
its apply finishes) or, when only a person can tell, names
`archive-closed.sh <n>`.

**The merge-wait race.** The merge closes the issue before the waiting run
wakes, so a sweep from another run may take the tree first. The merge-wait
block skips the manifest when the tree is gone. `apply`'s wrap-up reads
`apply-state.json` live, else from the newest archive
(`publish-decisions.sh path`, the one live-or-archived lookup). The newest
archive is this run's: `archive()` never overwrites, and no archive can carry
a later date than today.

## Owner rulings

- The sweep takes a `review/` tree once its issue is closed and a merged PR
  into the default branch closes it, and keeps it on any doubt.
- `apply`'s wrap-up falls back to the archived `apply-state.json` ("Read the
  archived state").

## Plan review

These came from the plan review, not from the owner.

- A tree whose apply is unfinished and whose review file was written after
  the PR's `mergedAt` is kept: a bug brief's children are reviewed only once
  every slice merged, and their `apply` needs `review/slice.md`. Unfinished
  means `apply-state.json` is missing, or a finding or suggestion ID of the
  review has no applied or skipped entry. Times compare the review file's
  mtime with `mergedAt`, never commit ancestry, which a squash merge breaks;
  a time that cannot be read keeps the tree. A review written before the
  merge (`review-loop`) still goes.
- `ship` Phase 5 has the same race: it reads the manifest after the merge
  wait, and a sweep may have taken the tree. Accepted; no fallback.

## Rejected alternatives

- **Keep skipping `review/` trees.** Leaves the trees above live for good.
- **Take every closed `review/` tree.** Slice-mode `apply` closes the issue
  before its PR merges, and a cleanup PR may still be open.
- **Read the live tree only in `apply`'s wrap-up.** A sweep during the merge
  wait would stop the wrap-up after the PR merged.
