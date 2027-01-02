# Coordination — monitoring workers (coordinator only)

On demand from [coordination.md](coordination.md), which says when a worker
beats; linked from [/stenswf:coordinate](../skills/coordinate/SKILL.md).
Workers do not read this file.

## Reading a heartbeat

[scripts/heartbeat.sh](../scripts/heartbeat.sh) keeps one file per run and
role, `.stenswf/<N>/heartbeat/<role>`, so a reviewer and an applier on one
issue never overwrite each other. Each beat replaces it with one line:

```
<iso8601-utc> <run> <skill> <phase> <pid|->
```

The file reports progress, not life:

- **Line older than the phase's cap** — progress overdue.
- **Recorded pid gone** (`kill -0 <pid>` fails) — command ended: the
  waited-on command finished; the worker should beat again soon.
- **Neither signal** shows death: only the harness's agent status shows that a
  worker died. Check it before dispatching a replacement.

## A report that does not arrive

When a driver's worker has ended and its report is missing, cut off or refused
(the harness may refuse one after the permission mode changed), look for the
envelope file its brief named before you ask the worker again. With the file
there it had finished, also when it died: it needs no replacement. Go on as
after any worker that ended
([Driver](../skills/coordinate/SKILL.md#driver), step 2): one loop's file still
waits for the other loop.

## Caps

Caps are the coordinator's policy. Guidance:

| Phase | Guidance cap |
|---|---|
| Phase boundary to the next one (interview, planning, one TDD step) | 30 min |
| Explore, lens or task subagent | 20 min |
| The suite | twice its usual run time |
| A wait for the checks | CI's usual run time plus 15 min |
| A loop's wait for the other side's next pass | that loop's cadence plus 15 min |

## Overdue and dead workers

While a worker runs, the driver checks that worker's beat alone: its role
and its run ID (the brief's `Run ID:`, else `run_find <skill> <issue>` once
the worker has started). An issue holds other beats, an earlier worker's or
the driver's own; they never count against this worker. The cap is the
[Caps](#caps) row for what the worker waits on:

```bash
bash "{plugin}/scripts/heartbeat.sh" heartbeat_overdue <issue> <role> <run> <cap-min>
```

It prints `<phase> <age-min>` when that beat is older than the cap, and
nothing otherwise. Then the harness's agent status decides:

- **Alive:** when the beat is overdue, report it to the owner with its
  overdue line. Never kill it; keep waiting.
- **Dead:** unless it left its [envelope file](#a-report-that-does-not-arrive),
  the steps below, in order.

Log each overdue beat and each replacement per
[Coordinator friction](feedback-log.md#coordinator-friction).

First record the replacement in the driver's run. It allows `RR_RESTARTS`
(one) replacement per worker run:

```bash
RUN=<driver run ID>
bash "{plugin}/scripts/run-record.sh" run_restart "$RUN" <run>
```

Then, by its result:

- **Recorded** (it prints `restart:`): dispatch the replacement, the same
  brief plus `Run ID: <run>`. It recovers per
  [coordination-recovery.md](coordination-recovery.md) and accepts the
  pending answer once. A recovery that parks a checkpoint (`parked:`) comes
  back to the coordinator for reconciliation: check the external state by
  hand, then mark it applied.
- **Refused** (exit 1, a second death of that run): dispatch nothing. Hand
  back `HANDBACK blocked <issue-url>` with the worker's last beat and its
  last envelope, or none.
