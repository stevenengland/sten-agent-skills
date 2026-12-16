# Coordination route — what the driver does next

The rules `/stenswf:coordinate <issue>` follows between workers, run by
[scripts/route.sh](../scripts/route.sh). The envelopes are
[coordination.md](coordination.md)'s; the driver loop is
[coordinate](../skills/coordinate/SKILL.md#driver).

## Actions

`route_next <issue> [<envelope-file>]` prints one line. `<issue>` is the
issue the envelope's worker ran on, or, with no envelope, the issue to
enter. The envelope's last non-empty line is the terminal line.

- `DISPATCH <skill> <args>` — run `/stenswf:<skill> <args>` as a worker.
- `DISPATCH review-loop+apply-loop <pr-url>` — run both loops on that PR,
  `apply-loop` as the git writer.
- `WAIT checks <pr-url>` — checks still run: wait, then route the same
  envelope again.
- `HANDBACK <kind> <url>` — stop; a reason may follow after ` — `.

Every call reads GitHub and the issue's `.stenswf/` files again; nothing is
stored.

## Entry

The first row that fits decides.

| The issue | Action |
|---|---|
| An unresolved HITL slice | `HANDBACK blocked` |
| A slice with `lite_eligible: true` and no plan on disk (`plan-light.md` or `manifest.json`) | `DISPATCH plan-light <N>` |
| Anything else | `HANDBACK stopped`, naming its shape |

## Terminal lines

A skill's `NEXT_STEP` decides the edge it names. `route_edges` prints the
edge table; a test fails when it contradicts a skill's `NEXT_STEP` line.

| Terminal line | Action |
|---|---|
| `NEXT_STEP` naming `<skill> <args>` | `DISPATCH <skill> <args>`; `review-loop` dispatches the pair, or is [held](#held-review) |
| `LOOP_CONVERGED <pr-url> <sha>` | The [checks](#checks) at `<sha>` decide |
| `LOOP_CAPPED <pr-url> <sha>` | `HANDBACK capped <pr-url>` |
| `CI_BLOCKER <pr-url>` | `HANDBACK blocked <pr-url>` |
| `ROUTE_HEAVY: <reason>` | `DISPATCH plan <N>` after the [re-route](#re-route) confirmation; an unresolved HITL slice, or a HITL status that cannot be read or validated, gives `HANDBACK blocked` |
| `BLOCKED: blocked by #<n>` | #n's entry action when #n is a slice of the same PRD and can start, else `HANDBACK blocked` |
| `BLOCKED: <reason>` | `HANDBACK blocked`, with the reason |
| `PARKED: <decision>` | `HANDBACK parked`, with the decision |
| Anything else (`ABORT_NOT_SLICE`, a bare `READY`, no line) | `HANDBACK stopped`, quoting it |

## Held review

The driver sets `STENSWF_ROUTE_GOAL` to the issue it drives. A `NEXT_STEP`
to `review-loop` from a worker on another issue (a blocker routed first,
now pushed) gives the goal's entry action instead: the goal is retried, and
review waits until the goal itself has pushed.

## Checks

After `LOOP_CONVERGED <pr-url> <sha>`, by
[CI mode](pr-ci-merge.md#ci-mode). The checks are read once by
`ci_snapshot` ([scripts/pr-threads.sh](../scripts/pr-threads.sh)), which
`final_checks` shares, between two head reads that must both name `<sha>`.

- `skip`: CI is not read. `HANDBACK merge` says CI is left to the caller.
- A head past `<sha>`, before or during the read: the pair runs again.
- A read that fails or a malformed check list: `HANDBACK blocked`.
- Any check failed or cancelled: `HANDBACK blocked`, naming them.
- Any check pending: `WAIT checks <pr-url>`.
- A required check not successful (skipped, neutral): `HANDBACK blocked`.
- `final-only`: the envelope must also carry `apply-loop`'s `final_checks`
  line for `<sha>`, `ci-green` or `ci-no-checks`; any other, or none, gives
  `HANDBACK blocked`, quoting it.
- Otherwise, also with no checks at all: `HANDBACK merge <pr-url>`.

## Re-route

Before it dispatches `plan` after a `ROUTE_HEAVY`, the driver records the
re-route in its own run as a confirmation it answers itself (`Kind: confirm`,
`Tier: coordinator`;
[Decided by coordinator](coordination.md#decided-by-coordinator)):

```bash
C=$(bash ../../scripts/run-record.sh checkpoint_open "$RUN" "Re-route #<N> to plan and ship
<the ROUTE_HEAVY reason>" <N>)
bash ../../scripts/run-record.sh checkpoint_answer "$C" "plan and ship" "Coordinator: <why a full re-plan fits>"
bash ../../scripts/run-record.sh checkpoint_applied "$C"
```
