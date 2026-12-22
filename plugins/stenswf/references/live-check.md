# Live check — ask the owner to look

A planning question can hang on a fact only the live system holds. The agent
never runs a fresh live query: it asks the owner to look. Why:
[2026-12-22-live-checks.md](../../../docs/stenswf/decisions/2026-12-22-live-checks.md).

## When

The agent reads existing evidence itself: the repo and its history, the
issues, attached files, and logs or data someone already captured. A live
check, a fresh query of the live system (production data, logs, dashboards,
a third-party account), stays with the owner even when one of the agent's
connectors could run it. Ask only when both hold:

1. The fact decides a question in play.
2. The existing evidence cannot give it. Name where you looked.

Never ask for, or use, the owner's credentials, tokens or session: the owner
signs in and looks.

## The ask

Word it per [owner-questions.md](owner-questions.md), as an
[ASK](decision-escalation.md#the-ask-contract):

- **Decision**: the question the fact settles.
- **Context**: the fact needed and why it decides; where to look, or the
  exact read-only command; what to paste back — the smallest answer (a
  count, a status, one line), never a dump.
- **Alternatives**: the options, each tied to a value of the fact ("if the
  count is 0, …").
- **Recommendation**: by the fact's value — "if the count is 0, choose A;
  otherwise B". Never guess the fact: it stays unknown until the owner
  answers, and only the answer is recorded.

Coordinated: `Kind: decision`, `Tier: human` — only the owner can look.

## Recording

Record the command or place and the fact, never the raw output. Write
secrets, tokens and personal data as placeholders, as for a
[review proof](review-proof.md#where-proofs-live-and-run). Raw output stays
in the conversation; it never goes into `.stenswf/`, an issue or a PR.
Write "owner", never a person's name.

| Where | Form |
|---|---|
| Lens verdict | `evidence: live check by owner: <command or place> → <fact>` |
| Decision anchor `Rationale` (≤180 chars) | `live check by owner: <fact>` |
| PRD or plan text | `Live check by owner (<date>): <command or place> → <fact>` |

## Lenses never ask

A read-only lens that needs a live fact names it in its `uncertain:` field.
The parent asks.

## When nobody can answer

| Skill | Unattended | Coordinated |
|---|---|---|
| `grill-me` | attended only: just ask | — |
| `plan`, `plan-light` | PARK | human tier |
| `prd-from-grill-me` | parks with its heavy questions (Step 2a's park target) | human tier |
| `triage-issue` | `R-info`: the needs-info comment names the fact and where to look | human tier |
| `wayfinder` | a HITL `task` ticket holding the ask, parked per its run mode | — |
