# Decision: a security specialist on every PR, once (2026-12-22)

Status: **adopted**.
Source: issue #152.
Supersedes: in the [review specialists record](2026-12-20-review-specialists-once.md),
the three-name marker and "A delta pass runs none" for `security`; its
[placement table](2026-12-20-review-specialists-once.md#placement) gains a
Security column.
Refs: `plugins/stenswf/references/security-subagent.md`,
`plugins/stenswf/references/review-proof.md`,
`plugins/stenswf/references/review-finding-validation.md`,
`plugins/stenswf/skills/review/slice.md`,
`plugins/stenswf/skills/review/prd.md`,
`plugins/stenswf/skills/review-loop/SKILL.md`,
`plugins/stenswf/scripts/pr-threads.sh`,
`plugins/stenswf/scripts/subagent-prompt.sh`,
`plugins/stenswf/skills/plan/SKILL.md`,
`plugins/stenswf/skills/plan-light/SKILL.md`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`.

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
  inline perspectives
  ([security-subagent.md](../../../plugins/stenswf/references/security-subagent.md)).
- **Q3 — how often.** Once per PR, recorded in the specialists marker, with a
  light inline zero-trust check on the other passes; no capstone run.

**Design choices** (delegated by the owner):

- **D4 — when "once" happens.** `security` stays due on any pass, full or
  delta, until a marker lists it, and is written to the marker only when it
  ran. Its trigger and diff cover the whole PR (merge-base..head). The
  marker ignores the SHA, so a first pass with no code would otherwise skip
  security for good, and a later fix-up that adds code would never get it.
- **D5 — trigger.** `SECURE_HIT` is `DEEPEN_HIT`'s rule with config,
  manifests and lockfiles counted: only `.md`/`.markdown`, test paths and
  `.txt` other than `requirements*.txt` are skipped.
- **D6 — placement.** Once on every slice, standalone slice, PRD-scope and
  cleanup PR (`prd/<N>-cleanup`); none at the capstone
  ([placement table](2026-12-20-review-specialists-once.md#placement)). PRD
  mode is gated by the same `SECURE_HIT`. The cleanup PR holds new code
  `apply` wrote for capstone findings, which no slice PR reviewed; deepening,
  the rubric and thermo still run none there. The cleanup-PR run is the
  coordinator's call, made for Steven after the PR review; Steven can
  overrule it.
- **D7 — proof.** The subagent returns candidates with a reproduction; the
  caller proves them. A new narrow
  [static security proof](../../../plugins/stenswf/references/review-proof.md#static-security-proof)
  covers security claims with no runtime assertion (a committed secret, a
  workflow permission, an unpinned action, an advisory range). A secret is
  never quoted: file, line and kind, the value as `<redacted>`, and an
  instruction to rotate it.
- **D8 — pre-existing weaknesses** (ones the diff did not introduce or
  worsen) are not findings and are never posted to a PR, an issue or a
  committed file: they go to the local summary only, with a note that the
  owner may open a private advisory.
- **D9 — severity.** `critical`, `high`, `medium`; no `low`. Slice mode
  enters `critical` as `high`, as it already does; the PRD XML keeps it.
- **D10 — tier.** Role `security-reviewer` at `strong/medium`.
- **D11 — planning.** One sentence at a named design step in `plan`,
  `plan-light` and `prd-from-grill-me`; no lens, angle, question or artifact.
- **D12 — harness.** A plugin-owned prompt, not a harness's built-in
  security review: stenswf stays harness-agnostic.

## Consequences

- One more strong subagent run per PR that touches code or config, once,
  not per fix-up round.
- 0.32 markers are unreadable to 0.31's regex: an older loop reruns its
  specialists once (retry uncertain work).
- PRs mid-loop at upgrade get the security pass on their next pass, delta
  included.
- The capstone gets only the Axis 5 inline check, so cross-slice security
  interactions get no dedicated pass.
- A `.md`-only diff never triggers the pass, bash blocks in a SKILL.md
  included.

## Rejected alternatives

- **A threat lens at plan time.** The owner wanted planning framed, not
  reviewed; a lens adds questions and artifacts to every plan.
- **A sharper inline checklist only.** Still one pass shared with four
  perspectives, the gap #152 names.
- **Every pass.** Multiplies a strong dispatch by the fix-up rounds.
- **A capstone run.** Every slice PR ran it; the capstone would reread the
  same code.
- **No pass on the cleanup PR.** `apply`'s fixes for capstone findings would
  reach the default branch with only the inline check.
- **The harness's built-in security review.** Ties stenswf to one harness.
- **Full passes only, like the other specialists.** A docs-only first pass
  would skip security for the rest of the PR (D4).
