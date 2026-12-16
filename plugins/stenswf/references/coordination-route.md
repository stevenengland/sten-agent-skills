# Coordination route — what the driver does next

The rules `/stenswf:coordinate <issue>` follows between workers. The
envelopes and the rest of the contract are
[coordination.md](coordination.md); the driver loop is
[coordinate](../skills/coordinate/SKILL.md#driver). The rules run in
[scripts/route.sh](../scripts/route.sh), which is tested.

## route_next

```bash
source ../../scripts/route.sh
route_next <issue> [<envelope-file>]
```

`<issue>` is the issue the envelope's worker ran on. With no envelope it is
the issue to enter. The envelope file holds the worker's final output; its
last non-empty line is the terminal line. `route_next` prints exactly one
action line:

- `DISPATCH <skill> <args>` — run `/stenswf:<skill> <args>` as a worker.
- `DISPATCH <skill> <args> & <skill> <args>` — steps that can start
  together: at most one shipper, first, then planners
  ([A PRD's slices](#a-prds-slices)).
- `DISPATCH review-loop+apply-loop <pr-url>` — the loop pair on that PR:
  `review-loop` and `apply-loop` run side by side, `apply-loop` as the run's
  one git writer. Route on `review-loop`'s final output.
- `WAIT checks <pr-url>` — checks are still running on the PR: wait for them
  (`gh pr checks <pr-url> --watch`), then route again with the same envelope.
- `HANDBACK <kind> <url>` — stop and hand back. A reason, when there is one,
  follows on the same line after ` — `.

Route state is derived, never stored. Each call reads GitHub and the
`.stenswf/` files of the route's issues again, so a re-run after an
interruption gives the next undone step and never repeats a done one. The PR
scope is `STENSWF_PR_SCOPE`, else `prd`, as the driver's
[brief](../skills/coordinate/SKILL.md#brief) names it.

## Entry

The first row that fits decides. A shape no row fits stops with its reason,
and so does an issue the route leads back to.

| The issue | Action |
|---|---|
| No `stenswf:v1` front-matter, and a comment `Triaged → PRD #<p>` or `Triaged → bug-brief #<p>`, or a bug brief whose manifest has `bug_ref: <N>` | #p's entry |
| No front-matter, closed | `HANDBACK stopped`: rejected, or closed by hand |
| No front-matter, with a [triage handoff](coordination-triage.md#triage-handoff) | `DISPATCH prd-from-grill-me <N>` |
| No front-matter | `DISPATCH triage-issue <N>` |
| A wayfinder map or ticket | `HANDBACK stopped` |
| A PRD or bug brief | [Its slices](#a-prds-slices) |
| A slice with both a lite and a heavy plan (`plan-light.md` and `manifest.json`) | `HANDBACK stopped` |
| A slice that has pushed, or whose blocker has not | [Its PRD's slices](#a-prds-slices); with no PRD, or in slice scope, the blocker's entry (`HANDBACK blocked` off the route) |
| An unresolved HITL slice without a plan | `HANDBACK blocked`: only the owner can resolve it |
| Any other slice | Its next step: `plan-light` or `plan` by `lite_eligible`, then the shipper its plan names (`ship-light` or `ship`) |
| Any other type | `HANDBACK stopped`, naming it |

A slice has pushed once the PRD's open PR closes it, or it is closed as
completed: the rule `blockers_unmet` applies
([pr-threads.sh](../scripts/pr-threads.sh)).

## A PRD's slices

A PRD's or bug brief's slices are its sub-issues and the slices its manifest
lists. In PRD scope they ship into its one PR:

- **No slices:** `DISPATCH prd-to-issues <N>`. So too while an open
  `prd-to-issues` run names it (`run_find`): slicing was interrupted.
- **Planned just in time:** a slice's planner (`plan-light` or `plan`, by
  its `lite_eligible`) starts once every slice it is blocked by has pushed,
  so it reads the code it ships onto. Slices with no blocker relation plan
  together.
- **Shipped one at a time, in blocker order:** the lowest ready slice with a
  plan.
- Every step that can start now is on the one `DISPATCH` line: the shipper,
  then each planner. An unresolved HITL slice holds back nothing else; when
  only it is left, `HANDBACK blocked`. A slice whose blocker no ready slice
  ships (a cycle, another PRD's issue) gives `HANDBACK blocked`, naming both.
- **The loop pair, once:** after the last slice has pushed,
  `DISPATCH review-loop+apply-loop <pr-url>` on the PRD's PR. Once the pair
  has converged on the PR's head, the [checks](#checks) decide.
- The capstone `review` / `apply` is never routed: the PR's closing
  references close the PRD.

With `STENSWF_PR_SCOPE` set to `slice` by the owner, a PRD with several
slices gives `HANDBACK stopped`: the driver ships a PRD in one PR.

## Edges

A skill's `NEXT_STEP` decides the edge it names, and the driver dispatches
it as it is. `route_edges` prints the edge table: every edge a skill's
`NEXT_STEP` names, and the edges no skill owns. A test fails when the table
contradicts a skill's `NEXT_STEP` line. No skill owns these edges:

- `review-loop` runs paired with `apply-loop`.
- `ROUTE_HEAVY` from `plan-light` or `ship-light` re-routes the slice to
  `plan`, whose `NEXT_STEP` is `ship`.

## Terminal lines

| Terminal line | Action |
|---|---|
| `NEXT_STEP` naming `<skill> <args>` | `DISPATCH <skill> <args>`; `review-loop` dispatches the pair, held in PRD scope while a slice of the PRD has not pushed: [its slices](#a-prds-slices) instead |
| `LOOP_CONVERGED <pr-url> <sha>` | The [checks](#checks) at `<sha>` decide |
| `LOOP_CAPPED <pr-url> <sha>` | `HANDBACK capped <pr-url>` |
| `CI_BLOCKER <pr-url>` | `HANDBACK blocked <pr-url>` |
| `ROUTE_HEAVY: <reason>` | `DISPATCH plan <N>`, after the [re-route](#re-route) confirmation; an unresolved HITL slice gives `HANDBACK blocked` |
| `BLOCKED: blocked by #<n>` | #n's entry action when #n is on this run's route (a slice of the same PRD), else `HANDBACK blocked` |
| `BLOCKED: <reason>` | `HANDBACK blocked`, with the reason |
| `PARKED: <decision>` | `HANDBACK parked`, with the decision |
| Anything else (`ABORT_NOT_SLICE`, a bare `READY`, no line) | `HANDBACK stopped`, quoting it |

`ROUTE_HEAVY` means a full re-plan only; a failing tool or environment ends
`BLOCKED: <reason>` ([NEXT_STEP](coordination.md#next_step)).

## Checks

After `LOOP_CONVERGED <pr-url> <sha>`:

- The PR's head moved past `<sha>`: no reviewer saw it, so the pair runs
  again.
- Any check failed or was cancelled: `HANDBACK blocked`, naming the checks.
- Any check still pending: `WAIT checks <pr-url>`.
- Otherwise, also with no checks at all: `HANDBACK merge <pr-url>`.

A PR or check list that cannot be read gives `HANDBACK blocked` with the
error.

## Re-route

Before it dispatches `plan` after a `ROUTE_HEAVY`, the driver records the
re-route as a confirmation in its own run (`Kind: confirm`,
`Tier: coordinator`), answered by itself
([Decided by coordinator](coordination.md#decided-by-coordinator)):

```bash
C=$(bash ../../scripts/run-record.sh checkpoint_open "$RUN" "Re-route #<N> to plan and ship
<the ROUTE_HEAVY reason>" <N>)
bash ../../scripts/run-record.sh checkpoint_answer "$C" "plan and ship" "Coordinator: <why a full re-plan fits>"
bash ../../scripts/run-record.sh checkpoint_applied "$C"
```

## Hand-back line

Every hand-back starts with one line
`HANDBACK <merge|parked|blocked|capped|stopped> <issue-or-pr-url>`, then the
owner-facing summary. The line is `route_next`'s `HANDBACK` line without its
reason; the reason goes into the summary.
