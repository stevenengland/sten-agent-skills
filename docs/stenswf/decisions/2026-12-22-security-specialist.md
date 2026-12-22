# Decision: a security specialist on every PR, once (2026-12-22)

Status: **adopted**.
Source: issue #152.
Supersedes: in the [review specialists record](2026-12-20-review-specialists-once.md),
the three-name marker and "A delta pass runs none" for `security`; its
[placement table](2026-12-20-review-specialists-once.md#placement) gains a
Security column.
Contract: [security-subagent.md](../../../plugins/stenswf/references/security-subagent.md).

## Decision

Security was "Perspective 3 — Security Engineer" in the slice review: two
lines answered in one pass with four other perspectives. PRD mode had no
security check and planning never named threats. Deepening and thermo were
split into their own subagents for the same reason; GitHub runs CodeQL as its
own check on every PR, and Microsoft's SDL keeps security code review a
separate step.

**Owner rulings.**

- **Q1 — where.** Planning gets one zero-trust framing sentence, nothing
  more; the real review runs on PRs only.
- **Q2 — form.** A dedicated read-only security subagent, separate from the
  inline perspectives.
- **Q3 — how often.** Once per PR, recorded in the specialists marker, with a
  light inline zero-trust check on the other passes; no capstone run.

**Design choices** (delegated by the owner):

- **D4 — when "once" happens.** `security` stays due on any pass, full or
  delta, until a marker lists it, and reads the whole PR. A docs-only first
  pass would otherwise skip it for good, and a later fix-up that adds code
  would never get it.
- **D5 — trigger.** `SECURE_HIT` is `DEEPEN_HIT`'s rule with config,
  manifests and lockfiles counted.
- **D6 — placement.** Every slice, standalone slice, PRD-scope and cleanup
  PR. The cleanup PR holds new code `apply` wrote for capstone findings,
  which no slice PR reviewed. The cleanup-PR run is the coordinator's call,
  made for Steven after the PR review; Steven can overrule it.
- **D7 — proof.** The caller proves the subagent's candidates. A narrow
  [static security proof](../../../plugins/stenswf/references/review-proof.md#static-security-proof)
  covers claims no run can show, and never quotes a secret.
- **D8 — pre-existing weaknesses** are not findings and go to the local
  summary only: a published weakness is an attack recipe.
- **D9 — severity.** `critical`, `high`, `medium`; no `low`.
- **D10 — tier.** Role `security-reviewer` at `strong/medium`.
- **D11 — planning.** The sentence sits at a named design step in `plan`,
  `plan-light` and `prd-from-grill-me`; no lens, angle, question or artifact.
- **D12 — harness.** A plugin-owned prompt: stenswf stays harness-agnostic.

## Consequences

- One more strong subagent run per PR that touches code or config.
- 0.32 markers are unreadable to 0.31's regex: an older loop reruns its
  specialists once. PRs mid-loop at upgrade get the security pass on their
  next pass.
- Cross-slice security interactions get only the capstone's inline check.
- A `.md`-only diff never triggers the pass, bash blocks in a SKILL.md
  included.

## Rejected alternatives

- **A threat lens at plan time.** Adds questions and artifacts to every plan.
- **A sharper inline checklist only.** Still one pass shared with four
  perspectives, the gap #152 names.
- **Every pass.** Multiplies a strong dispatch by the fix-up rounds.
- **A capstone run.** It would reread code every slice PR already reviewed.
- **No pass on the cleanup PR.** Its fixes would reach the default branch
  with only the inline check (D6).
- **The harness's built-in security review.** Ties stenswf to one harness.
- **Full passes only, like the other specialists.** See D4.
