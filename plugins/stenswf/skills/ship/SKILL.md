---
name: ship
description: Implement a slice issue by dispatching one subagent per local task fragment (TDD + clean code), run a refactor pass, file a PR, monitor CI to green, and archive the local plan on merge.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).
Subagents do NOT load `brevity`. A terse-reasoning rule is inlined in
`stable-prefix.md` instead.

---

Implement issue number $ARGUMENTS by dispatching subagents against the
local plan tree at `.stenswf/$ARGUMENTS/`. The local plan is the
**definitive specification** of intent; its anchors may have moved since
it was written (the [DRIFT RULE](../../references/drift-check.md#code-drift)).
The issue body states the goal. On conflict, the local plan wins unless
the issue body has drifted (see drift check).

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

If `.stenswf/$ARGUMENTS/` missing, stop and ask the user to run
`/stenswf:plan $ARGUMENTS` first. Log `missing_artifact`.

**Decisions.** On a **heavy** decision (per
[../../references/decision-escalation.md](../../references/decision-escalation.md))
the orchestrator ASKs the user when available and PARKs when run
unattended (`STENSWF_UNATTENDED`); dispatched subagents emit
`DECISION_NEEDED` for the orchestrator to resolve (see [dispatch.md](dispatch.md)).
Easy decisions are made in-line.

**Coordinated:** follow [coordination](../../references/coordination.md). Work every task inline per [Inline execution](dispatch.md#inline-execution),
with no per-task worker, so the run keeps one git writer; only read-only passes go via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request).
Heartbeat as `shipper` (waits: a task subagent, the suite, the checks).
Work the tasks in [batches](dispatch.md#batches).
It never waits for the merge
([merge wait](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only)).
Once it opens or pushes a PR it runs
`run_close "$RUN"` and ends `PR_OPENED <pr-url>`, then `NEXT_STEP: /stenswf:review-loop <pr-url>`, per the
[envelope](../../references/pr-ci-merge.md#envelope-when-dispatched-as-a-subagent).

---

## Prerequisites

- [ ] **Batch size** ([coordinated](../../references/coordination.md) only;
  an attended run ignores it). Read the setting `batchSize` before any work,
  and again in a replacement worker; it prints the size this worker uses, or
  `BLOCKED: <reason>` to end the turn with:

  ```bash
  BATCH=$(bash "{plugin}/scripts/config.sh" batchSize 2>&1) || { echo "BLOCKED: $BATCH"; exit 1; }
  echo "batch size $BATCH"
  ```

- [ ] Capture feedback-session baseline per
  [../../references/feedback-session.md](../../references/feedback-session.md).
  Apply context-hygiene per
  [../../references/context-hygiene.md](../../references/context-hygiene.md).

- [ ] Archive the plan trees of issues closed since the last run, per
  [Archive](../../references/pr-ci-merge.md#archive):

  ```bash
  bash "{plugin}/scripts/archive-closed.sh"
  ```

- [ ] Not [coordinated](../../references/coordination.md): close the slices of
  this PRD whose PR has merged into its
  [feature branch](../../references/pr-ci-merge.md#feature-branch), which GitHub
  leaves open. It does nothing for a PRD without one; pass a `BLOCKED:` line on:

  ```bash
  bash "{plugin}/scripts/integration.sh" feature_reconcile "$ARGUMENTS"
  ```

- [ ] Put a spent plan away: one of a slice that was closed, and reopened since
  ([Archive](../../references/pr-ci-merge.md#archive)). It needs a new plan; stop
  if this fails:

  ```bash
  [ ! -e ".stenswf/$ARGUMENTS/spent" ] || bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
  ```

- [ ] Confirm the local plan tree exists:

  ```bash
  D=.stenswf/$ARGUMENTS
  [ -s "$D/manifest.json" ]     || { echo "run /stenswf:plan $ARGUMENTS first"; exit 1; }
  [ -s "$D/stable-prefix.md" ]  || { echo "stable-prefix missing; re-run /stenswf:plan"; exit 1; }
  ```

- [ ] **Drift check** — full procedure at
  [../../references/drift-check.md](../../references/drift-check.md).
  On `(c)ontinue`, append a drift-accepted meta-entry to
  `decisions.md` and log `user_override`.

- [ ] **Establish the feature branch** (adopt-or-create, resume-safe). On a
  branch of your own, adopt it; on the default branch or the PRD's
  [feature branch](../../references/pr-ci-merge.md#feature-branch), create
  `impl/$ARGUMENTS-$SLUG` off `origin/$TARGET`, the branch the slice's PR goes
  into. With `prScope=prd`, a first
  run establishes the branch per
  [PRD scope](../../references/pr-ci-merge.md#prd-scope) in place of
  adopt-or-create, then records it below. Never dispatch tasks onto
  the default branch:

  ```bash
  set -euo pipefail
  D=.stenswf/$ARGUMENTS
  DEFAULT=$(bash "{plugin}/scripts/forge.sh" default_branch)
  [ -n "$DEFAULT" ] || { echo "ERROR: could not resolve default branch"; exit 1; }

  # Resume-safe: branch + base_sha persist in the manifest after the first run.
  SAVED_BR=$(jq -r '.branch // ""' "$D/manifest.json")
  CUR=$(git branch --show-current)

  if [ -n "$SAVED_BR" ]; then
    # Resume — ensure we are on the recorded branch; never re-create or
    # clobber base_sha (Phase 2 refactor diff reads the original .base_sha).
    [ "$CUR" = "$SAVED_BR" ] || git checkout "$SAVED_BR" || {
      echo "ERROR: cannot resume on recorded branch $SAVED_BR"; exit 1; }
  else
    # First run — adopt-or-create.
    TARGET=$(bash "{plugin}/scripts/feature.sh" slice_base "$ARGUMENTS") || {
      echo "ERROR: cannot tell which branch #$ARGUMENTS ships into"; exit 1; }
    if [ -n "$CUR" ] && [ "$CUR" != "$DEFAULT" ] && [ "$CUR" != "$TARGET" ]; then
      # Adopt the current branch — but refuse a stale branch from another
      # issue (e.g. left on impl/42-* after shipping #42, now shipping #43).
      case "$CUR" in
        "impl/$ARGUMENTS"|"impl/$ARGUMENTS-"*) BR="$CUR" ;;  # our own — adopt
        impl/*|prd/*-integration) echo "ERROR: on $CUR — looks like another issue's branch; switch to $DEFAULT and re-run"; exit 1 ;;
        *) BR="$CUR" ;;                                      # user's own named branch — adopt
      esac
    else
      git fetch origin "$TARGET"
      SLUG=$(bash "{plugin}/scripts/forge.sh" issue_get title $ARGUMENTS | bash "{plugin}/scripts/branch-slug.sh")
      BR="impl/$ARGUMENTS-$SLUG"
      git checkout -b "$BR" "origin/$TARGET" || {
        echo "ERROR: branch creation failed (stale $BR from a prior run? delete or check it out, then re-run)"
        exit 1; }
    fi
    BASE_SHA=$(git rev-parse HEAD)
    jq --arg b "$BR" --arg s "$BASE_SHA" \
      '.branch=$b | .base_sha=$s' "$D/manifest.json" \
      > "$D/manifest.json.tmp" && mv "$D/manifest.json.tmp" "$D/manifest.json"
  fi
  ```

- [ ] **Resume detection** — find first `manifest.tasks[].status != "done"`.
  All done → run the cross-task seam reflection (Phase 1, end) and print its
  `Seams:` line, then go straight to [post-dispatch.md](post-dispatch.md).
  A later [batch](dispatch.md#batches) starts there.

---

## Phase 1 — Task Execution (Orchestrator Loop)

**Branch gate — HARD INVARIANT (before the first dispatch).** No task may be
dispatched while HEAD is on the default branch:

```bash
CUR=$(git branch --show-current)
DEFAULT=$(bash "{plugin}/scripts/forge.sh" default_branch)
BR=$(jq -r '.branch // ""' .stenswf/$ARGUMENTS/manifest.json)
[ -n "$BR" ] && [ "$CUR" = "$BR" ] && [ "$CUR" != "$DEFAULT" ] || {
  echo "ERROR: branch gate failed (on=$CUR expected=$BR default=$DEFAULT) — refusing to dispatch onto the default branch"
  exit 1; }
```

Do NOT recover a gate violation by retroactively branching off a dirty HEAD —
abort and let the user recover.

**Pre-dispatch behavior-change re-validation (per task).** Before
dispatching each task, re-fetch the issue body and re-evaluate the
AC tags against the classifier in
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder).
On disagreement with the manifest's `tasks[].acs[].behavior_change`:

- Update the manifest in place.
- Regenerate the per-task `BEHAVIOR FLAGS` block emitted by the
  dispatch tail (see [dispatch.md](dispatch.md)). Task fragment
  files on disk are NOT modified — the flags live only in the
  per-dispatch tail so the cached `stable-prefix.md` stays
  identical across all tasks.
- Log `behavior_change_override` with `<ac> <old>→<new> <reason>`
  as evidence, where `<old>` and `<new>` are each `behavior` or
  `structural`. Subagent reports use the same wire format — no
  translation. See [dispatch.md](dispatch.md).

Ship wins on conflict. Untagged ACs at this checkpoint are a
`contract_violation` — stop and surface to the user; do not silently
default.

**Migration-mode bias.** If the slice front-matter carries
`migration_mode`, re-evaluate with the fallback the
[classifier](../../references/behavior-change-signal.md#classifier)
sets for it.

Full dispatch loop, subagent prompt, verify steps, manifest update,
and Task Blocker template: [dispatch.md](dispatch.md).

Walk pending tasks in order (`T10`, `T20`, …); coordinated, per
[Batches](dispatch.md#batches). When all report `done`,
proceed to [post-dispatch.md](post-dispatch.md) for Phases 2–5
(refactor pass, review step, PR + CI + merge, archive).

**Cross-task seam reflection — before handoff to `post-dispatch.md`.**
Per-task `done` ≠ slice-level integration `done`. Each subagent
verified its own fragment in isolation; nobody verified the seams
between fragments. Pause and step back: are there contracts or
assumptions spanning two tasks that no single task owned? If yes,
file a follow-up task fragment and resume the orchestrator loop
instead of advancing (coordinated: at the [batch step](dispatch.md#batches)).

Print this required
[evidence line](../../references/reasoning-effects.md#evidence-line)
before the handoff to `post-dispatch.md`: `Seams: <n> tasks; unowned <n>`.
For example: `Seams: 4 tasks; unowned 1 (retry config T20↔T30 → T60)`.

---

## Feedback

Log friction throughout per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=ship` and `STENSWF_ISSUE=$ARGUMENTS`.
