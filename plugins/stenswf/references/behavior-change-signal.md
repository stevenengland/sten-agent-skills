# Behavior-change signal — TDD-as-lens

Single source of truth for the AC-tag syntax, the heuristic ladder
that detects behavior change, and the canonical ceremony-invariant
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

> An AC is a **behavior change** iff a black-box public-interface
> test could be written that fails before the change and passes
> after.

Apply rules in order; first match wins:

0. Does the AC change an observable guarantee of the product, its
   tooling or its delivery process, or introduce a policy the repo
   intends to enforce automatically? Yes → `true`. Clearly no →
   `false`. Unclear → continue with rule 1.
1. Done-when uses observable verbs (`returns | rejects | persists |
   emits | displays | restores | handles`) → `true`.
2. Done-when starts only with `Update docs | Rename | Remove unused
   | Reformat` → `false`.
3. AC introduces or modifies a public symbol / endpoint / CLI flag
   / config key / event payload / persisted shape → `true`.
4. AC is invariant-preservation only ("after refactor, all existing
   tests still pass") → `false`.
5. **Default `true`** when ambiguous.

Rule 0 runs first so that wording never decides a case the contract
can decide. An AC that starts "Update docs" but introduces a rule the
repo will enforce is `true` by rule 0; rule 2 never sees it.

### Worked examples

| Scenario AC | Expected tag | Evidence |
|---|---|---|
| Reword the README's install section | `(structural)` via rule 0 (no guarantee changed) | Suite green; the repo's link check passes if it has one |
| Release workflow publishes only on a version tag | `(behavior)` via rule 0 (delivery guarantee) | Failing-then-passing test that parses the workflow and asserts the trigger |
| Change the default of a runtime config setting | `(behavior)` via rule 0 (product guarantee) | Test through the public interface that observes the new default |
| Every workflow pins third-party actions by SHA | `(behavior)` via rule 0 (enforced policy) | Guard test over all workflows, including a fixture that violates the policy and fails |

The ladder runs at every detection checkpoint. Producers (PRD →
issue) tag from intent; planners re-tag against the ladder; shippers
re-tag once more against the diff.

---

## Structural completion

A `(structural)` AC is complete when **the existing suite stays green
and every applicable validator the repo already runs for the changed
artifacts passes**. No RED step applies.

"Applicable" comes from the first source that exists:

1. A current plan's named checks — the `Verify:` line of a heavy task,
   or the commands a `plan-light` task entry names.
2. Otherwise the shipper derives them from the changed files and the
   repo's conventions: CI workflow steps, task runner targets, and
   `CLAUDE.md` / `AGENTS.md`. This covers direct `ship-light` or
   `apply` runs and an absent or stale plan.

No new validator is ever required. If the repo runs no check for the
changed artifacts, the green suite is the whole evidence. Tests
covering behavior MUST NOT be deleted.

Every gate links here. None restates this policy.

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
ship read it and bias the heuristic:

- `behavior-preserving` → heuristic rule 4 fires more eagerly;
  every AC starts as a `(structural)` candidate.
- `contract-changing` → heuristic rule 3 fires more eagerly; every
  AC starts as a `(behavior)` candidate.

Producers still tag explicitly; the override is advisory bias for
the heuristic ladder, not a substitute for tags.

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
the public interface or deleted with one-line justification.
Implementation-coupled symptoms:

- Mocks an internal collaborator the AC does not name.
- Asserts on private state, internal storage, or framework
  internals.
- Re-implements production logic in fixture form.

`ship` Phase 2 + `ship-light` Phase 3 run this audit inline.
`review/slice.md` carries it as a capstone Test-quality
perspective. Behavior coverage MUST NOT drop.
