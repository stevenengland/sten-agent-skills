# Run B (coordinated): independent friction audit, coordinator checks and metrics

Auditor: an independent subagent working read-only (`post` row `abda1021…`). All times are UTC on 2026-12-14. Plugin citations point to the frozen copy `it86/plugin/` (f5838a2).

Sources:
- `journal.md` and `agents.tsv`: 24 run agents. The `post` rows (evaluator, auditor) are excluded everywhere.
- `friction/*.md`, `briefs/` and `scratch/`.
- From `run-b-capture/`: `gh.log` (792 lines), `state.json`, `origin-log.txt`, `stenswf/` (decisions.md ×6, `_runs/*/state.md` ×13, `_feedback/2026-12-14.jsonl`).
- The 24 subagent transcripts, plus the main session transcript for the coordinator's usage.

## How the audit was done

- **Failed commands:** every `tool_result` with `is_error`. I read each command and output, and also checked gh.log for `exit != 0`; there were none.
- **File access:** I extracted every Bash command and Read/Grep/Glob path from every agent. Then I searched them for the journal, `agents.tsv`, owner-intent, `/home/user`, other steps' `friction/` and `scratch/`, and `/tmp` writes.
- **Stalls:** I flagged every gap of 75 s or more between consecutive transcript events.
- **Git writers:** I built a timeline of every git-writing command (commit, push, merge, fetch, `prd_push`, `run_effect push`) per agent.
- **Envelopes:** I checked every SubagentHandback for DECISION_NEEDED, SUBAGENT_REQUEST and NEXT_STEP counts and for its last non-empty line.
- **Source labels** (same as run A):
  - `both`: a friction note reports it, and the transcript, gh.log, the run record or the journal independently shows it.
  - `self-reported`: only the note shows it.
  - `audit only`: no note mentions it.
  - Worker slips are listed but not counted.
- **Limitation:** my attempt to read the owner-intent sheet was denied by the permission classifier. Statements about the sheet's content come from the coordinator's journal and the owner's answers, and are marked *unverified*.

## Part 1: Skill findings by step

### Step 01: triage-issue #1 (worker a907a892, request handoff-explore)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S01-1 | The feedback baseline snippet `wc -l < "$FB_LOG" 2>/dev/null` prints a bash error when the log does not exist yet, because the redirection fails before `2>/dev/null` applies. The value falls back to 0. | misread (cosmetic) | self-reported (labelled harness; it is a snippet bug) | friction 01 | skills/triage-issue/SKILL.md:81 |
| S01-2 | `checkpoint_open` uses the first 60 characters of the question's first line as the pending anchor title, which cuts it mid-word ("…request (rout"). Nothing says the question's first line becomes the title. | workaround | both | #1/D1 before the edit; code: `head -n1 \| cut -c1-60` | scripts/run-record.sh:127; references/coordination.md:28-31 |
| S01-3 | No script completes the pending anchor (title and rationale with the `Coordinator:` prefix) or writes the `## Decided by coordinator` section. `checkpoint_applied` only drops `Status:`. The worker edited both with python. | workaround | both | python edit in the transcript; #1/decisions.md D1, §Decided | references/coordination.md:28-32, 61-75; scripts/run-record.sh:119-131 |
| S01-4 | The feature row says "If confirmed, exit", but only the linked coordination-triage says an exit first runs one Explore pass for the handoff. Confirming therefore costs a second turn with a SUBAGENT_REQUEST. | misread | self-reported | journal 16:03:44 | skills/triage-issue/SKILL.md:143; references/coordination-triage.md:35 |
| S01-5 | The digest comment (`publishIssueComment=true`) has no registered effect type, so it was posted with plain `gh issue comment`, outside the run record. | workaround | both | gh.log 16:05:05 `issue comment 1` | references/coordination.md:21-24, 55-59, 77-78; references/coordination-recovery.md:65-73 |
| S01-6 | The contract asks a read-only Explore item to write its own `.out.md`, which the `Explore` agent type cannot do. The coordinator ran it as general-purpose with a read-only instruction. | workaround | both (journal 16:03:44 + friction 02) | agents.tsv request rows | references/coordination.md:102-114; references/coordination-dispatch.md:19-26 |

### Step 02: prd-from-grill-me #1 → PRD #2 (worker ad31a8c2, 3 lenses)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S02-1 | The order of the class confirm relative to the handoff read and lens pass is unstated. The worker parked at Phase 0, which cost a separate round trip before the lens request. | stall | self-reported | C1 at 16:06:05, request at 16:07:16 | skills/prd-from-grill-me/SKILL.md:73-84 |
| S02-2 | Triage D1 ("feature/refactor") cannot pin the PRD class, so the coordinator answers nearly the same inference twice. | misread | self-reported | #1/D1 vs #1/D2 | skills/prd-from-grill-me/SKILL.md:60-74 |
| S02-3 | Anchors completed by hand (recurs from S01-3). | workaround | both | #1/D2–D6 python edits | references/coordination.md:28-32 |
| S02-4 | Lens prompts must paste three verbatim blocks, and no helper assembles them. They were built with a heredoc loop. | workaround | self-reported | /tmp/stenswf-1-dispatch.tv4sC5 | references/interview-lenses.md:96-101 |
| S02-5 | One DECISION_NEEDED per turn: C2, C3, C4 and C5 went out as four sequential round trips, with no way to batch independent checkpoints. | stall | both | journal 16:11:41 → 16:15:08 | references/coordination.md:26-34 |
| S02-6 | Lens verdicts are "never persisted", yet a checkpoint turn can end the worker. They were copied to scratch. | workaround | self-reported | scratch/02/lens-*.out.md | references/interview-lenses.md:63-64 |
| S02-7 | The safety skip needs a heartbeat freshness window, and no value is defined anywhere. 24 h was chosen and later accepted by the coordinator. | misread | both | #2/D9 | references/coordination.md:119-131 |
| S02-8 | No rule covers applying the uncontested part of an answer while one clause contradicts the record. | workaround | self-reported | #1/D3 + C3 | references/coordination.md:50-54 |
| S02-9 | The intake comment, the close of #1 and the digest comment are unregistered effects, so they were run by hand. | workaround | both | gh.log 16:16:43 ×2, 16:16:47 | references/coordination.md:55-59 |
| S02-10 | `issue_create` appends an action marker that then lands in `.stenswf/2/concept.md`. | misread | self-reported | concept.md last line | scripts/run-record.sh:239-240 |
| S02-11 | Answers given before the PRD existed stay in #1. No rule says whether they move to `#2/decisions.md`. | workaround | self-reported | #2 §Decided cites #1 anchors | references/coordination.md:67-68 |
| S02-12 | Condensing #1/D5 into #2/D1 dropped the human's hand-back ("name, subcommands and output were left to the skill"). Slices inherit only #2, so plan #3 could not see that output layout was already delegated, and it escalated the row shape to the human again (S04-4). | — | audit only | #1/decisions.md:35 vs #2/decisions.md:9 | references/coordination.md:67-68 (no carry-over rule) |

