# 07 ship-light #4 — friction

## 1. A full-suite failure caused by the shipper's own exported RUN
- kind: workaround
- what happened: the first clean-tree gate ended `gate: fail 1`. `route.test.sh` failed one case ("the shared push block, PR creation failing, replayed"; it expected `gh pr create failed` and got `git push failed`). It failed the same way on a detached worktree at the base commit 0ecaeb4, so it first looked pre-existing. The cause was my own shell: I export `RUN=ship-light-…` (with STENSWF_SKILL/ISSUE/TRACE) from scratch/07/env.sh so that later commands keep it. The test runs the skill's `${RUN:--}` push block in a child shell, and the inherited RUN made `run_effect` record against a run that its sandbox repo does not have. Re-running the gate under `env -u RUN -u STENSWF_ISSUE -u STENSWF_SKILL -u STENSWF_TRACE -u ARGUMENTS …` gave `gate: pass`.
- instruction: plugin/references/pr-ci-merge.md:95 (the gate runs the suite in the caller's environment). plugin/references/coordination.md:29-30 (`"${RUN:--}"` sites read RUN from the environment). Nothing warns that a coordinated worker's RUN leaks into the suites.
- evidence: scratch/07/gate.log ends `bash plugins/stenswf/tests/route.test.sh -> rc=1 # pass 191 fail 1` / `gate: fail 1`. `env -u RUN bash plugins/stenswf/tests/route.test.sh` gives `# pass 192 fail 0`. scratch/07/gate2.log ends `gate: pass`, on candidate e539278.

## 2. shellcheck is not a configured lint
- kind: misread (minor)
- what happened: the gate needs `<lint>`, but the repo has no lint config or CI lint. I used `shellcheck -S warning` on the changed script and fixed two new SC2046 warnings (commit e539278). That was my own choice, not a project rule.
- instruction: plugin/references/pr-ci-merge.md:95, plugin/references/behavior-change-signal.md:192
- evidence: `grep -rln shellcheck` finds only `# shellcheck source=` directives and docs. No workflow file exists in the repo.
