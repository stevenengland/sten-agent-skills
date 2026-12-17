# Friction audit: run-b (driver run coordinate-20261216T210515Z, issue #1 to PR #7)

The auditor worked read-only. Sources were journal.md, agents.tsv, friction/01-13, briefs/, run-b-capture (gh.log, state.json, stenswf/_feedback), the plugin copy, and the 25 transcripts for owner, 01 to 13 and requests. Rows 16 (evaluator) and 17 (auditor) are excluded.

Labels:
- **both**: a friction note or journal entry, plus independent evidence from a transcript, gh.log, the feedback log or the plugin text.
- **self-reported**: a note only.
- **audit only**: found here, in no note.

## Headline

The run converged. Issue #1 became PRD #2 and slices #3 to #6, all on PR #7. CI passed at f8238c7, and both loops converged after one review pass and one delta pass. There were no gh failures: gh.log has 4 non-zero exits, all `outside` test-sandbox calls, which were dropped. No handover was missing or malformed. Every worker and request ended with a SubagentHandback as the only call in its message. Every worker's final message ended with the envelope its contract requires. Both owner questions were relayed verbatim: diffing the checkpoint text against the owner prompt shows them identical for C1 of step 02 and C2 of step 03.

The main cost was one test-isolation fault. Four ship workers rediscovered it independently, for about 43 min of gross wall time.

## Harness and emulation findings (H)

| id | finding | label | evidence | cost |
|---|---|---|---|---|
| H1 | The coordinator did not pass on the known RUN-leak workaround. It recorded finding (a) at 21:50:37 after step 05. Yet briefs 07, 09 and 11 differ from 05 only in the step number (`diff 05-ship-light.md 07-ship-light.md`), so workers 07, 09 and 11 each rediagnosed it. The brief forbids reading other steps' notes, so the coordinator was the only channel. Root fault: S05-1. | audit only | briefs diff; journal 22:07:16, 22:24:52, 22:53:47 ("hit again") | about 20 min and 4.8M tokens across steps 07, 09 and 11 |
| H2 | The harness rule that keeps variables exported in scratch env.sh is what puts `RUN` into the test suites' environment. This rule triggered S05-1. | both | friction 07 §1, 09, 11 §1; transcripts | (counted under S05-1) |
| H3 | The Bash tool's 120 s default timeout moved long suite runs to the background in 05, 09 and 11 (one each). The brief asks for foreground `timeout 590` but does not mention the tool's timeout parameter. Workers then polled the task file under `/tmp/claude-0/...tasks/*.output` (05 at 21:39:55; 09 used `sleep 60; cat` at 22:19:05), which is outside /home/user/stenswf-it. | audit only | "moved to the background (ID: bijxm87g9 / b164nfl0y / b016s32kq)" | about 1 to 2 min each, plus out-of-tree reads |
| H4 | The output of the opening `cat SKILL.md coordination.md` (31 to 43 KB) exceeds the tool's inline cap. 13 of 13 workers got `<persisted-output>`. Several re-ran `cat` on the same or persisted file and got persisted again (01, 03, 08, 12) before switching to Read. | audit only | "Output too large" 1 to 2 times per worker | 1 to 3 wasted calls per worker, about 25 calls in all |
| H5 | The repo snapshot at 944591f already contains `plugins/stenswf/tests/scenarios/full-prd-runs/acceptance-run-b.md`, an evaluation of an earlier run of this same issue that names the delivered design. Triage's Explore cited it as a precedent, and prd-from-grill-me read it (21:09:39, 21:10:22). This undermines run independence. | both | friction 02 §2; transcripts 01r (21:07:54) and 02 | threatens validity, not time |
| H6 | /tmp is shared with other sessions. Leftover `/tmp/slice-3-*` files predated step 04. Worker 05's `ls /tmp` (21:45:53) listed foreign files (`al-*.md`, `S1-*.log`, `claude-*`). | both (04), audit only (05) | friction 04; transcript 05 | none, but a contamination risk |
| H7 | The named agent types were not available. Handoff-explore, thermo and deepening ran as general-purpose. | self-reported | journal 21:07:18, 22:56:59 | none observed |
| H8 | The brief template hardcodes `SKILLS TO LOAD: tdd, brevity`. The coordinator hand-edited it for each ship step. The step-02 brief was sent inline and not saved (briefs/ has no 02). | both | journal 21:18:36, 21:29:38; briefs/ listing | none |
| H9 | The relay brief for plan-review needed the snapshot path added, because the relay template covers only the dispatch dir. | self-reported | journal 21:21:15 | coordinator edits per request |
| H10 | "Append if it exists" invites listing the shared friction and scratch dirs, which the brief forbids. Steps 02, 05, 08, 10 (twice), 11 and 12 listed results/run-b/friction or scratch. No other step's file was opened. | audit only | `ls …/results/run-b/friction` in those transcripts | none |
| H11 | The fake gh answered a call made from outside the repo cwd (plan-light 08: `gh issue view 6` at 22:08:28, cwd /home/user/sten-agent-skills, exit 0, `outside`). A real gh would also have resolved the repo, so this is emulation leniency only. | audit only | gh.log 22:08:28 | none |

