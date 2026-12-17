# Friction — step 11, ship-light #6 (run ship-light-20261216T222956Z)

1. kind: workaround
   what: The delivery checkpoint's clean-tree gate failed twice on one case in route.test.sh ("the shared push block, PR creation failing, replayed"). The suite inherits the shipper's exported `RUN`. The test's `out_block` runs the push block with `env "$@"`, so `${RUN:--}` names the real run, `run_effect push` fails in the sandbox, and the case reads "git push failed" instead of "gh pr create failed". tests/lib/sandbox.sh:9 unsets STENSWF_SKILL/PHASE/ISSUE/TRACE but not RUN. I worked around it by running the gate with `env -u RUN`: gate pass, 192/192. I logged it as tool_failure in the skill's feedback log.
   instruction: plugin/references/pr-ci-merge.md:95 (clean-tree gate command); the harness rule to keep variables exported in scratch/11/env.sh is what put RUN in the environment
   evidence: scratch/11/gate.txt and gate2.txt: "FAIL plugins/stenswf/tests/route.test.sh / gate: fail 1"; gate-logs2/route.test.sh.log: "actual: HANDBACK blocked …/108 — git push failed"; scratch/11/gate3.txt (env -u RUN): "gate: pass". Standalone runs without RUN: 192/192 at HEAD and at base 41a39df.

2. kind: misread
   what: The rubberduck commit 78059f1 ran in the same shell command as the affected tests, so it was made although route.test.sh had just shown 1 failure. That failure was the env leak in point 1, not the change (docs only), but the before-commit checkpoint was not honoured in order.
   instruction: plugin/references/behavior-change-signal.md:255 (before each implementation commit: affected tests pass)
   evidence: command output "route: # pass 191 fail 1" then "78059f1"

3. kind: workaround
   what: The first gate run wrote per-suite logs to /tmp/claude-gate-*.log. That temp path is not one the skill names. I moved the logs to scratch/11/gate-logs/ and used scratch for the later runs.
   instruction: harness rules (temp files go in the scratch dir)
   evidence: scratch/11/gate-logs/
