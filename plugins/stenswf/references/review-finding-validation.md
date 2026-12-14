# Review finding validation

Treat every finding as a hypothesis, regardless of author.

1. Verify the diagnosis against the current code, requirements, active
   decisions, and tests. Reproduce behavior claims RED-first per
   [../skills/tdd/SKILL.md](../skills/tdd/SKILL.md). When the safe remedy
   only brings a doc or comment in line with what the code does, no test can
   fail first: reproduce the claim by a run or a test pinning the current
   behaviour, and cite that as the evidence.
2. **User-reachable or rejected.** A behaviour, security or ops claim is
   `confirmed` only when it reproduces through a user-reachable path, by the
   [reachability bar](review-proof.md#reachability-bar--real-actor-real-boundary)
   the reviewer is held to: a real actor, through an entry point they reach.
   A claim that reproduces only by calling internals with inputs no entry
   point produces is `rejected — not user-reachable`.
3. **The reviewer's proof is a hypothesis too.** When the finding embeds or
   names a proof, re-run it yourself against the current code; never trust
   its recorded output. Where it fits the repo's test conventions, adopt or
   adapt it into the test suite as the first failing test; otherwise write
   your own. Either way, do your normal job: behavioural and structural or
   integration tests, RED-first via `tdd`.
4. Derive the smallest safe remedy yourself — the reviewer's remedy is not
   authoritative. Scope drift alone does not justify reverting collateral work
   that enables, preserves, or repairs required behavior.
5. Report: `Diagnosis: confirmed | rejected | rejected — not user-reachable | inconclusive` ·
   `Evidence: <code/test/spec citations>` ·
   `Remedy: safe | unsafe | unknown — <minimum change, or none>` ·
   `Rollback: yes | no`.

Rejected or inconclusive → do not edit; record the evidence. Confirmed with no
safe remedy → block; never report it handled.

An `Unverified (environment)` claim is not a finding: never fix it. It waits
for a human, per
[review-proof.md](review-proof.md#when-the-environment-blocks-a-proof).

**Rollback** — intentionally reversing delivered behavior or a recorded
decision (ordinary code removal is not one) — is a **heavy decision**: ASK
with alternatives + recommendation, PARK when unattended, per
[decision-escalation.md](decision-escalation.md). YOLO and autonomous loops do
not supply that approval, and a parked PR thread stays unresolved and
unhandled.