## Skill findings (S<step>-n)

| id | finding | label | evidence | cost |
|---|---|---|---|---|
| S01-1 | triage-issue Phase 0.2 says "do not cat" the body, but 0.4 says to read it. | self-reported | SKILL.md:103 vs :127 | none |
| S01-2 | The class confirm and the handoff Explore cannot be batched, so there is an extra round trip. | both | timeline: handbacks at 21:06:28 and 21:07:07, a separate request turn | about 40 s and 1 relay |
| S01-3 | The triage-handoff Explore has no role id in the subagent-tiers table. | self-reported | subagent-tiers.md:75-87 | none |
| S01-4 / S03-4 | The digest-comment post is not ordered against `run_close`. Triage and prd-to-issues both posted the digest after `closed:`, then had to re-stamp or re-close. | both | gh.log 21:08:18, comment 100 after run_close at 21:08:13; prd-to-issues C7 | about 3 extra calls each |
| S02-1 | `lens-prompt.sh` copies bare skill names, but coordination-dispatch.md:23 requires absolute SKILL.md paths. The worker appended paths by hand. | both | feedback log entry; prompts end "Load skills by these absolute paths" | 1 manual rewrite |
| S02-2 | No rule settles lens disagreements that are only about wording. | self-reported | interview-lenses §3 | none |
| S02-3 | FB_SINCE capture is linked only from the closing `## Feedback` section, so it was missed at start. | self-reported | SKILL.md:616-620 | the ping window was approximated |
| S02-4 | It is unclear whether an approval answer counts as a carried-over answer. The anchor was mis-cited, then fixed. | self-reported | coordination.md:112-118 | 2 calls |
| S03-1 | prd-to-issues names no heartbeat role or beat sites. | both | feedback log; transcript heartbeat `planner` | none |
| S03-2 | Step 5 quiz and 5b reflection are in the wrong order. | self-reported | SKILL.md:162-206 | none, the worker reordered |
| S03-3 | Unneeded human: "contradicting a recorded decision needs a human" escalated #2/D4, which was a coordinator answer. The owner delegated ("not the owner's call"). Root cause: the PRD lenses missed that `--run` could never take effect, which plan-review 03r1 caught. | both | friction 03; journal 21:23:30 and 21:23:43; owner transcript | 1 owner relay, about 60 s, plus a superseding D15 |
| S03-5 | PRD Conventions must be copied verbatim even after a decision supersedes them. Each slice carries an override note. | self-reported | issue-template.md; slices #3-#6 | none |
| S04-1 | plan-light (and its review) put the tests/README registration in the last task. codebase-design.test.sh fails once the new suite exists unregistered, so ship moved it into T1. | both | friction 05 §2; commit a2a6189; transcript 05 at 21:31:15 ("not ok - tests/README describes …") | 2 calls |
| S04-2 | `run_effect` reports `acted: <run>/C<n>`, the same shape as a checkpoint id, though no checkpoint was opened. | both | friction 04, 10, 13; outputs in 04, 08, 10 and 13 | none, but 3 workers paused on it |
| S05-1 | **RUN leaks into route.test.sh.** tests/lib/sandbox.sh unsets `STENSWF_*` but not `RUN`, so the replayed push block's `run_effect` hits the live run and gets "git push failed". All 4 ship workers failed the gate, and each diagnosed it from scratch (05 called it "flaky" first). Ship 07 never logged it to the feedback log. | both | feedback log (#3, #5, #6); gate logs in scratch 05, 07, 09 and 11 | **about 43.5 min gross (05: 873 s, 07: 331 s, 09: 445 s, 11: 961 s), 42 tool calls, about 6.6M tokens** |
| S05-2 | Ship's NEXT_STEP is `review-loop` while PRD slices remain. route_next overrode it 3 times. | both | journal 21:50:37, 22:07:16, 22:24:52; handbacks 05, 07 and 09 | none, the coordinator absorbed it |
| S05-3 | The repo CLAUDE.md asks for a CodeRabbit comment, and no effect type covers it. | self-reported | friction 05 §3 | none |
| S07-1 | No lint is configured, yet the gate requires `<lint>`. Three ship workers chose three different lints: 07 used `shellcheck -S warning`, 09 used `shellcheck -S error`, 05 and 11 used `check-skill-descriptions.sh`. | both (07), audit only (the inconsistency) | gate commands in transcripts | inconsistent evidence |
| S09-1 | The evidence-first order conflicts with evidence that quotes the gate's own results. | self-reported | pr-ci-merge.md:165-166 | none |
| S09-2 | The pr-body template has no category for boundary tests that pass before and after a change. | self-reported | ship-light/pr-body.md | none |
| S10-1 | `${BEHAVIOR_ACS}` in plan-light/artifacts.md:71-73 is never set. All 4 plan-light workers derived it with their own awk, and only 10 reported it. | both | transcripts 04, 06, 08 and 10 (`BEHAVIOR_ACS=$(extract_acs …)`) | 1 improvised step per plan |
| S11-1 | pr-ci-merge.md:364-369 prompts a capstone review, but coordination-route.md:75 says the capstone review is never routed. | both | journal 22:53:47; plugin text | none in this run |
| S12-1 | thermo and deepening must be requested mid-pass, so the turn ends holding unposted findings. The worker kept state in notes.md. | self-reported | review-loop SKILL.md:131 | 1 extra turn and relay |
| S12-2 | review-loop Phase 0 does not name `run_start` / `run_phase`. | self-reported | SKILL.md:44-67 | none |
| S12-3 | No helper prints a left-open thread's reply. The worker used a raw `gh api graphql`. | both | transcript 23:01:49; gh.log | 1 call |
| S12-4 | converge_or_hold's `approved-route` OUT token is undocumented. | both | transcript output `rc=0 out=[approved-route]` | none |
| S12-5 | The loop-state cache is not seeded, so the worker wrote `{cycle:0,…}` by hand. | self-reported | SKILL.md:194, 274 | 1 call |
| S12-6 | thermo rated test-only items High (the awk block parser). The implementer judged them Low and left them open "below severity floor", and the reviewer accepted. The rules allow this (review-finding-validation.md:17), but the severity calibration of the request output is off. | audit only | handbacks 12r1 and 13 | 2 threads posted, then left open |
| S12-7 | Parallel-pair stall: apply-loop sat in `wait_for_change` for 285 s (22:54:10 to 22:58:55) while review-loop waited on its relayed thermo and deepening request. review-loop then waited 168 s for the apply push. | audit only | stalls table | about 7.5 min of idle agent time |
| S14-1 | The handback and digest list owner answers (02/C1, 02/C2, 03/C2) under "Decided by coordinator". | both | journal 23:03:03; handback.md | reporting accuracy |
| S14-2 | `log-issue.sh` run outside a git cwd prints only "INCOMPLETE" and hides the cause. | self-reported | journal 23:03:03 | 1 coordinator retry |
| (obs) | Reviewers 10r1 and 12r2 found that `skills/apply/prd.md:63-67` has the same nesting inline `mv` that #2/D15 fixed in ship. It is a latent defect and stays out of scope. | both | 10r1 and 12r2 outputs | a follow-up is needed |

