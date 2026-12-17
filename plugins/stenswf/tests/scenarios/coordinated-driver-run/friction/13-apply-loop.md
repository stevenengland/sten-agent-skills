# Step 13 — apply-loop (PR #7), run apply-loop-20261216T225359Z

none

Observation only (no stall, no change to the run): `run_effect $RUN publish_issue 2`
reported `acted: apply-loop-20261216T225359Z/C1` on stderr although this run opened
no checkpoint; the effect ID uses the same `<run>/C<n>` shape as checkpoint IDs
(plugin/references/coordination.md:24-28 describes `acted: <id>` without saying
what the id is). Evidence: command output "acted: apply-loop-20261216T225359Z/C1"
after https://github.com/test-owner/stenswf-it/issues/2#issuecomment-121.
