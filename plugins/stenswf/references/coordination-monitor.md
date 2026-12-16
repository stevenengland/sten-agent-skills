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

## Caps

Caps are the coordinator's policy. Guidance:

| Phase | Guidance cap |
|---|---|
| Phase boundary to the next one (interview, planning, one TDD step) | 30 min |
| Explore, lens or task subagent | 20 min |
| The suite | twice its usual run time |
| `gh pr checks --watch` | CI's usual run time plus 15 min |
| A loop's wait for the other side's next pass | that loop's cadence plus 15 min |

The driver uses this table. While a worker runs, it checks the worker's
issue against the cap for what the worker waits on:

```bash
bash ../../scripts/heartbeat.sh heartbeat_overdue <issue> <cap-min>
```

It prints `<role> <phase> <age-min>` for each beat older than the cap, and
nothing otherwise.

## Overdue and dead workers

- **Alive but over its cap** (the harness's agent status): report it to the
  owner with its overdue line and log it as `tool_failure`. Never kill it;
  keep waiting.
- **Dead:** the driver first records the replacement in its own run with
  `run_restart "$RUN" <worker-run>`. It allows `RR_RESTARTS` (one)
  replacement per step. When it refuses, a second death at the same step,
  hand back `HANDBACK blocked <issue-url>` with the worker's last beat and
  its last envelope, or none.

## Replacing a dead worker

Once the harness shows the worker died, dispatch a replacement with the same
brief plus `Run ID: <run>`. It recovers per
[coordination-recovery.md](coordination-recovery.md) and accepts the pending
answer once. A recovery that parks a checkpoint (`parked:`) comes back to you
for reconciliation: check the external state by hand, then mark it applied.
