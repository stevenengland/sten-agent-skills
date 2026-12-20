# Slice-mode — interactive per-suggestion apply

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

Work through `.stenswf/$ARGUMENTS/review/slice.md`.

## Step 0 — Freshness check

The review artifact carries a `<!-- reviewed-at: <SHA> diff-sha256:
<HASH> -->` trailer (see [../review/slice.md](../review/slice.md)
Output section). Refuse to apply against a working diff that no
longer matches the reviewed diff:

```bash
export STENSWF_SKILL=apply STENSWF_ISSUE=$ARGUMENTS
ART=".stenswf/$ARGUMENTS/review/slice.md"
REVIEWED_SHA=$(grep -oE 'reviewed-at: [0-9a-f]+' "$ART" | awk '{print $2}' | head -1)
REVIEWED_DIFF=$(grep -oE 'diff-sha256: [0-9a-f]+' "$ART" | awk '{print $2}' | head -1)

# Fall back to legacy reviews missing the trailer (one-time leniency).
if [ -z "$REVIEWED_SHA" ] || [ -z "$REVIEWED_DIFF" ]; then
  echo "warn: review artifact predates freshness stamp; proceeding without check" >&2
  bash "{plugin}/scripts/log-issue.sh" missing_artifact \
    "review/slice.md missing reviewed-at/diff-sha256 trailer" "$ART"
else
  CUR_SHA=$(git rev-parse HEAD)
  CUR_DIFF=$(git diff --staged | sha256sum | cut -d' ' -f1)
  if [ "$REVIEWED_DIFF" != "$CUR_DIFF" ]; then
    echo "review/slice.md is stale (reviewed at $REVIEWED_SHA / $REVIEWED_DIFF; current $CUR_SHA / $CUR_DIFF)" >&2
    echo "Re-run /stenswf:review $ARGUMENTS before applying." >&2
    bash "{plugin}/scripts/log-issue.sh" contract_violation \
      "slice review artifact stale" "reviewed=$REVIEWED_DIFF current=$CUR_DIFF"
    exit 1
  fi
fi
```

## YOLO Mode

If the user says **YOLO**:

- Skip interactive questions.
- Run Phase 1 without its approval prompts — self-approve safe, non-rollback
  remedies and still persist every disposition. A rollback keeps its explicit
  approval (PARK when unattended).
- Show a brief summary:

  Implementing:
  - #N: one-line reason

  Skipped:
  - #K: one-line reason

## Phase 1 — Evaluation

For each numbered suggestion:

1. Validate independently per
   [../../references/review-finding-validation.md](../../references/review-finding-validation.md).
2. For a confirmed diagnosis with a safe remedy, show the evidence and ask
   whether to apply the fix, naming the fix in the question itself:
   _"Suggestion #N: <the fix, in plain words>. Apply it?"_ — YOLO self-approves
   unless it is classified `Rollback: yes`, which always goes through the
   shared approval gate.
   **[Coordinated](../../references/coordination.md):** `Kind: approval`, `Tier: coordinator`; a rollback is `Tier: human`.
3. Persist the disposition in `apply-state.json` under `entries.S<n>`.
   **Resume-safe write:** never overwrite an entry already in
   `applied` or `skipped` state (the resume contract from
   [SKILL.md](SKILL.md)):

   ```bash
   N=<suggestion number>
   export STENSWF_SKILL=apply STENSWF_ISSUE=$ARGUMENTS
   ID="S$N"
   STATUS="approved"   # or "skipped" with a reason
   REASON=""           # verification/decline reason when skipped
   STATE=".stenswf/$ARGUMENTS/apply-state.json"
   CUR=$(jq -r --arg id "$ID" '.entries[$id].status // "missing"' "$STATE")
   case "$CUR" in
     applied|skipped)
       echo "refusing to overwrite $ID (status=$CUR); inspect $STATE manually" >&2
       bash "{plugin}/scripts/log-issue.sh" contract_violation \
         "apply-state overwrite refused for $ID" "current=$CUR target=$STATUS"
       exit 1
       ;;
     missing)
       echo "$ID not found in $STATE (init step skipped?)" >&2
       exit 1
       ;;
   esac
   jq --arg id "$ID" --arg status "$STATUS" --arg reason "$REASON" \
     '.entries[$id] = {
       "status":$status,
       "commit_sha":null,
       "reason":(if $status == "skipped" then $reason else null end)
     }' \
     "$STATE" > /tmp/as.json && mv /tmp/as.json "$STATE"
   ```

   Use `status: "skipped"` with a `reason` for declined, rejected,
   inconclusive or below-severity-floor suggestions.

Do not implement anything during this phase.

## Phase 2 — Implementation

Load `tdd`, `clean-code`, `lint-escape` before any edits.

Implement all approved suggestions in a single pass.

