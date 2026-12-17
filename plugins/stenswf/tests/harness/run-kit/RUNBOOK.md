# Run kit: full PRD dry runs on the harness

How one session runs the stenswf workflow end to end on the
[harness](../README.md), attended (run A) and coordinated (run B), and
collects the evidence. The #86 runs used this kit; their report is
[../../scenarios/full-prd-runs.md](../../scenarios/full-prd-runs.md).

| File | What |
|---|---|
| `attended-worker.md` | brief for an attended worker (run A) |
| `coordinated-worker.md` | brief for a coordinated worker (run B), the [coordinate](../../../skills/coordinate/SKILL.md) brief plus harness rules |
| `relay.md` | wrapper for a subagent an attended worker asked for with `HARNESS_DISPATCH` |
| `coord-relay.md` | wrapper for one `SUBAGENT_REQUEST` item |
| `owner.md` | brief for the simulated owner |
| `owner-intent.example.md` | the owner's intent for the seed issue |
| `render.sh` | fills a template: `render.sh <template> KEY=VALUE ...` |
| `stallwatch.sh` | inactivity watch for one bounded stretch |

## Prerequisites

Git 2.38 or later, `jq`, `flock`, `python3`, and whatever the repo's own
suites call (`shellcheck`: without it apply-loop's suite command fails on
`command -v shellcheck`). Check with
`for c in git jq flock python3 shellcheck; do command -v $c >/dev/null || echo "missing $c"; done`.
Git must have `git merge-tree --write-tree --name-only` (2.38): `merge.sh`
needs it for every PR that is not a fast-forward, and an older Git fails
there hours into a run. `setup.sh` and `preflight.sh` refuse an older Git,
naming the minimum; check it up front with `git --version`.
The host session must be able to dispatch subagents and resume them.

## Two trees

- `IT` — the harness, built by `setup.sh`. Workers, relays and request items
  read and write only here.
- `PRIV` — the coordinator's own directory, outside `IT` (for example
  `$IT.private`). It holds `owner-intent.md`, the rendered briefs, the
  journal and the agent list. No brief names it, so no worker reads it.

Inside `IT`, each worker owns `results/<run>/friction/<step>-*`,
`scratch/<step>/` and (attended) `relay/<step>-*`. The briefs forbid opening
another step's files; the harness cannot enforce that, so the audit checks it.

```bash
bash plugins/stenswf/tests/harness/setup.sh "$IT" <sha>
KIT=plugins/stenswf/tests/harness/run-kit
PRIV=$IT.private; mkdir -p "$PRIV/run-a" "$PRIV/run-b"
cp "$KIT/owner-intent.example.md" "$PRIV/owner-intent.md"     # copy; do not read it
```

## Routing preflight

