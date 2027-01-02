# ship — Phase 1 dispatch loop

**Ceremony invariant (TDD-as-lens).** This phase MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Walk pending tasks in order (`T10`, `T20`, …). `BASE_SHA` and the
current-task tracker are the orchestrator's state.

## 1a. Delegate to a subagent

Each dispatch pastes `stable-prefix.md` **verbatim** as the prompt head
(prompt caching hits on dispatches 2..N; the one prompt not handed over as a
file, per [paths](../../references/paths.md#subagents-and-coordinated-briefs)), then task-specific tail, and
starts at `standard/high` per
[subagent-tiers.md](../../references/subagent-tiers.md). Unless coordinated (below), each task is
dispatched; only when that reference finds no eligible pair for a task (over
the rails) does the orchestrator work that one task in its own session per
[Inline execution](#inline-execution), since
the orchestrator is a judgment role — it resolves the decisions task
subagents bubble up per decision-escalation. The tail carries the per-task BEHAVIOR FLAGS block — derived from the
manifest's `tasks[].acs[].behavior_change` mirror per
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).
The flags are per-task (NOT in `stable-prefix.md`) so the cached prefix
stays identical across all tasks; only the tail varies.

**[Coordinated](../../references/coordination.md):** never dispatch a task; work each one per [Inline execution](#inline-execution).

**Compute the decision trailers here, in the orchestrator**, and paste the
result into the tail: if the call failed inside the subagent, the commit
would still succeed with a bare `Refs:` and nobody would notice.

```bash
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
REFS="Refs: #$ARGUMENTS T<id>"   # idLabels=false drops the task id
[ "$(bash "{plugin}/scripts/config.sh" idLabels)" = false ] && REFS="Refs: #$ARGUMENTS"
printf '%s\n%s\n' "$REFS" "$DEC"
```

Recompute per dispatch — task N+1 must not repeat what task N's commit
already recorded, and the script derives that from the log the previous
subagent just wrote to.

[Structural completion](../../references/behavior-change-signal.md#structural-completion)
is static, so it lives in `stable-prefix.md` (see
[plan-artifact-schemas.md](../../references/plan-artifact-schemas.md#stable-prefixmd)).
A prefix generated before that change lacks the `STRUCTURAL COMPLETION`
block. For such a plan only, compute the block once, before the first
dispatch, and paste the same text into every tail:

```bash
D=.stenswf/$ARGUMENTS
grep -q '^STRUCTURAL COMPLETION' "$D/stable-prefix.md" || (
  source "{plugin}/scripts/extractors.sh"
  extract_section 'Structural completion' "{plugin}/references/behavior-change-signal.md"
  extract_section 'Coverage invariant'    "{plugin}/references/behavior-change-signal.md")
```

A prefix generated before the [DRIFT RULE](../../references/drift-check.md#code-drift)
lacks it too, and its house rules still say to pause on any conflict with
the codebase. Compute it the same way:

```bash
D=.stenswf/$ARGUMENTS
grep -q '^DRIFT RULE' "$D/stable-prefix.md" || (
  source "{plugin}/scripts/extractors.sh"
  extract_section 'Code drift' "{plugin}/references/drift-check.md")
```

```
$(cat .stenswf/$ARGUMENTS/stable-prefix.md)

ISSUE: #$ARGUMENTS
TASK_ID: T<id>
TASK_FILE: .stenswf/$ARGUMENTS/tasks/T<id>.md

--- BEHAVIOR FLAGS ---
BEHAVIOR_CHANGE_ACS: <space-separated AC ids whose tag is (behavior)>
STRUCTURAL_ACS:      <space-separated AC ids whose tag is (structural)>
RULE: For each (behavior) AC, load tdd and follow RED-first; it is
      done only per behavior-change-signal.md#behavioral-completion.
      For each (structural) AC, skip RED; meet STRUCTURAL
      COMPLETION.
LOCAL-ID RULE: Never write AC<n>/F<n>/D<n> codes into source, comments,
      test names, or the commit subject — they are local-only and
      unresolvable to a later reader. Describe the behavior in plain
      language. Codes are allowed only in commit trailers (Refs:, etc.).
TEST SCOPE: Run only the affected tests (those that cover this task's
      change) and the validators for the files you changed. Never run
      the full suite, even where the fragment's Verify line names it: the orchestrator
      runs it once, at the clean-tree gate before the push.
--- STRUCTURAL COMPLETION ---
<the structural-completion block printed above, verbatim; omit this whole section when
 the prefix already carries it>
--- DRIFT RULE ---
It overrides a house rule to pause on any conflict with the codebase.
<the code-drift block printed above, verbatim; omit this whole section when
 the prefix already carries it>
--- COMMIT TRAILERS ---
<the decision trailers printed above, verbatim; omit this whole section when empty>

RE-VALIDATE: Before any test or implementation edit, re-evaluate AC
      tags against the Done-when text and the files you have read. The current
      tag for each AC is derivable from the lists above
      (BEHAVIOR_CHANGE_ACS → `behavior`, STRUCTURAL_ACS →
      `structural`). If you disagree with the manifest, emit one
        BEHAVIOR_CHANGE_OVERRIDE: <ac> <old>→<new> <one-sentence reason>
      line per disagreement at the END of the success report (after
      `tests:`), where <old> and <new> are each `behavior` or
      `structural`; a downgrade stops first, per the LIVE TAG RULE.
      The orchestrator merges each override into the manifest. Omit
      entirely when no overrides fire.

LIVE TAG RULE: The live per-AC tag always governs execution,
      regardless of where it changed (the orchestrator's re-tag before
      this dispatch, or your RE-VALIDATE). Adapt stale fragments:
      behavior → RED–GREEN–REFACTOR; structural → implement directly
      and meet STRUCTURAL COMPLETION. Supply missing steps and checks
      before editing. Adapt the fragment's Files list and `git add`
      paths too (drop a test path you no longer write; add one you now
      write). The commit type describes the actual change, not the tag
      (a behavioral CI change stays `ci:`); where the `commit`
      attribute no longer fits, your adapted subject overrides it.
      Trailers stay as given. Your own re-tag: structural → behavior,
      upgrade at once, go RED-first and report the override. Never
      downgrade silently: for behavior → structural, edit nothing for
      that AC; stop with DECISION_NEEDED whose Decision is the
      BEHAVIOR_CHANGE_OVERRIDE line, so the orchestrator reclassifies
      before you edit. Only its re-tag drops RED.

FETCH YOUR TASK FRAGMENT (do this first):

  cat .stenswf/$ARGUMENTS/tasks/T<id>.md

Execute the extracted task block as written, adapted per the LIVE TAG
RULE and the DRIFT RULE: the live tag where a fragment's steps disagree
with it, the code at HEAD where the fragment's anchors moved. It is
fully self-contained: test cases, paths, commands, Done-when, commit
message.

At the end, commit with a `$REFS` trailer (full
commit-message spec at
[../../references/conventional-commits.md](../../references/conventional-commits.md)):

  git add <paths from Files>
  git commit -m "<commit attribute, or its LIVE TAG RULE adaptation>" -m "$REFS"

If your prompt carried a COMMIT TRAILERS section, append those lines to
the SAME paragraph as `Refs:` — no blank line between them, or `Refs:`
stops being a trailer. Write them verbatim; do not invent, renumber, or
reword them.

REPORT FORMAT — silent on success, loud on failure.

On success (3 fixed lines + 0..N optional override, adapted and
recovered lines, no other output):

  TASK_REPORT T<id> DONE <sha>
  files: <space-separated list>
  tests: <N passed>[; deferred: <CI-only check> ...]
  BEHAVIOR_CHANGE_OVERRIDE: <ac> <old>→<new> <one-sentence reason>
  BEHAVIOR_CHANGE_OVERRIDE: <ac> <old>→<new> <one-sentence reason>
  adapted: <one line>
  recovered: <ac> <test> fails at <sha>^, passes at HEAD
  pending: <check> — needs <what it needs>

Name an applicable check that runs only in CI as `deferred:` on the
tests line, never as passed, and a check you cannot run at all (on a device,
by hand) on a `pending:` line of its own. Emit one `BEHAVIOR_CHANGE_OVERRIDE` line
per AC where re-evaluation disagreed with the manifest's tag, and one
`adapted:` line per DRIFT RULE adaptation. Omit both when none fire —
the 3 fixed lines remain the silent-success default. When the base
already delivered the task, `<sha>` is that commit, `files:` lists only
a recovery test you added, and one `recovered:` line per `(behavior)`
AC shows its Missed-RED recovery.

On failure (BLOCKED) use the verbose form:

  TASK_REPORT T<id> BLOCKED
  ─────────────────────────────────────────────
  Task:         T<id> <task name>
  Commands run: <list each with exit code>
  Tests:        <final test run output summary>
  Error:        <exact error message or conflict>
  Suggested resolution:
    A) <concrete fix>
    B) <alternative>
  ─────────────────────────────────────────────

On a HEAVY decision (one-way door, no tiebreaker, a contract/behavior change
not already pinned by the task ACs, plan, or an active decision, or an
architectural choice the task fragment did not pin) do NOT guess and do
NOT decide. Stop before committing the affected change and emit:

  TASK_REPORT T<id> DECISION_NEEDED
  ─────────────────────────────────────────────
  Decision:       <one sentence>
  Context:        <in plain words: goal, current behavior, relevant evidence
                  or earlier decision, what remains unknown and why it matters>
  Reversible:     yes | no
  Alternatives:
    A) <option> — <one-line trade-off>
    B) <option> — <one-line trade-off>
  Recommendation: <A|B> — <one-line rationale>
  ─────────────────────────────────────────────

DECISION_NEEDED is NOT a failure (unlike BLOCKED) — it is a healthy stop at a
fork the orchestrator must resolve with the user.
```

Never tell the subagent to "read the plan" in prose. The explicit `cat`
above is the only way it should touch the plan.

## Inline execution

When the orchestrator works a task in its own session, it takes the tail it
would have dispatched as its own instructions: the BEHAVIOR FLAGS,
RE-VALIDATE, the LIVE TAG RULE, the DRIFT RULE, the task fragment, and the commit with `Refs:` and the
COMMIT TRAILERS. It writes the same `TASK_REPORT` for itself — including any
`DECISION_NEEDED` stop — and runs 1b and 1c on it unchanged. After an ASK is
answered, it resumes inline with the chosen alternative; it re-dispatches only
when an eligible worker now exists.

## Batches

[Coordinated](../../references/coordination.md) only. A worker works at most
`$BATCH` tasks ([batch size](SKILL.md#prerequisites)), a replacement worker
included, so none runs out of context on a long plan. The manifest is the
only record of progress. `WORKED` counts the tasks this worker has committed,
0 at the start. Run the batch step before each task, and again when the
cross-task seam reflection adds one:

```bash
RUN=<run ID> BATCH=<the batch size it printed> WORKED=<tasks this worker committed>
M=.stenswf/$ARGUMENTS/manifest.json
while :; do
  NEXT=$(jq -er 'first(.tasks[] | select(.status != "done") | .id) // ""' "$M") \
    || { echo "BLOCKED: cannot read $M"; exit 1; }
  [ -n "$NEXT" ] || { echo "all tasks done"; exit 0; }
  if [ "$WORKED" -ge "$BATCH" ]; then
    bash "{plugin}/scripts/run-record.sh" run_close "$RUN" >/dev/null \
      || { echo "BLOCKED: run_close refused run $RUN"; exit 1; }
    printf 'BATCH_DONE %s\nNEXT_STEP: /stenswf:ship %s\n' "$NEXT" "$ARGUMENTS"; exit 0
  fi
  # A worker that died between a task's commit and its manifest update left
  # a pending task with a commit: take it as done rather than repeat it. A
  # blocked task is worked again. With idLabels=false the trailer names no
  # task, so after such a crash one task may be worked twice; none is lost.
  [ "$(jq -r --arg id "$NEXT" '.tasks[] | select(.id==$id) | .status' "$M")" = pending ] \
    || { echo "TASK $NEXT"; exit 0; }
  SHAS=$(git log --format=%H --grep="^Refs: #$ARGUMENTS $NEXT\$" "$(jq -r .base_sha "$M")..HEAD") \
    || { echo "BLOCKED: cannot read the commits of #$ARGUMENTS"; exit 1; }
  case $(grep -c . <<<"$SHAS") in
    0) echo "TASK $NEXT"; exit 0 ;;
    1) jq --arg id "$NEXT" --arg sha "$SHAS" '(.tasks[] | select(.id==$id)) |= (.status="done" | .sha=$sha)' \
         "$M" > "$M.tmp" && mv "$M.tmp" "$M" || { echo "BLOCKED: cannot update $M"; exit 1; } ;;
    *) echo "BLOCKED: $NEXT has several commits:" $SHAS; exit 1 ;;
  esac
done
```

It prints one of:

- `TASK <id>` — work that task per [Inline execution](#inline-execution),
  through [1c](#1c-update-manifest); add one to `WORKED`.
- `all tasks done` — only after a manifest read that shows none pending.
  This is the last batch: go on to the cross-task seam reflection, then the
  post-task steps ([post-dispatch.md](post-dispatch.md)) with the delivery
  checkpoint and the PR step.
- `BATCH_DONE <next-task-id>` and its `NEXT_STEP` — the worker's
  [final lines](../../references/coordination.md#next_step): end the turn with them.
- `BLOCKED: <reason>` — end the turn with it.

## 1b. Verify the subagent report

- [ ] First line is one of `TASK_REPORT T<id> DONE <sha>`,
  `TASK_REPORT T<id> BLOCKED`, or `TASK_REPORT T<id> DECISION_NEEDED`.
- [ ] **On `DONE`** — a commit was made and the reported SHA matches `HEAD_SHA`:

  ```bash
  BASE_SHA=<HEAD before this task>
  TASK_SHA=
  HEAD_SHA=$(git rev-parse HEAD)
  [ "$HEAD_SHA" != "$BASE_SHA" ] && TASK_SHA=$HEAD_SHA || { echo "FAIL — no commit"; }
  echo "TASK_SHA=$TASK_SHA HEAD_SHA=$HEAD_SHA"
  ```

- [ ] **On `DONE` already on the base** — the report carries an
  `adapted: already on the base in <sha>` line (per the
  [DRIFT RULE](../../references/drift-check.md#code-drift)). Run this
  block instead of the one above, with the reported SHA in `REPORTED`
  and the report in `REPORT`. Accept it only when the reported SHA was
  on the base at dispatch, HEAD moved only by the worker's own commits
  (a recovery test), and each `(behavior)` AC has a `recovered:` line
  ([Missed-RED recovery](../../references/behavior-change-signal.md#missed-red-recovery)):

  ```bash
  D=.stenswf/$ARGUMENTS BASE_SHA=<HEAD before this task> REPORTED=<the reported SHA>
  REPORT=$(cat <<'END_REPORT'
  <the task report, verbatim>
  END_REPORT
  )
  TASK_SHA=
  if git merge-base --is-ancestor "$REPORTED" "$BASE_SHA" 2>/dev/null \
     && git merge-base --is-ancestor "$BASE_SHA" HEAD 2>/dev/null; then
    TASK_SHA=$REPORTED
  else
    echo "FAIL — $REPORTED is not on the base, or HEAD left it"
  fi
  for AC in $(jq -r '.tasks[] | select(.id=="T<id>") | .acs[] | select(.behavior_change) | .id' "$D/manifest.json"); do
    grep -q "^recovered: $AC " <<<"$REPORT" || { echo "FAIL — no recovery evidence for $AC"; TASK_SHA=; }
  done
  while IFS= read -r F; do
    [ -n "$F" ] || continue
    awk -v f="$F" '$1 == "recovered:" && ($3 == f || index($3, f "::") == 1) { hit = 1 } END { exit !hit }' <<<"$REPORT" \
      || { echo "FAIL — $F changed since dispatch but is no recovery test"; TASK_SHA=; }
  done < <(git log -m --format= --name-only "$BASE_SHA..HEAD" 2>/dev/null | sort -u)
  echo "TASK_SHA=$TASK_SHA"
  ```

  `<test>` in a `recovered:` line is the test file's path, optionally
  with `::<name>`. Every file any commit since dispatch touched must be
  one of them, so only recovery tests move HEAD; a change reverted later
  still counts, and so does a merge commit's own change. Check that each `recovered:`
  line names a real test and the reported SHA. A worker that stops before 1c leaves the task pending; the next
  one reaches the same result.
- [ ] Collect the report's `adapted:` lines, joined with `; `, into
  `ADAPTED` (empty when none).
- [ ] Record each `pending:` line of the report as a
  [pending check](../../references/behavior-change-signal.md#a-check-still-to-be-run).
- [ ] On `BLOCKED`, or with no `TASK_SHA`: post `TASK_BLOCKER` (template
  below) and stop. Log `tool_failure`.
- [ ] On `DECISION_NEEDED`: the subagent hit a heavy fork (no commit
  expected). Before asking or parking, get missing background or evidence
  from the worker. Resume it if possible, else re-dispatch for that
  information. Route per
  [../../references/decision-escalation.md](../../references/decision-escalation.md):
  **available** → ASK the user with the reported alternatives + recommendation,
  worded from `Context:` per
  [../../references/owner-questions.md](../../references/owner-questions.md).
  Then re-dispatch the task with the chosen alternative appended to the tail
  (or resume inline when no worker is eligible, per
  [Inline execution](#inline-execution)),
  and record the choice as a `decision` anchor (source `ship`). **unattended**
  → PARK per
  [PARK step 1](../../references/decision-escalation.md#park--heavy-decision-no-answer-obtainable)
  (a comment on the PR, or on the issue if no PR exists yet) + a pending
  `parked` anchor in `decisions.md`, and stop with `PARKED: <decision>`.
  A Decision that is a `BEHAVIOR_CHANGE_OVERRIDE` downgrade is a tag
  question, not a user question: the orchestrator settles it with the
  [classifier](../../references/behavior-change-signal.md#classifier),
  unclear tags included, applies any change per the override check
  below, then re-dispatches.
- [ ] **Behavior-change override.** Scan the report tail for
  `BEHAVIOR_CHANGE_OVERRIDE: <ac> <old>→<new> <reason>` lines, where
  `<old>` and `<new>` are each `behavior` or `structural`. For each:
  verify `<old>` matches the manifest's current
  `tasks[].acs[].behavior_change` for `<ac>` (treat `behavior` as
  `true`, `structural` as `false`); on mismatch, log
  `contract_violation` and stop. Otherwise update the manifest's
  per-AC `behavior_change` to `<new>`, recompute the per-task
  `behavior_change` aggregate (`any(acs.behavior_change)`), and log
  `behavior_change_override` with evidence verbatim:
  `<ac> <old>→<new> <reason>` (the wire format is the canonical
  format — no translation).
- [ ] `BASE_SHA = HEAD_SHA` (loop-tail bookkeeping; the original slice
  base is already persisted in `manifest.json:.base_sha` for Phase 2).

## 1c. Update manifest

```bash
D=.stenswf/$ARGUMENTS TASK_SHA=<the SHA 1b accepted>
ADAPTED=$(cat <<'END_ADAPTED'
<ADAPTED from 1b, empty when none>
END_ADAPTED
)
jq --arg id "T<id>" --arg sha "$TASK_SHA" --arg adapted "${ADAPTED:-}" \
  '(.tasks[] | select(.id==$id)) |= (.status="done" | .sha=$sha
     | if $adapted != "" then .adapted=$adapted else . end)' \
  "$D/manifest.json" > "$D/manifest.json.tmp" \
  && mv "$D/manifest.json.tmp" "$D/manifest.json"
```

## Task Blocker Template

On `BLOCKED`: post as issue comment, set task status to `"blocked"` in
manifest, log `tool_failure`, stop:

```
TASK_BLOCKER
─────────────────────────────────────────────
Task:      T<id> <task name>
BASE_SHA:  <SHA before dispatch>
HEAD_SHA:  <SHA after subagent returned>
Committed: YES | NO
Error:     <paste from subagent's verbose TASK_REPORT>
Options:
  A) <concrete resolution — file, line, change>
  B) <alternative>
─────────────────────────────────────────────
```

If the user's `BLOCKED` override materially differs from the task's
`Done when`, append one `decision` entry to `decisions.md` (source
`ship`, refs include task id + paths). Routine BLOCKED-then-fix → no
entry.