- Before editing, classify each approved finding by the contract it
  affects, using the
  [classifier](../../references/behavior-change-signal.md#heuristic-ladder),
  independent of the original AC tags. A finding can change a
  guarantee no AC names.
- Behavioral finding → follow `tdd` RED-first until
  [Behavioral completion](../../references/behavior-change-signal.md#behavioral-completion).
- Otherwise meet
  [Structural completion](../../references/behavior-change-signal.md#structural-completion).
- Authorization, not the tag, decides escalation. A fix that restores
  an already-intended guarantee (one the issue, its PRD, an AC or a
  recorded decision states) proceeds RED-first even when no AC
  names it. One that adds or alters a guarantee outside the approved
  scope is a heavy decision per
  [../../references/decision-escalation.md](../../references/decision-escalation.md),
  in YOLO too, unless the user already explicitly approved that
  specific contract change.
- Apply `clean-code`.
- Keep changes focused.
- **Ponytail guard (anti-balloon).** Before applying a suggestion,
  check it does not grow into an unrequested abstraction — prefer the
  one-line / stdlib / native form per
  [../../references/ponytail-pass.md](../../references/ponytail-pass.md).
  Apply the suggestion's intent, not a heavier version of it.
- **Local-ID hygiene.** Never write `S<n>`/`AC<n>`/`F<n>`/`D<n>` codes into
  source, comments, test names, or commit subjects — describe the change in
  plain language. See
  [../../references/local-id-hygiene.md](../../references/local-id-hygiene.md).

If the review artifact contains an AC coverage matrix, any approved
`not covered` / `partially covered` row must be addressed. Re-check
the matrix after; if still uncovered, stop and report. Log
`contract_violation`.

If an applied suggestion contradicts an active entry in
`.stenswf/$ARGUMENTS/decisions.md`, overriding that recorded decision is a
**heavy decision** — ASK the user (alternatives + recommendation) when
available, PARK when unattended, per
[../../references/decision-escalation.md](../../references/decision-escalation.md).
On sign-off, append a superseding entry (same category, source `apply`) and
strikethrough the old header per
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).

## Phase 3 — Wrap-up (Slice-mode)

- Add a brief issue comment reflecting what changed and why
  (referencing suggestion numbers). Comment, not issue-body edit: the
  body is hashed whole into `manifest.json:concept_sha256`, so editing
  it makes every later `ship` / `plan --resume` / `review` / `apply`
  raise a false drift prompt.
- Ask the user to confirm the final review is complete.
  **[Coordinated](../../references/coordination.md):** `Kind: confirm`, `Tier: coordinator`.
- After confirmation: craft a **single conventional commit** for the
  review-fix delivery (does NOT squash prior `ship`/`ship-light`
  commits — this is one additional commit on top). Stage, check and
  commit per the
  [delivery checkpoint](../../references/pr-ci-merge.md#delivery-checkpoint),
  which establishes its own base, so a fresh session works too:

  ```bash
  git add <every intended path, new files included>
  DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
  git commit -m "<type>(<scope>): <imperative summary, ≤72 chars>" \
             -m "$(printf 'Refs: #%s\n%s' "$ARGUMENTS" "$DEC")"
  ```

  `apply` slice-mode allowed types per
  [../../references/conventional-commits.md](../../references/conventional-commits.md):
  `feat|fix|refactor|perf|docs|test|chore|build|ci|style|revert`.

  Commit **after** the Phase 2 anchor writes, so this commit carries the
  superseding entry — the trailer names what it retired
  (`supersedes #$ARGUMENTS/D<n>`), while the commit that introduced the
  original keeps its own trailer. The log is a journal of what was believed
  when, not a current-state view; that is what the two upserts below are for.

- **Refresh the published decisions.** This mode is what strikes entries
  through (Phase 2 override), so a block published at PR-create time now
  contradicts the code that shipped. Re-render it — the upsert replaces
  the existing block in place and preserves everything around it:

  ```bash
  RUN=<run ID, empty when uncoordinated>
  source "{plugin}/scripts/pr-threads.sh"
  # No-arg resolve_pr = the current branch's PR, which is where slice-mode
  # already is. Never pass $ARGUMENTS: resolve_pr returns a numeric argument
  # verbatim, so it would silently address the PR whose number happens to
  # equal the issue number.
  PR=$(resolve_pr) || PR=""
  # effects: coordination.md#intake
  [ -n "$PR" ] && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_pr "$ARGUMENTS" "$PR"
  bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
  ```

  Both upserts replace their existing block in place, so the superseded
  entry disappears from the PR body and the issue comment rather than
  standing next to its replacement. No PR (slice shipped without one) →
  the comment is the only surface. A
  [PRD-scope](../../references/pr-ci-merge.md#prd-scope) PR has no
  decisions block: `publish_pr` leaves it untouched and says so, and the
  comment is again the only surface.
- Push the branch and close the issue, unless a deferred CI-only check
  is still unconfirmed per the
  [CI loop](../../references/pr-ci-merge.md#ci-loop): then leave the
  issue open and report the check as outstanding. No labels applied.

Emit the feedback-log boundary ping.
