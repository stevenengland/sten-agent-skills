# Coordination — the coordinated-run contract

What a skill and its coordinator exchange when the run is **coordinated**.
When a run is coordinated, and which tier a checkpoint carries, belong to
[decision-escalation.md](decision-escalation.md) (`## Availability` and
`### Checkpoint tiers (coordinated runs)`). This file owns the envelope
tokens below; skills link here and never restate them.

The dispatch prompt says: "You are running coordinated per
references/coordination.md." A replacement worker's prompt also names the
run ID.

## DECISION_NEEDED in a coordinated run

At every checkpoint the skill emits one `DECISION_NEEDED` envelope, in
decision-escalation's wire format, and ends its turn. A coordinated envelope
names its checkpoint ID on the first line and adds three lines:

```
DECISION_NEEDED <run>/C<n>
─────────────────────────────────────────────
Kind:           decision | confirm | approval
Tier:           coordinator | human
Decision:       <one sentence>
…               (decision-escalation's fields, unchanged)
Side effects:   <what answering sets in motion>   (optional)
─────────────────────────────────────────────
```

- `Kind:` — `decision` for a fork, `confirm` for an inferred fact, `approval`
  for an artifact.
- `Tier:` — from decision-escalation's tier table; human-tier content
  outranks the kind.

## Run record and resume

[scripts/run-record.sh](../scripts/run-record.sh) keeps the run's state in
`.stenswf/_runs/<run>/state.md`, outside any issue tree, so it works before
an issue exists (for example an inline brief in Phase 0).

- **Intake.** `run_start <skill>` returns the run ID,
  `<skill>-<yyyymmddThhmmssZ>`. A replacement worker takes the ID from its
  prompt instead.
- **Phase.** `run_phase <run> <phase> [<issue>]` at each phase boundary;
  the issue once it exists. Once the run has an issue, a pending checkpoint
  also has its pending anchor in that issue's `decisions.md`.
- **Checkpoint.** `checkpoint_open <run>` returns `<run>/C<n>` and records it
  pending; the envelope carries that ID.
- **Answer once.** An answer names its checkpoint ID. The skill runs
  `checkpoint_answer <id> "<answer>"` and applies the answer only when it
  succeeds. A repeated or unknown ID fails, changes nothing, and is reported
  back, never applied.
- **Resume.** The answer arrives as the next message to the same worker. If
  that worker is gone, the coordinator dispatches a replacement with the run
  ID; it reads `run_phase <run>`, resumes at that phase and accepts the
  matching answer.
- **Park.** A coordinator that cannot obtain an answer parks the checkpoint
  through decision-escalation's PARK. Without an issue, it first creates the
  plain intake issue that the skill's unattended inline-brief path uses.

## Decided by coordinator

Every answer the coordinator gives is recorded as an anchor per
[decision-anchor-link.md](decision-anchor-link.md): `Source:` is the host
skill and the rationale starts with `Coordinator:`. The anchor schema gains
no field. Answers given before an issue exists stay in the run record until
the issue's `decisions.md` is seeded.

The skill lists them, one line each, under `Decided by coordinator` in its
final report and in `decisions.md`:

    - <run>/C<n> <decision> — <answer> — #<N>/D<n>

It posts the digest as an issue comment only when
`stenswf_config publishIssueComment` is true.

## NEXT_STEP

A coordinated skill never chains into the next skill. A handover ends with
exactly one final line:

```
NEXT_STEP: /stenswf:<skill> <args>
```

Each HARD STOP, y/N handover and approval site carries one coordinated line
that links this file.

## SUBAGENT_REQUEST

A skill running as a subagent cannot dispatch subagents. It writes each
prompt to a file in its dispatch directory
(`${TMPDIR:-/tmp}/stenswf-<N>-dispatch.XXXXXX/`), emits one request and ends
its turn:

```
SUBAGENT_REQUEST
- name:      <name>
  prompt:    <dir>/<name>.prompt.md
  output:    <dir>/<name>.out.md
  agent:     <agent type>
  read_only: true | false
  model:     <hint>
```

- **Publish.** The subagent writes its result to a temporary name and renames
  it to `<name>.out.md`. When it errors, times out or returns nothing, the
  coordinator writes `<name>.failed`.
- **Wait for all.** The skill resumes only when every item has an `.out.md`
  or a `.failed`. A failed lens is handled as interview-lenses handles one:
  no retry. The skill deletes the directory after reading the outputs.
- Top-level runs dispatch inline, unchanged.

## Path rule

Script paths resolve against the directory of the SKILL.md that was loaded or
read; every other relative path resolves against the repo root. A dispatch
prompt names the absolute SKILL.md path and the repo root as the working
directory.

## Single git writer

A run has exactly one git writer. Read-only skills and passes (triage, PRD,
planning, lenses, Explore) never switch branches or write git state.

## Model precedence

A model policy set for the run, by the user or the coordinator, beats a
skill's default tier ([subagent-tiers.md](subagent-tiers.md)). A skill does
not choose a model; it passes the run's policy through.
