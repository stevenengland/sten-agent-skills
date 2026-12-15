---
name: slice-e2e
description: One-shot lite pipeline dispatching `plan-light` then `ship-light` in separate subagent sessions for context separation.
disable-model-invocation: true
---

## Token Efficiency

**Load and apply the `brevity` skill now, before the first response.**
It governs orchestrator narration. Subagent dispatch prompts are full
prose.

---

This skill is a **facade**. All actual work happens in two dispatched
subagents. The orchestrator parses one-line envelopes and passes
control through. Zero judgment calls — run on the
cheapest model at or above its workers' tier: `slice-e2e-worker`, resolved at
intake per [Overrides](../../references/subagent-tiers.md#overrides)
(`standard/medium` when nothing sets it). When an owner source sets
`slice-e2e-worker`, dispatch both workers at that tier and never stop. With
no owner choice and the caller on a lower tier (class or effort) than the
resolved one, stop at intake, before Phase 0, with
`BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>`
per [subagent-tiers.md](../../references/subagent-tiers.md#over-the-rails).

slice-e2e is the **unattended batch entry**: it runs both phases unattended
(each dispatch prompt tells the subagent it cannot prompt), so a heavy decision
PARKs rather than blocking the batch on a question nobody is there to answer (per
[../../references/decision-escalation.md](../../references/decision-escalation.md)).
slice-e2e makes no technical calls itself; the dispatched `plan-light` /
`ship-light` subagents weigh competing options per
[../../references/decision-weighting.md](../../references/decision-weighting.md)
(quality over build cost).

**Coordinated:** heartbeat as `driver` per [coordination](../../references/coordination.md#heartbeat) (waits: each dispatched subagent).

Pipeline for slice issue $ARGUMENTS:

0. Resolve `slice-e2e-worker`'s tier. No owner choice sets it and the
   caller runs below it: print the `BLOCKED: tier` line and exit.
1. Dispatch subagent → `plan-light` → writes artifact, returns envelope.
2. On `READY`: dispatch subagent → `ship-light` → implements, opens PR,
   watches CI, returns terminal state.
3. On `ROUTE_HEAVY` from either phase: surface reason, recommend heavy
   `plan` + `ship`, exit. **Exception:** when the reason names an
   unresolved HITL slice, recommend instead running
   `/stenswf:plan-light $ARGUMENTS` attended first — its HITL escape
   hatch resolves the outstanding judgment calls (see
   [../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md))
   — then re-running `slice-e2e`. `slice-e2e` itself stays unattended and
   never runs the hatch.
4. On `BLOCKED: blocked by #<n>` from either phase: print it and exit.
5. On `PARKED` from either phase: surface the parked decision and where the
   tension lives (PR body, or an issue comment if no PR exists, plus a pending
   `parked` anchor in `decisions.md`), tell the user to resume when available,
   exit.

---

## Phase 0 — Preflight

**Ceremony invariant (TDD-as-lens).** This skill MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list (it appears in every dispatched
subagent's SKILLS list), (c) accept `manual check` or "rely on
existing suite" as completion evidence for a `(behavior)` AC,
unless an explicitly approved verification decision records what
was verified, how, and what uncertainty remains, or (d) emit guidance that contradicts `tdd/SKILL.md`. Detection of
behavior change is the gate; loading `tdd` is the lens; whether to
write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Confirm the target is a slice issue. Use the canonical front-matter
extractor from
[../../references/extractors.md](../../references/extractors.md) — do
NOT scrape body sections (issues encode `type` only inside the
`<!-- stenswf:v1 -->` HTML-comment block):

```bash
source ../../scripts/extractors.sh
gh issue view $ARGUMENTS --json body -q .body > /tmp/slice-$ARGUMENTS.md
# Version guard + key read per extractors.md
if ! head -5 /tmp/slice-$ARGUMENTS.md | grep -q '^<!-- stenswf:v1'; then
  echo "issue #$ARGUMENTS has no stenswf:v1 front-matter — re-run prd-to-issues or prd-from-grill-me" >&2
  exit 1
fi
TYPE=$(get_fm type /tmp/slice-$ARGUMENTS.md)
```

- `$TYPE` starts with `slice` → continue.
- Anything else → tell the user:
  *"Not a slice issue. `slice-e2e` only handles slices. Use
  `/stenswf:prd-to-issues` first if this is a PRD."* Exit.

---

## Phase 1 — Dispatch `plan-light` subagent

Dispatch the `plan-light` worker at `slice-e2e-worker`'s resolved tier
(`standard/medium` by default) per
[subagent-tiers.md](../../references/subagent-tiers.md). Message template
(paste verbatim; `<SKILLS>` is the absolute parent of this skill's base
directory, per the [path rule](../../references/coordination.md#path-rule)):

```
READ AND FOLLOW: <SKILLS>/plan-light/SKILL.md
SKILLS TO LOAD: tdd, brevity

Run the plan-light skill for issue #$ARGUMENTS in unattended mode. You are a
subagent and cannot prompt the user: a heavy decision must PARK, never block
on a question.

ARTIFACT CONTRACT — you MUST create exactly three files per artifacts.md:
  .stenswf/$ARGUMENTS/plan-light.md   (NOT plan.md — filename matters)
  .stenswf/$ARGUMENTS/plan-light.json (5-field identity stub)
  .stenswf/$ARGUMENTS/lite-notes.md   (review handoff)
Before returning READY, verify all three exist and are non-empty.
If any file is missing, you have not completed the skill.

Your FINAL line of output must be exactly one of:
  READY
  PARKED: <one-sentence decision>
  ROUTE_HEAVY: <one-sentence reason>
  BLOCKED: blocked by #<n> — re-run once it is met
  ABORT_NOT_SLICE: route to prd-to-issues

Do not ask the user anything. On a heavy decision, PARK: write the tension to an
issue comment (or the PR body if one exists) plus a pending `parked` anchor in
`decisions.md`, then return `PARKED`. Otherwise return `READY`, `ROUTE_HEAVY`,
or `ABORT_NOT_SLICE`.
```

Capture the subagent's final non-empty line:

```bash
# Parse the last non-empty line of the subagent's output
FINAL=$(printf '%s\n' "$SUBAGENT_OUTPUT" | awk 'NF' | tail -1)
```

Branch on the envelope:

- **`READY`** → continue to Phase 2.
- **`ABORT_NOT_SLICE: <reason>`** → print to the user:

  > `plan-light` aborted: <reason>
  >
  > This is a PRD or non-slice issue. Run:
  >
  >     /stenswf:prd-to-issues <PRD-N>

  Exit. Do not post anything on the issue.
- **`ROUTE_HEAVY: <reason>`** → print to the user:

  > `plan-light` aborted: <reason>
  >
  > This slice needs the full pipeline. Run:
  >
  >     /stenswf:plan $ARGUMENTS
  >     /stenswf:ship $ARGUMENTS

  Exit. Do not post anything on the issue.
- **`PARKED: <decision>`** → print to the user:

  > `plan-light` parked a heavy decision: <decision>
  >
  > The alternatives + recommendation are on issue #$ARGUMENTS and a pending
  > `parked` anchor is in `.stenswf/$ARGUMENTS/decisions.md`. Resume when
  > available:
  >
  >     /stenswf:plan-light $ARGUMENTS

  Exit.
- **Anything else** (malformed output, subagent harness failure) →
  print the last ~10 lines of subagent output verbatim to the user
  and exit.

**Artifact sanity-check + one retry (suspenders).** `plan-light` self-verifies
its artifacts before returning `READY`, but a subagent can still return `READY`
without the files landing. Check disk; on a miss, re-dispatch `plan-light`
**once** before giving up:

```bash
artifacts_ok() {
  [ -s ".stenswf/$ARGUMENTS/plan-light.md" ]   && \
  [ -s ".stenswf/$ARGUMENTS/plan-light.json" ] && \
  [ -s ".stenswf/$ARGUMENTS/lite-notes.md" ]
}
```

- `artifacts_ok` → continue to Phase 2.
- Missing/empty → re-dispatch the `plan-light` subagent **exactly once** with
  the Phase-1 template plus this prepended note (paste verbatim):

  ```
  NOTE: A previous run returned READY but the artifacts were not on disk.
  Write .stenswf/$ARGUMENTS/plan-light.md and plan-light.json (and
  lite-notes.md) NOW via the Write tool / heredocs, verify each exists with
  a real file-read, then return READY.
  ```

  Re-check `artifacts_ok` after the retry.
- Still missing after the one retry → surface to the user and route heavy;
  do NOT proceed to Phase 2:

  > `plan-light` returned READY but did not write its artifacts (twice). Run:
  >
  >     /stenswf:plan $ARGUMENTS
  >     /stenswf:ship $ARGUMENTS

---

## Phase 2 — Dispatch `ship-light` subagent

`tdd` is a non-removable member of every dispatched SKILLS TO LOAD
list. AC tags from the issue body (`(behavior)` / `(structural)`) are
the gate; the subagent re-validates per
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Dispatch the `ship-light` worker at `slice-e2e-worker`'s resolved tier
(`standard/medium` by default) per
[subagent-tiers.md](../../references/subagent-tiers.md). Message template
(paste verbatim; `<SKILLS>` as in Phase 1):

```
READ AND FOLLOW: <SKILLS>/ship-light/SKILL.md
SKILLS TO LOAD: visual-pr, tdd, clean-code, lint-escape, brevity

Run the ship-light skill for issue #$ARGUMENTS in unattended mode. You are a
subagent and cannot prompt the user: a heavy decision must PARK, never block
on a question.

A plan-light artifact is on disk at .stenswf/$ARGUMENTS/plan-light.md
(with identity stub plan-light.json, including `behavior_change_acs`).
Consume it as advisory implementation guidance per ship-light's
Phase 0.5 detection block. Issue body acceptance criteria remain
authoritative for "done." Re-validate every AC tag against the
classifier; untagged ACs are a hard contract_violation.

Your FINAL line of output must be exactly one of:
  PR_OPENED <pr-url>
  CI_BLOCKER <pr-url>
  PARKED: <one-sentence decision>
  ROUTE_HEAVY: <one-sentence reason>
  BLOCKED: blocked by #<n> — re-run once it is met

Do not ask the user anything. On a heavy decision, PARK: write the tension to
the PR body (or an issue comment if none exists) plus a pending `parked` anchor
in `decisions.md`, then return `PARKED`. Otherwise ship, or abort.
```

Parse the final line the same way. Then **validate the URL token** via
host CLI round-trip (contract boundary — producers populate, consumer
verifies):

```bash
KEYWORD=$(printf '%s' "$FINAL" | awk '{print $1}')
ARG=$(printf '%s' "$FINAL" | cut -d' ' -f2-)
case "$KEYWORD" in
  PR_OPENED|CI_BLOCKER)
    RESOLVED=$(gh pr view "$ARG" --json url -q .url 2>/dev/null) || {
      echo "Malformed envelope: $ARG is not a PR URL"; exit 1; }
    [ "$RESOLVED" = "$ARG" ] || {
      echo "Malformed envelope: PR URL mismatch ($RESOLVED vs $ARG)"; exit 1; }
    ;;
esac
```

Branch:

- **`PR_OPENED <pr-url>`** → print:

  > Shipped (PR open, awaiting merge): <pr-url>

  Exit silently.
- **`CI_BLOCKER <pr-url>`** → print:

  > CI blocked after ship-light's cycle cap: <pr-url>
  >
  > The PR has a `CI_BLOCKER` comment with diagnosis and next-step
  > suggestions. Review there.

  Exit.
- **`ROUTE_HEAVY: <reason>`** → print:

  > `ship-light` aborted mid-flight: <reason>
  >
  > Partial commits are on the branch. Continue with:
  >
  >     /stenswf:plan $ARGUMENTS
  >     /stenswf:ship $ARGUMENTS

  Exit.
- **`PARKED: <decision>`** → print:

  > `ship-light` parked a heavy decision: <decision>
  >
  > Partial commits are on the branch. The alternatives + recommendation are
  > on the PR / issue and a pending `parked` anchor is in
  > `.stenswf/$ARGUMENTS/decisions.md`. Resume when available:
  >
  >     /stenswf:ship-light $ARGUMENTS

  Exit.
- **Malformed output** → print the last ~10 lines verbatim and exit.

---

## Out of scope (deliberate)

- No retry logic. If a subagent fails, surface and exit.
- No parallel multi-slice (`slice-e2e 123 124 …`) — single issue only
  in v0.5.
- No caching across runs. Re-invoking re-dispatches both phases.
- No issue comments. The only side effects are what `plan-light` and
  `ship-light` themselves perform (local artifacts, branch, PR, PR
  comments).
- No judgment calls. If you find yourself reasoning about anything
  other than "which envelope did I receive," you are doing it wrong —
  that work belongs inside one of the dispatched subagents.