### Step 03: prd-to-issues #2 → slices #3–#6 (worker a113bd5e, request explore-modules)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S03-1 | The Explore fast-path ("already happened this session") cannot fire for a fresh coordinated worker. That meant one extra request (0.79 M tokens) although step 02's lenses had explored the same modules. | stall | both | journal 16:17:53 | skills/prd-to-issues/SKILL.md:44 |
| S03-2 | Anchor title truncation recurs: "…bikeshed " (D11). | workaround | both | #2/D11 pending title | scripts/run-record.sh:127 |
| S03-3 | `run_effect` discards the handler's stdout, so the new issue URL is lost and `SLICE_URL=$(gh issue create …)` cannot be used. Recovering the numbers took extra `gh issue list` searches. | workaround | both | `_rr_do … >/dev/null`; gh.log 16:21 (17 calls) | scripts/run-record.sh:261; skills/prd-to-issues/SKILL.md:233 |
| S03-4 | A checkpoint answer records one effect. C2 authorised 4 creations, which became unlinked effect checkpoints C3–C6. | misread | both | prd-to-issues state.md C3–C6 | references/coordination.md:55-57 |
| S03-5 | prd-to-issues has no coordinated NEXT_STEP line. The worker inferred `plan-light 3`. | workaround | both | handback 16:21:46 | references/coordination.md:80-88; skills/prd-to-issues/SKILL.md (none) |