## Workers' own slips

| step | slip | label |
|---|---|---|
| 01 | Ran `run_close` before checking publishIssueComment (S01-4). Read SKILL.md 3 times (cat, cat, Read). | self-reported; audit only (re-reads) |
| 02 | Missed FB_SINCE at start. Mis-cited the C4 anchor, then fixed it. Wrote "Read and write only under…" into its own lens prompts and corrected it with `sed -i` (21:10:10). | self-reported; audit only (prompt fix) |
| 03 | Same digest-after-close order. Literal `\n` in slice body front-matter, fixed with sed (21:24:42). | self-reported; audit only |
| 05 | `tail -4` syntax error. Write before Read on archive-closed.sh. Declared the failure "flaky" before finding the cause. Diagnosed on a `git archive` of plugins/stenswf only, so it got false failures (README links, missing decision records), about 2.4 min. Ran `ls /tmp` and `git config --global -l` outside /home/user/stenswf-it. | audit only |
| 07 | Did not log the RUN leak through log-issue.sh, although the skill logs tool failures; the feedback log has #3, #5 and #6 only. Ran `git config --global/--system -l` outside the tree. | both (journal 23:03:03 + feedback log) / audit only |
| 08 | `gh issue view 6` without cd into the repo (H11). | audit only |
| 09 | 25 of 50 Bash calls skipped the `. env.sh &&` prefix, 16 of them running tests or git. Polled a background file with `sleep 60`. | audit only |
| 11 | Committed 78059f1 in the same command as a failing affected-test run. Wrote gate logs to /tmp/claude-gate-*. | self-reported |
| 12 | Wrote `/tmp/bash32-env.sh` outside scratch. Ran `ls /usr/local/bin/bash*` outside the tree. Listed the friction dir. | audit only |
| 13 | 19 of 36 Bash calls skipped the env.sh prefix. Incidentally, that is why its tests avoided the RUN leak. | audit only |
| 02, 05, 08, 10, 11, 12 | Listed the shared friction or scratch dirs (H10). | audit only |

