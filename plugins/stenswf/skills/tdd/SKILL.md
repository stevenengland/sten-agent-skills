---
name: tdd
description: Test-driven development with a red-green-refactor loop for features, bug fixes, or integration tests.
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).

# Test-Driven Development

## Philosophy

**Core principle**: Tests should verify behavior through public interfaces, not implementation details. Code can change entirely; tests shouldn't.

**Good tests** are integration-style: they exercise real code paths through public APIs. They describe _what_ the system does, not _how_ it does it. A good test reads like a specification - "user can checkout with valid cart" tells you exactly what capability exists. These tests survive refactors because they don't care about internal structure.

**Bad tests** are coupled to implementation. They mock internal collaborators, test private methods, or verify through external means (like querying a database directly instead of using the interface). The warning sign: your test breaks when you refactor, but behavior hasn't changed. If you rename an internal function and tests fail, those tests were testing implementation, not behavior.

See [tests.md](tests.md) for examples and [mocking.md](mocking.md) for mocking guidelines.

## Scope

The
[classifier](../../references/behavior-change-signal.md#heuristic-ladder)
decides which ACs get TDD, unclear ones included: an AC that adds, changes
or removes a guarantee gets it. A `(structural)` AC skips the whole
RED–GREEN loop below and meets
[Structural completion](../../references/behavior-change-signal.md#structural-completion).

When a check is worth writing, check the underlying guarantee, not its
literal form. Match the test's strength to the guarantee the AC states,
and pick the cheapest test that reliably proves it at the right boundary:

- A static check proves a static contract. "The Dockerfile's configured
  Node version equals `.nvmrc`" is a config-consistency guarantee: compare
  the two values, do not pin a version number. It does not prove the
  built image runs that version. If the AC is the image's runtime
  version, build the image and check `node --version` inside it.
- "Each dependency file feeds the CI cache key" is a static contract:
  assert each file appears in the key's inputs, do not pin the exact
  `hashFiles` expression. If the AC is that a dependency change really
  invalidates the cache, exercise that in the delivery pipeline.
- "The publish job triggers only on a version tag" is a static contract
  over that one job's trigger. "Nothing publishes without a version tag"
  is a repo-wide guarantee: check every job and workflow that can publish,
  so a bypass fails and a tagged release passes.

Once a test is warranted, pick its form with three questions:

1. What defect must it catch, and what harmless change should still pass?
2. Can an existing public entry point, fixture, shared contract suite or
   standard parser show that? Start with the smallest representative
   failure and success; new behavior stays RED-first.
3. What distinct failure would escape without the extra machinery, layer
   or case? Add it only when that gap matters; stop once the guarantee
   is covered. Size alone says little about test value.

- Pagination: serve two canned responses through the existing fake
  transport and check cursor, items and termination. A simulator that
  computes cursors with the client's own algorithm reproduces its bugs.
  Add a repeated-cursor case only if that behavior is promised.
- Two storage adapters: run one save/restore contract against both. Keep
  a database-specific restart test when it alone proves durability.

When no meaningful automated test is feasible, do not invent one: follow
[No meaningful automated test](../../references/behavior-change-signal.md#no-meaningful-automated-test).

## Anti-Pattern: Horizontal Slices

**DO NOT write all tests first, then all implementation.** This is "horizontal slicing" - treating RED as "write all tests" and GREEN as "write all code."

This produces **crap tests**:

- Tests written in bulk test _imagined_ behavior, not _actual_ behavior
- You end up testing the _shape_ of things (data structures, function signatures) rather than user-facing behavior
- Tests become insensitive to real changes - they pass when behavior breaks, fail when behavior is fine
- You outrun your headlights, committing to test structure before understanding the implementation

**Correct approach**: Vertical slices via tracer bullets. One test → one implementation → repeat. Each test responds to what you learned from the previous cycle. Because you just wrote the code, you know exactly what behavior matters and how to verify it.

```
WRONG (horizontal):
  RED:   test1, test2, test3, test4, test5
  GREEN: impl1, impl2, impl3, impl4, impl5

RIGHT (vertical):
  RED→GREEN: test1→impl1
  RED→GREEN: test2→impl2
  RED→GREEN: test3→impl3
  ...
```

## Anti-Pattern: Ceremony tests

**DO NOT write tests that guard nothing.** A ceremony test passes or fails
without telling you whether anything works.

Common forms:

- Pins of prose — a test that asserts a README or docs sentence word for word
- Pins of one literal nothing depends on — a value no other file, script or
  user reads
- Budget gates raised every time they trip — a line or size limit that each
  change bumps instead of meeting

Each one fails on harmless edits and never catches a real break. The fix is
to delete it, or to rewrite it as a check of the guarantee behind it (see
[Scope](#scope)).

## Tests you encounter

When a test you encounter needs attention, first rule out a real
regression; never weaken a valid check to make a failure disappear.
If it pins an incidental detail or is overbuilt, name the meaningful
failures, if any, only it catches. Rewrite it at the boundary people
rely on and show the new check still catches them (a known failing
case or violating fixture where practical), or remove it only when the
[coverage invariant](../../references/behavior-change-signal.md#coverage-invariant)
permits. If equivalence is unclear, keep the stronger check and flag
it. If a safe fix falls outside the task, flag it instead. Give each
change or flag one line in the commit body: what and why. Do not
search for other tests to clean up.

## Workflow

### 1. Before the first test (contract-boundary lens)

Before writing the failing test for a `(behavior)` AC, name its
observable contract boundary (public runtime interface or policy
boundary) in your own working memory — do NOT ask the user, do NOT
write a planning document. This is a thinking step, not a ceremony.

Only when the AC poses an actual interface design problem, apply
[interface-design.md](interface-design.md) and
[codebase-design](../codebase-design/SKILL.md):

- Function/method signature: inputs as parameters (accept dependencies,
  don't construct them), output as return value (return results, don't
  mutate hidden state).
- Smallest surface that satisfies the AC. Prefer one deep function over
  many shallow ones — weigh competing signatures per
  [../../references/decision-weighting.md](../../references/decision-weighting.md)
  (quality and maintainability over build cost), not by which is quickest to
  write.
- The signature you name here is the signature the failing test calls —
  it is the single action in the test's `When` block (see [tests.md](tests.md)).

If two materially different signatures both satisfy the AC and the
codebase offers no tiebreaker, this is a heavy decision — escalate per
the caller's decision-escalation rules (ASK when available, PARK when
unattended; `ROUTE_HEAVY` only for a full re-plan) per
[../../references/decision-escalation.md](../../references/decision-escalation.md).
Do not silently pick.

### 2. Tracer Bullet

Write ONE test that confirms ONE thing about the system, in Given/When/Then
shape (see [tests.md](tests.md)):

```
RED:   Write test for first behavior → test fails
GREEN: Write minimal code to pass → test passes
```

This is your tracer bullet - proves the path works end-to-end.

### 3. Incremental Loop

For each remaining behavior:

```
RED:   Write next test → fails
GREEN: Minimal code to pass → passes
```

Rules:

- One test at a time
- Only enough code to pass current test
- Don't anticipate future tests
- Keep tests focused on observable behavior

### 4. Refactor

After all tests pass, look for [refactor candidates](refactoring.md):

- [ ] Extract duplication
- [ ] Deepen modules (move complexity behind simple interfaces)
- [ ] Apply SOLID principles where natural
- [ ] Consider what new code reveals about existing code
- [ ] Run tests after each refactor step

**Never refactor while RED.** Get to GREEN first.

## Checklist Per Cycle

```
[ ] Test describes behavior, not implementation
[ ] Test shaped Given/When/Then — one action (When), one logical outcome (Then)
[ ] Test uses the observable contract boundary only (public runtime interface or policy boundary)
[ ] Test would survive internal refactor
[ ] Code is minimal for this test
[ ] No speculative features added
```
