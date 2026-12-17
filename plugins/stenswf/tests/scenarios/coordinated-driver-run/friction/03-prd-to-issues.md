# 03 prd-to-issues — friction (turn 1: up to the Step-5 confirm checkpoint)

- kind: misread (ambiguity, resolved by guess)
  what: the skill never says which heartbeat role it beats as, or where; coordination.md lists roles planner/shipper/applier/reviewer/driver. I beat as `planner` at step-1 and step-5.
  instruction: plugin/references/coordination.md (## Heartbeat, roles line); plugin/skills/prd-to-issues/SKILL.md:24 (only "follow coordination")
  evidence: `bash $S/heartbeat.sh 2 planner "$RUN" prd-to-issues step-5` → rc 0; logged via log-issue.sh ambiguous_instruction.

- kind: workaround
  what: Step 5 says to quiz and iterate until approved, and Step 5b (reflection) comes after, so a reflection change would force a second quiz round trip. I ran the 5b reflection questions before opening the Step-5 checkpoint, so the quiz shows the reflected set; the plan review (5b) still follows the confirm answer.
  instruction: plugin/skills/prd-to-issues/SKILL.md:162-206
  evidence: checkpoint prd-to-issues-20261216T211848Z/C1 opened after reflection; slice set in scratch/03/slices.md.

# turn 2 (C1 answer → plan-review request)

none

# turn 3 (plan review → C2)

- kind: workaround
  what: plan review change 1 reverses a recorded clause (#2/D4 "caller's run exempt via --run") that the PRD stage settled. The PRD-stage lens did not catch that ship's archive block never runs in a coordinated run, so the human-tier checkpoint costs an extra round trip at slicing time.
  instruction: plugin/references/plan-review.md ("Owner first"); plugin/references/decision-escalation.md (tier table: contradiction of a recorded decision → human)
  evidence: /tmp/stenswf-2-dispatch.8JFjWV/plan-review.out.md Change 1; checkpoint prd-to-issues-20261216T211848Z/C2.

# turn 4 (C2 answer → issues created, run closed)

- kind: misread
  what: Step 8 says to run `run_close`, and coordination.md says to post the digest only when `publishIssueComment` is true. Step 8 does not order the digest post before `run_close`. I closed the run first, then posted the digest as `run_effect issue_comment digest 2` (C7). The run record accepted an effect after `closed:`, and I ran `run_close` again.
  instruction: plugin/skills/prd-to-issues/SKILL.md:324-326; plugin/references/coordination.md ("Decided by coordinator", the digest-comment paragraph)
  evidence: run_close → "closed: prd-to-issues-20261216T211848Z"; then run_effect → issuecomment-103, "acted: …/C7".

- kind: workaround
  what: C2 drops `--run`, but the PRD's Conventions still name it, and the skill forbids editing the PRD body and requires copying Conventions verbatim. Each slice's "What to build" carries a note that #2/D15 overrides those lines. Step 5b's "re-quiz before step 6" was skipped because the coordinator's C2 answer already told me to revise and create the slices.
  instruction: plugin/skills/prd-to-issues/SKILL.md:205-206, 266-267; plugin/references/issue-template.md ("Copy … verbatim")
  evidence: issues #3-#6 bodies; .stenswf/2/decisions.md D15 (Supersedes: D4).
