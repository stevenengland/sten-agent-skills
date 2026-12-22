# Decision: own-tree archive by name (2026-12-22)

Status: **adopted**.
Source: issue #123; PR 144 review.
Refs: `plugins/stenswf/scripts/archive-closed.sh`,
`plugins/stenswf/references/pr-ci-merge.md`,
`plugins/stenswf/skills/apply/prd.md`,
`plugins/stenswf/skills/ship/post-dispatch.md`,
`plugins/stenswf/tests/delivery.test.sh`.

## Decision

`apply` (zero findings, and on merge) and `ship` Phase 5 archived their own
tree with an inline `mv .stenswf/N .stenswf/.archive/N-DATE`. When that
name was taken, `mv` nested the tree as `.archive/N-DATE/N/`, which hides
its `decisions.md` from every `.stenswf/.archive/*/decisions.md` reader:
the README's archived anchors, `publish-decisions`, and the run-record
replay.

`archive-closed.sh <n>` now archives the caller's own tree. It reads no
issue state (the caller has just merged or closed it) and moves the tree,
`review/` and all. One function owns the move for both modes, so neither
nests or overwrites: a taken name keeps the source, names both paths on
stderr and exits 3 (1 stays a repo-root refusal or a failed move). No live
tree is exit 0, so a re-run is a no-op. The sweep is unchanged and still
skips a tree holding `review/`.

**Known gap.** The sweep's rule "its review and apply own it" holds only
where apply archives by name. No step archives a reviewed tree when a
coordinated cleanup PR merges (`apply` never waits), in `apply-loop` PRD
mode, or for a slice tree holding `review/` whose merge no run waited for
(`ship-light`, a deferred merge wait, a coordinated run). Those trees stay
live; a follow-up.

## Owner rulings

- `apply` moves only its own reviewed tree, and only after the PRD comment
  and close succeed.
- When the destination exists, keep the source and report both paths.
- The general sweep keeps skipping trees holding `review/`.

Not a ruling: `ship` Phase 5 uses the same named mode, since its inline
`mv` nested the same way.

## Rejected alternatives

- **Suffix a taken name** (`N-DATE-2`). Hides the collision and leaves two
  archives of one issue for every reader to merge.
- **An inline guard in `apply` only.** `ship` keeps the nesting `mv`, and
  the never-nest rule gets a second owner.
- **Let the sweep take `review/` trees.** Archives a tree its review or
  apply may still need.
