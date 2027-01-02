# PRD-mode — cleanup PR from capstone findings

A bug brief whose `capstone_due` says `yes` is applied here too, as the
PRD, and closed like one.

**Ceremony invariant (TDD-as-lens).** This mode MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

## In apply-loop

Driven by `apply-loop`, PRD mode fixes on the PR branch and opens
no `prd/<N>-cleanup` branch or PR. Skip Step 0, the zero-findings
short-circuit, Phase 1's axis grouping and its "Proceed?" gate (each thread
is fixed and committed on its own; a rollback still needs its approval, per
`apply-loop`), Phase 2's branch step and Phase 3; findings come from the PR
threads, and `apply-loop` pushes. The parent PRD body is
`/tmp/al-prd-$PR.md`. Every other rule holds.

## Step 0 — Strict gating (mirrors review/prd.md)

Refuse to run on a PRD with a
[feature branch](../../references/pr-ci-merge.md#feature-branch), which ends in
its final PR:

```bash
F=$(bash "{plugin}/scripts/feature.sh" feature_branch "$ARGUMENTS") || exit 1
[ -z "$F" ] || { echo "BLOCKED: #$ARGUMENTS ships into $F; /stenswf:coordinate $ARGUMENTS delivers it by its final PR"; exit 1; }
```

Refuse to run while any slice of this PRD is still open. The capstone
review already enforces this gate, but `apply` may be invoked directly
on an old PRD whose children have since drifted back to open
(reverted, reopened, or new follow-up slices linked to the same PRD):

```bash
OPEN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" open) || exit 1
if [ -n "$OPEN" ]; then
  echo "PRD-apply blocked: slices still open: $(printf '#%s ' $OPEN)" >&2
  echo "Ship them first or close abandoned ones as not planned" >&2
  exit 1
fi
```

Its slices are its sub-issues and the slices its manifest lists, as the
driver counts them ([delivery](../../references/coordination-route.md#delivery)).

[Coordinated](../../references/coordination.md), end
`BLOCKED: PRD-apply blocked: slices still open (#A, #B, …)` instead.

## Short-circuit: zero findings

Parse `<counts>` from the XML:

```bash
awk '/<counts>/,/<\/counts>/' .stenswf/$ARGUMENTS/review/prd-review.xml
```

A `not covered` or `partially covered` matrix row is an implicit finding
(see Phase 1's coverage matrix), so it voids the short-circuit:

```bash
grep -qE '<row [^>]*status="(not|partially) covered"' .stenswf/$ARGUMENTS/review/prd-review.xml \
  && echo "coverage gaps: not a zero-findings review; go to Phase 1"
```

If all zero and that prints nothing, finalize without a branch or PR. First
check the review still covers what was delivered: for this PRD, from its
`prd_base_sha`, reviewed at a commit holding every merged slice PR. A slice
that merged after it makes it stale; then stop and close nothing:

```bash
export STENSWF_SKILL=apply STENSWF_ISSUE=$ARGUMENTS   # capstone_fresh reads each slice's HITL state, which can log
bash "{plugin}/scripts/delivery.sh" capstone_fresh "$ARGUMENTS" .stenswf/$ARGUMENTS/review/prd-review.xml \
  || { echo "capstone review is stale; re-run /stenswf:review $ARGUMENTS" >&2; exit 1; }
```

[Coordinated](../../references/coordination.md), a stale review ends
`BLOCKED: capstone review is stale; re-run /stenswf:review <PRD>`: the
driver reviews again on its next route.

1. Post `No cleanup needed — capstone review returned zero findings.` and
   close the PRD issue, both [effects](../../references/coordination.md#intake):
   ```bash
   RUN=<run ID, empty when uncoordinated>
   echo "No cleanup needed — capstone review returned zero findings." > /tmp/prd-$ARGUMENTS-clean.md
   bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "prd-$ARGUMENTS-clean" "$ARGUMENTS" /tmp/prd-$ARGUMENTS-clean.md >/dev/null \
     && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ARGUMENTS" completed >/dev/null \
     || { echo "PRD #$ARGUMENTS: the comment or the close failed; nothing archived" >&2; exit 1; }
   ```
   If either effect fails, stop here and archive nothing: the PRD state stays
   where it is, so a re-run finds it. Coordinated, end
   `BLOCKED: PRD #<N> comment or close failed; nothing archived`.
   Then close the request the PRD came from, when it names one (`request_ref`):
   ```bash
   RUN=<run ID, empty when uncoordinated>
   source "{plugin}/scripts/extractors.sh"
   REQ=$(get_fm request_ref ".stenswf/$ARGUMENTS/concept.md")
   if [ -n "$REQ" ]; then
     echo "Delivered by PRD #$ARGUMENTS." > /tmp/prd-$ARGUMENTS-request.md
     bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "prd-$ARGUMENTS-request" "$REQ" /tmp/prd-$ARGUMENTS-request.md >/dev/null \
       && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$REQ" completed >/dev/null
   fi
   ```
2. Archive, only once both effects succeeded, by
   [name](../../references/pr-ci-merge.md#archive):
   ```bash
   bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
   ```
   On failure, relay the script's stderr; the PRD stays closed and
   commented.
3. Tell the user no cleanup PR was opened; coordinated, see the
   [coordinated end](#coordinated-end).

## Phase 1 — Extract and group findings

Per axis:

```bash
for axis in alignment scope architectural-coherence test-strategy ops-readiness; do
  awk "/<axis name=\"$axis\">/,/<\/axis>/" \
    .stenswf/$ARGUMENTS/review/prd-review.xml
done
```

Parse each `<finding>`: id, severity, class, axis, what, why, evidence,
proof. `<unverified>` elements are not findings; `apply` lists them first
(see [SKILL.md](SKILL.md)).

**Validate before grouping.** For every explicit or implicit finding, follow
[../../references/review-finding-validation.md](../../references/review-finding-validation.md).
Record rejected, inconclusive or below-severity-floor diagnoses as skipped with their evidence; stop
with `FINDING_BLOCKER` when a confirmed diagnosis has no safe remedy.

**Coverage matrix.** `<coverage-matrix>` rows with
`status="not covered"` or `status="partially covered"` are first-class
findings even without matching `<finding>` elements. Treat as implicit
findings with ID `USn`, group under `alignment`. After implementation,
re-read PRD user stories/ACs and confirm coverage; if any remain
`not covered`, stop and report. Log `contract_violation`.

**Group by axis.** Each axis with ≥1 confirmed finding → one commit.
Sub-commits OK for disjoint areas within an axis.

Present the grouping (skipped in YOLO):

> I'll produce <N> themed commits:
> - alignment: F1, F2 (2 findings)
> - architectural-coherence: F5, F6, F7 (3 findings)
> - test-strategy: F9 (1 finding)
>
> Skipping: F3 (diagnosis rejected — evidence), F8 (already addressed).
> Proceed? (y/N)

This gate does not cover any finding classified `Rollback: yes` — each of
those needs its own approval per the shared contract, in YOLO too.
**[Coordinated](../../references/coordination.md):** `Kind: approval`, `Tier: coordinator`; each rollback's own
approval is `Tier: human`.

## Phase 2 — Branch and implement

```bash
DEFAULT=$(bash "{plugin}/scripts/forge.sh" default_branch)
git fetch origin "$DEFAULT"
git checkout -b "prd/$ARGUMENTS-cleanup" "origin/$DEFAULT"
```

For each approved axis group (severity order: critical → low):

1. Implement all findings. Load `tdd`, `clean-code`, `lint-escape`
   first. Before editing, classify each finding by the contract it
   affects, using the
   [classifier](../../references/behavior-change-signal.md#heuristic-ladder),
   independent of the original AC tags. Behavioral → follow `tdd`
   RED-first until
   [Behavioral completion](../../references/behavior-change-signal.md#behavioral-completion);
   otherwise meet
   [Structural completion](../../references/behavior-change-signal.md#structural-completion).
   A fix restoring an already-intended guarantee (one the PRD, a slice
   AC or a recorded decision states) proceeds RED-first;
   one adding or altering a guarantee outside the approved scope is a
   heavy decision per
   [../../references/decision-escalation.md](../../references/decision-escalation.md),
   in YOLO too, unless that
   specific contract change was already explicitly approved.
   `lint-escape` as required.
2. Pass the
   [before-commit checkpoint](../../references/behavior-change-signal.md#verification-checkpoints)
   before committing.
3. Commit:

   ```bash
   DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
   git commit -m "refactor(<axis-or-scope>): address <axis> findings from PRD #$ARGUMENTS" \
              -m "<one paragraph summary>" \
              -m "$(printf 'Addresses: F1, F2\nRefs: #%s\n%s' "$ARGUMENTS" "$DEC")"
   ```

   Types by axis: `test(...)`, `refactor(...)`, `fix(...)`,
   `chore(ops):`, `feat(ops):`.

   The trailers matter more here than anywhere else: the curated excerpt
   below keeps only entries whose `Refs:` carries a file path, so a PRD
   decision without one would otherwise reach neither the git tier nor
   `docs/stenswf/decisions/` — recorded nowhere in the repo at all.

   **Local-ID hygiene.** `F<n>` codes belong in the `Addresses:` trailer and
   the PR body only — never in the commit subject, source, comments, or test
   names. See
   [../../references/local-id-hygiene.md](../../references/local-id-hygiene.md).

4. Update `apply-state.json`. **Resume-safe write:** abort if the row
   was already `applied` or `skipped` (the resume contract from
   [SKILL.md](SKILL.md) forbids overwriting terminal states):

   ```bash
   export STENSWF_SKILL=apply STENSWF_ISSUE=$ARGUMENTS
   ID="F1"
   SHA=$(git rev-parse HEAD)
   STATE=".stenswf/$ARGUMENTS/apply-state.json"
   CUR=$(jq -r --arg id "$ID" '.entries[$id].status // "missing"' "$STATE")
   case "$CUR" in
     applied|skipped)
       echo "refusing to overwrite $ID (status=$CUR); inspect $STATE manually" >&2
       bash "{plugin}/scripts/log-issue.sh" contract_violation \
         "apply-state overwrite refused for $ID" "current=$CUR target=applied"
       exit 1
       ;;
     missing)
       echo "$ID not found in $STATE (init step skipped?)" >&2
       exit 1
       ;;
   esac
   jq --arg id "$ID" --arg sha "$SHA" \
     '.entries[$id] = {"status":"applied","commit_sha":$sha,"reason":null}' \
     "$STATE" > /tmp/as.json && mv /tmp/as.json "$STATE"
   ```

If any group cannot complete, post `FINDING_BLOCKER` on the PRD and
stop. Log `tool_failure`.

## Phase 3 — Ship the cleanup PR

Generate and confirm the decisions excerpt per
[decisions-excerpt.md](decisions-excerpt.md) (user chooses whether to
persist).

Then run the shared PR+CI+merge procedure with `CI_MAX_CYCLES=3` and
`WAIT_FOR_MERGE=yes`:
[../../references/pr-ci-merge.md](../../references/pr-ci-merge.md).
Its delivery checkpoint runs after the excerpt commit, so it covers that
commit too; it also confirms the deferred CI-only checks.

With these substitutions:

- **Issue number:** `$ARGUMENTS` (PRD).
- **Branch:** `prd/$ARGUMENTS-cleanup`.
- **PR title:** `fix(PRD): #$ARGUMENTS cleanup — capstone findings`.
- **PR body — built by `visual-pr`.** Write the evidence to
  `.stenswf/$ARGUMENTS/pr-evidence.md`, one line per finding, within the
  [PR body budget](../../references/pr-ci-merge.md#pr-body-budget):

  ```
  ## Findings addressed
  - F1 title
  - F2 title

  ## Findings skipped
  - F3 title: low severity, out of scope
  - F8 title: already addressed in slice #<N>
  ```

  A check this run cannot do goes in as a
  [pending check](../../references/behavior-change-signal.md#a-check-still-to-be-run).

  Then Load `visual-pr` in body-only mode with these inputs:

  - issue context: `.stenswf/$ARGUMENTS/concept.md`
  - base ref: `origin/$DEFAULT`
  - evidence: `.stenswf/$ARGUMENTS/pr-evidence.md`
  - closing line: `Closes #$ARGUMENTS (capstone cleanup).`
    When the PRD names the request it came from (`request_ref` in its
    front-matter), add the line `Closes #<request>` to `PR_BODY_FILE`
  - output: `.stenswf/$ARGUMENTS/pr-description.md`

  Its **Why the change** says the PR addresses the capstone findings from
  the local `<prd-review>`. Its links header names the curated decisions
  excerpt `docs/stenswf/decisions/prd-$ARGUMENTS.md` (committed as
  `docs(stenswf): curated decisions for PRD #$ARGUMENTS`). Point
  `PR_BODY_FILE` at the output and append the rendered decision block
  **before** the PR is created:

  ```bash
  PR_BODY_FILE=".stenswf/$ARGUMENTS/pr-description.md"
  bash "{plugin}/scripts/publish-decisions.sh" pr-body "$ARGUMENTS" >> "$PR_BODY_FILE"
  ```
- **After PR opened, post the capstone summary on the PR:**

  ```bash
  bash "{plugin}/scripts/capstone-summary.sh" post "$ARGUMENTS" <pr-num>
  ```

  The comment is for people on the PR; no step reads it back. It holds a
  counts line, one row per finding and coverage gap (ID, severity, title,
  `path:line`, disposition from `apply-state.json`) and a pointer to the
  local `prd-review.xml`, which stays the source of truth. Proofs stay
  local. Each field has a fixed budget, and the script checks the whole
  comment against the comment cap in `pr-body.sh` before it posts.
  Over the cap it splits the rows into numbered comments, `(1/N)` to
  `(N/N)`, each under the cap; the first keeps the counts. It posts them in
  order. If one fails, it stops and says how many it posted: name that in
  the closing message. A re-run posts every part again.

- **Before the merge wait**, once the CI loop is done, write the wrap-up
  comment to `/tmp/prd-<N>-wrapup.md`: the themed commits and the findings
  addressed, read from `apply-state.json`. A sweep may
  [archive the tree](../../references/pr-ci-merge.md#archive) during the
  wait. A coordinated run never waits: skip this and the next step.
- **On merge:** post that file, close the PRD, then archive its tree
  [by name](../../references/pr-ci-merge.md#archive), each only once the one
  before it succeeded. No labels. The named archive exits 0 when a sweep
  already took the tree.

  ```bash
  RUN=<run ID, empty when uncoordinated>
  bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "prd-$ARGUMENTS-wrapup" "$ARGUMENTS" /tmp/prd-$ARGUMENTS-wrapup.md >/dev/null \
    && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ARGUMENTS" completed >/dev/null \
    && bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
  ```

  The merge may have closed the PRD already; the close then only warns. On
  failure, relay the script's stderr.

## Idempotence

Re-running `apply` after a partial cleanup:

- `review` refreshes the `<prd-review>` — re-extract findings.
- `apply-state.json` already records `applied` / `skipped` — skip those.
- Branch may exist; rebase on current default and add commits for new
  findings. Do not amend prior cleanup commits.

## Coordinated end

[Coordinated](../../references/coordination.md), `apply` never waits for the
merge ([merge wait](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only)):
the driver hands the cleanup PR back. After `run_close "$RUN"` it ends:

- the cleanup PR open: `PR_OPENED <pr-url>`, then
  `NEXT_STEP: /stenswf:review-loop <pr-url>`;
- zero findings, the PRD closed with no PR:
  `DONE: #$ARGUMENTS closed — the capstone review found nothing`; when the
  archive failed, append `; ` and its stderr;
- the CI budget spent: `CI_BLOCKER <pr-url> <sha>`, per the
  [envelope](../../references/pr-ci-merge.md#envelope-when-dispatched-as-a-subagent).
