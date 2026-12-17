# Friction — step 10 plan-light #6 (run plan-light-20261216T222509Z), turn 1

- kind: workaround
  what: The plan-light.json template uses `${BEHAVIOR_ACS}` ("the space-separated id list it produces"), but no step or script sets it; `extract_acs` prints `AC<n>\t<tag>\t<text>` records. I derived it myself with `extract_acs /tmp/slice-6.md | awk -F'\t' '$2=="behavior"{print $1}'`.
  instruction: /home/user/stenswf-it/plugin/skills/plan-light/artifacts.md:71-73
  evidence: `grep -n BEHAVIOR_ACS plugin/scripts/extractors.sh` → no match; result `"behavior_change_acs": ["AC1","AC2"]` in .stenswf/6/plan-light.json.
- kind: misread (minor)
  what: `run_effect ... publish_issue 6` reported `acted: plan-light-20261216T222509Z/C1`, an ID in the same `<run>/C<n>` form coordination.md gives checkpoints, though no checkpoint was opened. Unclear whether a later checkpoint_open would collide or whether run_close treats it as a checkpoint.
  instruction: /home/user/stenswf-it/plugin/references/coordination.md:24-28 vs :37-39
  evidence: publish_issue output "https://github.com/test-owner/stenswf-it/issues/6#issuecomment-108 / acted: plan-light-20261216T222509Z/C1".

## Turn 2 (after plan review)
none — the review returned one finding (C1, the Phase 5 closing message). It was applied to T1, decisions.md was unchanged so nothing was republished, and run_close succeeded.
