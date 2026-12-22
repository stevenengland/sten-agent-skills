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
nests or overwrites; a taken name keeps the source. Exit codes: the
[script header](../../../plugins/stenswf/scripts/archive-closed.sh). ~~The
sweep is unchanged and still skips a tree holding `review/`.~~ Callers relay
the script's stderr on any failure. ~~The
known gap (reviewed trees no run archives) is a follow-up.~~
Superseded by [2026-12-22-reviewed-tree-sweep.md](2026-12-22-reviewed-tree-sweep.md):
the sweep takes a reviewed tree once a merged PR closes its issue.

## Owner rulings

- `apply` moves only its own reviewed tree, and only after the PRD comment
  and close succeed.
- When the destination exists, keep the source and report both paths.
- ~~The general sweep keeps skipping trees holding `review/`.~~
  Superseded by [2026-12-22-reviewed-tree-sweep.md](2026-12-22-reviewed-tree-sweep.md).
- `ship` Phase 5 uses the same named mode, since its inline `mv` nested
  the same way (accepted in the owner's PR 150 review).

## Rejected alternatives

- **Suffix a taken name** (`N-DATE-2`). A suffix hides the same-day
  collision and archives a second copy silently; keeping the source reports
  it (owner ruling).
- **An inline guard in `apply` only.** `ship` keeps the nesting `mv`, and
  the never-nest rule gets a second owner.
- ~~**Let the sweep take `review/` trees.** Archives a tree its review or
  apply may still need.~~
  Superseded by [2026-12-22-reviewed-tree-sweep.md](2026-12-22-reviewed-tree-sweep.md):
  it takes them once a merged PR closes the issue, and keeps them on any doubt.