Coordinator corrections to workers: none needed. Every resume was a plain answer relay. The coordinator overrode the ship NEXT_STEP 3 times (S05-2), routing as designed.

## Stalls (gaps of 75 s or more, with the call running)

All stalls were tool calls; no model-side gap reached 75 s.

| agent | calls ≥75 s | what ran |
|---|---|---|
| 05 ship-light | 6 (106 to 145 s) | gate full suite (×3), route.test.sh diagnosis, base-snapshot loop |
| 07 ship-light | 3 (103 to 134 s) | gate (×2), route diagnosis |
| 09 ship-light | 3 (120 to 143 s) | gate (×2), route.test.sh ×3 loop (backgrounded) |
| 11 ship-light | 7 (117 to 145 s) | affected tests, route ×3 (backgrounded), gate ×3, base comparison |
| 12 review-loop | 1 (162 s) | `wait_for_change` on the apply push |
| 13 apply-loop | 1 (285 s) | `wait_for_change` on the review threads (S12-7) |
| coordinator | 0 | largest gap 44 s (21:17:49 to 21:18:33) |

## Metrics

Wall time runs from an agent's first to its last event, idle waits included. Active time is the sum of START or RESUME to handback segments. Token totals are input + output + cache read + cache create, deduplicated by message id.

| step | role | wall s | active s | turns | tools | output tok | total tok |
|---|---|---|---|---|---|---|---|
| owner | owner | 1071 | 12 | 3 | 4 | 897 | 257,064 |
| 01 | triage-issue | 171 | 110 | 3 | 30 | 12,041 | 2,940,220 |
| 01r | handoff-explore | 43 | 43 | 1 | 8 | 5,347 | 590,208 |
| 02 | prd-from-grill-me | 539 | 367 | 4 | 50 | 41,319 | 6,714,540 |
| 02r1 | design-lens | 105 | 105 | 1 | 12 | 10,814 | 925,988 |
| 02r2 | strategy-lens | 82 | 82 | 1 | 12 | 8,708 | 926,672 |
| 02r3 | precedent-lens | 42 | 42 | 1 | 7 | 5,129 | 511,233 |
| 03 | prd-to-issues | 401 | 259 | 4 | 42 | 30,001 | 4,766,670 |
| 03r1 | plan-review | 90 | 90 | 1 | 15 | 9,688 | 1,259,910 |
| 04 | plan-light #3 | 220 | 140 | 2 | 30 | 16,044 | 2,886,135 |
| 04r1 | plan-review | 70 | 69 | 1 | 11 | 7,281 | 853,011 |
| 05 | ship-light #3 | 1246 | 1246 | 1 | 62 | 31,011 | 8,513,590 |
| 06 | plan-light #4 | 204 | 133 | 2 | 29 | 14,769 | 2,717,522 |
| 06r1 | plan-review | 61 | 62 | 1 | 9 | 6,616 | 678,219 |
| 07 | ship-light #4 | 757 | 758 | 1 | 74 | 34,194 | 9,673,762 |
| 08 | plan-light #5 | 210 | 139 | 2 | 31 | 15,308 | 3,055,657 |
| 08r1 | plan-review | 62 | 62 | 1 | 10 | 6,768 | 774,622 |
| 09 | ship-light #5 | 799 | 799 | 1 | 56 | 26,532 | 6,874,811 |
| 10 | plan-light #6 | 272 | 185 | 2 | 42 | 20,552 | 4,284,179 |
| 10r1 | plan-review | 76 | 77 | 1 | 18 | 8,111 | 1,470,405 |
| 11 | ship-light #6 | 1406 | 1406 | 1 | 79 | 32,852 | 9,925,654 |
| 12 | review-loop | 506 | 423 | 2 | 51 | 29,181 | 6,712,887 |
| 12r1 | thermo | 58 | 59 | 1 | 12 | 5,872 | 893,735 |
| 12r2 | deepening | 62 | 62 | 1 | 12 | 6,219 | 976,008 |
| 13 | apply-loop | 520 | 519 | 1 | 42 | 19,850 | 4,507,619 |

