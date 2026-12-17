# Friction — 02 prd-from-grill-me (turn 1: lens dispatch)

1. kind: workaround — The dispatch contract says each request prompt names every skill to load by its absolute SKILL.md path, but `lens-prompt.sh` copies the lens blocks verbatim, which name skills by bare name (`SKILLS TO LOAD: architecture, brevity`). I appended a line with the absolute paths to each prompt.
   Instruction: plugin/references/coordination-dispatch.md:23 vs plugin/references/interview-lenses.md:159,175,194 (and plugin/scripts/lens-prompt.sh).
   Evidence: /tmp/stenswf-1-dispatch.eN6rYI/*.prompt.md end with "Load skills by these absolute paths: …".
2. kind: harness — The repo snapshot at the read SHA already holds `plugins/stenswf/tests/scenarios/full-prd-runs/acceptance-run-b.md`, an acceptance evaluation of an earlier run of this same issue #1 (it names the delivered design `archive-closed.sh list|archive [N...]`). The triage handoff cites it as a precedent, so lenses can copy an earlier run's answer instead of researching.
   Instruction: none (fixture content). Evidence: sed -n 1,5p $CODE_ROOT/plugins/stenswf/tests/scenarios/full-prd-runs/acceptance-run-b.md; .stenswf/1/triage-handoff.md "Candidate designs" item 1.

# Turn 2: lens verification and checkpoints

3. kind: misread (near) — The design and precedent lenses proposed different output vocabularies for `list` (design: `would move →` / `kept: <reason>`; precedent: `archive` / `keep: <reason>`). Neither the lens contract nor the classifier says how to settle a disagreement that is only wording. I picked design's because it matches the existing stderr `kept #N:`.
   Instruction: plugin/references/interview-lenses.md §3 "When lenses recommend different options, investigate". Evidence: $DIR/design-lens.out.md Q4 vs precedent-lens.out.md Q8.
4. kind: none further this turn — The C3 answer created a consequence (how the caller names its own run). I settled it as Q12 via the changed-premises rule, with no extra checkpoint.

# Turn 4: PRD write-up and close

5. kind: misread — I did not capture FB_SINCE at session start, as feedback-session.md asks. The SKILL.md only links that file under its closing `## Feedback` heading, so I read it only at exit. I used the run ID's start time (2026-12-16T21:09:01Z) for the ping.
   Instruction: plugin/skills/prd-from-grill-me/SKILL.md:616-620; plugin/references/feedback-session.md:7-13. Evidence: `log-issue.sh --ping "2026-12-16T21:09:01Z"` → "1 workflow issues reported this session".
6. kind: misread (near) — `checkpoint_open … 1` anchored the approval checkpoint C4 in #1 as D5. I first cited it as "approval C4" in the PRD's carried-over anchor, then corrected the ref to #1/D5 after listing #1's anchors. The carry-over rule (coordination.md:112-118) does not say whether the approval answer itself counts as an answer to carry.
   Evidence: .stenswf/2/decisions.md D5.
