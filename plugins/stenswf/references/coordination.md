# Coordination — the coordinated-run contract

What a skill and its coordinator exchange in a **coordinated** run. When a run
is coordinated, and which tier a checkpoint carries:
[decision-escalation.md](decision-escalation.md#availability--the-single-switch).
This file alone defines the envelope tokens; skills and the files below link
here and never restate them. Read those only when their case arises:
[recovery](coordination-recovery.md) (resuming a run),
[dispatch](coordination-dispatch.md) (a request site),
[triage](coordination-triage.md) (the triage handoff) and, for the
coordinator only, [monitor](coordination-monitor.md) and
[route](coordination-route.md) (a driver run).

## Intake

A coordinated skill never prompts. At intake,
[scripts/run-record.sh](../scripts/run-record.sh) `run_start <skill>` prints
the run ID and opens `.stenswf/_runs/<run>/state.md`; a replacement worker
takes `Run ID:` from its prompt and [recovers](coordination-recovery.md)
first. `ARGUMENTS=<args>` in the brief is the value of `$ARGUMENTS` in the
SKILL.md it names. Where that skill sets `$ARGUMENTS` anew for a file it hands
over to, as `review-loop` does for its review engine, the new value holds
there. An `Owner context:` line
is what the owner said for this run: read it like a comment of the owner's on
the issue. At each phase boundary: `run_phase <run> <phase> [<issue>]`, where
`<phase>` is the same token the [heartbeat](#heartbeat) carries (`phase4`,
`step-3`). Each external effect (a push, a PR, a PR body edit, an issue, and
every issue comment or close a skill names) runs at its phase
as `run_effect <run> <type> <key> <arg>...`, which records it and runs its
[registered handler](coordination-recovery.md#replay-policy) (none: it is
refused), so a replacement replays it by handler rather than by inspection.
It prints what the handler prints, such as a new issue's URL, and reports
`acted: <id>` (`present: <id>` when the effect already exists) on stderr.
A site that also runs attended passes `"${RUN:--}"`: with `-` the handler
runs unrecorded, the same call an attended run makes.
Before its final line a finished skill runs `run_close <run>`, after its
last effect, the digest comment included. `run_close` records phase `done`
and fails, naming them, while any checkpoint is not applied; a turn that
ends waiting for an answer, or `PARKED`, leaves the run open.

A git writer's brief from the driver carries `Branch: <branch>`, the branch
the driver checked out for it
([branch transitions](coordination-route.md#branch-transitions)). Before
anything else the worker checks it, and on a mismatch ends with the
`BLOCKED:` line it prints:

```bash
bash "{plugin}/scripts/writer-checkout.sh" writer_on <branch> || exit 1
```

Its own guards still hold: `ship` still refuses another issue's branch.

## DECISION_NEEDED in a coordinated run

At every checkpoint the skill runs `checkpoint_open <run> "<question and
context>" [<issue>]`, which prints its ID `<run>/C<n>`. Given the run's
issue, it also writes the pending anchor (`Status: parked`) in that issue's
`decisions.md`, titled with the question's first line: that line names the
decision in a few words, and the context follows below it. The skill then
emits one `DECISION_NEEDED` in decision-escalation's wire format, with the
ID and three more lines, and ends its turn:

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

Each checkpoint site names its `Kind:` and `Tier:`; the tier rules,
human-tier precedence included, are decision-escalation's.

- **Batch what is independent.** When the skill reaches several checkpoints
  and none needs another's answer, it opens each and emits their envelopes
  in one turn, one after another, with at most one
  [`SUBAGENT_REQUEST`](#subagent_request) whose items need none of those
  answers. It resumes once every envelope is answered. A checkpoint that
  needs another's answer waits for the next turn.
- **Answer once.** An answer names its checkpoint ID. Run
  `checkpoint_answer <id> "<answer>" "<rationale>"` before its effects and
  apply it only when that succeeds; a repeated or unknown ID, or a failed
  write, fails, changes nothing and is reported, never applied. The
  rationale is recorded with the answer, so a replacement worker can finish
  the decision. Then `checkpoint_applied <id>`, which completes the pending
  anchor with that rationale ([Decided by coordinator](#decided-by-coordinator)).
- **Partial answers.** When one clause of an answer contradicts the record,
  the skill applies the rest, records it as the answer, and opens a
  human-tier checkpoint for that clause alone.
- **External effects** (a PR, an issue, a PR body or comment edit) are
  recorded with the answer — `checkpoint_answer <id> "<answer>" "<rationale>"
  <type> <key> <arg>...` — and run by `checkpoint_act <id>`, which marks them
  applied and completes the anchor.
  An answer that sets several effects in motion (four issues) records none
  itself: each runs as `run_effect <id> <type> <key> <arg>...`, which links
  it to that answer, and `checkpoint_applied <id>` follows the last.
  Only [registered types](coordination-recovery.md#replay-policy) have
  handlers; act by hand on any other.

## Decided by coordinator

Every answer the coordinator gives is recorded as an anchor per
[decision-anchor-link.md](decision-anchor-link.md): `Source:` is the host
skill and the rationale starts with `Coordinator:`, or with `Human (via
coordinator):` for a human answer it relays. A human answer that hands the
choice back ("your call") is a delegation, not a choice: its rationale
starts `Human (via coordinator): delegated to <skill>.` and goes on with the
skill's own reason for what it chose. The anchor schema gains no field.

`checkpoint_applied <id>` (or `checkpoint_act <id>`) writes the rationale
recorded with the answer in the issue's pending anchor and lists the anchor,
once, in a `## Decided by coordinator` section at the end of `decisions.md`;
a rationale passed as `checkpoint_applied <id> "<rationale>"` takes its place.
Until the digest lists it, an applied checkpoint is not finalized and
`run_close` refuses the run. An archived `decisions.md` counts; a missing one
does not ([recovery](coordination-recovery.md#replay-policy)).
[publish-decisions.sh](../scripts/publish-decisions.sh) skips the digest
section (its entries render already). The skill lists the same lines under `Decided by
coordinator` in its final report:

    - <run>/C<n> <decision> — <answer> — #<N>/D<n>

An owner's answer carries a label after the answer, read from the
rationale: `<answer> (owner)` for `Human (via coordinator):`, and
`<answer> (owner delegated)` for `Human (via coordinator): delegated to`.
A coordinator answer has no label.

It posts the digest as an issue comment only when
`stenswf_config publishIssueComment` is true, as `run_effect <run>
issue_comment digest <N> <file>`, and before `run_close`: an effect after it
is recorded after the run closed.

**Carry-over.** Answers given before an issue exists stay in the run record
until the issue's `decisions.md` is seeded. A skill that seeds a new issue
from another (a PRD from its intake issue) carries every answer recorded
there or in the run record into the new `decisions.md`, each as its own
anchor with `Refs:` naming its source (`#1/D5`). It may merge anchors but
never drops a clause, a delegation included: slices inherit only the new
issue's decisions.

## NEXT_STEP

A coordinated skill never chains into the next skill. When a next skill
exists, the skill's result envelope (`PR_OPENED`, `BATCH_DONE`, …), if it has
one, is the line before exactly one final line:

```
NEXT_STEP: /stenswf:<skill> <args>
```

A worker records each [evidence line](reasoning-effects.md#evidence-line)
right after printing it. The worker ending the skill run (the `NEXT_STEP` to
the next stage, or `ship`'s `PR_OPENED`) runs `run_evidence <run>` and repeats
every line it prints above the envelope, or above the final line when there is
none, so lines an earlier or replaced worker printed reach the one output
`route_next` [checks](coordination-route.md#terminal-lines). It logs a missing
line as [coordinator friction](feedback-log.md#coordinator-friction).

```bash
RUN=<run ID, empty when uncoordinated>
LINE=$(cat <<'EOF'
<the evidence line>
EOF
)
bash "{plugin}/scripts/run-record.sh" run_evidence "${RUN:--}" "$LINE"
```

`ROUTE_HEAVY`, `PARKED`, `CI_BLOCKER` and `BLOCKED: <reason>` end the turn without one.
`ROUTE_HEAVY: <reason>` only ever means "re-plan with the full planner".
A failing tool or environment ends `BLOCKED: <reason>`, and an unmet blocker
`BLOCKED: blocked by #<n>`. What a driver does with each line:
[coordination-route.md](coordination-route.md).
A shipper (ship, ship-light) that opens or pushes to a PR and does not wait
for its merge ends `PR_OPENED <pr-url>`, then
`NEXT_STEP: /stenswf:review-loop <pr-url>`. In PRD scope the driver holds
this review until every slice of the PRD has pushed
([A PRD's slices](coordination-route.md#a-prds-slices)); the line is still
printed. A coordinated `ship` that ends a
[batch](../skills/ship/dispatch.md#batches) with tasks left ends
`BATCH_DONE <next-task-id>`, then `NEXT_STEP: /stenswf:ship <N>`.
The PRD capstone chains the same way: `review` (PRD mode) ends
`NEXT_STEP: /stenswf:apply <PRD>`; `apply` (PRD mode) that opens the
cleanup PR ends `PR_OPENED <pr-url>`, then
`NEXT_STEP: /stenswf:review-loop <pr-url>`, and one that closes the PRD with
no PR ends `DONE: <reason>`, with no `NEXT_STEP`.
The PR loops end with the one
terminal line [pr-conversation-loop.md](pr-conversation-loop.md) defines,
with no `NEXT_STEP`: what merges, and who does it, is the route's.

Each HARD STOP, y/N handover and approval site carries one coordinated line
that links this file.

### Final output

A driver's brief carries `Envelope: <path>`. As its last step, after
`run_close`, the worker writes its complete final output there, every evidence
line and the terminal line (`NEXT_STEP`, `BLOCKED: <reason>`, …) included: to
`<path>.tmp` first, then renamed to `<path>`, so a partial file never counts.
Then it ends with a short message whose last line is the same terminal line.
If the file cannot be written, it ends with the complete output as its message,
as a worker without an `Envelope:` line does. `DECISION_NEEDED` and
`SUBAGENT_REQUEST` are never written there: they stay messages.

## SUBAGENT_REQUEST

A skill running as a subagent cannot dispatch subagents. At each Explore,
lens, thermo, deepening or security site it emits one request for all of the
site's items and ends its turn; steps: [dispatch](coordination-dispatch.md).

```
SUBAGENT_REQUEST
- name:      <name>
  prompt:    <dir>/<name>.prompt.md
  output:    <dir>/<name>.out.md
  agent:     <agent type>
  read_only: true | false
  role:      <id>
  tier:      <class>/<effort>
```

- **Agent type.** `agent:` names the role (`Explore`, a lens). The
  coordinator runs the item on an agent that can write its output file:
  when the named type cannot write (`Explore`), on a general-purpose agent
  told to write nothing else.
- **Tier.** `role:` and `tier:` are the item's role id and resolved tier
  per [subagent-tiers.md](subagent-tiers.md); the coordinator runs the item
  at `tier:`.
- **Atomic results.** Only the rename of `<name>.out.md.tmp` to
  `<name>.out.md` publishes, so a partial file never counts. The coordinator
  writes `<name>.failed` for an item that errors, times out or returns
  nothing.
- **Wait for all.** The skill resumes only when every item has an `.out.md`
  or a `.failed`, which it handles as a failed inline dispatch (a failed lens
  is not retried). Verdicts never land under `.stenswf/` or the work tree.

## Heartbeat

A skill beats at every phase boundary and before every long wait: a
subagent request, a requested [plan review](plan-review.md), the suite,
the checks or the other loop's next move. It passes the pid
(`$!`) of a backgrounded command it waits on. An empty or `-` run writes
nothing. Beats go to an issue, so they start once the issue exists: a skill
started from an inline brief with no issue number (`prd-from-grill-me`)
beats from the moment it has one.

```bash
bash "{plugin}/scripts/heartbeat.sh" <N> <role> <run> <skill> <phase> [pid]
```

Roles: `planner`, `shipper`, `applier`, `reviewer`, `driver` (`coordinate`),
one file each. A beat stays fresh for 60 minutes: anything that must tell,
without the coordinator, whether a run on an issue may still be live (a
cleanup guard) treats a fresher beat as live and an older one as ended.

## Path rule

Script calls, the working directory and the paths a brief names follow
[paths.md](paths.md).

## Base ref

Reads are pinned in a coordinated run or when `stenswf_config baseRef` is
non-empty; otherwise the skill reads the working tree. When pinned, the
parent resolves the read SHA once, at intake, with
[scripts/base-ref.sh](../scripts/base-ref.sh), which records it in the run
record (given the run ID; empty outside a coordinated run) so a resumed run
reads the same SHA with `base_ref "$RUN"`. A slice's planner passes the branch
it will ship onto, which `prd_read_ref` prints: its PRD's
[feature branch](pr-ci-merge.md#feature-branch), or in PRD scope the branch of
the PRD's open PR; nothing otherwise. A manual planner pins too when it prints
one:

```bash
RUN=<run ID, empty when uncoordinated>
source "{plugin}/scripts/base-ref.sh"
REF=$(prd_read_ref <N>) && READ_SHA=$(base_ref "$RUN" "$REF") && CODE_ROOT=$(base_tree "$READ_SHA")
echo "READ_SHA=$READ_SHA CODE_ROOT=$CODE_ROOT"
```

Other skills pass no ref. An explicit ref re-pins the run. With no ref, no
recorded SHA and no configured one, `base_ref` fetches `origin/<default>`
before it pins, so a planner started right after the owner merged a blocker
reads the merged code; a fetch that fails fails, never reads the stale ref.
That fetch (`fetch_default`) asks origin which branch is its default now,
so a renamed default branch is followed, never a stale cached one. The git writer
(ship, ship-light) reads its own checkout and pins nothing; review and apply,
loops included, read the PR head they fetch, not `base_ref`.

The parent reads code under `$CODE_ROOT`, and every Explore, lens, thermo,
deepening or security prompt starts: "Code root: `<CODE_ROOT>` (snapshot of
`<READ_SHA>`); read code there, not in the working tree. Working directory
(repo root): `<repo root>`." For a lens, thermo, deepening or security prompt,
[scripts/subagent-prompt.sh](../scripts/subagent-prompt.sh)'s
`--code-root <CODE_ROOT> <READ_SHA>` writes that line. Issue, `.stenswf/` and dispatch paths stay put.
`prd_base_sha` and triage's base are always `integration_base`
(origin/<default-branch>), never the read SHA.

## Single git writer

A run has exactly one git writer. Read-only skills and passes (triage, PRD,
planning, lenses, Explore) never switch branches or write git state. A `git fetch`,
which moves only remote-tracking refs, is allowed, and so is the temporary
detached worktree a reviewer adds to run its proofs and removes after
([review-proof.md](review-proof.md#where-proofs-live-and-run)).

## Model precedence

The coordinator forwards the owner's tier choices as the brief's
`Model policy:` line and sets none of its own; the rules are
[subagent-tiers.md § Overrides](subagent-tiers.md#overrides).
