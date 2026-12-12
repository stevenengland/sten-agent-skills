# Behavior-change signal — TDD-as-lens

Single source of truth for the AC-tag syntax, the classifier that
detects behavior change, and the canonical ceremony-invariant
clause that protects `tdd` against silent skip.

Loaded lazily by `prd-to-issues`, `triage-issue`, `plan`,
`plan-light`, `ship`, `ship-light`, `slice-e2e`, `apply`, `review`,
and `prd-from-grill-me`.

---

## Philosophy

- TDD is a **lens, not a quota**. Loading `tdd` = "agent now knows
  behavior-only-test discipline + RED-first." Not loading it = "no
  behavior change here, don't bother."
- Detection of *behavior change* is the gate, not test writing.
- Two-tier detection: planning tries first, ship verifies. **Ship
  wins on conflict.**

---

## AC-tag syntax (canonical)

In every issue body's `## Acceptance criteria` section, every checkbox
MUST carry exactly one of two tags as its first parenthesised token:

```markdown
- [ ] (behavior) Returns 401 on missing token
- [ ] (behavior) Persists user preference across sessions
- [ ] (structural) Rename `FooFactory` to `FooBuilder`; all call sites updated
- [ ] (structural) Move `helpers/` under `internal/`
```

Rules:

- Tag is a single word: `behavior` or `structural`. No other values
  permitted.
- The tag is the first parenthesised token after the checkbox.
- **Untagged ACs are a hard error.** No safe-default.
  `prd-to-issues`, `triage-issue`, `plan`, `plan-light`, `ship`,
  `ship-light` MUST refuse to proceed and log
  `contract_violation` with `untagged AC: <quote>` as evidence.
  Resolution: edit the issue body (or re-run `prd-to-issues` /
  `triage-issue`).

### AC IDs

AC IDs are **positional**, assigned at parse time by the consumer:
`AC1` for the first checkbox in `## Acceptance criteria`, `AC2` for
the second, and so on. IDs do NOT appear in the issue body — they
exist only in machine-readable mirrors (`manifest.json`,
`plan-light.json`, `BEHAVIOR FLAGS` block in `dispatch.md`). Every
consumer that parses the AC list MUST use this same positional
scheme so IDs round-trip across the planner/shipper boundary.

`prd-to-issues` is the primary author. `triage-issue` annotates
bug-brief slice ACs. `plan` / `plan-light` re-validate. `ship` /
`ship-light` re-validate, with rubberduck as backstop.

---

## Heuristic ladder

> An AC is a **behavior change** iff it adds, changes or removes an
> observable guarantee: one a test at the right boundary could check,
> failing before the change and passing after. That boundary may be
> the public interface at runtime, or a static check over config,
> workflows or code when the guarantee is an enforced policy.

### Classifier

One question decides the tag:

- The AC **adds, changes or removes** an observable guarantee of the
  product, its tooling or its delivery process, or an automatically
  enforced policy → `(behavior)`.
