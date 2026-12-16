# Plan review — a second reader before shipping

A read-only reviewer checks a plan, a plan-light plan or a slicing before
anything ships. It asks the [review rubric](review-proof.md#review-rubric)
of the plan, so a flawed plan is fixed before code is written. Shared by the
self-review phase of `plan`, `plan-light` and `prd-to-issues`.

It runs in a [coordinated](coordination.md) run only. Attended and
unattended runs emit no request and skip this file: a planner started by hand
is unchanged.

## The request

The planner emits one [`SUBAGENT_REQUEST`](coordination.md#subagent_request)
with one item, per the [dispatch steps](coordination-dispatch.md):
`name: plan-review`, `prompt: <dir>/plan-review.prompt.md`,
`output: <dir>/plan-review.out.md`, `agent: general-purpose`,
`read_only: true`, `role: plan-review`, `tier: strong/medium`
([subagent-tiers.md](subagent-tiers.md)).

It requests the review once, after its own self-review has settled the
plan. Fill in the template below as the prompt:

- `<N>`: the issue planned (the PRD, for `prd-to-issues`).
- `<PLAN>`: what to review. `plan`: `.stenswf/<N>/` (its manifest, design
  summary and task fragments). `plan-light`: `.stenswf/<N>/plan-light.md`
  and `lite-notes.md`. `prd-to-issues`: the approved slice set, written to
  `<dir>/slices.md` in the Step-5 form (titles, types, blockers, user
  stories, Lite flags, ACs).
- `<REF>`: the ref the planner read code at (its
  [base ref](coordination.md#base-ref), else `HEAD`).
- `<PLUGIN>`: the plugin root, as in the brief's `Scripts:` path.

```
SKILLS TO LOAD: <PLUGIN>/skills/brevity/SKILL.md

Read-only plan review for issue #<N>. You MUST NOT edit any file or run
state-modifying git or gh. Do not run tests. Read code at <REF> only.

Review the plan at <PLAN>. Read issue #<N> and its comments, its parent PRD
when it has one, and the decisions recorded in .stenswf/<N>/decisions.md and
in any docs/adr/ or docs/**/decisions/ directory.

Answer, of this plan, the analysis, soundness and strategy questions of the
review rubric in <PLUGIN>/references/review-proof.md (section "Review
rubric"). Then: what would you do differently, if anything?

Raise a finding only where you would change the plan, and say how. You may
propose revising a recorded decision when you are very sure you have a
better solution and can justify it: name the decision. A fork you cannot
settle, with no option clearly better, is a finding too.

Return each finding as one block, nothing else between blocks:

  what: <one line: what to change in the plan>
  why: <one line: the flaw, and why the change is better>
  evidence: <issue, decision, plan section or path:line at <REF>>
  revises: <the recorded decision it overturns, e.g. #<N>/D3> | none
  fork: yes | no

Then one line per rubric question that raised nothing, starting "Sound:".
End with exactly one line:
  PLAN_REVIEW: <n> findings
```

## Applying the findings

The reviewer proposes; only the planner edits. The planner holds the
context, so it checks each finding against the plan and its sources, then
applies them in one revision round, capped at one: no second plan review
follows, whatever the revision changed. A finding that does not hold goes
in the final report with the reason.

Each finding is a decision on the
[tier table](decision-escalation.md#checkpoint-tiers-coordinated-runs). Two
always go to the owner, through a checkpoint the planner opens:
`Kind: decision`, `Tier: human`.

- A finding with `revises:` set: it would revise a recorded decision.
- A finding with `fork: yes`, or any fork with no sound winner.

After the revision the planner re-runs its own self-review checks, as for any
change to the plan. Its final report lists the findings applied, the ones
rejected, and the checkpoints opened. A failed item (`plan-review.failed`)
is not retried: the report says `Plan review: failed`, and the planner
finishes without it.
