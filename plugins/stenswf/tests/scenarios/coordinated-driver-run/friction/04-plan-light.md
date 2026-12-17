# 04 plan-light #3 — friction (turn 1, up to plan-review request)

- kind: harness. /tmp held slice-3 files this step did not write (`/tmp/slice-3-conventions.md`, `-now.md`, `-wtb.md`), left by an earlier step that shares the /tmp namespace. The skill's own extraction overwrote the five files it names, so nothing changed. Instruction: plugin/skills/plan-light/SKILL.md:91-101. Evidence: `wc -c /tmp/slice-3-*.md` in Phase 0 listed 8 files.
- kind: misread (near miss, no effect). `run_effect "$RUN" publish_issue 3` reported `acted: plan-light-20261216T212551Z/C1` on stderr. The ID has the checkpoint form `<run>/C<n>`, but no checkpoint was opened. Instruction: plugin/skills/plan-light/SKILL.md:397; plugin/references/coordination.md (Intake: "reports `acted: <id>`"). Evidence: command output `https://github.com/test-owner/stenswf-it/issues/3#issuecomment-104` / `acted: plan-light-20261216T212551Z/C1`.

# turn 2 (after plan review)
- none. The review raised one finding (reorder so the classifier lands with the sweep) and one note (header usage); both applied, nothing rejected, no human-tier checkpoint, decisions.md unchanged so no republish.