- The AC **preserves** all of them → `(structural)`.
- **Genuinely unknown** → clarify first (ASK or PARK per the
  caller's escalation rules). Still unknown → the **fallback**:
  `(behavior)`.

On `class: migration` slices, `migration_mode` sets the fallback; see
[Migration-mode override](#migration-mode-override-class-migration-only).

### Evidence signals

These inform the classifier. None decides a tag alone; when a signal
contradicts the guarantee, the guarantee wins.

- Done-when uses observable verbs (`returns | rejects | persists |
  emits | displays | restores | handles`) → points to `(behavior)`.
- Done-when starts only with `Update docs | Rename | Remove unused
  | Reformat` → points to `(structural)`.
- AC introduces or modifies a public symbol / endpoint / CLI flag
  / config key / event payload / persisted shape → points to
  `(behavior)`.
- AC is invariant-preservation only ("after refactor, all existing
  tests still pass") → points to `(structural)`.

An AC that starts "Update docs" but introduces a rule the repo will
enforce is `(behavior)`: the wording points one way, the guarantee
decides.

### Worked examples

| Scenario AC | Expected tag | Evidence |
|---|---|---|
| Reword the README's install section | `(structural)` (no guarantee changed) | Suite green; the repo's link check passes if it has one |
| Release workflow publishes only on a version tag | `(behavior)` (delivery guarantee) | Failing-then-passing test that asserts the publish job's trigger and that no other job publishes |
| Change the default of a runtime config setting | `(behavior)` (product guarantee) | Test through the public interface that observes the new default |
| Every workflow pins third-party actions by SHA | `(behavior)` (enforced policy) | Guard test over all workflows, including a fixture that violates the policy and fails |

The classifier runs at every detection checkpoint. Producers (PRD →
issue) tag from intent; planners re-tag against the classifier;
shippers re-tag once more against the diff.

---

## Structural completion

A `(structural)` AC is complete when **the existing suite stays green
and every applicable validator the repo already runs for the changed
artifacts passes**. No RED step applies.

Find the applicable checks from the actual change:

- A current plan's named checks (the `Verify:` line of a heavy task,
  or the commands a `plan-light` task entry names) are a starting
  point, not the whole set.
- Supplement them from the final diff and the repo's conventions:
  CI workflow steps, task runner targets, and `CLAUDE.md` /
  `AGENTS.md`. A workflow file in the diff brings in the repo's
  workflow linter even when the plan names only the unit tests.
- Run every applicable existing check. This covers direct
  `ship-light` or `apply` runs, an absent or stale plan, re-tagged
  ACs and mixed tasks.

No new validator is ever required. If the repo runs no check for the
changed artifacts, the green suite is the whole evidence. If an
applicable check runs only in CI and cannot run locally, do not
install it: name it in the report and let the PR's CI run be its
evidence. The [coverage invariant](#coverage-invariant) holds.

Every gate links here. None restates this policy.

---

## Coverage invariant

> Behavioral coverage MUST NOT decrease. Redundant or
> implementation-coupled tests may be removed or replaced with
> justification when equivalent coverage remains.

A ceremony test (one that pins prose or a literal no guarantee
depends on) covers no behavior, so removing or rewriting it keeps
coverage. Put the one-line justification in the body of the commit
that removes or replaces the test; a skill may also log it in its own
notes.

Every gate that touches tests links here instead of restating it.

---

## Missed-RED recovery

A test added after the implementation counts as evidence for a
`(behavior)` AC only when it is shown to **fail for the intended
reason on the relevant pre-change state** (an isolated worktree at
the base commit, or the change stashed) **and pass on the
implementation**. A merely green test is not evidence.

This recovers from a missed RED step. It never replaces writing the
test first.

---

## Manifest mirror (heavy path)

`.stenswf/<n>/manifest.json` mirrors AC tags as machine-readable
booleans. Per-task `behavior_change` is `any(acs.behavior_change)`;
per-slice is `any(tasks.behavior_change)`.

```json
{
  "tasks": [{
    "id": "T10",
    "behavior_change": true,
    "acs": [
      {"id": "AC1", "behavior_change": true,  "text": "..."},
      {"id": "AC2", "behavior_change": false, "text": "..."}
    ]
  }]
}
```

## Plan-light mirror

`.stenswf/<n>/plan-light.json` extends the 4-field stub to 5 fields:
`behavior_change_acs: ["AC1", "AC3"]`.

---

## Migration-mode override (`class: migration` only)

Front-matter `migration_mode: behavior-preserving |
contract-changing` is REQUIRED on slices whose parent PRD has
`class: migration`, and absent everywhere else. Plan / plan-light /
ship read it and bias the classifier:

- `behavior-preserving` → every AC starts as a `(structural)`
  candidate; the invariant-preservation signal weighs more; the
  fallback for a genuinely unknown AC is `(structural)`.
- `contract-changing` → every AC starts as a `(behavior)` candidate;
  the public-symbol signal weighs more; the fallback is `(behavior)`.

A clear guarantee change or preservation still decides. Producers
still tag explicitly; the override is advisory bias for the
classifier, not a substitute for tags.

---

## Ceremony invariant (canonical wording)

> **Ceremony invariant.** This skill MUST NOT (a) instruct skipping
> tests for ACs annotated `(behavior)`, (b) remove `tdd` from any
> SKILLS TO LOAD list, (c) accept `manual check` or "rely on
> existing suite" as completion evidence for a `(behavior)` AC, or
> (d) emit guidance that contradicts `tdd/SKILL.md`. Detection of
> behavior change is the gate; loading `tdd` is the lens; whether
> to write a test follows from the AC tag, not from this skill.

Inserted verbatim into every lifecycle skill. Re-read this file
when any of those skills changes — drift here is a hard regression.

---

## Bad-test audit (refactor-time diagnostic)

A test that breaks during refactor of code with no observable
behavior change is implementation-coupled and MUST be rewritten to
the public interface or deleted with one-line justification, under
the [coverage invariant](#coverage-invariant).
Implementation-coupled symptoms:

- Mocks an internal collaborator the AC does not name.
- Asserts on private state, internal storage, or framework
  internals.
- Re-implements production logic in fixture form.

`ship` Phase 2 + `ship-light` Phase 3 run this audit inline.
`review/slice.md` carries it as a capstone Test-quality
perspective.
