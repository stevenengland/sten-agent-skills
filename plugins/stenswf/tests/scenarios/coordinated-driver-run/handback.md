HANDBACK merge https://github.com/test-owner/stenswf-it/pull/7

Routed issues: #1 (request), #2 (PRD), #3-#6 (slices).
- PR and head: https://github.com/test-owner/stenswf-it/pull/7 at f8238c7387bebf3de294c70d4c31959870397104
- Loop outcome: converged (review-loop and apply-loop both LOOP_CONVERGED at f8238c7; marker comment, no formal approval because the PR is self-authored). Needs a human: none. Threads left open: PRRT_fake112 (four-line test-only block picker), PRRT_fake113 (test-only helper duplication), both below severity floor, impact Low.
- CI at f8238c7: test pass (1m0s).
- Parked items: none.
- Decided by coordinator:
  - #1: triage-issue-20261216T210554Z/C1 feature request — A — #1/D1
  - #1: prd-from-grill-me-20261216T210901Z/C1 archive only, never delete (owner answer) — A — #1/D2
  - #1: prd-from-grill-me-20261216T210901Z/C2 script only, README (owner answer) — B — #1/D3
  - #1: prd-from-grill-me-20261216T210901Z/C3 route ship's own move through archive-closed.sh — A — #1/D4
  - #1: prd-from-grill-me-20261216T210901Z/C4 approve PRD design — A — #1/D5
  - #2: prd-to-issues-20261216T211848Z/C1 approve four slices — A — #2/D14
  - #2: prd-to-issues-20261216T211848Z/C2 drop --run (owner delegated) — A — #2/D15
- Friction report:
  ambiguous_instruction: 2
  tool_failure: 3
  - ambiguous_instruction — prd-from-grill-me #1: lens-prompt.sh copies lens blocks naming skills bare though coordination-dispatch.md:23 wants absolute SKILL.md paths
  - ambiguous_instruction — prd-to-issues #2: prd-to-issues names no heartbeat role or beat sites
  - tool_failure — ship-light #3, #5, #6: route.test.sh fails when RUN is exported; tests/lib/sandbox.sh unsets STENSWF_* but not RUN
  Log: .stenswf/_feedback/ (log-issue.sh --trace coordinate-20261216T210515Z)

You merge: the driver never does.
