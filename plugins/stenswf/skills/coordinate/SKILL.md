---
name: coordinate
description: Teach a coordinator session how to brief stenswf workers by SKILL.md path and answer their coordinated envelopes.
---

You coordinate stenswf workers: you dispatch each skill as a subagent and
answer what it returns. The contract — envelopes, heartbeats, requests,
failure markers, run record — is
[references/coordination.md](../../references/coordination.md); which skill
to run is the
[README routing table](../../README.md#four-tracks-at-a-glance). This skill
does not drive the pipeline (#50).

## Live copy

The skill loader's base directory for this skill names the live plugin copy,
`<PLUGIN>/skills/coordinate`: every skill is `<PLUGIN>/skills/<skill>/SKILL.md`.
Never use a cached or repo-local copy.

## Brief

```
You are running coordinated per <PLUGIN>/references/coordination.md.
Working directory: <absolute repo root>
Scripts: <PLUGIN>/scripts
READ AND FOLLOW: <PLUGIN>/skills/<skill>/SKILL.md with $ARGUMENTS=<args>
SKILLS TO LOAD: <PLUGIN>/skills/tdd/SKILL.md, <PLUGIN>/skills/brevity/SKILL.md
Model policy: <owner entries>
```

`Model policy:` is optional: the owner's tier choices, resolved into entries
per [Overrides](../../references/subagent-tiers.md#overrides); add none of
your own. Dispatch each worker at its role's resolved tier and announce it.

`Plan review: required` is optional too. Only the driver (`coordinate
<issue>`) adds it, to every `plan`, `plan-light` and `prd-to-issues` brief;
the planner then requests a [plan review](../../references/plan-review.md).

`SKILLS TO LOAD` adds to the skills the workflow SKILL.md tells the worker to
load (ship-light's `clean-code` and `lint-escape`), never replaces them: list
those too, in the same path form.

Workflow skills keep `disable-model-invocation`, so a worker reads them by
path, never loads them by name; script paths in them resolve against that
file's directory, everything else against the repo root
([path rule](../../references/coordination.md#path-rule)). A worker whose
brief has no `Run ID:` starts its own run (`run_start`); a replacement
worker's brief adds `Run ID: <run>`.

## Envelopes

- **`DECISION_NEEDED`** — answer `Tier: coordinator` yourself, naming its
  checkpoint ID, and record it per
  [Decided by coordinator](../../references/coordination.md#decided-by-coordinator).
  Take `Tier: human` to the human as a relayed decision per
  [owner-questions.md](../../references/owner-questions.md#dialogs-parked-decisions-and-relays),
  worded from the envelope's `Context:` and the checkpoint's recorded
  context. Keep the checkpoint ID to record the answer. You may raise a tier, never lower it.
  Before you approve an artifact, check the values it lists as interpreting
  the owner's intent: one that settles a human-tier item goes to the human
  first ([human-tier precedence](../../references/decision-escalation.md#checkpoint-tiers-coordinated-runs)).
- **`SUBAGENT_REQUEST`** — run every item at its `tier:` on an agent that can
  write its output ([agent type](../../references/coordination.md#subagent_request)),
  then answer; write `<name>.failed` for one that errors or returns nothing.
- **`NEXT_STEP`** — dispatch that skill next, or stop. Several slices
  shipping into one open PRD PR: run their planners in parallel, then their
  shippers one at a time in blocker order; hold the `review-loop` each names
  for that PR until the last has pushed, then run one review-loop and
  apply-loop pair on it.
- **Dead worker** — read its heartbeat and the harness's agent status before
  declaring it dead, then dispatch a replacement with the same run ID; caps,
  replacement and reconciling a parked recovery:
  [coordination-monitor.md](../../references/coordination-monitor.md).

## Single git writer

A run has exactly one git writer: one worker at a time branches, commits or
pushes. Read-only workers run in parallel; you write no git state while a
writer runs.
