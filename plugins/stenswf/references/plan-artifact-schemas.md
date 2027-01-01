# plan — local-tree artifact schemas

Materialized under `.stenswf/$ARGUMENTS/` by `plan` Phase 2.

## Tree

```
.stenswf/$ARGUMENTS/
├── manifest.json
├── concept.md              # verbatim issue body at plan time (drift)
├── stable-prefix.md        # assembled dispatch prefix (cache-friendly)
├── conventions.md          # verbatim from slice body's Conventions section
├── decisions.md            # cross-skill decision anchor (see README)
├── house-rules.md
├── design-summary.md
├── acceptance-criteria.md
├── file-structure.md
├── review-step.md
├── evidence/               # probe scripts and their output, lint-<conflict>.txt records; no patches
└── tasks/
    ├── T10.md
    ├── T20.md
    └── T<last>.md          # documentation task (always last)
```

## manifest.json

```json
{
  "issue": $ARGUMENTS,
  "prd": <parent-prd-number>,
  "kind": "slice",
  "slice_type": "HITL|AFK|spike",
  "branch": null,
  "base_sha": null,
  "plan_created_at": "<ISO-8601>",
  "claude_md_sha": "<git log -1 --format=%H -- CLAUDE.md AGENTS.md>",
  "concept_sha256": "<sha256 of /tmp/slice-$ARGUMENTS.md>",
  "section_hashes": {
    "acceptance_criteria": "<sha256>",
    "conventions": "<sha256>",
    "what_to_build": "<sha256>"
  },
  "tasks": [
    {"id": "T10", "name": "<slice name>", "file": "tasks/T10.md",
     "commit_subject": "<type>(<scope>): <subject>",
     "status": "pending", "sha": null,
     "behavior_change": true,
     "acs": [
       {"id": "AC1", "behavior_change": true,  "text": "..."},
       {"id": "AC2", "behavior_change": false, "text": "..."}
     ]},
    {"id": "T<last>", "name": "Update documentation",
     "file": "tasks/T<last>.md",
     "commit_subject": "docs(<scope>): update docs for issue <n>",
     "status": "pending", "sha": null,
     "behavior_change": false,
     "acs": []}
  ],
  "refactor_pass": {"status": "pending", "sha": null},
  "review_step":   {"status": "pending", "sha": null},
  "pr":            {"status": "pending", "url": null}
}
```

SHA computation: `sha256sum <file> | cut -d' ' -f1`. `branch` +
`base_sha` are filled by `ship` at dispatch time. A task's `sha` is its
commit, or the base commit that already delivered it. `ship` adds an
optional `tasks[].adapted` holding the executor's `adapted:` lines,
joined with `; ` (see [Code drift](drift-check.md#code-drift)). `ship` marks
`refactor_pass` and `review_step` done only once each ran, adding `report`
when no commit of its own holds it.

Per-task `behavior_change` is `any(acs.behavior_change)`. Per-AC
`behavior_change` is the boolean form of the issue body's AC tag
(`(behavior)` → `true`, `(structural)` → `false`). See
[behavior-change-signal.md](behavior-change-signal.md).

## concept.md

Full issue body copied verbatim at plan time. Used by drift detection
(`ship`, `review`, `apply` re-fetch and compare).

## stable-prefix.md

Pasted byte-identical at the start of every subagent dispatch so
prompt caching hits on dispatches 2..N. Assemble once at plan time,
never modify.

```
SKILLS TO LOAD: tdd, clean-code, lint-escape

HARD CONSTRAINTS (from CLAUDE.md — non-negotiable, verbatim, compressed):
<compressed hard-constraints block: untouchable files, forbidden
 suppressions, required tooling, enforced commands>

TEST COMMAND: <exact test command from orientation, and how to run the affected tests>
LINT COMMAND: <exact lint/check command from orientation>

HOUSE RULES (from the plan, read before every task):
<paste house-rules.md verbatim>

CONVENTIONS (from parent PRD — hard spec, follow verbatim):
<paste conventions.md verbatim>

STRUCTURAL COMPLETION (for every AC tagged (structural)):
<paste verbatim the `## Structural completion` and `## Coverage invariant`
 sections of behavior-change-signal.md, via extract_section>

DRIFT RULE (the code moved since the plan):
<paste verbatim the `## Code drift` section of drift-check.md, via
 extract_section>

REASONING STYLE: Keep internal reasoning terse. No pre-summaries, no
restating the task, no filler. Commit messages, PR bodies, and error
quotes remain verbatim.

CONTEXT HYGIENE: Do not re-read files you already read in this task. If
your harness supports `clear_tool_uses_20250919`, fire it with `keep: 3`
after each green test.

--- (stable prefix ends here; everything above is identical across tasks) ---
```

## conventions.md

Verbatim contents of the slice body's `## Conventions (from PRD)` section.
If it says `None — slice-local decisions only.`, write that single line.

## house-rules.md

```
- Follow `tdd` per live AC tag: each `(behavior)` AC gets one failing test, minimal code, next, done per `behavior-change-signal.md#behavioral-completion`; each `(structural)` AC is implemented directly and meets STRUCTURAL COMPLETION.
- Follow `clean-code`.
- Follow `conventions.md` verbatim — no alternative names/shapes/layouts. Escalate on conflict.
- DRY, YAGNI. No speculative abstractions. No error handling for impossible cases.
- Use each task's pre-written commit message; adapt it only when the live tag changed what the commit delivers. Trailers stay as given.
- If the code contradicts a task's Goal, an AC, a Convention or a decision, pause and report; adapt other drift per DRIFT RULE — never re-plan silently.
- One task at a time. No read-ahead.
```

## design-summary.md

3–5 short sentences: key components, interfaces, data/error flow, and why this is the best solution for the underlying problem, the architecture and the business rules, and its trade-off against the strongest plausible alternative.

Last line: the [seam prototype](../skills/plan/SKILL.md#seam-prototype)
outcome, `Prototype: run (<seams>)`, `Prototype: not needed (<reason>)` or
`Prototype: not run (<reason>)`. Lint and type-check results may go in it, test
results not. `plan-self-review.sh` checks it.

## acceptance-criteria.md

Every AC from the issue, verbatim, one bullet each. Each maps to
exactly one task's `Done when` line, per the
[AC mapping](plan-task-template.md) rule.

## file-structure.md

```
- Create: `path/to/new_file.py` — <responsibility>
- Modify: `path/to/existing.py` — <what changes>
- Test:   `tests/path/to/test_file.py` — <what it covers>
```

## review-step.md

```
# Slice-level Review Step — #$ARGUMENTS (<one-line title>)

## Architectural Invariants
- [ ] **<Invariant name>.** <What the test asserts. Symbol paths only.>

## Recommended Regression Tests
- [ ] **<Scenario>.** <Setup, action, expected outcome.>

## Self-report Checklist
- [ ] `<lint command>` green.
- [ ] `<test command>` green for the affected tests.
- [ ] Invariants pass.
- [ ] Regression tests exist or absences justified in PR.
- [ ] No stale references to deleted symbols.
```

## decisions.md

Bootstrap with the canonical snippet from
[Decision Anchor Contract](../README.md#decision-anchor-contract).
Append one entry per Design Decision that passes the
[grep-blame + surfaces test](../README.md#what-qualifies-as-an-entry), category `decision`|`arch`, source `plan`.

Inherited PRD stubs (from `prd-to-issues`) stay untouched.

Task bodies: see [plan-task-template.md](plan-task-template.md).
