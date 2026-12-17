# Friction — step 01 triage-issue #1 (turn 1)

1. kind: misread
   what: Phase 0.2 says "confirm fetch; do not cat" the body, but Phase 0.4 says "Read the title, body and comments" to classify. I cat'd the 6-line body (and empty comments) in the fetch command itself to classify.
   instruction: plugin/skills/triage-issue/SKILL.md:103 vs :127
   evidence: fetch command printed `6 /tmp/triage-1-body.md`, then the body text; no harm, body is 6 lines.

2. kind: misread (judgment, no stall)
   what: Feature route says the exit "needs one Explore pass (a SUBAGENT_REQUEST) when none ran yet". Batching rule allows one SUBAGENT_REQUEST with the confirm only if its items "need none of those answers". The handoff Explore is only useful if the class is confirmed, so I emitted the confirm alone; the Explore request follows on the next turn (one extra round trip if confirmed).
   instruction: plugin/skills/triage-issue/SKILL.md:139; plugin/references/coordination.md:59-63
   evidence: checkpoint triage-issue-20261216T210554Z/C1 opened, no dispatch dir created.

# Turn 2 (after C1 answer)

3. kind: misread (judgment)
   what: The triage-handoff Explore pass has no role id in subagent-tiers.md's table; I used `explore` (fast/medium start) and moved it to standard/medium because it must propose candidate designs and answers, not only retrieve.
   instruction: plugin/references/coordination-triage.md (handoff: "runs one (thoroughness: medium)"); plugin/references/subagent-tiers.md:75-87
   evidence: SUBAGENT_REQUEST item handoff-explore, dispatch dir /tmp/stenswf-1-dispatch.lrlMCI

# Turn 3 (after the Explore result)

4. kind: misread
   what: I wrote the handoff, ran run_close, and only then checked publishIssueComment (true), so the digest comment was posted after the run closed and after the first intake-hash stamp. I posted it with run_effect (it was recorded as triage-issue-20261216T210554Z/C2), re-stamped the handoff's intake hash, checked handoff_current, and re-ran run_close. The handoff rule "Triage hashes after it posts any digest comment" is in coordination-triage.md, but the digest step is not named on the E-prd/feature exit path in the skill.
   instruction: plugin/references/coordination.md:108-110; plugin/references/coordination-triage.md:11-13; plugin/skills/triage-issue/SKILL.md:139
   evidence: gh.log 2026-12-16T21:08:18Z `issue comment 1` (comment 100); intake hash 9741b5e3… → 97320c2a…; run_close printed `closed:` both times.

5. kind: harness/observation
   what: Explore found the issue's premise partly outdated: scripts/archive-closed.sh already moves closed issues' trees to .stenswf/.archive at ship/ship-light start (verified at the snapshot, lines 16-28). This is recorded in the handoff for prd-from-grill-me; it did not change the route.
   instruction: n/a
   evidence: /tmp/stenswf-base-944591f…/plugins/stenswf/scripts/archive-closed.sh:16-28
