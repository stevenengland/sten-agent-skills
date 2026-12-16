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
- `DISPATCH review-loop+apply-loop <pr-url>` — the loop pair on that PR:
  `review-loop` and `apply-loop` run side by side, `apply-loop` as the run's
  one git writer. Route on `review-loop`'s final output.
- `WAIT checks <pr-url>` — checks are still running on the PR: wait for them
  (`gh pr checks <pr-url> --watch`), then route again with the same envelope.
- `WAIT shipper <N>` — the ship worker that ended a batch has not closed its
  run: wait until it has ended, then route again with the same envelope.
- `HANDBACK <kind> <url>` — stop and hand back. A reason, when there is one,
  follows on the same line after ` — `.

Route state is derived, never stored. Each call reads GitHub and the
issue's `.stenswf/` files again.

## Entry

The first row that fits decides.

| The issue | Action |
|---|---|
| An unresolved HITL slice | `HANDBACK blocked`: only the owner can resolve it |
| A slice with `lite_eligible: true` and no plan on disk (`plan-light.md` or `manifest.json`) | `DISPATCH plan-light <N>` |
| Anything else | `HANDBACK stopped`, naming its shape |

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
| `NEXT_STEP` naming `<skill> <args>` | `DISPATCH <skill> <args>`; `review-loop` dispatches the pair |
| `BATCH_DONE <next-task-id>`, then `NEXT_STEP` naming `ship <N> --batch <n>` | `DISPATCH ship <N> --batch <n>`, the next worker on the same branch, once the batch's worker has ended; `WAIT shipper <N>` while the run in #N's `shipper` heartbeat is open |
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
