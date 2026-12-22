# Decision: reflection steps print an evidence line (2026-12-20)

Status: **adopted**.
Source: issue #132.
Refs: `plugins/stenswf/references/reasoning-effects.md#evidence-line`,
`plugins/stenswf/scripts/run-record.sh` (`run_evidence`),
`plugins/stenswf/skills/coordinate/SKILL.md#evidence-lines`.

## Decision

Seven reflection steps are pure judgement and leave no trace when skipped.
#132 asked for a verdict per step, cheapest first: prose, a required line,
or an artifact, which is allowed only where a script consumes the step's
output or a skip was observed. Every step gets a **required line**; none
gets a file. Each skill states its own template; `reasoning-effects.md`
holds the rule and indexes the prefixes.

### Verdict per step

| # | Step | Verdict | Line prefix | Reason |
|---|---|---|---|---|
| 1 | `prd-from-grill-me` 4b, step back and reflect | line | `Reflection 4b:` | No script reads its output. No skip reported. |
| 2 | `prd-to-issues` 5b, pre-finalize reflection | line | `Reflection 5b:` | No script reads it; the one observation (`tests/scenarios/coordinated-driver-run/friction/03-prd-to-issues.md`) is a reordering, not a skip. |
| 3 | `plan` semantic reflection + ponytail | line | `Reflection plan:` | `plan-self-review.sh` runs before the reflection and checks shape only. |
| 4 | `plan-light` pre-finalize reflection + ponytail | line | `Reflection plan-light:` | No script reads it; the line adds no file and is never the final line. |
| 5 | `triage-issue` pre-finalize reflection | line | `Reflection triage:` | No script gates the panel. The prefix names the skill: triage can chain into `plan-light` in one transcript. |
| 6 | `ship` cross-task seam reflection | line | `Seams:` | The handoff to `post-dispatch.md` reads no reflection output. |
| 7 | Lens pre-mortem (`interview-lenses.md` §4) | line | `Pre-mortem:` | Easy questions decided alone left no trace; printed with the §6 digest, once per lens pass. |

No step stays prose: each changes an outcome when skipped, so a skip must
be visible. No step gets an artifact: no script consumes any step's
output and no skip was observed, so #132's own rule excludes them.

### Former decisions weighed

- **The brevity warning** in `reasoning-effects.md` names reflections
  collapsing to "did I miss anything? no" as the signal to revisit. A bare
  yes/no line would invite it; counts that name each finding are the cheap
  middle.
- **#128: a check "cannot prove good judgement".** The lens gate made a
  skip a written false reason. The line does the same at lower cost: a
  non-zero count names its items.

### The driver check

Coordinated, the owner reads only the hand-back, so a transcript-only line
is lost. The driver checks each skill run that got past its step, by how
it ended, and logs a missing line as `contract_violation` friction. A
check that reads "any worker of the run" is itself a skippable judgement,
because a run spans workers (checkpoints, resumes, replacements). So each
worker records the lines it prints (`run_evidence`, latest per prefix), and
the worker ending the run repeats them all above its envelope: the driver
checks one output, the envelope file it already saves for `route_next`. A deterministic check
in `route.sh` was considered and deferred: it changes the route's design
and deserves its own change (#139).

**2026-12-22 (#139):** `route.sh` now makes the check. The driver passes
the skill it dispatched, `route_next <issue> [<envelope-file> <skill>]`;
with an envelope it is required, and a missing or unknown skill exits 2.
The check trusts that dispatch identity, so a known but wrong skill can
bypass it. A missing line goes to stderr and is logged as friction on
every observation, `WAIT` replays included; the action is unchanged. The
owed prefixes live on `ROUTE_EDGES`. The check proves a prefix plus
non-empty text, not honesty or fields. This extends
[2026-12-16](2026-12-16-coordinate-driver.md)'s "the module knows only
what no single skill can see".

## Consequences

- A skipped reflection is visible in the transcript, and coordinated in the
  friction report. A skipped reflection can still print all zeros.
- An unattended `plan` or `plan-light` that parks a contentious cut prints
  its line, with the `parked` count, before `PARKED:` ends the run.
- `prd-from-grill-me` prints the 4b line before any re-approval it asks for.
- `ship`'s all-done resume path runs the seam reflection too.

## Rejected alternatives

- **Artifacts.** Excluded by #132's rule, above.
- **Counts only.** Collapse to "0, 0, 0" as easily as "no".
- **Transcript only.** Nobody reads a driver worker's transcript.
- **Per-skill rules without a shared rule.** Seven copies drift.

## Carved invariants

- `reasoning-effects.md` holds the rule, `coordination.md#next_step` the recording step; each template lives only in its skill.
- `ponytail-pass.md` stays the single source of the ponytail text.
- A line reports on the reflection's existing questions, never changes them.
- An evidence line is never a final line, and never between the envelope and it.
