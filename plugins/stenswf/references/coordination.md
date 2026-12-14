# Coordination — the coordinated-run contract

What a skill and its coordinator exchange in a **coordinated** run. When a run
is coordinated, and which tier a checkpoint carries:
[decision-escalation.md](decision-escalation.md#availability--the-single-switch).
This file owns the envelope tokens below; skills link here and never restate
them.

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
- **Checkpoint.** `checkpoint_open <run> "<question and context>"` returns
  `<run>/C<n>`, records it pending and keeps the question
  (`checkpoint_question <id>`); the envelope carries that ID.
- **Answer once.** An answer names its checkpoint ID. The skill runs
  `checkpoint_answer <id> "<answer>"` before the answer's effects and
  `checkpoint_applied <id>` after them, and applies the answer only when the
  first succeeds. A repeated or unknown ID, or a failed write, fails, changes
  nothing and is reported back, never applied. Writes hold the run's lock.
  An external effect is recorded with the answer as an action — type, stable
  key, arguments: `checkpoint_answer <id> "<answer>" <type> <key> <arg>...` —
  and run with `checkpoint_act <id>`, which marks it applied.
- **Resume.** The answer arrives as the next message to the same worker. If
  that worker is gone, the coordinator dispatches a replacement with the run
  ID. It first runs `checkpoint_replay <run>`, then reads `run_phase <run>`,
  resumes at that phase and accepts the matching answer.
- **Replay policy (default-deny).** Bash cannot give exactly-once across external systems; default-deny bounds duplication, so a recoverable action goes through a handler in [run-record.sh](../scripts/run-record.sh).
  Idempotent types (`prd_pr_close`, `publish_pr`, `publish_issue`) replay; verifiable ones (`pr_open`, `issue_create`) replay only when their check finds the effect missing.
  Any other type parks (`parked:`, exit 3): the worker reports it, and the coordinator reconciles by hand, then runs `checkpoint_applied`.
  A `redo:` line is an answer with local effects only: the worker redoes them, then runs `checkpoint_applied`.
- **Park.** A coordinator that cannot obtain an answer parks the checkpoint
  through decision-escalation's PARK. Without an issue, it first creates the
  plain intake issue that the skill's unattended inline-brief path uses.

## Heartbeat

[scripts/heartbeat.sh](../scripts/heartbeat.sh) gives a coordinator one
progress signal per run and role. A skill beats at each phase boundary and
immediately before each long wait, passing the pid (`$!`) of a backgrounded
command it waits on. It writes nothing when `<run>` is empty or `-`, so
only coordinated runs beat:

```bash
bash ../../scripts/heartbeat.sh <N> <role> <run> <skill> <phase> [pid]
```

That replaces `.stenswf/<N>/heartbeat/<role>` with one line:

```
<iso8601-utc> <run> <skill> <phase> <pid|->
```

Roles: `planner`, `shipper`, `applier`, `reviewer`, `driver` (`slice-e2e`).
Each role has its own file, so a reviewer and an applier on one issue never
overwrite each other.

- **Line older than the phase's cap** — progress overdue.
- **Recorded pid gone** (`kill -0 <pid>` fails) — command ended: the
  waited-on command finished; the worker should beat again soon.
- **Neither signal** shows death: only the harness's agent status shows that a
  worker died. Check it before dispatching a replacement.

Caps are the coordinator's policy. Guidance:

| Phase | Guidance cap |
|---|---|
| Phase boundary to the next one (interview, planning, one TDD step) | 30 min |
| Explore, lens or task subagent | 20 min |
| The suite | twice its usual run time |
| `gh pr checks --watch` | CI's usual run time plus 15 min |
| A loop's wait for the other side's next pass | that loop's cadence plus 15 min |

## Triage handoff

In a coordinated run, on a feature or refactor route, `triage-issue` leaves
`.stenswf/<N>/triage-handoff.md` so `prd-from-grill-me` does not explore again.
It writes nothing on a bug route. The file is stamped with the code SHA triage
read and the intake hash of the issue body plus its comments
([scripts/extractors.sh](../scripts/extractors.sh)). Triage hashes
after it posts any digest comment, so its own comment cannot stale the file:

```bash
source ../../scripts/extractors.sh
CODE_SHA=${READ_SHA:-$(git rev-parse HEAD)}   # READ_SHA when reads are pinned
HASH=$(intake_hash <N>)
```

```
# Triage handoff — #<N>

Code SHA: <CODE_SHA>
Intake hash: <HASH>

## Problem (verified at <CODE_SHA>)
## Code map
## History (with SHAs)
## Invariants
## Candidate designs
## Open questions (with proposed answers)
```

Triage fills it from its Explore reports; an exit before any Explore pass
first runs one (thoroughness: medium) that returns those six sections.
A coordinated `prd-from-grill-me` computes both stamps the same way and uses
the file only while `handoff_current <file> "$CODE_SHA" "$HASH"` succeeds: a
different SHA, an edited body, a new comment or no file means it explores as
usual.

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

A skill running as a subagent cannot dispatch subagents. At each Explore,
lens, thermo or deepening dispatch site it creates a dispatch directory with
[scripts/dispatch.sh](../scripts/dispatch.sh), writes each prompt there, emits
one request for all of the site's items and ends its turn:

```bash
source ../../scripts/dispatch.sh
DIR=$(dispatch_dir <N>)   # <N>: the issue, or the run ID before one exists
bash ../../scripts/run-record.sh run_dispatch "$RUN" "$DIR"
```

```
SUBAGENT_REQUEST
- name:      <name>
  prompt:    <dir>/<name>.prompt.md
  output:    <dir>/<name>.out.md
  agent:     <agent type>
  read_only: true | false
  model:     <hint>
```

- **Prompt.** The site's usual dispatch message, ending: "Write your full
  return to `<dir>/<name>.out.md.tmp`, rename it to `<dir>/<name>.out.md`, and
  reply with only that path, your return's summary line if it has one, and at
  most five bullets." `model` is free text, from the run's policy.
- **Publish.** Only the rename publishes, so a partial file never counts.
  When a subagent errors, times out or returns nothing, the coordinator writes
  `<name>.failed`.
- **Wait for all.** The skill resumes only when every item has an `.out.md`
  or a `.failed`: `dispatch_pending "$DIR"` prints nothing and exits zero
  (a missing or empty `$DIR` exits 2). A replacement worker reads `$DIR`
  from `run_dispatch "$RUN"`. A `.failed` item is handled as an inline
  dispatch that failed; a failed lens is not retried. After reading the
  outputs the skill runs `rm -rf "$DIR"` and `run_dispatch "$RUN" -`:
  verdicts are never under `.stenswf/` or the work tree.

## Path rule

Script paths resolve against the directory of the SKILL.md that was loaded or
read; every other relative path resolves against the repo root. A dispatch
prompt names the absolute SKILL.md path and the repo root as the working
directory. Scripts that touch repo state source
[scripts/repo-root.sh](../scripts/repo-root.sh) and fail outside a git
repository; an executed one then acts on the repo top level, while a sourced
library never moves its caller and path arguments resolve against the caller.

## Base ref

Reads are pinned in a coordinated run or when `stenswf_config baseRef` is
non-empty; otherwise the skill reads the working tree, as today. When pinned,
the parent resolves the read SHA once, at intake, with
[scripts/base-ref.sh](../scripts/base-ref.sh); given the run ID (empty
outside a coordinated run), it records the SHA in the run record, and a
resumed run reads that same SHA:

```bash
source ../../scripts/base-ref.sh
READ_SHA=$(base_ref "$RUN") && CODE_ROOT=$(base_tree "$READ_SHA")
```

The parent reads code under `$CODE_ROOT`, and every Explore or lens prompt
starts: "Code root: `<CODE_ROOT>` (snapshot of `<READ_SHA>`); read code
there, not in the working tree." Issue, `.stenswf/` and dispatch paths stay
where they are. `prd_base_sha` and triage's base are always
`integration_base` (origin/<default-branch>), never the read SHA.

## Single git writer

A run has exactly one git writer. Read-only skills and passes (triage, PRD,
planning, lenses, Explore) never switch branches or write git state. A `git fetch`,
which moves only remote-tracking refs, is allowed.

## Model precedence

A model policy set for the run, by the user or the coordinator, beats a
skill's default tier ([subagent-tiers.md](subagent-tiers.md)). A skill does
not choose a model; it passes the run's policy through.
