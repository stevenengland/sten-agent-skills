# Decision: planning skills ask the owner for live facts (2026-12-22)

Status: **adopted**.
Source: issue #143 (split out of #51).
Rules: [live-check.md](../../../plugins/stenswf/references/live-check.md).
Refs: `plugins/stenswf/references/live-check.md`,
`plugins/stenswf/references/owner-questions.md`,
`plugins/stenswf/references/decision-escalation.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/skills/grill-me/SKILL.md`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`,
`plugins/stenswf/skills/plan/SKILL.md`,
`plugins/stenswf/skills/plan-light/SKILL.md`,
`plugins/stenswf/skills/wayfinder/SKILL.md`,
`plugins/stenswf/skills/triage-issue/SKILL.md`,
`plugins/stenswf/tests/live-check.test.sh`.

## Decision

Some planning questions hang on a fact only the live system holds: a
production log, a dashboard, an API response, a row count. The agent either
guessed or asked ad hoc, with no rule on who looks or what gets recorded.

**D1. The owner looks** (owner's decision). The agent never runs a live
check. It names the fact, why it decides the question, and where to look or
the exact read-only command; the owner looks and reports back. A live check
is only what the agent cannot reach with its own access: what its own tools
or connectors can read, it reads itself, and it never asks for or uses the
owner's credentials.

**D2. Every planning skill, last resort only** (owner's decision):
`grill-me`, `prd-from-grill-me`, `plan`, `plan-light`, `wayfinder` and
`triage-issue`, and only when the repo, its history, the issues and the
agent's own tools cannot give the fact.

**D3. Record the place and the fact, redacted** (coordinator's call on the
recommendation; the owner did not weigh in). One line: the command or place
and the fact learned, secrets and personal data as placeholders (the
`review-proof.md` rule). Raw output stays in the conversation, never in
`.stenswf/` or on GitHub.

Consequences: unattended runs park the ask per each skill's existing park
rule; coordinated runs route it to the human tier, since only the owner can
look. Read-only lenses never ask; they name the missing fact in
`uncertain:` and the parent asks.

## Departure from the owner-questions record

[2026-12-15-owner-questions.md](2026-12-15-owner-questions.md) rejected "a
direct link at every question site" and lets `brevity` reach them all. Here
each planning skill carries one bare link to `live-check.md` where it asks
the owner. The live-check rule applies only in planning, so `brevity`, which
every skill loads, is the wrong carrier; six one-sentence links hold no
restated rule that could drift, and a test pins them.

## Rejected alternatives

- **The agent runs the read-only check itself** — the owner rejected it;
  production access stays with the owner.
- **Only the heavy planners (`plan`, `prd-from-grill-me`)** — the owner
  wanted every planning skill; a live fact can decide a triage or a
  wayfinder ticket as well.
- **Keep the raw output as evidence** — it can carry secrets and personal
  data into `.stenswf/` and onto GitHub; the fact is what decides.
- **A new evidence line or tracker field** — the existing ASK, PARK and
  record formats carry the ask and the fact.