### Step 04: plan #3 (worker af322908, requests orientation and lens-precedent)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S04-1 | Orientation and lenses are two sequential request sites, so there were two round trips before the first checkpoint. | stall | both | journal 16:23:00, 16:25:26 | skills/plan/SKILL.md:184, 204 |
| S04-2 | The PRD outline (`-  -  -`) and its conventions disagree on the shape of a non-issue row. | misread | self-reported | /tmp/prd-2.md:60, 76 | skills/prd-from-grill-me (PRD template output) |
| S04-3 | A human-tier item must go out as its own checkpoint before the approval: one more round trip. | stall | both | journal 16:28:57 | references/decision-escalation.md:197-200 |
| S04-4 | Unneeded human escalation: the human answered "your call; not the owner's call". The recorded decisions (#1/D5) had already left output to the skill. The tier rule asks for business intent "the recorded decisions do not settle", but the planner could not see #1 (S02-12). | unneeded-human | both | journal 16:29:06; owner 16:28:59 | references/decision-escalation.md:183 |
| S04-5 | There is no rule for a human-tier answer that delegates. #3/D13 is prefixed "Human (via coordinator)" although the planner chose the design. | workaround | both | #3/decisions.md:105 | references/coordination.md:63-66 |
| S04-6 | Anchor completed by hand (recurs). | workaround | both | D13 python edit | references/coordination.md:28-32 |
| S04-7 | The approval summary (C2, 3 tasks, ACs split) broke the task schema. After approval the plan became T10–T40 with ACs re-mapped, and nothing pointed at the schema rules before the approval site. | misread | both | feedback log `contract_violation` 16:34:34; journal 16:34:49 | skills/plan/SKILL.md:250-254; references/plan-task-template.md:12-13 |
| S04-8 | The approval record is stale. #3/D17, the `Decided by coordinator` digest and the run record still say "T10 → T20 → T30" after the plan became T10–T40. | — | audit only | #3/decisions.md D17 + §Decided; plan state.md C2 | references/coordination.md:61-75 |
| S04-9 | `run_effect` prints `replayed: <run>/C<n>` for a first-time effect, which reads like recovery. | misread | both | plan state.md C3 effect | scripts/run-record.sh:246, 261 |
| S04-10 | Digest comment posted with plain gh (recurs from S01-5). | workaround | both | gh.log 16:34:23 | references/coordination.md:77-78 |
| S04-11 | plan has no coordinated NEXT_STEP. The worker took `ship 3` from the coordinator's journal (see H1). | workaround | both | handback 16:34:40 "from your schedule" | references/coordination.md:80-88; skills/plan/SKILL.md (none) |

### Step 05: ship #3 (worker a5d76403, sole writer)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S05-1 | The PRD-scope title rule leaves the "PRD: " prefix and case undefined. Also, that line sits between the rows of the parameter table, which breaks the table. | workaround | both | pr create argv 16:39:57; line 16 is between rows 15 and 17 | references/pr-ci-merge.md:16 |
| S05-2 | `git add` of a tracked file under the ignored `.stenswf/` needs `-u`. | workaround | self-reported | commit 7a9065d | .stenswf/3/tasks/T40.md (template) |
| S05-3 | The row function name is not pinned (`classify` vs `row`). | misread | self-reported | – | .stenswf/3/tasks/T20.md |
| S05-4 | AC7 (a move failure exits 1) had no planned test. The worker added a fake `mv` test. | workaround | self-reported | commit 1823dc6 | skills/tdd/SKILL.md |
| S05-5 | `replayed:` on first-time effects (recurs). | misread | both | ship state.md C1–C3 | scripts/run-record.sh:261 |
| S05-6 | The wrap-up comment is an unregistered effect, posted by hand. | workaround | both | gh.log 16:40:09 | skills/ship/post-dispatch.md:189-194 |
| S05-7 | The deferred archive is orphaned. In PRD scope a non-waiting slice "defers its archive to the slice that waits", but every later slice was ship-light (`WAIT_FOR_MERGE=no`), so no slice waits. After the merge, `.stenswf/1`–`6` are all live, nothing is under `.archive/`, and the ship run record is stuck at `phase5`. | — | audit only (coordinator observed it, journal 16:57:31) | capture `stenswf/` listing; ship state.md | references/pr-ci-merge.md:264-270; skills/ship/post-dispatch.md:209-211 |
| S05-8 | ship (heavy) has no coordinated end instruction: no `PR_OPENED` + `NEXT_STEP` line like ship-light:510-511. The worker composed it correctly from the general contract. | misread | audit only | handback 16:40:31 | skills/ship/SKILL.md:39-41 vs skills/ship-light/SKILL.md:510-511 |

### Steps 06, 07b, 08: plan-light #4, #5, #6 (parallel; 07 dead, see H3)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S06-1 / S07b-1 / S08-1 | Base-ref ordering. The contract pins the read SHA "once, at intake" (recorded as master f5838a2), but the PRD-branch rule applies only after the Phase 0 blocker check. `base_ref "$RUN" "origin/<branch>"` returns the recorded SHA and ignores `<ref>`. All three workers overwrote the record by hand with `run_read_sha` (→ 8039da1). | workaround | both ×3 | state.md read_sha 8039da1; transcripts (06 16:41:18, 07b 16:41:43, 08 16:41:15) | references/coordination.md:146-159; scripts/base-ref.sh:30-33; skills/plan-light/SKILL.md:37, 130-138 |
| S06-2 | The read-only planner posts its decisions comment directly, not through `run_effect`. Whether issue comments are effects is unclear. | workaround | both | gh.log 16:42:47 `issue comment 4` | skills/plan-light/SKILL.md:386-390; references/coordination.md:21-24 |
| S08-2 | Overlapping rules on whether a rejected alternative in an easy call gets a `decision` entry. | misread | self-reported | – | skills/plan-light/SKILL.md:297-298 vs 381-384 |

Slip (not counted): all three ran `git rev-parse origin/main`, which exits 128 because the default branch is master, instead of `integration_base`.

### Steps 09–11: ship-light #6, #4, #5 (sequential sole writers on the PRD branch)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S09-1 / S10-2 / S11-2 | The brief template's SKILLS TO LOAD (`tdd`, `brevity`) conflicts with ship-light's "Load exactly: `tdd`, `clean-code`, `lint-escape`". 09 and 11 skipped clean-code; 10 read it. | misread | both ×3 | brief line 5; 09 transcript has no clean-code read | skills/coordinate/SKILL.md:27 vs skills/ship-light/SKILL.md:199 |
| S09-2 | The order of the visual-pr body vs `prd_push`/`pr_region` with an open PRD PR is unclear. | stall | self-reported | gh.log 16:46:33, 16:46:48 | skills/ship-light/SKILL.md:424-435 |
| S09-3 / S10-5 / S11-3 | `replayed:` on first-time effects (recurs). | misread | both ×3 | state.md C1–C6 | scripts/run-record.sh:261 |
| S09-4 | ship-light #6 never pinned a read SHA: its run record has no `read_sha`, although coordinated reads are pinned. | — | audit only | ship-light-20261214T164332Z/state.md | references/coordination.md:146-151 |
| S10-1 | The read SHA was pinned to master f5838a2 at intake, although #4's blocker is met only by PR #7 (same ordering defect as S06-1). It had no effect, because ship-light works in the PRD-branch working tree. | misread | both | state.md f5838a2 | references/coordination.md:146-159 |
| S10-3 | plan-light's T1 minimal GREEN already made the T2 test pass on arrival, so the worker ran Missed-RED recovery: a base export and a mutant. | stall | both | commit 4280b8e body; scratch/10 logs | skills/ship-light/SKILL.md:268-270; references/behavior-change-signal.md:223-234 |
| S10-4 | Unclear whether to append the decisions block with an open PRD PR. The worker skipped it. | stall | both | gh.log 16:52:31 | skills/ship-light/SKILL.md:442-451 vs references/pr-ci-merge.md:110-113 |
| S11-1 | Base-ref ordering, worked around by deferring the pin until after Phase 0 (→ 1755bc1). The worker chose this after reading step 10's friction note (H2). | workaround | both | state.md 1755bc1 | references/coordination.md:146-159 |
| S11-4 | The self-critique commit template is fixed to `refactor(...)`, but the only change was docs. | workaround | both | commit 270f23c `docs(...)` | skills/ship-light/SKILL.md:361-366 |

Slip (not counted): 11's `env.sh` lacked `B`, so `cat $B/plugin/skills/visual-pr/SKILL.md` read `/plugin/…` (16:56:32) and the call was retried.

### Step 12: review-loop PR #7 (worker ad3d2fef, requests thermo and deepening)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S12-1 | PRD-mode Steps 0–3 are replaced without naming where the delta patch goes, while thermo/deepening still name `/tmp/prd-$ARGUMENTS-diff.patch`. The worker wrote it by hand. That fixed path is shared with any concurrent PRD-mode run. | workaround | both | `git diff $MB..$HEAD_SHA > /tmp/prd-2-diff.patch` | skills/review-loop/SKILL.md:106-108; skills/review/prd.md:24-25, 137 |
| S12-2 | The first pass must end on a SUBAGENT_REQUEST before it posts any thread, so apply-loop waited on an empty PR for 223 s (16:58:00 → 17:01:43). | stall | both | 13 wait1 `threads-changed` | skills/review/SKILL.md:34; references/coordination.md:95-99 |
| S12-3 | The loop skills have no terminal token in a coordinated run. review-loop and apply-loop end in prose ("Decided by coordinator: none."), so the coordinator detects convergence by reading text, and no NEXT_STEP points at archiving after the merge. | — | audit only | handbacks 17:07:16, 17:17:13 | references/coordination.md:80-90 |

Slip (not counted): a multi-site finding got a hand-written anchor instead of `cross_anchor` (friction 12).

### Step 13: apply-loop PR #7 (worker a3e354b4, sole writer)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S13-1 | The convergence marker does not wake `wait_for_change`, so the worker waited idle for 588 s (17:06:45 → 17:16:33) after the reviewer converged at 17:07:04. gh.log shows a steady 9 polls a minute from 17:08 to 17:15. This is the same as run A's 5 instances: not fixed. | stall | both | transcript gap; scratch/13/wait2.out `timeout` | skills/apply-loop/SKILL.md:251; references/pr-conversation-loop.md:241 |
| S13-2 | The skip list leaves out Phase 1's grouping gate (coordinated `Kind: approval`). The worker followed apply-loop's "fix autonomously". | misread | self-reported | state.md has only effect checkpoints | skills/apply/prd.md:16-20 vs 90-103; skills/apply-loop/SKILL.md:127 |
| S13-3 | The first fix commit's trailer printed all 12 `#2/Dn` entries. | workaround | self-reported | commit 31da459 | skills/apply-loop/SKILL.md:133-140 |
| S13-4 | The end-of-session refresh `publish-decisions.sh pr "$ISSUE" "$PR"` (ISSUE = PRD 2) replaced the PR's decision block with #2/D1–D12. Slice #3's own D13–D17, including the human-delegated D13, are gone from the merged PR body, although "that PR's decision block stays the first slice's". | — | audit only | gh.log 17:16:42 `pr edit 7`; final body has D1–D12 only; .stenswf/3/pr-description.md had D1–D17 | skills/apply-loop/SKILL.md:264-269 vs references/pr-ci-merge.md:110-113 |

### Run level

| id | finding | source | evidence | path:line |
|---|---|---|---|---|
| R-1 | Run records never close. Only triage, prd, prd-to-issues and plan reach `phase: done`. plan-light is left at `phase4`, ship at `phase5`, ship-light at `phase6`, review-loop at `converge` and apply-loop at `summary`. No final phase is defined, so `_runs/` accumulates. | audit only | capture `_runs/*/state.md` | references/coordination.md:13-24 |

### Count of skill findings

These are instances; a recurring issue counts once per step.

| source | count |
|---|---|
| both | 43 |
| self-reported | 17 |
| audit only | 8 |
| **total** | **68** |

Recurring themes:
- base-ref ordering: 6 instances, steps 06, 07b, 08, 10, 11 and 09's missing pin.
- `replayed:` on first-time effects: 6.
- Anchors completed by hand, and title truncation: 7.
- Unregistered effect types for issue comments: 5.
- No NEXT_STEP in prd-to-issues, plan and ship: 3.
- Brief vs ship-light skill-load list: 3.
- One checkpoint per turn round trips: 4.

The 8 audit-only findings the workers missed:
- the orphaned archive (S05-7);
- the slice decisions dropped from the merged PR (S13-4);
- the lost hand-back that caused the unneeded escalation (S02-12);
- the stale approval record (S04-8);
- ship-light #6's missing pin (S09-4);
- the loops' missing terminal token (S12-3);
- ship's missing coordinated end (S05-8);
- the open run records (R-1).

## Harness and emulation findings

| id | finding | steps | source | evidence |
|---|---|---|---|---|
| H1 | **Workers read the coordinator's journal.** The coordinator suspected step 04 only, but 01, 02, 03 and 04 all ran `cat results/run-b/journal.md results/run-b/agents.tsv` as their first or second command. That tree was readable under the brief's "read only under it86" rule. 01 (16:02) and 02 (16:05) saw only setup rows. 03 (16:17) and 04 (16:22) saw the owner answers tagged with sheet item numbers ("[sheet 5]", "[sheet 9]"), the C5 BIAS NOTE quoting owner-sheet item 4 (the dry run shows title and closed date), and the coordinator's schedule with the F1/F8 test intents. 04 used that schedule for its NEXT_STEP. I found no visible effect on the output: D7's columns stayed without a title or closed date. Still, 03 and 04 are not blind to the owner sheet, and the coordinator moved the journal at 16:34:55. | 01–04 | audit (coordinator saw 04 only) | tool inputs; 03/04 tool results contain the journal rows |
| H2 | **Workers read each other's friction notes and scratch.** 02 read friction/01 and scratch/01. 04 read friction/03, 05 read friction/04, 10 read friction/09 and scratch/09, 11 read friction/09 and friction/10 and scratch/10 (×6), and 12 read scratch/11. 11 changed behaviour because of it (it deferred the pin, S11-1), so #5's F8 evidence is not independent. This is the same problem as run A's H12. | 02, 04, 05, 10, 11, 12 | audit only | tool inputs |
| H3 | **The dead worker 07 was misdiagnosed.** It put its first big `cat` and SubagentHandback(BLOCKED) in the same assistant message (msg …M3XYy2taffGXDEvJ, 16:40:51 and 16:40:54), so it reported "output never came back" before the read returned. The read had in fact succeeded: the output was over 30 KB and was persisted to tool-results. The journal's "transient tool failure" is wrong. The cause is a parallel handback plus large-output persistence. | 07 | audit only | 07 transcript message order |
| H4 | Output over 30 KB is persisted under `/root/.claude/projects/…/tool-results/`, so workers read files outside it86. This is harmless. | 01, 06, 08, 09, 10, 11 | self-reported (08) + audit | Read/cat of tool-results paths |
| H5 | Shell state is not kept between calls, so workers kept vars/env.sh files. One slip came from a missing variable (11). | 09–11 | self-reported | scratch/*/env.sh |
| H6 | **Owner simulation.** Sheet item 5 is internally inconsistent: it names `<N>/` and also "the same place ship archives" (journal 16:11:54). That produced the C3 contradiction checkpoint, so C3 was harness-induced. The owner also handed back "output layout" at C4, although by the coordinator's account sheet item 4 specifies what the dry run shows (title and closed date). The delivered `list` has neither. *Unverified: I was denied access to the sheet.* | 02 | journal + owner handbacks | owner 16:11:44, 16:13:37 |
| H7 | The coordinator has read the owner sheet (BIAS NOTE 16:15:08), so its coordinator-tier answers are not blind to owner intent. It declared this and did not act on it. | 02 | journal | – |
| H8 | The harness's coverage rule overrode `NEXT_STEP: /stenswf:plan-light 3` and sent #3 down plan+ship (heavy). #3's heavy route is therefore imposed, not skill-routed. | 04 | journal 16:22:02 | – |
| H9 | Model emulation: every subagent ran opus/medium whatever tier the skill named. All 806 API calls (subagents and coordinator) are `claude-opus-5-5`. | all | transcripts | – |
| H10 | gh.log noise: 6 `__sync` calls from origin.git and 1 `merge.sh` from `/home/user/sten-agent-skills` (the human merge). There were 0 non-zero exits, against run A's 44. | – | gh.log | – |
| H11 | shellcheck is absent, so apply-loop's suite command exits 1 on `command -v shellcheck`. | 13 | audit | 17:06:21 |
| H12 | The skills' feedback log got 1 entry (plan, `contract_violation`) for a run with about 70 friction instances, several of them `ambiguous_instruction` or `contract_violation` by feedback-log.md's categories. The brief's friction note displaced it; 02 says so explicitly. | all | audit | `_feedback/2026-12-14.jsonl` |
| H13 | Isolation otherwise held. No worker or request item read or wrote `/home/user/sten-agent-skills`, and only the owner read the sheet (`/home/user` appears only in a prompt's prohibition). Request items wrote only their `.out.md.tmp` and `.out.md`. The `/tmp` writes are skill-named (`/tmp/triage-1*`, `/tmp/slice-N*`, `/tmp/prd-2*`, `/tmp/stenswf-*-dispatch.*`, `/tmp/m.json` from pr-ci-merge.md) except the ad-hoc `/tmp/plan-3-digest.md` (04) and `/tmp/rl-prd-7.md` (12). | – | audit | tool inputs |
| H14 | Auditor note: I briefly created and then deleted two temp files (scratchpad `b-metrics.tsv` and `run-b/.audit-calls.tmp`) while extracting tool calls. Neither remains. | – | – | – |

Run A's H4 (script path rewrites) is resolved in run B. Every worker used the brief's `Scripts:` path, as coordination.md:137 now allows, and no call with the literal `../../scripts` failed.

## Part 2: Coordinator and contract checks

### Coordinator-tier answers (6)

| checkpoint | answer | tier check (decision-escalation.md:179-200) | verdict |
|---|---|---|---|
| triage C1: class | feature | "Confirmation of an inference (… triage class)" → coordinator (:189) | correct |
| prd C1: class | capability | same row | correct |
| prd C5: sketch + digest approval | A | "Artifact approval" → coordinator (:188), but the digest also settled D4 (eligibility), D5 (the safety-skip set), D7 (list columns) and D9 (the 24 h heartbeat window). D6–D8 were explicitly handed back by the human at C4. D4 is settled by the issue ("every plan I gave up on"). D5 and D9 decide what "anything I might still need" means. The skip set is conservative, but the 24 h window draws the line of the owner's "don't lose anything" intent. | **flagged, borderline**: D9 carries some business intent and should have been split out or noted to the human. Low impact (a reversible constant). |
| prd-to-issues C1: zero HITL | A | "HITL triage table" → coordinator (:189) | correct |
| prd-to-issues C2: 4 slices | A | "slice titles" confirmation → coordinator | correct |
| plan C2: plan approval | A | artifact approval → coordinator | correct tier. Process gap: the task list changed after approval (T40 added, ACs re-mapped), and the coordinator accepted it after the fact without a new approval (S04-7, S04-8). |

The coordinator also made decisions outside any checkpoint. None carries business intent:
- the coverage-rule reroute of #3 (H8);
- deferring review-loop and running plan-light ×3 in parallel against three NEXT_STEP review-loop lines;
- ship-light order 6 → 4 → 5;
- re-dispatching 07 as 07b;
- the concurrent 12/13 dispatch;
- the journal move;
- accepting the 1 left-open thread.

The deferral departs from coordinate/SKILL.md:45 ("NEXT_STEP — dispatch that skill next, or stop"). The contract has no rule for fanning several slices into one PRD PR. This is a contract gap, not a coordinator error.

### Human-tier checkpoints (4)

| checkpoint | correctly human? | owner response | verdict |
|---|---|---|---|
| prd C2: archive vs delete | yes. The issue says "I haven't decided" (business intent, :183). | answered (item 5), plus a wrong path correction | needed |
| prd C3: owner's `<N>/` vs ship's `<N>-<date>` | yes. It contradicts a recorded invariant (:184). | answered; the owner admits the mistake | needed, but harness-induced (H6) |
| prd C4: name and interface | yes. A released CLI surface is a one-way door (:187). | half answered: "script only" (item 9). "Name, subcommands and output layout: not the owner's call." | needed in part; the layout half was unneeded |
| plan C1: non-issue row shape | tagged [business] by the planner, and the coordinator may not lower a tier (coordinate/SKILL.md:42) | "Your call … [not the owner's call]" | **unneeded escalation**. It was already delegated by #1/D5, a hand-back that was lost in #2/D1 (S02-12, S04-4). |

### Anchors

- **Coordinator answers** carry `Coordinator:`: #1/D1, D2, D6; #2/D9, D11, D12; #3/D17.
- **Relayed answers** carry `Human (via coordinator):`: #1/D3–D5; #2/D1–D3; #3/D13.
- **`## Decided by coordinator` sections** are present in #1, #2 and #3, in the specified `- <run>/C<n> <decision> — <answer> — #N/Dn` form. #4–#6 had no checkpoints, and their workers reported "Decided by coordinator: none".
- **Digest comments** were posted (publishIssueComment = true), by plain gh (S01-5).

Defects:
1. #3/D13 attributes a planner choice to the human (S04-5).
2. #3/D17 and the #3 digest describe the pre-change plan (S04-8).
3. #2/D1 drops part of the human answer (S02-12).
4. Run-record `applied:` lines for triage C1, prd-to-issues C1/C2 and plan C2 lack the `Coordinator:` prefix. The contract asks for it only in anchors, so this is acceptable.
5. The merged PR's decision block lost #3/D13–D17 (S13-4).

### Single git writer: Pass

Git-writing commands by time:

| writer | window |
|---|---|
| ship 05 | 16:36:22–16:40:22 |
| ship-light 09 | 16:43:51–16:47:15 |
| ship-light 10 | 16:48:21–16:52:57 |
| ship-light 11 | 16:53:51–16:57:13 |
| apply-loop 13 | 17:03:23–17:06:27 (push) |

The windows do not overlap.
- The plan-lights fetched at 16:41:17 and 16:41:43, which fetch-only reads allow (coordination.md:172-173). They did no git write after that. 06 and 07b were still alive at 16:43:08 and 16:43:18 while 09 started at 16:43:12, but 09's first git op was at 16:43:51.
- review-loop (12) ran concurrently with 13 and used only `git diff`, `git show` and `git archive` into scratch.
- The coordinator wrote no git state during the run; merge.sh ran at 17:17:19, after 13 ended.
- origin-log shows a linear history f5838a2 → c3258a8, merged fast-forward.

### #85 regression checks

| check | verdict | evidence | vs coordinator |
|---|---|---|---|
| F1: a slice blocked by a slice shipping on the same PRD PR is not routed heavy | **Pass** | Plan-light #4, #5 and #6 are blocked by #3, which was open and closed only by PR #7. Each returned NEXT_STEP ship-light with no ROUTE_HEAVY (`blockers_unmet 5 3` → empty; `prd_scope` → pr 7). ship-lights 09–11 likewise. #3's own heavy route is the harness override (H8), not a blocker route. | confirmed |
| F8: reading from the unmerged PRD branch | **Fail, as specified** (the outcome was reached only by workarounds) | The documented call `base_ref "$RUN" "origin/<branch>"` is a no-op once intake has pinned (coordination.md:148 vs :158-159; base-ref.sh:32-33). 06, 07b and 08 overwrote the record by hand to 8039da1. ship-light #4 kept master f5838a2, #6 pinned nothing, and #5 got 1755bc1 only by reordering after reading 10's note. The code itself was right only because ship-light works in the PRD-branch working tree. | coordinator said "Partial"; corrected to Fail |
| F14: `PR_OPENED` vs `NEXT_STEP` in a coordinated shipper | **Pass** | ship #3 and ship-light ×3 end `PR_OPENED <url>` then exactly one final `NEXT_STEP: /stenswf:review-loop <url>` (coordination.md:82-88). Caveat: ship has no own coordinated end line (S05-8). | confirmed |
| F18: shared PR title and summary refreshed by later slices | **Pass** | The title was PRD-shaped from creation (`feat(stenswf): archive the .stenswf/ folders of closed issues (#2)`, 16:39:57). The visual-pr region was refreshed by 09, 10 and 11 (pr edit 16:46:33, 16:51:15, 16:56:30). The final "Special things to note" covers all four slices and "closes the PRD". Caveat: the decision block regressed at 17:16:42 (S13-4). | confirmed (adds the caveat) |
| F22: review reads the actual PR head | **Pass** | review-loop used `fetch_pr_head` (270f23c) and `CODE_ROOT=$(base_tree $HEAD_SHA)`, diffed MB..HEAD_SHA and fed thermo and deepening from that root. Pass 2 woke on `head-advanced c3258a8`. | confirmed |

## Part 3: Metrics

### Method

- **Tokens:** for each agent in agents.tsv (`post` rows excluded, 24 agents), I took the `type=="assistant"` lines with `.message.usage`, de-duplicated by `.message.id` (keeping the last line). I summed input_tokens, cache_creation_input_tokens, cache_read_input_tokens and output_tokens. "Total" is the sum of the four.
- **Counts:** API calls are the distinct message ids. Tool calls are the `tool_use` blocks.
- **Wall time:** first to last timestamped event in the transcript. Resumed workers include their idle time.
- **Model:** `.message.model`. Every call is `claude-opus-5-5`.
- **Owner:** split per answer by the timestamp of each de-duplicated call. Calls 1–5 (to 16:13:36) fall before slicing: 331,444 tokens. Call 6 (16:28:58) answered plan C1 for #3: 70,127.
- **Coordinator:** main session transcript `b65900eb-….jsonl`, assistant messages from 16:01:00 to 17:17:30, reported separately.

### Per agent / per step (worker + its requests)

| step | skill | agents | input | cache create | cache read | output | total | API | tools | wall (worker) |
|---|---|---|---|---|---|---|---|---|---|---|
| 00 | owner | 1 | 20 | 204,110 | 196,102 | 1,339 | 401,571 | 6 | 6 | 1,612 s (idle) |
| 01 | triage-issue (+handoff-explore 959,041) | 2 | 76 | 106,708 | 3,105,643 | 18,075 | 3,230,502 | 36 | 37 | 182 s |
| 02 | prd-from-grill-me (+3 lenses 3,522,496) | 4 | 204 | 286,178 | 10,164,147 | 90,619 | 10,541,148 | 96 | 101 | 704 s |
| 03 | prd-to-issues (+explore 787,739) | 2 | 100 | 116,041 | 4,343,613 | 30,653 | 4,490,407 | 47 | 49 | 278 s |
| 04 | plan (+orientation 1,373,417, +lens 2,027,559) | 3 | 200 | 254,824 | 10,884,889 | 84,288 | 11,224,201 | 96 | 100 | 759 s |
| 05 | ship | 1 | 142 | 140,773 | 10,235,638 | 31,065 | 10,407,618 | 71 | 75 | 342 s |
| 06 | plan-light #4 | 1 | 52 | 69,903 | 2,399,690 | 15,004 | 2,484,649 | 26 | 27 | 141 s |
| 07 | plan-light #5 (dead) | 1 | 4 | 13,005 | 104,443 | 754 | 118,206 | 2 | 3 | 7 s |
| 07b | plan-light #5 | 1 | 52 | 70,188 | 2,411,858 | 14,878 | 2,496,976 | 26 | 27 | 135 s |
| 08 | plan-light #6 | 1 | 52 | 70,368 | 2,327,380 | 14,173 | 2,411,973 | 26 | 28 | 135 s |
| 09 | ship-light #6 | 1 | 84 | 100,498 | 4,805,713 | 23,098 | 4,929,393 | 42 | 42 | 250 s |
| 10 | ship-light #4 | 1 | 110 | 118,754 | 6,918,906 | 26,831 | 7,064,601 | 55 | 56 | 335 s |
| 11 | ship-light #5 | 1 | 110 | 118,314 | 6,866,841 | 20,919 | 7,006,184 | 55 | 57 | 250 s |
| 12 | review-loop (+thermo 591,741, +deepening 927,824) | 3 | 124 | 205,393 | 6,413,035 | 37,075 | 6,655,627 | 61 | 64 | 585 s |
| 13 | apply-loop | 1 | 100 | 279,039 | 6,143,000 | 33,877 | 6,456,016 | 50 | 52 | 1,182 s |

### Per skill (workers only)

| skill | invocations | total | API | tools | per invocation |
|---|---|---|---|---|---|
| triage-issue | 1 | 2,271,461 | 23 | 23 | 2,271,461 |
| prd-from-grill-me | 1 | 7,018,652 | 53 | 54 | 7,018,652 |
| prd-to-issues | 1 | 3,702,668 | 36 | 37 | 3,702,668 |
| plan | 1 | 7,823,225 | 55 | 57 | 7,823,225 |
| ship | 1 | 10,407,618 | 71 | 75 | 10,407,618 |
| plan-light | 4 (1 dead) | 7,511,804 | 80 | 85 | 2,464,533 (3 effective, dead excluded) |
| ship-light | 3 | 19,000,178 | 152 | 155 | 6,333,393 |
| review-loop | 1 | 5,136,062 | 41 | 42 | – |
| apply-loop | 1 | 6,456,016 | 50 | 52 | – |

### Per role

| role | agents | total | share | API | tools | output | wall (sum) |
|---|---|---|---|---|---|---|---|
| worker | 14 | 69,327,684 | 86.7% | 561 | 580 | 353,037 | 5,285 s (88m05s) |
| request item | 9 | 10,189,817 | 12.8% | 128 | 138 | 88,272 | 809 s (13m29s) |
| owner | 1 | 401,571 | 0.5% | 6 | 6 | 1,339 | 1,612 s (mostly idle) |
| **subagents** | 24 | **79,919,072** | | 695 | 724 | 442,648 | |
| coordinator (main session) | – | 57,479,863 | – | 111 | 113 | 49,634 | run window |

### Request-item overhead

The 9 items total 10,189,817 tokens, 12.8% of the subagent total. By type:

| type | total |
|---|---|
| Explore-type (handoff-explore, explore-modules, orientation) | 3,120,197 |
| lenses (3 in step 02, precedent in step 04) | 5,550,055 |
| thermo | 591,741 |
| deepening | 927,824 |

By step:

| step | total |
|---|---|
| 01 | 959,041 |
| 02 | 3,522,496 |
| 03 | 787,739 |
| 04 | 3,400,976 |
| 12 | 1,519,565 |

The 6 request round trips are 01, 02, 03, 04 ×2 and 12. Run A had no in-session ship: its relays included 3 implementers and a refactor, about 2.49 M tokens. In B, ship works inline per ship/SKILL.md:39.

### Per slice (workers + requests; owner split; review cycle separate)

| slice | steps | workers + requests | request share | owner | human answers | API | tools | span / active wall |
|---|---|---|---|---|---|---|---|---|
| before slicing | 01–03 | 18,262,057 | 28.9% | 331,444 | 3 (+ "ready") | 179 | 187 | 16:02:14–16:21:46 (19m32s) |
| #3 heavy | 04–05 | 21,631,819 | 15.7% | 70,127 | 1 (handed back) | 167 | 175 | 16:22:02–16:40:31 (18m29s) |
| #4 lite | 06, 10 | 9,549,250 | 0% | 0 | 0 | 81 | 83 | 476 s active |
| #5 lite | 07, 07b, 11 | 9,621,366 (incl. dead 118,206) | 0% | 0 | 0 | 83 | 87 | 392 s active |
| #6 lite | 08, 09 | 7,341,366 | 0% | 0 | 0 | 68 | 70 | 385 s active |

- The lite average is 8,837,327 tokens per slice, review excluded.
- Heavy #3 is 2.45× the lite average, review excluded.
- The lite slices overlapped: plan-light ran in parallel 16:40:47–16:43:18, then the ship-lights ran serially 16:43:12–16:57:19.

### Per review cycle

| PR | slices covered | review passes | threads | review-loop | apply-loop | thermo + deepening | cycle total | per pass | per slice reviewed | span | idle on marker |
|---|---|---|---|---|---|---|---|---|---|---|---|
| #7 | 4 (#3–#6) | 2 | 7 (6 fixed, 1 left open) | 5,136,062 | 6,456,016 | 1,519,565 | 13,111,643 | 6,555,822 | 3,277,911 | 16:57:31–17:17:13 (19m42s) | 588 s (+223 s first wait on the request) |

### Human interventions and coordinator decisions

| phase | owner answers | merges | coordinator-tier answers | request round trips |
|---|---|---|---|---|
| setup | 1 ("ready") | – | – | – |
| before slicing | 3 (C2, C3, C4; C3 harness-induced, C4 half handed back) | – | 5 (triage C1, prd C1, C5, p2i C1, C2) | 4 |
| #3 heavy | 1 (plan C1, fully handed back) | – | 1 (plan C2) | 2 |
| #4–#6 lite | 0 | – | 0 | 0 |
| review / merge | 0 | 1 (PR #7, all slices) | 0 | 1 |
| **total** | **4 + setup** | **1** | **6** | **7 sites** (9 items) |

- Coordinator decisions: 6 checkpoint answers, 4 human relays, and about 8 routing or acceptance decisions (listed in Part 2).
- One real-user direction arrived mid-run (16:49:49, "fix findings right away"). It is meta and not counted.

### Run totals

- **Wall-clock span:** the journal runs 16:01:15 → 17:17:26, which is 76m11s (4,571 s). Agents were active 16:02:07 → 17:17:13 (75m06s).
- **Subagents (24 agents):** 79,919,072 tokens from 695 API calls and 724 tool calls:
  - input 1,430;
  - cache creation 2,154,096;
  - cache read 77,320,898 (96.7%);
  - output 442,648.
- **Coordinator:** 57,479,863 tokens (input 310; cache creation 148,757; cache read 57,281,162; output 49,634) from 111 API calls and 113 tool calls.
- **Grand total:** 137,398,935 tokens.
- **Model:** claude-opus-5-5 for all calls.
- **gh.log:** 792 calls, 0 non-zero exits.
- **Outcome:** PR #7 merged, closing #2–#6; #1 closed by the PRD step. `.stenswf/1`–`6` are left unarchived (S05-7).

### Run A vs run B

| metric | run A (attended) | run B (coordinated) | B / A |
|---|---|---|---|
| slices | 5 (1 heavy, 4 lite) | 4 (1 heavy, 3 lite) | – |
| PRs / review cycles / review passes | 5 / 5 / 11 | 1 / 1 / 2 | – |
| subagent tokens | 94,762,291 | 79,919,072 | 0.84 |
| coordinator tokens | 65,829,195 | 57,479,863 | 0.87 |
| grand total | 160,591,486 | 137,398,935 | 0.86 |
| wall-clock span | 8,037 s | 4,571 s | 0.57 |
| subagent tokens per slice | 18,952,458 | 19,979,768 | 1.05 |
| grand total per slice | 32,118,297 | 34,349,734 | 1.07 |
| subagent tokens per skill invocation (worker dispatch) | 4,120,100 (23) | 5,708,505 (14) / 6,147,621 (13 effective) | 1.39 / 1.49 |
| tokens per review cycle | 8,137,288 | 13,111,643 | 1.61 |
| tokens per review pass | 3,698,768 | 6,555,822 | 1.77 |
| review tokens per slice reviewed | 8,137,288 | 3,277,911 | 0.40 |
| human interventions per slice (answers + merges) | 2.8 (9 + 5) | 1.25 (4 + 1) | 0.45 |
| human answers per slice | 1.8 | 1.0 | 0.56 |
| answers judged "not the owner's call" | 6+ (whole or part) | 2 (C4 part, plan C1) | – |
| apply-loop idle on the convergence marker | 2,912 s (5 cycles) | 588 s (1 cycle) | – |
| wall per slice | 1,607 s | 1,143 s | 0.71 |
| skill findings (both / self / audit) | 74 (30 / 30 / 14) | 68 (43 / 17 / 8) | – |

What makes the two runs not directly comparable:
1. **PR scope:** A shipped one PR per slice. B shipped one PRD PR for all slices, so B had one review cycle where A had five, and one merge where A had five.
2. **Slice count and routing:**
   - A had 5 slices, B had 4.
   - A routed #4 heavy. B routed #3 heavy only by the harness coverage rule (H8).
   - B's plan-lights ran in parallel, and it includes a dead worker (07).
3. **Human tier:** A's owner answered everything through the main session as a relay. In B the coordinator answered 6 checkpoints itself, so B's human counts are lower partly by design. B's coordinator knew the owner sheet (H7).
4. **In-session ship:** in B, ship ran its tasks inline. A dispatched implementer and refactor relays (about 2.49 M tokens) and waited 833 s on merge.
5. **Different PRDs:** A's PRD had a skill plus a follow-up issue. B's was script only, with different owner hand-backs.
6. **Contamination:** in B, workers 01–04 read the coordinator journal (H1), and both runs cross-read friction notes.
7. **Cache state:** B ran right after A on the same session. Cache-read shares are 95.9% in A and 96.7% in B.
