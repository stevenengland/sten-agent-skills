# Behavior-change signal — TDD-as-lens

Single source of truth for the AC-tag syntax, the classifier that
detects behavior change, and the canonical ceremony-invariant
clause that protects `tdd` against silent skip.

Loaded lazily by `prd-to-issues`, `triage-issue`, `plan`,
`plan-light`, `ship`, `ship-light`, `apply`, `review`,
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
- **Genuinely unknown** → clarify first. If what is open is a material
  product or design decision (what the guarantee should be), it is a
  heavy decision: ASK or PARK per the caller's escalation rules and
  implement nothing it affects until it is resolved. A park is not
  permission to proceed. If only the tag is unclear, use the
  **fallback**: `(behavior)`, or what `migration_mode` sets on
  migration slices
  ([override](#migration-mode-override-class-migration-only)). The
  [delivery checkpoint](pr-ci-merge.md#delivery-checkpoint) ignores
  `migration_mode` and always falls back to `(behavior)`: defense in
  depth over intent classification.

Callers link here; none restates the fallback.

### Evidence signals

These inform the classifier. None decides a tag alone; when a signal
contradicts the guarantee, the guarantee wins (an AC that starts
"Update docs" but adds an enforced rule is `(behavior)`).

- Done-when uses observable verbs (`returns | rejects | persists |
  emits | displays | restores | handles`) → points to `(behavior)`.
- Done-when starts only with `Update docs | Rename | Remove unused
  | Reformat` → points to `(structural)`.
- AC introduces or modifies a public symbol / endpoint / CLI flag
  / config key / event payload / persisted shape → points to
  `(behavior)`.
- AC is invariant-preservation only ("after refactor, all existing
  tests still pass") → points to `(structural)`.

### Worked examples

| Scenario AC | Expected tag | Evidence |
|---|---|---|
| Reword the README's install section | `(structural)` (no guarantee changed) | Suite green; the repo's link check passes if it has one |
| Rename an internal class | `(structural)` (no caller outside the module sees the name) | Suite green |
| Rename a public API | `(behavior)` (consumers depend on the name) | Test through the new name fails, then passes; the old name is gone or rejected |
| Refactor a CI workflow without changing what it runs or when | `(structural)` (delivery guarantees kept) | Suite green plus the repo's workflow linter |
| The release workflow's publish job runs only on a version tag | `(behavior)` (delivery guarantee of one job) | Failing-then-passing static test over that job's trigger |
| Nothing in the repo publishes without a version tag | `(behavior)` (repo-wide delivery guarantee) | Failing-then-passing static test over every job and workflow that can publish, so an alternate publish path fails it |
| Change the default of a runtime config setting | `(behavior)` (product guarantee) | Test through the public interface that observes the new default |
| Every workflow pins third-party actions by SHA | `(behavior)` (enforced policy) | Guard test over all workflows, RED per the policy-guard sequence below |

**Policy-guard RED.** When the repo already meets the policy:

1. Write a test asserting that a violating fixture is rejected.
2. Run it: it fails because enforcement is absent or too weak.
3. Implement the enforcement.
4. Run it: it passes because the fixture is now rejected.
5. Confirm a compliant fixture is accepted.

A guard written before step 2 has no RED; recover per
[Missed-RED recovery](#missed-red-recovery).

The classifier runs at every detection checkpoint. Producers (PRD →
issue) tag from intent; planners re-tag against the classifier;
shippers re-tag once more against the diff.

### No meaningful automated test

A `(behavior)` AC is verified RED-first through the cheapest reliable
boundary. When no meaningful automated test is feasible, escalate the
verification decision as a heavy decision per
[decision-escalation.md](decision-escalation.md): ASK when available,
PARK when unattended. **[Coordinated](coordination.md):**
`Kind: approval`, [`Tier: human`](decision-escalation.md#checkpoint-tiers-coordinated-runs).
Never manufacture a test that merely restates the
implementation. An explicitly approved alternative is recorded as a
`decision` anchor and in the PR body's evidence (`pr-evidence.md`),
stating what was verified, how, and what uncertainty remains. That
evidence is written whatever `publishPrBody` says (it gates only the
`## Decisions` block); a later slice on a shared
[PRD-scope](pr-ci-merge.md#prd-scope) PR appends its own. Completion follows
[Behavioral completion](#behavioral-completion).

### A check still to be run

Some checks cannot be run before the PR opens: on a device, by hand, with
something this environment lacks. Never report one as passed or done, in no
report, commit, plan or PR. It is a **pending check**, an
[unverified claim](pr-conversation-loop.md#needs-a-human) on the PR from the
moment that exists. Record it as soon as you know, one call for each:

```bash
source "{plugin}/scripts/pr-threads.sh"
pending_check "$ARGUMENTS" "<what is to be checked>" "<what it needs>" >> ".stenswf/$ARGUMENTS/pending-checks.md"
```

When the evidence is written, and only then, add what is still pending to it, so
that the PR opens with it. This is the same in every run, coordinated or not. A
check that was run meanwhile has its two lines deleted from that file first and
its result under `## Validation`:

```bash
P=".stenswf/$ARGUMENTS/pending-checks.md"
[ ! -s "$P" ] || { printf '\n## Not run yet\n\n'; cat "$P"; } >> ".stenswf/$ARGUMENTS/pr-evidence.md"
```

Each is two lines, the claim and its marker; keep both as they are, and shorten
other evidence when the [budget](pr-ci-merge.md#pr-body-budget) is short.

- **A later commit makes an earlier check stale**, one that passed or one that
  was cleared: `note_pending <pr> <issue> <check> <what it needs>` records it
  again, before that commit is pushed.
- **Run, and passed:** `check_verified <pr> <fp> "<who ran what, at which commit, with what result>"`
  clears it, on the PR that carries it. Only whoever ran the check, or whom the
  owner told its result, calls it. The owner can also dismiss it, by deleting its
  two lines or its comment. Nothing else clears it, a review that does not raise it
  least of all.
- **Run, and failed:** it is a defect to fix, and the check stays pending.

It does not hold a slice's merge into a
[feature branch](pr-ci-merge.md#feature-branch), which can be undone: the final PR
lists it and is not approved while it is live.

**When the check must come before the merge**, because an acceptance criterion or
the owner says so, it is no pending check but an open question. Open no PR:
ASK, or PARK when unattended ([decision-escalation.md](decision-escalation.md)).
**[Coordinated](coordination.md):** `Kind: approval`, `Tier: human`; the open
checkpoint [holds the slice](coordination-route.md#ready-to-integrate). On a PR
that is open, the owner holds it with a review that requests changes.

---

## Behavioral completion

A `(behavior)` AC is complete with one of:

- **RED–GREEN evidence**: its test failed for the intended reason,
  then passed, or a valid [Missed-RED recovery](#missed-red-recovery).
- **An approved verification decision**, recorded per
  [No meaningful automated test](#no-meaningful-automated-test) before
  the AC counts as done. An unattended run without that approval
  PARKs; it never passes.

Nothing else counts. Every gate links here. None restates this policy.

---

## Structural completion

A `(structural)` AC is complete when **the tests that cover the change
stay green and every applicable validator the repo already runs for the
changed artifacts passes**. No RED step applies.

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
- Look once per run. A check is applicable only when the repo names
  it in one of those places; a tool none of them names (e.g.
  `shellcheck` with no workflow running it) is not, so never probe
  for it. With no CI workflow and no runner target, the plan's checks
  and the suite are the whole set.

No new validator is ever required. If the repo runs no check for the
changed artifacts, the green suite is the whole evidence. If an
applicable check runs only in CI and cannot run locally, do not
install it and never report it as passed: name it as deferred on the
report's existing tests line (`tests: 42 passed; deferred: actionlint
(CI)`). The [CI loop](pr-ci-merge.md#ci-loop) settles it.
The [coverage invariant](#coverage-invariant) holds.

Every gate links here. None restates this policy.

---

## Coverage invariant

> Coverage of retained guarantees MUST NOT decrease. Structural work
> retains every guarantee. When an explicitly authorized change
> removes or alters a guarantee, tests of the old contract may be
> removed or replaced, with a meaningful test of the new contract
> (e.g. the removed call is now rejected). Redundant or
> implementation-coupled tests may be removed or replaced when
> equivalent coverage remains.

A ceremony test (one that pins prose or a literal no guarantee
depends on) covers no behavior, so removing or rewriting it keeps
coverage. Justify each removed or replaced test in one line in the
commit body: an extra `-m` paragraph before the trailer paragraph.
A skill may also log it in its own notes.

Every gate that touches tests links here instead of restating it.

---

## Missed-RED recovery

A test added after the implementation counts as
[behavioral completion](#behavioral-completion) evidence only when it is shown to **fail for the intended
reason on the relevant pre-change state** (an isolated worktree at
the base commit, or the change stashed) **and pass on the
implementation**. A merely green test is not evidence.

When the test protects a branch of code the same change adds, there is
no older version of that code to run: the pre-change state is the new
code with only that branch removed or neutralised (e.g. `|| return` made
`|| :`). Show the failure there, restore the branch, and show the pass.

This recovers from a missed RED step. It never replaces writing the
test first.

---

## Verification checkpoints

Every shipping path verifies at three points. Evidence covers only the
content it checked: any later change invalidates it, and the
checkpoint runs again.

| Checkpoint | What it requires |
|---|---|
| Before implementation | Classify each AC or finding ([classifier](#classifier)), resolve any uncertainty, and write the failing test first for each `(behavior)` one unless an approved verification decision covers it ([Behavioral completion](#behavioral-completion)). |
| Before each implementation commit | Tests of the affected behavior pass, the relevant existing checks pass ([Structural completion](#structural-completion) for `(structural)` work), and only intended files are staged, by explicit path. Affected tests only, never the full suite: not per task, AC, TDD step, refactor or ponytail cut. |
| Before delivery (push, or reporting work complete) | The [delivery checkpoint](pr-ci-merge.md#delivery-checkpoint): the whole candidate against the branch base, coverage, and the full applicable suite once per candidate commit, from a clean tree, at the [clean-tree gate](pr-ci-merge.md#clean-tree-gate). Then each deferred CI job confirmed on the delivered commit, per the [CI loop](pr-ci-merge.md#ci-loop). |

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
> existing suite" as completion evidence for a `(behavior)` AC,
> unless an explicitly approved verification decision records what
> was verified, how, and what uncertainty remains, or (d) emit guidance that contradicts `tdd/SKILL.md`. Detection of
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
