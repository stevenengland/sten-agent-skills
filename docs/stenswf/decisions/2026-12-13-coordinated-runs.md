# Decision: coordinated runs (2026-12-13)

Status: **adopted**.
Source: PRD #53, slice #55; request #46.
Refs: `plugins/stenswf/references/coordination.md`,
`plugins/stenswf/references/decision-escalation.md`,
`plugins/stenswf/references/interview-lenses.md`,
`plugins/stenswf/scripts/run-record.sh`,
`plugins/stenswf/skills/prd-from-grill-me/SKILL.md`.

## Decision

A coordinator session that dispatches stenswf skills is a third availability
value, `coordinated`, beside available and unattended. A coordinated skill
never prompts: at each checkpoint it emits one `DECISION_NEEDED` with a kind,
a tier and a checkpoint ID, and ends its turn. The coordinator answers
coordinator-tier checkpoints and relays human-tier ones. A run record keyed by
run ID lets a replacement worker resume and apply each answer once.

**Why this is not unilateral.** decision-escalation forbids one agent deciding
a heavy question alone. Here the skill makes a researched recommendation and
the coordinator accepts it after its own check: two agents agree, as in a
deliberation. Contradicting the record still needs a human.

## Consequences

- Attended and unattended ladders are unchanged.
- For coordinated runs only, interview-lenses' "availability never changes who
  decides" no longer holds; human-tier content still reaches the human.
- Coordinator answers are anchors (`Coordinator:` rationale, no new field) and
  listed in a `Decided by coordinator` digest the owner can audit and veto.
- The envelope tokens are defined once, in `coordination.md`;
  `tests/coordination.test.sh` checks that no other file restates them.

## Owner rulings

- The coordinator may settle two-way-door forks, confirmations, approvals and
  handovers; business intent, contradictions, one-way doors, forks with no
  sound winner and tactical compromises reach the owner.
- The supersession of "availability never changes who decides" applies to
  coordinated runs only.
- Workflow skills keep `disable-model-invocation`; reading SKILL.md by path
  works.

## External review

A second-opinion review before planning (PRD #53, comment of 2026-12-11)
revised the design:

- Human-tier content outranks the checkpoint's kind: a delegated approval never
  settles an open business rule.
- Run and checkpoint IDs exist from intake, in a run record that needs no
  issue, so a replacement worker can resume and an answer applies once.
- A subagent result counts only after an atomic publish; a failure gets an
  explicit marker.

## Rejected alternatives

#46's own proposal, part by part:

- **A separate `QUESTION` envelope.** A second wire format beside
  `DECISION_NEEDED`.
- **A per-repo escalation key.** Lets a config key shrink who decides; the tier
  table replaces it.
- **`STENSWF_ROOT` in every snippet.** Contradicts CLAUDE.md's script-path rule.
- **A committed `.stenswf/config`.** Writes one owner's workflow into every
  contributor's repo; policy lives in git config instead.

## Carved invariants

- No unilateral heavy decision.
- Merge is never automated.
- The anchor schema gains no field.
- With no coordinator, every skill behaves as before.
