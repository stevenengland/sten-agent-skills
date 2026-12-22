# Decision: planning skills ask the owner for live facts (2026-12-22)

Status: **adopted**.
Source: issue #143 (split out of #51).
Rules: [live-check.md](../../../plugins/stenswf/references/live-check.md).

## Decision

Some planning questions hang on a fact only the live system holds: a
production log, a dashboard, an API response, a row count. The agent either
guessed or asked ad hoc, with no rule on who looks or what gets recorded.

**D1. The owner looks** (owner's decision). The agent never runs a fresh
live query, even when one of its connectors could (owner's clarification in
the PR #146 review), and never uses the owner's credentials. It reads
existing evidence itself and recommends by the fact's value, never by a
guess.

**D2. Every planning skill, last resort only** (owner's decision):
`grill-me`, `prd-from-grill-me`, `plan`, `plan-light`, `wayfinder` and
`triage-issue`, and only when existing evidence cannot give the fact.

**D3. Record the place and the fact, redacted** (owner's decision: the
owner adopted this recommended default in the PR #146 review). Raw output
never goes into `.stenswf/` or onto GitHub.

## Departure from the owner-questions record

[2026-12-15-owner-questions.md](2026-12-15-owner-questions.md) rejected "a
direct link at every question site" and lets `brevity` reach them all. Here
each planning skill carries one bare link to `live-check.md` where it asks
the owner. The live-check rule applies only in planning, so `brevity`, which
every skill loads, is the wrong carrier; six one-sentence links hold no
restated rule that could drift, and a test pins them.

## Rejected alternatives

- **The agent runs the read-only check itself**, even through one of its
  own connectors — the owner rejected it; production access stays with the
  owner.
- **The agent recommends its best estimate of the fact** — a guess would
  pass for evidence; the recommendation names the option for each value
  instead.
- **Only the heavy planners (`plan`, `prd-from-grill-me`)** — the owner
  wanted every planning skill; a live fact can decide a triage or a
  wayfinder ticket as well.
- **Keep the raw output as evidence** — it can carry secrets and personal
  data into `.stenswf/` and onto GitHub; the fact is what decides.
- **A new evidence line or tracker field** — the existing ASK, PARK and
  record formats carry the ask and the fact.
