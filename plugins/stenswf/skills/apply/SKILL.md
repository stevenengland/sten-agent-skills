---
name: apply
description: Apply a review — slice-mode (interactive per-suggestion) or PRD-mode (themed cleanup PR from local `<prd-review>` findings, summarised on the PR).
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).

**Decisions.** Overriding a recorded decision (Phase 2) is a **heavy**
decision — ASK the user when available, PARK when run unattended
(`STENSWF_UNATTENDED`), per
[../../references/decision-escalation.md](../../references/decision-escalation.md).
When a suggestion offers competing ways to apply it, weigh them per
[../../references/decision-weighting.md](../../references/decision-weighting.md)
— quality and maintainability over build cost.

**Coordinated:** follow [coordination](../../references/coordination.md). Heartbeat as `applier` (waits: the suite, the checks).

**Finding validation.** Read and follow
[../../references/review-finding-validation.md](../../references/review-finding-validation.md)
before evaluating any suggestion or finding.

**Needs a human first.** Before any suggestion, list every claim in the
review artifact's unverified section (slice: `## Unverified (environment,
not counted)`; PRD: `<unverified>` elements) not marked dismissed, under
`Needs a human`, and repeat them in the final report. They are not findings:
never fix them. Each waits for a human, per
[../../references/review-proof.md](../../references/review-proof.md#when-the-environment-blocks-a-proof).

---

## Mode Detection

**Ceremony invariant (TDD-as-lens).** This skill MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Capture feedback-session baseline per
[../../references/feedback-session.md](../../references/feedback-session.md).
Apply context-hygiene per
[../../references/context-hygiene.md](../../references/context-hygiene.md).

Detect mode (slice / PRD / bug-brief) per
[../../references/mode-detection.md](../../references/mode-detection.md),
then load the matching sub-file:

- `TYPE == "PRD"` → load [prd.md](prd.md).
- `TYPE == "bug-brief"` → load [bug-brief.md](bug-brief.md) (gates
  like PRD-mode; when `delivery.sh capstone_due` says `yes`, runs the
  PRD-mode capstone apply, [prd.md](prd.md), with the bug brief as the PRD;
  else iterates children running slice-mode apply).
- `TYPE` starts with `slice` → load [slice.md](slice.md).

## Prerequisites (slice + PRD modes)

*(Skipped for a bug brief without the capstone — see [bug-brief.md](bug-brief.md),
which enforces per-child prerequisites. A bug brief with the capstone
(`capstone_due`) is PRD-mode here, as its Step 0 decides.)*

- Confirm the review artifact exists on disk:
  - Slice-mode: `.stenswf/$ARGUMENTS/review/slice.md`.
  - PRD-mode: `.stenswf/$ARGUMENTS/review/prd-review.xml`.
  - Bug-brief-mode without a capstone (`capstone_due` says no) delegates
    this check to each child slice; see [bug-brief.md](bug-brief.md).

  If missing, stop: `Run /stenswf:review $ARGUMENTS first.` Log
  `missing_artifact`.

- Drift check: [../../references/drift-check.md](../../references/drift-check.md).

- Initialise/load `.stenswf/$ARGUMENTS/apply-state.json`. Both modes
  share one schema; entry-ID prefix differs. Slice-mode `S<n>` (from
  `review/slice.md`); PRD-mode `F<n>` (from `review/prd-review.xml`).

  ```json
  {
    "mode": "slice",
    "entries": {
      "S1": {"status": "pending", "commit_sha": null, "reason": null},
      "S2": {"status": "pending", "commit_sha": null, "reason": null}
    }
  }
  ```

  `status`: `pending | approved | applied | skipped`. `commit_sha` set
  when landed; `reason` set when skipped.

  On init, set `mode` to the detected mode and pre-populate `entries`
  by enumerating suggestion/finding IDs. On re-run, load and resume —
  do not overwrite `applied`/`skipped` entries.

**Constraint reminder before handing off to mode-specific logic.**
The single most dangerous failure of this skill is corrupting
`apply-state.json` on resume. Restate before proceeding: **on re-run,
load and resume — never overwrite entries with `status: applied` or
`status: skipped`. New runs only mutate `pending`/`approved` entries.
If state looks inconsistent, stop and surface, do not heal silently.**

---

## Feedback

Log friction throughout per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=apply` and `STENSWF_ISSUE=$ARGUMENTS`.
