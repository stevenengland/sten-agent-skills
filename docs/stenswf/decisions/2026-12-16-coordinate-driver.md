# Decision: the coordinate driver (2026-12-16)

Status: **adopted**. Source: PRD #107, slice #108; requests #49, #50, #69.
Rules: [coordination-route.md](../../../plugins/stenswf/references/coordination-route.md).
Refs: `plugins/stenswf/scripts/route.sh`,
`plugins/stenswf/skills/coordinate/SKILL.md`,
`plugins/stenswf/references/coordination.md`.

## Decision

`/stenswf:coordinate <issue>` drives one issue to a PR ready to merge. The
coordinator session no longer chooses each step: a small, tested routing
module does, and the session briefs the workers and answers their envelopes
as before. Without an argument, `coordinate` keeps its brief-and-answer role.

**Why state is derived.** On every step the driver works out where the issue
stands from GitHub and the existing `.stenswf/` files: front-matter, plans on
disk, the PR, its convergence and its checks. There is no route state file. A
second copy would drift whenever the owner merges, closes or edits by hand,
and deriving makes entry, resume and the owner's manual edits one case, not
three. The run record holds only what cannot be derived.

**Why `NEXT_STEP` stays authoritative.** Each skill knows its successor and
says so in `NEXT_STEP`; the driver dispatches it as it is. The module knows only what no single skill can see: the
`review-loop` / `apply-loop` pair, what each terminal line means, and where
an issue enters. Its edge table is checked against every `NEXT_STEP` line in
the skills, so an edge cannot drift silently. This follows #50's "following
each skill's NEXT_STEP" and the repo's pattern of contract logic in small
tested scripts (the run record, the heartbeat, dispatch, PR threads).

**Why `ROUTE_HEAVY` means re-plan only.** It meant both "this slice needs the
full planner" and "a tool failed", so a driver could not tell a re-route from
a failure. A failing tool or environment now ends `BLOCKED: <reason>`, which
goes back to the owner; `ROUTE_HEAVY` re-routes the slice to `plan`, as a
coordinator-tier confirmation.

**Why the driver never merges.** (Since 2027-01-01 it does, on a PRD's feature
branch only: [one owner merge per PRD](2027-01-01-owner-review-capstone.md).) The merge is the owner's. The driver waits
for the checks on the converged head and hands back a red PR as blocked, so
the owner is never told a red PR is ready, nor told a PR is ready on checks
that belong to another head or could not be read.

**Why `CI_BLOCKER` ends a shipper's turn.** It means the CI budget is spent.
Naming `review-loop` after it would start both loops on a red PR, so the
shipper names a successor only after `PR_OPENED`.

## Owner answers

- **Entry.** The driver accepts any issue on the route: a raw request, a PRD,
  a bug brief, a slice or an issue with an open PR. Re-entry is the same
  command and the same derivation. An unknown shape stops with a reason; the
  driver does not guess.
- **Questions.** Attended, human-tier checkpoints go to the owner in chat and
  the driver waits. Unattended (`STENSWF_UNATTENDED`), the driver parks each
  on its issue and continues with work that does not depend on it.
- **Friction.** One trace ID per run selects the run's friction entries,
  shown once, at the merge hand-back.
- **Plan review.** In driver runs only, a read-only reviewer checks every
  plan and slicing before shipping.
- **Review rubric.** Every code review asks whether the solution is sound and
  strategic, and whether each ADR is worth having.
- **First scope (PR #116 reviews).** The first driver runs one fresh lite
  slice, attended. A slice blocked by another hands back; routing the
  blocker first moves to #110, with PRD scope and planning order, because in
  slice scope a pushed blocker is not met until it merges. A coordinated
  `ship` never waits for the merge, so a re-route still reaches review. In
  `final-only` the writer's own check outcome must be green too; `skip`
  hands back saying CI was not checked.
- **`slice-e2e` is removed (#114)**, with no alias. The driver started
  unattended on a slice replaces it, and also runs the review loops.

## Rejected alternatives

- **A central workflow engine** with its own state file and a full route
  table (the Step Functions or Temporal shape). It would make the driver's
  state explicit and replayable, but it duplicates every skill's successor
  knowledge, adds a persisted shape that drifts from GitHub whenever the owner
  acts by hand, and contradicts #50.
- **A prose route table in the skill.** It cannot be tested, and entry at any
  point needs a derivation, not a lookup.
- **`NEXT_STEP` as advisory.** The module would override skills that know
  their successor better than it does.
- **A human-only `coordinate`.** It contradicts PRD #53's record of a
  model-invocable coordinator; every other workflow skill keeps
  `disable-model-invocation`.
- **An automatic second loop after `LOOP_CAPPED`.** A capped loop goes to the
  owner, as does `CI_BLOCKER`.
