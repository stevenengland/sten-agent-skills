# Decision anchor — link

Full contract: [stenswf README — Decision Anchor Contract](../README.md#decision-anchor-contract).

Quick recipes (copy verbatim):

- **Bootstrap** (run before first append in a session): see Contract.
- **Append** (new entry, auto-incremented ID): see Contract.
- **Supersede** (strikethrough old, append new): see Contract.

Write contract by skill (one-line summary):

| Skill | Writes? | When | Category |
|---|---|---|---|
| `prd-from-grill-me` | yes | seed | arch, decision |
| `triage-issue` | yes | Phase 5 convert | arch (root cause), decision (introduced convention) |
| `prd-to-issues` | yes | stub inheritance | inherited |
| `plan` | yes | Phase 1 interview, ASK-resolved fork | decision, arch |
| `plan-light` | yes | ASK-resolved or parked heavy fork; HITL escape-hatch resolution; Phase 3 | decision, arch |
| `ship` | yes | drift-continue, BLOCKED override, ASK-resolved or parked fork | decision |
| `ship-light` | yes | rubberduck-rejected alternatives, ASK-resolved or parked fork, HITL escape-hatch resolution | decision, arch |
| `review` | no | — | — |
| `review-loop` | no | — | — |
| `apply` | yes | Phase 2 override, ASK-resolved or parked fork | matches superseded |
| `apply-loop` | yes | via the `apply` engine; deliberated agreements | matches superseded |
| `deliberate` | yes | always, on an accepted proposal | decision, arch |
| `deliberate-peer` | no | — (peers argue; agent A records) | — |

Publishing an entry is a separate contract from writing one — it is what
makes the entry survive the machine it was made on, since `.stenswf/` is
gitignored. Renderer:
[../scripts/publish-decisions.sh](../scripts/publish-decisions.sh); who
publishes where is stated once, in
[the Publication section](../README.md#publication).

**`decisions.md` is public text.** An entry's title, rationale and refs are
published to the issue and the PR and recorded in commits. Write the decision
and its reason, never private details about the owner or their setup: how they
answered, their accounts, machines or devices, or paths outside the repo. The
`Human (via coordinator):` label stays; it says who decided, and no more.

Recording is a third contract again: every skill that **commits** also emits
`Decision:` / `Rationale:` / `Touches:` trailers for whatever this branch has
not recorded yet. Form:
[conventional-commits.md](conventional-commits.md); rationale:
[Recording in git](../README.md#recording-in-git). A **parked** entry is
written and published but deliberately **not** recorded — an open question is
not a decision.

ASK-resolved and parked forks come from
[decision-escalation.md](decision-escalation.md); HITL escape-hatch resolutions
from [hitl-escape-hatch.md](hitl-escape-hatch.md); peer-deliberated agreements
from [deliberation-loop.md](deliberation-loop.md). Provenance stays with the
host skill — there is no `decision-escalation`, `hitl-escape-hatch`, or
`deliberate` source. A deliberated entry is marked instead by a
`delib#<issue>-<id>` token in `Refs:`, which points at the transcript without
spending `Source:` on the mechanism rather than the host skill.

## Parked decisions

A heavy decision reached with no answer obtainable (unattended) is
**parked**: write a pending `decision` anchor carrying a
`- **Status:** parked` field line, pointing at the comment where the full
tension lives: the URL `scripts/park.sh` printed, on the PR or the issue. On
resume the anchor is answered and the `Status:` line is removed (it becomes
an ordinary resolved `decision`).

Field form only — see the [schema](../README.md#schema). A bare
`status: parked` paragraph is the legacy form: still parsed by
[publish-decisions.sh](../scripts/publish-decisions.sh) so old anchors keep
their `⚠`, never written by a new one.

Severity rules for contradictions (consumed by `review`):

- `arch` → High
- `decision` → Medium (→ High if `Refs:` contains `AC#`)
- `parked` (a `decision` anchor with `status: parked`) → **High / blocking** —
  the work is not done until the parked decision is resolved
- superseded (`### ~~D<n>~~`) → ignored
