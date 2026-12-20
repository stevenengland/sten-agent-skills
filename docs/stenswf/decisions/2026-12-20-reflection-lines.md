# Decision: reflection steps print an evidence line (2026-12-20)

Status: **adopted**.
Source: issue #132.
Refs: `plugins/stenswf/references/reasoning-effects.md`,
`plugins/stenswf/references/ponytail-pass.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/references/coordination.md`,
`plugins/stenswf/references/feedback-log.md`,
`plugins/stenswf/skills/coordinate/SKILL.md`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`,
`plugins/stenswf/skills/prd-to-issues/SKILL.md`,
`plugins/stenswf/skills/plan/SKILL.md`,
`plugins/stenswf/skills/plan-light/SKILL.md`,
`plugins/stenswf/skills/triage-issue/SKILL.md`,
`plugins/stenswf/skills/ship/SKILL.md`,
`plugins/stenswf/tests/reflection-lines.test.sh`.

## Decision

#128 made the lens gate leave a file dispatch needs
([lens-gate record](2026-12-19-lens-gate-artifact.md)). Seven other steps are
pure judgement between two steps that produce output, and leave no trace when
skipped. #132 asked for a verdict per step, cheapest evidence first: keep as
prose, a required visible line, or an artifact the next step's script needs.
An artifact is allowed only where a script already consumes the step's output
or a skip was observed.

Every step gets a **required line**. No new file or artifact.

- The rule and the table live in
  [reasoning-effects.md → Evidence line](../../../plugins/stenswf/references/reasoning-effects.md#evidence-line),
  the single source of the reflection templates. Each skill states only its
  own line and fields.
- One field per question the reflection already asks. A context field (a
  total, a class, a yes/no) is never itemised. A finding field is a count;
  when it is not zero its items follow in parentheses
  (`hidden HITL 1 (#S4 → HITL)`). Zeros stay bare.
- The line is printed in every run, zeros included, before the next step. A
  coordinated worker also repeats it in its final output, above the result
  envelope, or above the final line when there is none
  ([NEXT_STEP](../../../plugins/stenswf/references/coordination.md#next_step)).
- In `plan` and `plan-light` the line ends with ponytail's own text.
  `ponytail-pass.md` stays its single source and gains the plan-time form:
  `<N>` is the estimated lines avoided, and contentious findings show as
  `asked <n> (…)` or `parked <n> (…)`.
- The driver (`coordinate <issue>`) checks each skill run's worker reports
  for the lines it owes and logs a missing one as `contract_violation`
  friction, with the skill and the line's prefix as evidence.
- One new topic suite, `tests/reflection-lines.test.sh`, pins the table, the
  lines in their files and their order.

### Verdict per step

| # | Step | Verdict | Line prefix | Reason |
|---|---|---|---|---|
| 1 | `prd-from-grill-me` 4b, step back and reflect | line | `Reflection 4b:` | No script reads its output; the PRD it shapes is written by the agent. No skip reported. |
| 2 | `prd-to-issues` 5b, pre-finalize reflection | line | `Reflection 5b:` | No script reads it. The only observation is a reordering, not a skip (below). |
| 3 | `plan` semantic reflection + ponytail | line | `Reflection plan:` | `plan-self-review.sh` runs before the reflection and checks shape only, so it cannot consume the reflection's result. |
| 4 | `plan-light` pre-finalize reflection + ponytail | line | `Reflection plan-light:` | No script reads it; the skill keeps one markdown file and an exact final line. |
| 5 | `triage-issue` pre-finalize reflection | line | `Reflection triage:` | The panel is presented by the agent, no script gates it. The prefix names the skill because triage can chain into `plan-light` in one transcript. |
| 6 | `ship` cross-task seam reflection | line | `Seams:` | The handoff to `post-dispatch.md` reads no reflection output. No skip reported. |
| 7 | Lens pre-mortem (`interview-lenses.md` §4) | line | `Pre-mortem:` | Easy questions the agent decides alone left no trace of it; §5 reads no file from it. Once per lens pass, counting gate pre-mortems on easy questions (`via orientation`) and those on verified verdicts. |

Prose was kept for none: every step changes an outcome when skipped (the
issue's own table), so a skip must be visible.

### Former decisions weighed

- **reasoning-effects.md's brevity warning.** It names reflections collapsing
  to "did I miss anything? no" as the signal to revisit. A bare yes/no line
  would invite exactly that; counts that name each finding are the cheap
  middle.
- **#128: a check "cannot prove good judgement".** The gate made each heavy
  question carry its trigger, so a skip becomes a written false reason. The
  line does the same at lower cost: a non-zero count names its items.
- **ponytail-pass.md's existing line.** It already prints `ponytail: lean
  already` or `ponytail: -<N> lines — …` for commit and PR bodies. Plan time
  has neither, so the same text ends the reflection line rather than adding a
  second line.
- **plan-light's exact final line and "do not over-document".** The line is
  printed before the final line, never as it, and adds no file.
- **brevity's no-post-summary rule.** It does not apply: the line is
  evidence, not a recap.
- **Driver workers' unread transcripts.** In driver runs the owner reads only
  the hand-back, so a transcript-only line is lost. Workers repeat it in their
  final output; the driver flags a missing one. The friction report reaches
  the owner only in `merge`, `capped` and `done` hand-backs
  ([friction report](../../../plugins/stenswf/references/coordination-route.md#friction-report));
  after other hand-backs it waits in the log under the run's trace.
- **Tests are per topic, not per skill.** #132 said "each skill's structural
  test suite"; none exists, so one topic suite pins all seven.
- **No observed skip, and `plan-self-review.sh` runs before the reflection.**
  #132's own rule then forbids an artifact for every row.
- **The one observation.**
  `plugins/stenswf/tests/scenarios/coordinated-driver-run/friction/03-prd-to-issues.md`
  records a coordinated `prd-to-issues` that ran the 5b questions before the
  Step-5 quiz, so the quiz showed the reflected set, and later skipped 5b's
  re-quiz because the coordinator's answer already said to create the slices.
  The reflection ran, out of order; it is known only because the worker
  reported it. The line makes that visible without relying on a friction
  note.

### Extras

- `ship`'s resume path that goes straight to `post-dispatch.md` when every
  task is done now runs the seam reflection, and prints `Seams:`, first.
- `ponytail-pass.md` says "without asking" where it said "silently" for safe
  cuts, since the cut is now reported on the line.
- The stale Inlined-by table in reasoning-effects.md gains `triage-issue` and
  `references/interview-lenses.md`.
- The driver checks only skill runs that got past the step, by how they
  ended (`triage-issue` to a planner or `prd-to-issues`; `prd-from-grill-me`
  to `prd-to-issues`; `prd-to-issues` to a planner; `plan` to `ship`;
  `plan-light` to `ship-light`; `ship` with `PR_OPENED`). It skips
  `triage-issue` runs that end in `prd-from-grill-me`, since one such exit
  (Phase 0.4) comes before the reflection, and any run with a replacement
  worker, whose earlier output is lost.

## Consequences

- A skipped reflection is visible: its line is missing from the transcript,
  and in driver runs from the friction report.
- A line cannot prove the reflection was honest, only that it was written
  down with named findings. The tests prove the rule, the table and the
  placement in each file, not that an agent prints the line or that its
  counts are true.
- Each step costs one printed line per run.
- `log-issue.test.sh` counts eight Coordinator-friction events.

## Rejected alternatives

- **Artifacts, or a plan file checked by `plan-self-review.sh`.** No script
  consumes any step's output and no skip was observed, so #132's rule rules
  them out. The validator also runs before the reflection.
- **Counts only.** Collapses to "0, 0, 0" as easily as "no"; naming each
  finding costs little more.
- **A reason per question.** More than the steps need; it turns a line into
  a report.
- **Transcript only.** Nobody reads a driver worker's transcript.
- **A `.stenswf/<N>/` file.** Adds state no step reads.
- **Two ponytail lines.** Ponytail runs inside the reflection; one line keeps
  them together.
- **Spreading the tests over existing suites.** The suites are per topic;
  this is one topic.
- **Per-skill rules without a shared rule.** Seven drifting copies; the
  single source of the templates holds the rule.
- **The driver copying all lines into the hand-back.** Floods the hand-back;
  only a missing line is news.
- **Keeping the pre-mortem as prose.** The easy questions it decides alone
  were exactly the ones without a trace.

## Carved invariants

- `reasoning-effects.md` stays the single source of the evidence-line rule
  and its table; a skill states only its own line.
- `ponytail-pass.md` stays the single source of the ponytail text.
- The line reports on a reflection's existing questions; it never changes
  what they ask.
- No reflection writes a file for its evidence.
- An evidence line is never a worker's final line and never sits between the
  envelope and the final line.