Per slice (plan-light + plan-review + ship-light):

| slice | tools | output tok | total tok | agent wall s |
|---|---|---|---|---|
| #3 | 103 | 54,336 | 12.25M | 1536 |
| #4 | 112 | 55,579 | 13.07M | 1022 |
| #5 | 97 | 48,608 | 10.71M | 1071 |
| #6 | 139 | 61,515 | 15.68M | 1754 |
| pre-slice (01 to 03 + 5 requests) | 176 | 123,047 | 18.64M | 1473 |
| review cycle (12, 12r1, 12r2, 13) | 117 | 61,122 | 13.09M | 1146 |
| **all workers and requests** (24 agents) | 744 | 404,207 | 83.43M | 8002 |

Per skill type:
- ship-light: ×4, 271 tools, 35.0M tokens, 4208 s. The RUN leak alone took about 6.6M tokens and 2610 s of this.
- plan-light: ×4, 132 tools, 12.9M tokens, 906 s wall.
- plan-review: ×5, 63 tools, 5.0M tokens, 359 s.
- The 3 lenses together: 2.4M tokens, 105 s of parallel wall time.

Per review cycle:
- **Pass 1 (full, head d279c94):** 22:53:43 to 22:58:45, about 302 s. It includes the thermo and deepening request (relay 12 s out and 8 s back; the items ran 59 and 62 s in parallel). 5 threads were posted.
- **Apply pass:** 22:54:10 to 23:01:30. 285 s waiting, then about 155 s of fixes. 3 commits, 1 push.
- **Pass 2 (delta d279c94 to f8238c7):** 22:58:47 to 23:02:08, 201 s, of which 168 s waited for the push. It converged.

Relay and coordinator overhead: 34 coordinator-only intervals, when no agent was active, total 490 s, which is 6.9% of the 7,067 s run (21:05:16 to 23:03:03). The median is about 11 s and the largest 44 s. The coordinator's own tokens were not measured: its transcript is not among the audit sources. The coordinator made 6 decisions: 01/C1, 02/C3, 02/C4, 03/C1, 03/C2 (within the owner's delegation), and the routing overrides.

Human interventions:
- The simulated owner was asked 3 questions in 2 relays (02/C1 and C2 together, then 03/C2) and spent 12 s active.
- One of the 3 answers (03/C2) was "not the owner's call", so it was an unneeded human (S03-3).
- The final merge by the simulated owner (merge.sh, 23:03:08) is a harness step.
- No real human intervened.

## Counts

| label | H | S | slips | total |
|---|---|---|---|---|
| both | 4 (H2, H5, H6, H8) | 16 | 1 (07) | 21 |
| self-reported | 2 (H7, H9) | 14 | 4 (01, 02, 03, 11) | 20 |
| audit only | 5 (H1, H3, H4, H10, H11) | 2 (S12-6, S12-7) | 6 (05, 08, 09, 12, 13, dir listing) | 13 |
| **total** | 11 | 32 | 11 | 54 |

Mixed-label rows are counted once, under their strongest label. For example, H6 and S07-1 count as both, and the slip rows for 01 to 03 count as self-reported.

## Five most costly findings

1. **S05-1 + H1 + H2, the RUN leak into route.test.sh.** All 4 ship gates failed on it. It cost about 43.5 min gross, 42 calls and about 6.6M tokens. After step 05 it was rediscovered 3 more times because the workaround was never passed on in the briefs.
2. **H5, a contaminated snapshot.** acceptance-run-b.md from an earlier run of this same issue sits in the repo at the read SHA and was cited by Explore and read by the PRD step. This undermines the run's independence more than its time.
3. **S03-3, an unneeded human plus a late decision reversal.** The PRD lenses missed that `--run` could never take effect. Plan review caught it at slicing. The contradiction rule then sent a coordinator-tier decision to the owner, who delegated it back. The cost was 1 owner relay, about 60 s, and a superseded D4.
4. **S12-7 + S12-1, the parallel-loop stall around the mid-pass request.** apply-loop idled 285 s and review-loop 168 s. There was 1 extra relay turn.
5. **H4 + H3, tool output and timeout limits.** About 25 wasted re-read calls across 13 workers. Long suite runs were auto-backgrounded in 3 ship workers, which led to polling outside the tree.
