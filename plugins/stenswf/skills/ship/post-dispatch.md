# ship — Phases 2–5 (post-dispatch)

**Ceremony invariant (TDD-as-lens).** These phases MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Runs after Phase 1 reports `all done`; coordinated, in the last
[batch](dispatch.md#batches) only. All phases read
`manifest.json` as the source of truth for `base_sha`, task SHAs, and
PR state.

## Phase 2 — Refactor Pass (fresh session)

Runs in a **fresh session**, not the orchestrator parent. If your
harness cannot spawn one, `/clear` (or equivalent) and reload manually.
Either way, open the fresh session with: "Read `{plugin}/skills/ship/SKILL.md`
and run Phase 2 of its post-dispatch for #<N>.", `{plugin}` written out as
the absolute path: the fresh session has no skill loaded, and takes
`{plugin}` from that path.
**[Coordinated](../../references/coordination.md):** it runs inline in this session, the run's one git writer.

**Inputs:**

```bash
# Phase 1b mutates the orchestrator's BASE_SHA per task; the original
# slice base lives in the manifest. Always read it back here.
BASE_SHA=$(jq -r .base_sha .stenswf/$ARGUMENTS/manifest.json)
git diff "$BASE_SHA..HEAD" > /tmp/ship-$ARGUMENTS-refactor-diff.patch
wc -l /tmp/ship-$ARGUMENTS-refactor-diff.patch   # if huge, read ranged slices
cat .stenswf/$ARGUMENTS/file-structure.md
cat .stenswf/$ARGUMENTS/acceptance-criteria.md
```

Read those plus `CLAUDE.md` hard lines. Nothing else.

**Commit sequencing.** Slice commits stay atomic. Refactor pass is one
additional commit on top. Do not squash or amend.

Review every touched file against:

- `CLAUDE.md` hard constraints.
- Repo coding guidelines.
- `clean-code`, SOLID, DRY, KISS.

Focused refactor: eliminate TDD-introduced duplication, clarify naming
where beneficial. No new scope.

**Ponytail pass (subtractive).** Run the subtractive self-review over
the combined diff (`$BASE_SHA..HEAD`) per
[../../references/ponytail-pass.md](../../references/ponytail-pass.md).
This fresh session — not the implementer subagents — is the fresh lens
over their work. A contentious cut is a heavy decision: ASK when available,
PARK when unattended, per
[../../references/decision-escalation.md](../../references/decision-escalation.md).
Any test that breaks from a cut feeds the bad-test audit below — never
green-by-deletion. The reference owns the safe/contentious test and the
never-override precedence rule.

**Bad-test audit.** Classify each test that failed during this
refactor cycle per the
[bad-test audit](../../references/behavior-change-signal.md#bad-test-audit-refactor-time-diagnostic):
**legitimate** (the refactor changed observable behavior) → fix
whichever of code or test is wrong; **implementation-coupled** →
rewrite to the public interface or delete, with a one-line
justification appended to `decisions.md`. **No green-by-deletion.**

**Refactor commit.** Stage and commit per the
[before-commit checkpoint](../../references/behavior-change-signal.md#verification-checkpoints).
Apply `lint-escape` if needed. Phase 4's
[delivery checkpoint](../../references/pr-ci-merge.md#delivery-checkpoint)
checks the whole candidate before the push.

```bash
git add <every intended path, new files included>
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS") \
  || { echo "decision trailer failed for #$ARGUMENTS; nothing committed" >&2; exit 1; }
git commit -m "refactor(<scope>): post-implementation refactor for #$ARGUMENTS" \
           -m "$(printf 'Refs: #%s\n%s' "$ARGUMENTS" "$DEC")"
```

Mark the manifest only once the pass ran; a skipped pass stays pending.
`sha` is the commit that holds it: the refactor commit, or the HEAD it
reviewed when it changed nothing, with `REPORT` saying so in one line:

```bash
REPORT=$(cat <<'END_REPORT'
<the one-line report, empty when none>
END_REPORT
)
jq --arg sha "$(git rev-parse HEAD)" --arg r "${REPORT:-}" \
  '.refactor_pass |= (.status="done" | .sha=$sha | if $r == "" then . else .report=$r end)' \
  .stenswf/$ARGUMENTS/manifest.json > /tmp/m.json \
  && mv /tmp/m.json .stenswf/$ARGUMENTS/manifest.json
```

## Phase 3 — Review Step

If `.stenswf/$ARGUMENTS/review-step.md` is missing (entry path was
`plan-light → ship` rather than heavy `plan`), synthesise a minimal
one from the issue body's `Acceptance criteria` section and any
`plan-light.json` hints on disk:

```bash
export STENSWF_SKILL=ship STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
RS=".stenswf/$ARGUMENTS/review-step.md"
if [ ! -s "$RS" ]; then
  bash "{plugin}/scripts/forge.sh" issue_get body $ARGUMENTS > /tmp/slice-$ARGUMENTS.md
  {
    echo "<!-- synthesized by ship (plan-light pivot) -->"
    echo "# Review Step (synthesized)"
    echo
    echo "## Architectural Invariants"
    echo "_None declared (lite path)._"
    echo
    echo "## Recommended Regression Tests"
    extract_section 'Acceptance criteria' /tmp/slice-$ARGUMENTS.md \
      | sed -n 's/^- \[.\] /- /p'
    echo
    echo "## Self-report Checklist"
    echo "- [ ] Every \`(behavior)\` AC meets Behavioral completion (behavior-change-signal.md#behavioral-completion)."
    echo "- [ ] Every \`(structural)\` AC meets Structural completion (behavior-change-signal.md)."
    echo "- [ ] No new invariants introduced without Behavioral completion."
  } > "$RS"
  bash "{plugin}/scripts/log-issue.sh" missing_artifact \
    "review-step.md synthesised on plan-light pivot" "$RS"
fi
```

(See `extract_section` in
[../../references/extractors.md](../../references/extractors.md).)

Then work through `$RS`:

- **Architectural Invariants:** run the invariant test file. All pass.
- **Recommended Regression Tests:** confirm each exists, or note
  justified absence in PR body.
- **Self-report Checklist:** execute each item. Run affected tests only,
  even when an older checklist names the full suite.

Mark the manifest only once the pass ran; `sha` is the HEAD it reviewed and
`REPORT` names any justified absence:

```bash
REPORT=$(cat <<'END_REPORT'
<the justified absences, empty when none>
END_REPORT
)
jq --arg sha "$(git rev-parse HEAD)" --arg r "${REPORT:-}" \
  '.review_step |= (.status="done" | .sha=$sha | if $r == "" then . else .report=$r end)' \
  .stenswf/$ARGUMENTS/manifest.json > /tmp/m.json \
  && mv /tmp/m.json .stenswf/$ARGUMENTS/manifest.json
```

## Phase 4 — PR, CI Loop, Merge Wait

Run the shared PR+CI+merge procedure with `CI_MAX_CYCLES=3` and
`WAIT_FOR_MERGE=yes` (no wait in a
[coordinated](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only) run); name the files its
[clean-tree gate](../../references/pr-ci-merge.md#clean-tree-gate) restored
or moved in the final report. The CI loop runs per
[CI mode](../../references/pr-ci-merge.md#ci-mode). Full recipe:
[../../references/pr-ci-merge.md](../../references/pr-ci-merge.md).

With an open [PRD-scope](../../references/pr-ci-merge.md#prd-scope) PR
(`.pr` set in `T`), follow its open-PR order instead of the body and
decision-block steps below.

**Nothing to propose.** Without that PR, when every task is
already on the base and HEAD has no
commit over `origin/$TARGET`, open no PR. List the delivering commits,
one `T<id> — <sha>` line each, and end with
`BLOCKED: nothing to propose — #$ARGUMENTS is already on the base in <shas>; close it as completed`.
A driver hands that back with its reason
([terminal lines](../../references/coordination-route.md#terminal-lines)).

**PR body — built by `visual-pr`.** Write the evidence sections to
`.stenswf/$ARGUMENTS/pr-evidence.md`, omitting any that would be empty
(create the file even when all are; empty evidence is skipped). Keep it
within the [PR body budget](../../references/pr-ci-merge.md#pr-body-budget):
one line per item, and nothing that repeats the diff.

- `## Lint escapes` — one line per `lint-escape` action:
  `<rule> at <file>:<line> — <reason>`. No Before/After code.
- `## Review-step absences` — one line per justified Review-Step absence:
  `<test> — <why it is absent>`.
- `## Validation` — one line per [approved verification decision](../../references/behavior-change-signal.md#no-meaningful-automated-test):
  what was verified, how, and what stays uncertain.
- `## Already on the base` — one line per task with an
  `already on the base` note among its `adapted` notes, which 1b joined
  with `; `:

  ```bash
  jq -r '.tasks[] | select((.adapted // "") | test("(^|; )already on the base"))
    | "\(.id) — \(.sha)"' .stenswf/$ARGUMENTS/manifest.json
  ```

- `## Not run yet` — each [pending check](../../references/behavior-change-signal.md#a-check-still-to-be-run),
  added with the command there: the refactor pass and the review step may have
  made an earlier check stale.

Then Load `visual-pr` in body-only mode with these inputs:

- issue context: `.stenswf/$ARGUMENTS/concept.md`
- base ref: `origin/$TARGET` — the PR's target (`TARGET` is what `feature.sh slice_base` prints, as in pr-ci-merge.md), never the execution checkpoint in `manifest.json`
- evidence: `.stenswf/$ARGUMENTS/pr-evidence.md`
- closing line: `Closes #$ARGUMENTS`; in
  [PRD scope](../../references/pr-ci-merge.md#prd-scope) one per `.closes[]`
- output: `.stenswf/$ARGUMENTS/pr-description.md`; with an open PRD-scope PR,
  the region only ([refreshed](../../references/pr-ci-merge.md#push-and-open-pr) after the push)

visual-pr writes the one-sentence **Why the change**, **Special things to
note** and the **Change outline** (the change actually delivered) inside
its marker region and appends the evidence byte for byte. Point
`PR_BODY_FILE` at the output and append the rendered decision block
**before** the PR is created, so the PR carries it from its first render. In
[PRD scope](../../references/pr-ci-merge.md#prd-scope) (`T` set) nothing is
appended: a PRD-scope PR carries no decisions block.

```bash
PR_BODY_FILE=".stenswf/$ARGUMENTS/pr-description.md"
source "{plugin}/scripts/pr-threads.sh"
T=$(prd_scope "$ARGUMENTS") || exit 1
[ -n "$T" ] || bash "{plugin}/scripts/publish-decisions.sh" pr-body "$ARGUMENTS" >> "$PR_BODY_FILE"
```

The block is one line per decision this slice made; the PRD's decisions are
one count line. `.stenswf/` is gitignored and Phase 5 archives it, so the
full entries live on in the issue's decisions comment below and in the
commit trailers. Empty anchor → nothing appended. Never hand-write the
block or edit inside its `<!-- stenswf:decisions:… -->` markers.

## Phase 5 — Wrap-up + archive

Write a single wrap-up comment to `.stenswf/$ARGUMENTS/wrap-up.md`:

- Brief summary of approach.
- Task list by T-ID and commit SHA (from manifest).
- Any `lint-escape` actions taken.
- Any justified review-step absences.

Post it, then upsert the issue's **separate** decisions comment — the one
`plan` already posted, if it ran. Both are
[effects](../../references/coordination.md#intake):

```bash
RUN=<run ID, empty when uncoordinated>
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "wrap-up-$ARGUMENTS" "$ARGUMENTS" ".stenswf/$ARGUMENTS/wrap-up.md" >/dev/null
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
```

Decisions get their own comment rather than riding in the wrap-up prose
so that `apply` can refresh them in place later; a block embedded in the
wrap-up would go stale the moment an entry is superseded. Run it either
side of the archive below — the script resolves the anchor
live-or-archived.

After a merge wait, close the slice when its PR merged into the PRD's
[feature branch](../../references/pr-ci-merge.md#feature-branch), where GitHub
closes nothing (it does nothing otherwise):

```bash
bash "{plugin}/scripts/integration.sh" feature_reconcile "$ARGUMENTS"
```

Read the parent PRD before the archive moves the manifest:

```bash
PARENT=$(jq -r '.prd // empty' ".stenswf/$ARGUMENTS/manifest.json")
echo "PARENT=$PARENT"
```

Archive the local plan tree by name, then sweep every other closed one, per
[Archive](../../references/pr-ci-merge.md#archive). A slice of a PRD or bug brief
is left to the sweep, which keeps its tree while that one is open. When the
[merge wait](../../references/pr-ci-merge.md#merge-wait-wait_for_mergeyes-only)
was deferred, skip this block: a later sweep archives the tree after the
merge ([Archive](../../references/pr-ci-merge.md#archive)).

```bash
PARENT=<the PARENT printed above, empty when none>
[ -n "$PARENT" ] || bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
bash "{plugin}/scripts/archive-closed.sh"
```

If the named archive fails, relay its stderr; the issue stays merged.

Run the [last-slice check](../../references/pr-ci-merge.md#last-slice-of-a-prd)
with that `PARENT`, deferred merge wait or not.

Emit the feedback boundary ping per
[../../references/feedback-session.md](../../references/feedback-session.md).

Tell the user the issue shipped and where its plan tree is (archived, or kept
until its PRD is closed), or, when the
merge wait was deferred, that the PR is open. End with the
[envelope](../../references/pr-ci-merge.md#envelope-when-dispatched-as-a-subagent)
(coordinated: as [SKILL.md](SKILL.md) says).