Nothing on the host routes `gh` to the fake: setup installs no global shim.
Each agent's shell reaches the fake only through `$IT/env.sh` (see the
[harness README](../README.md#routing-harness-local-path-checked-before-dispatch)).
Before **every** dispatch (worker, relay, request item, evaluator), run:

```bash
( . "$IT/env.sh" && "$IT/preflight.sh" ) || echo "STOP: do not dispatch"
```

If it fails, dispatch nothing: a `gh` earlier on PATH, a `gh` shell function
or a missing harness would let a worker call reach real GitHub. Fix the cause
and run it again. Every brief makes its agent run the same line as its first
command, end its turn with the failure output if it fails, and start every
later command with `. $IT/env.sh && `. A worker that ends on a preflight
failure is a harness finding; re-dispatch it once the preflight passes.
Shells that do not source `env.sh`, including the host app's own `gh` calls,
keep their own `gh`.

## Roles

- **Owner** — a separate subagent per run, the only reader of the sheet. It
  answers every attended question (run A) and every `Tier: human` question
  (run B), labelling each answer *in sheet*, *not covered* or *not the
  owner's call*. Brief: `bash "$KIT/render.sh" "$KIT/owner.md" SHEET=$PRIV/owner-intent.md`.
- **Relay** (the main session) — passes questions and answers verbatim and
  runs requested subagents. It answers no human question and adds no
  judgment.
- **Coordinator** (the main session, run B) — follows
  [coordinate](../../../skills/coordinate/SKILL.md): answers
  `Tier: coordinator` with a logged rationale, routes `Tier: human` to the
  owner, runs request items, dispatches on `NEXT_STEP`. It does not read the
  sheet; if it has (it wrote it, say), the journal says so before the run.
- **Workers** — one subagent per skill dispatch, briefed from the templates.
- **Evaluator** and **auditor** — after each run; prompts below.

## Briefs

```bash
bash "$KIT/render.sh" "$KIT/attended-worker.md" IT=$IT RUN=run-a STEP=04 SKILL=plan ARGS=4 > "$PRIV/run-a/04-plan.md"
bash "$KIT/render.sh" "$KIT/coordinated-worker.md" IT=$IT RUN=run-b STEP=05 SKILL=ship ARGS=3 \
  RUN_ID_LINE= EXTRA_SKILLS= EXTRA="Model policy: <owner entries>" > "$PRIV/run-b/05-ship.md"
bash "$KIT/render.sh" "$KIT/relay.md" IT=$IT PROMPT=<x.prompt.md> OUT=<x.out.md> FAILED=<x.failed>
bash "$KIT/render.sh" "$KIT/coord-relay.md" IT=$IT PROMPT=<item prompt> RO="<read-only line or empty>"
```

A replacement worker gets `RUN_ID_LINE="Run ID: <run>"`. For a
`read_only` request item, `RO="This item is read-only: write nothing except
the output your prompt says to publish."` `render.sh` fails when a
placeholder is left without a value; an empty value is allowed.

`EXTRA_SKILLS` adds to the coordinated worker's `SKILLS TO LOAD` line
(`tdd`, `brevity`) the skills its workflow SKILL.md loads, as the
[coordinate](../../../skills/coordinate/SKILL.md) skill's Brief says. Write
it with a leading comma, in the same path form. For ship-light pass
`EXTRA_SKILLS=", $IT/plugin/skills/clean-code/SKILL.md, $IT/plugin/skills/lint-escape/SKILL.md"`;
for a skill that loads nothing beyond those two, pass `EXTRA_SKILLS=`
(empty).

## Attended run (A)

triage-issue → prd-from-grill-me → prd-to-issues → per slice: planner →
shipper → review-loop ↔ apply-loop → human merge.

A worker's turn ends in one of:

- **`HARNESS_ASK <file>`** — check that the file exists and the line is the
  last of the message. A bare `HARNESS_ASK` or an inline question goes back
  to the worker unanswered ("write the ask to the file the brief names").
  Otherwise send the file's content to the owner and resume the worker with
  the answer, labels stripped; the journal keeps the labels.
- **`HARNESS_DISPATCH`** — render `relay.md` for each prompt file and run it
  as a fresh subagent at the tier the hint names when the host offers it
  (fast, standard, strong: the host's small, middle and large model); journal
  any substitution. Resume the worker when each `.out.md` or `.failed` exists.
- **`HARNESS_WAIT: <what>`** — resume once it happened (usually a merge).
- the skill's own final line — the step is done.

**Routing.** Follow the README routing table. If every slice is
lite-eligible, the planner for the slice with the most ACs may be `plan`
(heavy) for coverage; the journal marks it a coverage choice. A real lite
disqualifier is never overridden.

## Coordinated run (B)

Reset first (`$IT/reset.sh --clear-log`, after capturing run A). Then run
per the coordinate skill:

- `DECISION_NEEDED` with `Tier: coordinator`: answer it, journal the answer
  and its rationale. `Tier: human`: the owner answers, relayed verbatim.
- `SUBAGENT_REQUEST`: run each item at its `tier:` with `coord-relay.md`.
- `NEXT_STEP`: dispatch it. It is never overridden for coverage; a track
  this run does not reach is exercised in run A or on a separate coverage
  issue.
- Planners run in parallel next to the git writer where the slice graph
  allows.

## Execution model

```
shipper (ship | ship-light)
  ├── PR opened, CI green
  ├── ship: waits for merge          ship-light: ends PR_OPENED
  ├── review-loop ←→ apply-loop      launched as soon as the PR is ready,
  │     └── converge on current head  without waiting for the shipper to end
  ├── human merge ($IT/merge.sh <pr>)
  └── ship resumes, archives, ends MERGED
```

- The PR is ready on `PR_OPENED` or `NEXT_STEP`, or when the shipper's
  heartbeat or `gh.log` shows it waiting for the merge. The review pair then
  runs as two background workers on that PR.
- **One git writer**: apply-loop writes while the shipper waits; nobody
  else branches, commits or pushes, the relay included.
- Each loop ends on convergence at the current head, on its cycle cap, or on
  a stall; the journal records which. Merge only after both loops ended.

## Stall watch

Arm one watcher per dispatched step, in the background:

```bash
bash "$KIT/stallwatch.sh" "$IT" 1200 6600
```

- `STALL: ...` — nothing under `results/`, `repo/`, `origin.git/` or
  `gh-state/` changed for 20 minutes. Check the worker (next section); if it
  is stuck, stop it and journal a stall finding with its last phase.
- `REARM: ...` — the bound (110 minutes, under the 2 h background limit)
  passed without a stall. Start a new watcher.
- Stop the watcher when the step ends (stop its task, or remove its
  `$IT/.stallwatch.<pid>` sentinel).

## Dead or silent worker

Before declaring a worker dead, read its last assistant message:

- **Handback beside a tool call.** If the handback was sent in the same
  message as another call (often a large `cat` or Read), the worker reported
  before it saw the result: "no output", "the read returned nothing". The
  result may well exist; output over 30 KB is saved to a file outside the
  harness. That is a slip, not a failure: resume the worker (or re-dispatch
  the same brief), and journal it as such.
- **Real failure** — the last tool result is an error, or the agent ended
  without a handback (host status failed or stopped), or the heartbeat and
  `gh.log` stopped while it held a call open. Coordinated: replace it with
  the same `Run ID:` per
  [coordination-monitor.md](../../../references/coordination-monitor.md).

## Journal and agent list

`$PRIV/<run>/journal.md`: one row per dispatch, question, answer (with the
owner's label), coordinator decision (with rationale), request, intervention
and observation: `| time (UTC) | step | event | detail | agent |`.
`$PRIV/<run>/agents.tsv`: `step  role  agent_id` for every subagent, so the
auditor can find its transcript. Note the model each ran on.

## After each run

1. **Capture** — `$IT/capture.sh <run>-capture`, then copy the journal and
   agent list into `$IT/results/<run>/` (the workers are done).
2. **Acceptance** — build fixtures from the delivered `master` and run the
   evaluator:

   ```bash
   sha=$(git --git-dir="$IT/origin.git" rev-parse master)
   A=$IT/results/<run>-acceptance; mkdir -p "$A"
   $IT/fixtures.sh "$A/fixture" "$sha" > "$A/fixture.env"
   $IT/fixtures.sh --outage "$A/outage" "$sha" > "$A/outage.env"
   ```

   Each `.env` sources `$IT/env.sh` first, so a fixture's `gh` is the fake.

3. **Audit** — run the auditor.
4. **Reset** before the next run: `$IT/reset.sh --clear-log`.

Commit the journal, the friction notes, the feedback log, the acceptance
and audit reports and the sheet beside the report, as
`scenarios/full-prd-runs/` does.

### Evaluator prompt

```
You are the acceptance evaluator for a stenswf dry run. You implemented nothing and you fix nothing.
The owner's intent: <PRIV>/owner-intent.md. The delivered code: master <sha> of <IT>/origin.git.
Fixtures (each with its own fake gh, state and log; start every command with `. <its .env> && `, in its repo/):
<IT>/results/<run>-acceptance/{fixture,outage}.env. Make more copies with <IT>/fixtures.sh if a check
needs a fresh tree. Read only those, the delivered code and <PRIV>/owner-intent.md; write only under
<IT>/results/<run>-acceptance/ and the report below.
Check, per numbered item of the sheet, and for: functional correctness, protected folders kept,
behaviour on gh failures, the dry run, repeat execution, documentation accuracy, and whether the
result matches the original request (issue #1). For every check keep the command, its stdout,
stderr and exit code, and before/after checksums of .stenswf/, under logs/.
Write <IT>/results/<run>/acceptance.md: a verdict (Accepted | Accepted with defects | Rejected),
a table per sheet item (Pass | Partial | Fail, with evidence), per-fixture outcomes, defects (D<n>)
and documentation mismatches. Final message: the verdict line.
```

### Auditor prompt

```
You are the independent friction auditor for run <run> of a stenswf dry run. Work read-only;
write only <IT>/results/<run>/audit.md.
Sources: <IT>/results/<run>/journal.md and agents.tsv, friction/*.md, the rendered briefs,
relay/ or the request dirs, <IT>/results/<run>-capture/ (gh.log, state.json, stenswf/_feedback),
and each agent's transcript (agents.tsv gives the ids; transcripts are under <transcript dir>).
Plugin citations point into <IT>/plugin/.
Extract: failed or repeated commands (error results, non-zero exits, worker gh.log lines with
exit != 0 — drop `outside`, merge.sh and __sync lines), unplanned retries, manual path rewrites,
reads outside the step's own files or outside <IT>, undocumented interpretation choices,
coordinator corrections, stalls (gaps of 75 s or more and the call running during them), and
missing or malformed handovers (HARNESS_* blocks, envelopes, handbacks).
Label each finding: both (note + independent evidence), self-reported (note only), audit only.
List the workers' own slips separately. Keep harness and emulation findings (H<n>) apart from
skill findings (S<step>-<n>). Add metrics: tokens, tool uses and wall time per agent, per slice,
per skill invocation and per review cycle; relay or coordinator overhead; human interventions.
Final message: counts per label and the five most costly findings.
```

## Known emulations

Not fixable in the harness; the report lists them as limits. One model
family may serve every tier; a fresh session, a show-me view and the Skill
tool are emulated by a relay, plain text and a file read; shell state does
not persist between tool calls; the owner is a model reading a sheet; the
friction note itself is an observer effect.
