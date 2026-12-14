# Run A (attended): independent friction audit and metrics

Auditor: an independent subagent working read-only. Sources: journal.md, agents.tsv (44 run agents; the `post` rows for the evaluator and this auditor are excluded), friction/*.md, briefs/, relay/, run-a-capture/gh.log, run-a-capture/stenswf/_feedback/2026-12-14.jsonl, and the 44 subagent transcripts under `/root/.claude/projects/-home-user-sten-agent-skills/b65900eb-8614-47c8-a8b0-209637486427/subagents/`. Plugin citations point to the frozen copy `it86/plugin/`. All times are UTC on 2026-12-14.

## How the audit was done

- **Failed or repeated commands:** I listed every tool_result where `is_error` is set, or whose text contains `Exit code [1-9]`, `command not found`, `No such file`, `not inside a git`, `parse error` or `rror:`. I then read each command and its result. I also listed every gh.log line with `exit != 0`.
- **Path rewrites and cwd:** I counted Bash calls that source or run plugin scripts by an absolute or repo-relative path (`$P/scripts`, `../plugin/scripts`, `$SC/`), calls that use the literal `../../scripts`, and calls that `cd` into a skill directory.
- **File access:** I extracted every absolute path from every tool input. Paths outside `it86/` were then checked against the `/tmp` names that the skills themselves use (grep of the plugin). I also flagged Bash calls that do not start with a `cd` and checked Grep/Glob calls for a missing `path`. Finally I searched for `owner-intent` and `/home/user/sten-agent-skills`.
- **Stalls:** I measured each gap of 75 s or more between consecutive transcript events and identified the tool call that was running during the gap.
- **Handovers:** I read the first and last line of every SubagentHandback message, every `HARNESS_*` line, and every `[handback-send-enforce]` event.
- **Source labels:**
  - `both`: the worker's note reports it, and the transcript, gh.log or journal independently shows the friction (an error, a workaround command, a wait, a journal flag).
  - `self-reported`: only the friction note shows it.
  - `audit only`: no friction note mentions it.
- Worker slips (the worker's own mistakes, not caused by the skill or the harness) are listed in the step tables as `slip`. They are not counted as skill findings.
- Harness and emulation findings are numbered H1 to H16 in their own section. They are not counted as skill findings.

## Part 1: Skill findings by step

### Step 01: triage-issue #1

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S01-1 | When the feedback log is missing, the baseline line `wc -l < "$FB_LOG" 2>/dev/null \|\| echo 0` leaks a stderr error. The redirection is opened before `2>/dev/null` applies. The result is still correct. | misread | both | tool results 13:47:08 and 13:47:45: `.stenswf/_feedback/2026-12-14.jsonl: No such file or directory` | plugin/skills/triage-issue/SKILL.md:81; plugin/references/feedback-session.md:12 |
| S01-2 | The class confirm at Phase 0.4 stops the run for one human answer, by design. The owner confirmed it from the sheet. | stall (by design) | self-reported | journal 13:47:34 / 13:47:43 | plugin/skills/triage-issue/SKILL.md:143 |

### Step 02: prd-from-grill-me #1 → PRD #3, follow-up #2

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S02-1 | Step 2 says "do not read files directly", but the lens gate and the verdict check need direct reads to verify sources. The worker made ranged `sed -n` reads. | workaround | both | 13:51:29 `echo "FRICTION-CANDIDATE: gate … requires verifying …"`; ranged reads 13:50–13:54; feedback 13:58:40 | plugin/skills/prd-from-grill-me/SKILL.md:117 vs plugin/references/interview-lenses.md:65-72 |
| S02-2 | The Explore orientation claimed that ship-light archives its plan tree. That is wrong, and the lenses corrected it. | misread (subagent) | self-reported | relay/02-explore.out.md item 3 | plugin/skills/prd-from-grill-me/SKILL.md:115-125 |
| S02-3 | Two lenses claimed that `<N>-<date>-2` sorts last under `sort \| tail -1`. The §3 check refuted this. | misread (subagent) | both | 13:54:11 `printf … \| sort \| tail -1` | plugin/references/interview-lenses.md:233-246 |
| S02-4 | Step 5 points to decision-anchor-link.md for the grep-blame and surfaces test, but that file does not contain it. | workaround | self-reported (also logged to feedback 13:58:40) | `grep -n grep-blame plugin/README.md` → 743 | plugin/skills/prd-from-grill-me/SKILL.md:321-322; plugin/references/decision-anchor-link.md:1-9 |
| S02-5 | The PRD template says to write the issue number back into the front-matter, but the template has no field for it. | misread | self-reported | PRD #3 body (gh.log 13:58:03) | plugin/references/prd-template.md:3-12 |
| S02-6 | The run-record block is not explicitly gated on "Coordinated". The worker skipped it. | workaround | self-reported | no `.stenswf/_runs/` | plugin/skills/prd-from-grill-me/SKILL.md:27-33 |
| S02-A | The class-confirm question went to the human, and the owner answered "not the owner's call". | unneeded-human | audit only | journal 13:48:27 / 13:48:39 (owner label: not the owner's call) | plugin/skills/prd-from-grill-me/SKILL.md:73-74 |
| S02-B | The lens gate settled the archive naming `.archive/<N>-<YYYY-MM-DD>` as easy, without asking. The owner sheet wants `.archive/<N>/` with skip-on-collision. The decision surfaced only in the "Decided without asking" digest at the Step 4a approval, which the owner approved in bulk. A business-adjacent choice was treated as easy despite the rule "default to heavy on any uncertainty". | interpretation | audit only | journal 13:51:53 observation; Step 4a ask 13:56:25 | plugin/references/interview-lenses.md:67-77, :304-311; plugin/references/decision-escalation.md:48-61 |
| S02-C | The Step 3 heavy questions bundled technical sub-questions (the H1 naming, the H4 naming and scope) with owner questions. The owner returned those parts as "not the owner's call". | unneeded-human | audit only | journal 13:55:27 labels | plugin/skills/prd-from-grill-me/SKILL.md:167, :183-184 |

### Step 03: prd-to-issues #3 → slices #4–#8

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S03-1 | The triage table, including row 8 (a test-structure choice), went to the human, who handed it back as the worker's call. | unneeded-human | both | journal 14:01:07 "unneeded-human candidate: whole table was bikeshed" | plugin/skills/prd-to-issues/SKILL.md:55-58, :90-91 |
| S03-2 | The Step 5 quiz asks about granularity, dependencies, HITL/AFK and Lite flags. The human returned all of them as the worker's call. | unneeded-human | both | journal 14:02:05 "granularity etc. not owner's call" | plugin/skills/prd-to-issues/SKILL.md:167-169 |
| S03-3 | The feedback baseline must be captured "at session start", but no Process step does it, so the exit ping has nothing to compare against. | misread | self-reported | no SESSION_START_N in the transcript | plugin/skills/prd-to-issues/SKILL.md:302-306; plugin/references/feedback-session.md:7-14 |

### Step 04: plan #4 (heavy route)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S04-1 | The template allows one `Done when` line per task, but plan-self-review.sh needs at least as many `Done when` lines as there are ACs. The worker wrote one line per AC. | workaround | both | Done-when edits 14:08–14:09; feedback entry 14:10:49; `plan self-review: OK` | plugin/references/plan-task-template.md:31; plugin/skills/plan/scripts/plan-self-review.sh:77-78 |
| S04-2 | The approval checkpoint sent Q1–Q8 and the task split to the human. Only Q9 needed the human. | unneeded-human | both | journal 14:06:44 "Q1-Q8/split not owner's call" | plugin/skills/plan/SKILL.md:250-254 |
| S04-3 | AC8 says "one line" in tests/README, but codebase-design.test.sh also requires a run line. | workaround | self-reported | prototype run in scratch/04/proto | plugin/skills/plan/SKILL.md (Phase 0 ACs verbatim) |
| S04-4 | Same as S03-3: no step captures the feedback baseline. | misread | self-reported | no SESSION_START_N | plugin/skills/plan/SKILL.md:379-381; plugin/references/feedback-session.md:7-14 |
| S04-A | To make the "Expected: FAIL …" lines exact (`# pass 6 fail 10`, `# pass 16 fail 0`), the planner built a full prototype of archive-closed.sh and its test suite under scratch/04/proto. That is implementation work inside the planning skill, and the template does not ask for it. The decision is not documented, and it added one quoting retry. | interpretation | audit only | 14:09:22 `cp -r … proto`; 14:09:28 writes scripts/archive-closed.sh; 14:09:39 edits T10.md to `# pass 6 fail 10`; 14:10:25 sed `eval` syntax error, then retried via python 14:10:28/31 | plugin/references/plan-task-template.md:44-48 |
| slip | Quoting error in a `sed -i` on the prototype (exit 2), then retried. | slip | audit only | 14:10:25 | – |

### Step 05: ship #4 (heavy route)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S05-1 | PR_TITLE is defined only as "from task", which is ambiguous for a slice with several tasks. The worker wrote the title by hand. | misread | self-reported | PR #9 title | plugin/references/pr-ci-merge.md:14 |
| S05-2 | The dispatch.md sentence about the orchestrator reads at first like "work every task inline". | misread | self-reported | relay/05-T10.prompt.md | plugin/skills/ship/dispatch.md:22-25 |
| S05-3 | The plan contradicts itself: T30 says the README tree is complete, but file-structure.md plans an entry for it. The T30 implementer and the refactor pass caught it. | workaround | both | journal 14:15:15 (T30 relay noted the README `scripts/` tree incomplete); commit e4084ec | .stenswf/.archive/4-2026-12-14/tasks/T30.md:14 (plan artifact) |
| S05-4 | The exit ping counts every line in the date-wide feedback log, so it reported review-loop's 2 entries as ship's. | misread | self-reported | `_feedback` 14:22:21Z entries have skill review-loop | plugin/references/feedback-session.md:44-50 |
| S05-A | The branch slug is cut at 40 characters mid-word and ends in a dash: `impl/4-31-list-closed-stenswf-folders-in-a-dry-`. | interpretation (cosmetic defect) | audit only (for this step; self-reported at step 25) | journal 14:12:24; `gh pr list` output 14:34:15 shows the branch | plugin/skills/ship/SKILL.md:104 |
| slip | Read a nonexistent `plugin/skills/ship/scripts/ship-precheck` (no instruction names it). | slip | audit only | 14:11:18 exit 1 | – |

### Step 06: review-loop PR #9

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S06-1 | review-loop writes `/tmp/rl-$ISSUE.md`, but the slice engine reads `/tmp/slice-$ARGUMENTS.md`. The worker copied the file. | workaround | both | 14:18:30 `cp /tmp/rl-4.md /tmp/slice-4.md`; feedback 14:22:21 | plugin/skills/review-loop/SKILL.md:57 vs plugin/skills/review/slice.md:41,50,75 |
| S06-2 | The Architect gate reads `git diff --staged`, which is always empty under review-loop, and ignores DIFF_RANGE. | misread | both | feedback 14:22:21 | plugin/skills/review/slice.md:97-98 vs plugin/skills/review-loop/SKILL.md:106-108 |
| S06-3 | A read-only reviewer must run the suites at the PR head without touching the checkout it shares with apply-loop. No instruction says how. The worker used `git archive` into scratch. | workaround | both | 14:18:52 `git archive e4084ec … \| tar -x` → 37/37, 29/29 | plugin/skills/review-loop/SKILL.md:97-100 |
| S06-4 | The thermo subagent gets no decision context, so it re-litigated recorded D10. The worker dropped the finding. | misread | self-reported | relay/06-thermo.out.md | plugin/references/thermo-subagent.md:21-62 vs plugin/references/deepening-subagent.md:114-141 |
| S06-5 | It is unclear whether the engine's local `review/slice.md` output is still due when output is "redirected" to threads. | misread | self-reported | no `.stenswf/4/review/slice.md` | plugin/skills/review-loop/SKILL.md:62-63 vs plugin/skills/review/slice.md:230-278 |

### Step 07: apply-loop PR #9

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S07-1 | `wait_for_change` does not wake on the reviewer's convergence marker, which is a plain PR comment. The wait ran to its timeout. | stall | both | gap 14:21:53→14:31:00 (547 s); gh.log 14:22:15 `pr comment 9 … stenswf-converged` | plugin/skills/apply-loop/SKILL.md:251; plugin/scripts/pr-threads.sh:739-764; plugin/references/pr-conversation-loop.md:240-251 |
| S07-2 | "RED-first" is unclear for a doc-only remedy to a behaviour claim. | misread | self-reported | commit 155e537 | plugin/skills/apply-loop/SKILL.md:124-125; plugin/references/review-finding-validation.md:6 |
| S07-3 | The boundary ping would count the peer loop's feedback entries. The worker suppressed it. | workaround | self-reported | `tail -2` of the feedback log | plugin/references/feedback-session.md:29-35 |
| S07-A | The first pass found zero threads (it started together with review-loop) but still bumped the cycle counter, spending 1 of 5 cycles. | interpretation / cap waste | audit only (self-reported only at step 22) | 14:18:25 `loop_cycle_bump` + wait, 162 s gap, no threads | plugin/skills/apply-loop/SKILL.md:250 |

### Step 09: plan-light #5

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S09-1 | The lite-notes heredoc has a placeholder and an instruction to "populate" it, but no command for that. The worker used an awk extraction. | workaround | self-reported | `.stenswf/5/lite-notes.md` | plugin/skills/plan-light/artifacts.md:92-107 |

### Step 10: ship-light #5

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S10-1 | The per-AC RED gate cannot apply to two ACs that share one implementation. The worker followed plan-light's task grouping. | workaround | self-reported | commits 6c0a5d5, f1c81c3 | plugin/skills/ship-light/SKILL.md:266-277 |
| S10-A | Structural completion asks the worker to find validators in "CI workflow steps". The repo has no `.github/workflows` and no shellcheck, so workers probed for them again and again (exit 1). This recurs in steps 12 (14:40:07), 15 (14:56:59), 17 (15:05:36), 20 (15:20:16) and 24 (15:37:17). | repeated probe | audit only | 14:35:30 `ls scripts tools .github; … which shellcheck` exit 1 | plugin/references/behavior-change-signal.md:178-186 |

### Step 11: review-loop PR #10

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S11-1 | Same rl/slice temp-file mismatch as S06-1. | workaround | both | 14:37:27 cp | plugin/skills/review-loop/SKILL.md:57 vs plugin/skills/review/slice.md:41,50,75 |
| S11-3 | The Architect gate and the freshness stamp use `--staged` instead of DIFF_RANGE. | misread | both | `git diff --stat 155e537..f1c81c3` | plugin/skills/review/slice.md:97-98, :259 |
| S11-A | The slice engine's conventions-synth feedback call (`bash ../../scripts/log-issue.sh missing_artifact …`) ran from the skill directory, so log-issue.sh refused ("not inside a git repository (…/plugin/skills/review)"). Because of `\|\| true` the failure was silent, and no feedback entry exists for #5: the log has nothing between 14:22:21 and 15:01:46, while steps 16, 21 and 26 each logged one. | silent failure | audit only | 14:37:34 result; _feedback/2026-12-14.jsonl | plugin/skills/review/slice.md:61-63 |
| slip | The worker's own repro sandbox used a relative PATH and hit the fake gh. | slip | self-reported | gh.log 2 calls from `scratch/11/w.zcB9/…/repo`; 14:42:07, 14:44:30 | – |

### Step 12: apply-loop PR #10

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S12-1 | The convergence-marker stall (S07-1) again. | stall | both | gap 14:43:59→14:53:46 (587 s); gh.log 14:44:38 marker | plugin/skills/apply-loop/SKILL.md:251; plugin/scripts/pr-threads.sh:748,758 |
| slip | The worker's own refactor (ca4d105) turned a jq failure into a fail-open. The reviewer caught it, and it cost a third pass. | slip | self-reported | commits ca4d105 → 87bd82b | (plugin/references/behavior-change-signal.md:172-176 did not catch it) |

### Step 14: plan-light #6

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S14-3 | The placeholder rule is unclear for an illustrative row in a code span. | misread | self-reported | `grep -nE 'TODO\|FIXME\|<[a-zA-Z]'` hits | plugin/skills/plan-light/SKILL.md:374-378 |

### Step 15: ship-light #6

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S15-2 | The test was written after the code. RED was shown by mutating the code, which the reference does not list as valid evidence. | workaround | self-reported | mutated run before c04b0dd | plugin/references/behavior-change-signal.md:225-229 |
| S15-3 | The first commit's `$DEC` trailer copies all 9 inherited PRD decisions (about 50 lines). | misread | self-reported | `git log -1 6f592e2` | plugin/skills/ship-light/SKILL.md:294-297 |

### Step 16: review-loop PR #11

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S16-1 | Same rl/slice mismatch as S06-1. | workaround | both | `cp /tmp/rl-6.md /tmp/slice-6.md` | plugin/skills/review-loop/SKILL.md:57 vs plugin/skills/review/slice.md:41,50,75 |
| S16-3 | The Architect gate ignores DIFF_RANGE (the freshness stamp too). | misread | both | `git diff --name-only 87bd82b..7863faa` | plugin/skills/review/slice.md:97-98, :259 |
| S16-4 | The status of the local engine output is unclear. | misread | self-reported | `.stenswf/6/review/` holds only the synth | plugin/skills/review-loop/SKILL.md:62-63 vs plugin/skills/review/slice.md:230,284 |
| S16-5 | The cross-cutting thread's second site is outside the diff. Nothing requires the anchor to be a file in the diff. | workaround | self-reported | thread PRRT_fake117 | plugin/references/pr-conversation-loop.md:129-131 |
| S16-6 | `wait_for_change` woke on `threads-changed` while apply-loop was mid-pass, before its push. The wake spent a cycle. | stall / cap waste | both | 15:04:27 wait → `threads-changed`; head still 7863faa | plugin/skills/review-loop/SKILL.md:180-184 |

### Step 17: apply-loop PR #11

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S17-1 | The convergence-marker stall (S07-1) again. | stall | both | gap 15:07:36→15:17:37 (600 s); gh.log 15:08:08 marker | plugin/skills/apply-loop/SKILL.md:251; plugin/references/pr-conversation-loop.md:240-251 |
| S17-2 | A "leave open" decision needs no code commit, so nothing carries its `Decision:` trailer. The worker amended the last commit. | workaround | self-reported | commit cfcdb67 body | plugin/skills/apply-loop/SKILL.md:131-141; plugin/references/decision-escalation.md:239 |
| S17-C | The worker emitted the boundary ping "stenswf: 1 workflow issues reported this session", but the one new entry was review-loop's synth entry (15:01:46). The same root cause as S05-4, S07-3 and S27-2, and here it was actually printed. The friction note is silent; only the final summary mentions it. | misread | audit only | final handback line 15:18:16; _feedback 15:01:46Z | plugin/references/feedback-session.md:29-35, :44-50 |
| S17-D | The empty first pass bumped the cycle counter (as S07-A). | cap waste | audit only | 15:01:43 bump + wait (162 s) | plugin/skills/apply-loop/SKILL.md:250 |

### Step 19: plan-light #7

No skill friction found. The worker reported none, and the transcript shows no errors, retries or long gaps.

### Step 20: ship-light #7

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S20-1 | plan-light bundled two ACs into one commit, while ship-light wants one commit per AC. Nothing says which wins (the opposite resolution from S10-1). | misread | self-reported | commits de749c7, 830d1fa | plugin/skills/ship-light/SKILL.md:268-270 vs :173-174 |
| S20-2 | "No squash" does not say whether amending an unpushed commit is allowed. | workaround | self-reported | a2c6245 amended | plugin/skills/ship-light/SKILL.md:292 |

### Step 21: review-loop PR #12

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S21-1 | Same rl/slice mismatch as S06-1. | workaround | both | `cp /tmp/rl-7.md /tmp/slice-7.md` | plugin/skills/review-loop/SKILL.md:57 vs plugin/skills/review/slice.md:41,50,75 |
| S21-2 | The gate and the freshness stamp use `--staged` and `HEAD`. | workaround | both | stamp `reviewed-at: ba321ef…` | plugin/skills/review/slice.md:97-98, :258-259 |
| S21-3 | Tests at the reviewed head need a checkout that "read-only" forbids. The worker used a temporary detached worktree. | workaround | both | `git worktree add --detach … a2c6245` → 60/60 | plugin/skills/review-loop/SKILL.md:99-100 |

### Step 22: apply-loop PR #12

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S22-1 | The convergence-marker stall again. | stall | both | gap 15:26:16→15:36:04 (588 s); gh.log 15:26:35 marker | plugin/skills/apply-loop/SKILL.md:251; plugin/scripts/pr-threads.sh:758 |
| S22-2 | The empty first pass spent a cycle. | cap waste | both | 15:23:42 bump with `list_threads` empty | plugin/skills/apply-loop/SKILL.md:250 |

### Step 24: plan-light #8

No skill friction found. The worker reported none. The one exit-1 probe (15:37:17 `ls .github/workflows`) is part of S10-A.

### Step 25: ship-light #8

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S25-1 | The commit snippet has no slot for the justification line that the coverage invariant requires when a test is replaced. | misread | self-reported | commits 1a8c2ba / 45daa73 | plugin/skills/ship-light/SKILL.md:286-288 vs plugin/references/behavior-change-signal.md (Coverage invariant) |
| S25-2 | A new guarantee had only a manual probe. The semantic backstop caught it, and the worker recovered with a missed-RED test. | misread | self-reported | commit f650ce3 | plugin/references/pr-ci-merge.md:62-74 |
| S25-3 | The spec's README heading placement re-parents the paragraphs that follow it. ship-light followed the spec; the step-27 review then moved the heading. | workaround | both | PR #13 "Special things to note"; thread PRRT_fake131, commit 569968d | plugin/skills/ship-light/SKILL.md:173-174, :308-310 |
| S25-4 | The slug cut produces `impl/8-35-archive-stale-folders-with---archive-` (triple dash, trailing hyphen). The same defect appeared at step 05. | cosmetic defect | both | `git checkout -b` output | plugin/skills/ship-light/SKILL.md:208-210 |
| slip | An Edit `old_string` was not found and was retried. A temp-dir probe deleted its own cwd (`getcwd` error). | slip | audit only | 15:40:19 Edit error; 15:39:42 `pwd: error retrieving current directory` | – |

### Step 26: review-loop PR #13

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S26-1 | Same rl/slice mismatch as S06-1. | workaround | both | cp; feedback 15:49:40 | plugin/skills/review-loop/SKILL.md:57 vs plugin/skills/review/slice.md:41,75 |
| S26-2 | The Architect gate uses `--staged`. | misread | both | feedback 15:49:40 | plugin/skills/review/slice.md:97-98 |
| S26-3 | The freshness stamp names the local HEAD and staged diff, not the PR head. | workaround | both | trailer in `.stenswf/8/review/slice.md` | plugin/skills/review/slice.md:257-260 |
| S26-4 | Thermo lacks decision context, so it proposed contradicting inherited D2 (recurs from S06-4). | misread | self-reported | relay/26-thermo.out.md finding 2 | plugin/references/thermo-subagent.md:64-80 |
| S26-A | The synth feedback entry was logged with `"skill":"unknown"`. The engine's `log-issue.sh` call ran without `STENSWF_SKILL`, although review-loop says to set it. | misread | audit only | _feedback 15:45:22Z `skill:"unknown"` | plugin/skills/review/slice.md:61-63 vs plugin/skills/review-loop/SKILL.md:204 |

### Step 27: apply-loop PR #13

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| S27-1 | The convergence-marker stall again. The harness `timeout 590` killed the wait (exit 124). | stall | both | gap 15:49:30→15:59:20 (590 s); gh.log 15:49:35 marker | plugin/skills/apply-loop/SKILL.md:247-252; plugin/scripts/pr-threads.sh:741-745 |
| S27-2 | The boundary ping would count review-loop's 3 entries. | misread | self-reported | `tail -3` of the feedback log | plugin/references/feedback-session.md:29-35 |
| S27-3 | The slice placement hint conflicted with the reviewer's remedy. The worker resolved it without asking, and said so. | interpretation (documented) | self-reported | commit 569968d | plugin/references/review-finding-validation.md:419-421 |
| S27-A | The empty first pass spent a cycle. | cap waste | audit only | 15:45:14 bump + wait (140 s gap) | plugin/skills/apply-loop/SKILL.md:250 |

### Run level (step 28)

| id | finding | kind | source | evidence | path:line |
|---|---|---|---|---|---|
| R-1 | PRD #3 is left open after its last slice. ship prints "All slices of PRD #N shipped. Run /stenswf:review N" on the last slice, but ship-light has no equivalent, and slices #5–#8 all ran on the lite route. Nothing in the route closes the PRD or prompts the PRD review. | skill gap | audit only | journal 16:00:29; state.json PRD #3 OPEN | plugin/skills/ship/post-dispatch.md:221-229 vs plugin/skills/ship-light/SKILL.md:470-489 |
| R-2 | Every lite-path review logs a `missing_artifact` feedback entry ("synthesized conventions …") by design. 3 of the 11 feedback lines are this noise, and they inflate the other loop's boundary ping (S17-C, S27-2). | skill design | audit only | _feedback 15:01:46, 15:23:48, 15:45:22 | plugin/skills/review/slice.md:61-63 |

### Count of skill findings

These are finding instances. A recurring issue counts once per step in which it occurs.

| source | count |
|---|---|
| both | 30 |
| self-reported | 30 |
| audit only | 14 |
| **total** | **74** |

Ten recurring themes cover most of the instances:
- the review-loop/slice-engine mismatches: the rl/slice temp file, `--staged` instead of DIFF_RANGE, the local output (13 instances);
- the convergence-marker stall (5);
- empty first apply-loop passes (4);
- boundary pings counting the peer loop's feedback (4);
- the missing feedback baseline (2);
- thermo lacking decision context (2);
- branch slug truncation (2);
- per-AC commit vs plan-light grouping (2, resolved in opposite ways);
- unneeded-human questions (6);
- validator probing (1, recurring in 6 steps).

The worker notes missed 14 audit-only instances. The most important are:
- the silently dropped feedback entry (S11-A);
- the "unknown" skill entry (S26-A);
- the prototype built inside plan (S04-A);
- the business-adjacent archive naming decided without asking (S02-B);
- the PRD never closed or reviewed (R-1);
- the wrong boundary ping actually printed at step 17 (S17-C).

## Harness and emulation findings

| id | finding | steps | source | evidence |
|---|---|---|---|---|
| H1 | The brief's isolation rule (write only under it86) conflicted with the skill-named `/tmp/triage-<N>*` files. The worker redirected them, and the brief was relaxed from step 02 on. | 01 | both (self + journal 13:47:34) | scratch/01/triage-1* |
| H2 | Workers can end a turn only through SubagentHandback. Six first attempts to end with plain text were rejected by `[handback-send-enforce]`, and each message was re-sent. | 01 (13:47:15), 02 (13:48:18), 05 (14:12:12), 06 (14:19:49), 21 (15:24:35), 26 (15:46:01) | self-reported (02) + audit | transcript events |
| H3 | Malformed HARNESS_ASK. 8 of 9 asks put the question inline in the handback after a bare `HARNESS_ASK` line, wrote no `relay/NN-ask-k.md`, and did not end on the HARNESS line. Only step 17 used the specified `HARNESS_ASK <path>` form (relay/17-ask-1.md). The coordinator relayed them anyway. HARNESS_DISPATCH and HARNESS_WAIT blocks were well formed. | 01, 02 (×4), 03 (×2), 04 | audit only | handbacks 13:47:20, 13:48:22, 13:54:55, 13:56:25, 13:59:06, 14:00:52, 14:01:33, 14:06:14 |
| H4 | Script paths: the brief says SKILL.md script paths resolve against the skill directory, but the scripts require the target repo as cwd (`repo-root.sh`). Every worker that ran plugin scripts rewrote `../../scripts/…` to `$P/scripts/…` or `../plugin/scripts/…` (2–16 rewritten calls per worker). The literal form was tried and failed at 11 (14:37:16, 14:37:34), 12 (14:37:13) and 17 (15:05:59). This may be a real skill issue on platforms that do not resolve against the skill directory, so it is worth a follow-up outside this harness. | 02–27 | self-reported (11, 12, 15, 16, 17) + audit counts | error results quoted |
| H5 | Subagents cannot sleep on a background task and be re-invoked. Long `wait_for_change` calls were run in the foreground (06: TaskStop then 570 s), through Monitor polling (11, 17), or under `timeout 590` (27). One wait exceeded the 600 s foreground cap (17). | 06, 11, 17, 26, 27 | self-reported (06, 17) + audit | 06 TaskStop 14:21:18; 17 "moved to background after 600s" |
| H6 | "Run the refactor pass in a fresh session" was emulated as a relay subagent. | 05 | self-reported | relay/05-refactor.* |
| H7 | show-me views were given as plain text, because the harness has no UI. | 02 | self-reported | Step 3/4a asks |
| H8 | `brevity` cannot be loaded through the Skill tool (it was read by hand), and `clear_tool_uses` is unavailable. | 14, 20, 25 | self-reported | – |
| H9 | Step 10's brief named no gh.log path; it was added from step 11 on. | 10 | both (self + journal 14:37:05) | – |
| H10 | The fake gh does not support ad-hoc `gh api graphql` queries (exit 2). Step 16 noticed and re-ran. Step 17's call (15:04:28) failed silently inside `2>&1 \| head`. | 16, 17 | self-reported (16), audit only (17) | gh.log 15:04:29Z, 15:07:35Z exit 2 |
| H11 | Model emulation: every relay ran opus/medium whatever tier the skill named (fast, standard, strong), so the relay token figures overstate cheaper tiers. Workers also wrote the tier hint inconsistently (`strong/medium (opus)`, `opus`, `strong/medium`). | all relays | audit (journal notes the substitution) | relay dispatch lines |
| H12 | Cross-step leakage inside the harness: workers read other steps' friction notes or relay prompts. Step 04 read friction/03 (14:10:39), 16 read friction/11 (15:01:26), 11 read relay/06-thermo.prompt.md (14:37:49), 21 read relay/16-thermo.prompt.md (15:24:14), and 26 read relay/21-thermo.prompt.md (15:45:48). The later review-loop friction notes and thermo prompts are therefore not independent. Recurring findings may be copied rather than rediscovered. | 04, 11, 16, 21, 26 | audit only | tool inputs |
| H13 | The simulated owner volunteered intent beyond the question (archive-not-delete) at step 02. This makes grill-me's own surfacing of the open question unobservable. | 02 | journal | 13:48:39 |
| H14 | 42 `gh pr view` calls from the host app in `/home/user/sten-agent-skills` hit the fake gh and failed closed. There are also 5 `merge.sh` entries for the human merges. Harmless, but they are noise in gh.log: 44 non-zero exits = these 42 + H10's 2. | – | journal + gh.log | gh.log cwd counts: repo 1409, source dir 47, origin.git 11, scratch sandbox 2 |
| H15 | Isolation: no worker or relay read or wrote `/home/user/sten-agent-skills` or the owner-intent sheet. Only the owner read the sheet (13:46:39). Minor deviations remain: /tmp files the skills do not name (`/tmp/wrapup-4.md` (05), `/tmp/al-st.json` (07), `/tmp/rl-state.tmp` (16), `/tmp/ac.bak` (15), a `mktemp -d` probe repo (25 15:39:47)); plan T10's Verify line moves the script to `/tmp/ac.sh`; and a stray `cd /tmp/claude-0/s/111933972383/plugin` (17 15:05:34, outside it86, nonexistent, stderr silenced). | 05, 07, 15, 16, 17, 25 | audit only | tool inputs |
| H16 | The stall watcher expired at its 2 h maximum (15:47:12). After that, inactivity was checked by hand. | – | journal | – |

Worker slips (not counted): 02 lens-precedent's `grep -rniw -- "$w" $P --include=…` misuse (13:52:37), 04 (sed quoting), 05 (guessed path), 11 (PATH sandbox), 12 (fail-open regression), 25 (Edit miss, deleted cwd).

## Relay and human interventions

| phase | owner answers | relay dispatch events (agents) | merges | other main-session interventions |
|---|---|---|---|---|
| setup | 1 ("ready") | – | – | harness reset, selftest |
| before slicing (01–03) | 7 (01: 1; 02: 4; 03: 2) | 3 (5: 02 explore, 02 three lenses, 03 explore) | – | brief relaxed after 01 (H1); owner labels stripped on every relay |
| #4 heavy (04–07) | 1 (04 approval) | 6 (7: explore, T10, T20, T30, refactor, thermo + deepening) | 1 (14:31:43) | ship resumed after HARNESS_WAIT (14:31:46) |
| #5 lite (09–12) | 0 | 1 (2) | 1 (14:54:31) | brief gained gh.log path after 10 (H9) |
| #6 lite (14–17) | 1 (17: heavy decision, deliberation unavailable) | 1 (2) | 1 (15:18:22) | – |
| #7 lite (19–22) | 0 | 1 (2) | 1 (15:36:43) | – |
| #8 lite (24–27) | 0 | 1 (2) | 1 (16:00:04) | stall watcher expired (H16) |
| **total** | **9 + setup** | **13 (20 agents)** | **5** | |

Owner answers labelled "not the owner's call", in whole or in part: 02 class, 02 H1 and H4 parts, 03 triage, 03 slice set (structure), 04 Q1–Q8 and split. Those labelled "not covered": 02 H3, 02 hand-off, 04 Q9, 17 decision.

## Part 2: Metrics

### Method

- **Tokens:** For each agent in agents.tsv (`post` rows excluded), I read its transcript and took each `type=="assistant"` line's `.message.usage`, de-duplicated by `.message.id`. The transcript writes one line per content block and repeats the usage on each, so de-duplication is needed. I then summed input_tokens, cache_creation_input_tokens, cache_read_input_tokens and output_tokens. "Total" is the sum of the four.
- **Counts:** API calls are the distinct message ids. Tool calls are the distinct `tool_use` ids.
- **Wall time:** the time from the first to the last timestamped event in the transcript. Resumed workers include their idle time (for example ship's 833 s merge wait).
- **Model:** `.message.model`. Every API call in all 44 transcripts is `claude-opus-5-5`.
- **Groupings:**
  - per step: the worker plus the relays it dispatched (by agents.tsv step), with the worker's wall time;
  - per slice: the workers and relays of its steps, with the span from the earliest first event to the latest last event;
  - per review cycle: review-loop + apply-loop + the thermo and deepening relays for one PR. "Per pass" divides that by the review-loop pass count from the journal and friction notes (2, 3, 2, 2, 2).
  - Owner tokens are split per answer by the timestamp of each de-duplicated owner API call.
- **Coordinator:** the main session's usage (`b65900eb-….jsonl`, assistant messages with timestamps between 13:46:32 and 16:00:30) is reported separately. It is not part of the "subagents" totals.

### Per agent

| step | role | agent | input | cache create | cache read | output | total | API calls | tool calls | first | last | wall | model |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 00 | owner | a39ce9bdc1173524a | 42 | 222,944 | 630,371 | 3,359 | 856,716 | 12 | 12 | 13:46:38 | 15:07:01 | 4822s | claude-opus-5-5 |
| 01 | worker:triage-issue | aaf651c6dbd3ccc7a | 26 | 36,420 | 778,755 | 4,215 | 819,416 | 11 | 11 | 13:46:53 | 13:47:55 | 62s | claude-opus-5-5 |
| 02 | worker:prd-from-grill-me | a4e0c1deb9fe7e725 | 108 | 117,646 | 5,489,914 | 43,816 | 5,651,484 | 47 | 46 | 13:48:02 | 13:59:27 | 684s | claude-opus-5-5 |
| 02 | relay:explore | aeda2541b2998a938 | 36 | 47,267 | 1,386,697 | 6,511 | 1,440,511 | 18 | 18 | 13:49:11 | 13:50:11 | 60s | claude-opus-5-5 |
| 02 | relay:lens-design | a8af04395868604e7 | 20 | 36,667 | 693,384 | 9,876 | 739,947 | 10 | 12 | 13:51:52 | 13:53:25 | 92s | claude-opus-5-5 |
| 02 | relay:lens-strategy | a6bbc5f1b7633f6f4 | 24 | 37,590 | 819,517 | 9,648 | 866,779 | 12 | 13 | 13:51:52 | 13:53:24 | 91s | claude-opus-5-5 |
| 02 | relay:lens-precedent | a391ebfbcda8da793 | 28 | 42,635 | 999,375 | 10,502 | 1,052,540 | 14 | 15 | 13:51:52 | 13:53:31 | 98s | claude-opus-5-5 |
| 03 | worker:prd-to-issues | a4eefb082e7723fd8 | 40 | 51,219 | 1,378,225 | 13,768 | 1,443,252 | 17 | 17 | 13:59:33 | 14:03:06 | 213s | claude-opus-5-5 |
| 03 | relay:explore | adf0424bdc01ee8e9 | 20 | 28,409 | 655,050 | 4,105 | 687,584 | 10 | 10 | 14:00:01 | 14:00:38 | 36s | claude-opus-5-5 |
| 04 | worker:plan | a9d7a154cfe67111d | 102 | 120,307 | 5,924,266 | 44,053 | 6,088,728 | 49 | 50 | 14:03:18 | 14:11:07 | 468s | claude-opus-5-5 |
| 04 | relay:explore | aeaf968627fc443cb | 24 | 41,735 | 879,677 | 5,619 | 927,055 | 12 | 12 | 14:04:01 | 14:04:51 | 50s | claude-opus-5-5 |
| 05 | worker:ship | a4e736a49f0582bcb | 106 | 192,541 | 5,084,034 | 23,680 | 5,300,361 | 47 | 47 | 14:11:14 | 14:32:19 | 1265s | claude-opus-5-5 |
| 05 | relay:T10 | a4a1d74552b0e4485 | 20 | 38,032 | 730,041 | 7,331 | 775,424 | 10 | 11 | 14:12:24 | 14:13:21 | 56s | claude-opus-5-5 |
| 05 | relay:T20 | aa15f7fd9d713899c | 20 | 32,529 | 699,060 | 5,628 | 737,237 | 10 | 10 | 14:13:46 | 14:14:35 | 49s | claude-opus-5-5 |
| 05 | relay:T30 | adf0a5e8144eee464 | 14 | 21,015 | 438,203 | 1,600 | 460,832 | 7 | 7 | 14:14:56 | 14:15:12 | 16s | claude-opus-5-5 |
| 05 | relay:refactor | a7e6d2d19a5a5d830 | 14 | 32,624 | 475,727 | 3,188 | 511,553 | 7 | 9 | 14:15:56 | 14:16:26 | 30s | claude-opus-5-5 |
| 06 | worker:review-loop | a32b6d4323ffed26b | 72 | 85,026 | 3,584,049 | 19,181 | 3,688,328 | 34 | 33 | 14:18:05 | 14:22:35 | 269s | claude-opus-5-5 |
| 07 | worker:apply-loop | aaa1ab206556e0dd2 | 52 | 152,443 | 2,140,598 | 10,620 | 2,303,713 | 26 | 26 | 14:18:05 | 14:31:38 | 813s | claude-opus-5-5 |
| 06 | relay:thermo | a182a5649410512fc | 14 | 33,160 | 471,777 | 2,891 | 507,842 | 7 | 8 | 14:20:04 | 14:20:32 | 27s | claude-opus-5-5 |
| 06 | relay:deepening | a5ceaa7996c0f150f | 22 | 39,549 | 790,770 | 3,837 | 834,178 | 11 | 12 | 14:20:04 | 14:20:43 | 38s | claude-opus-5-5 |
| 09 | worker:plan-light | a58091c811b5e322c | 36 | 55,556 | 1,501,014 | 9,422 | 1,566,028 | 18 | 19 | 14:32:29 | 14:33:53 | 84s | claude-opus-5-5 |
| 10 | worker:ship-light | a105c2e5759af6c28 | 62 | 99,303 | 3,479,376 | 15,746 | 3,594,487 | 31 | 32 | 14:33:58 | 14:36:54 | 176s | claude-opus-5-5 |
| 11 | worker:review-loop | a3c6dc2e6b484531e | 88 | 90,256 | 4,456,689 | 24,563 | 4,571,596 | 41 | 42 | 14:37:05 | 14:44:56 | 471s | claude-opus-5-5 |
| 12 | worker:apply-loop | a5619cf9839a102fb | 82 | 180,230 | 3,762,307 | 17,846 | 3,960,465 | 41 | 41 | 14:37:05 | 14:54:21 | 1036s | claude-opus-5-5 |
| 11 | relay:thermo | af218d0f0b4433aa8 | 12 | 24,252 | 368,503 | 1,983 | 394,750 | 6 | 6 | 14:38:42 | 14:39:03 | 20s | claude-opus-5-5 |
| 11 | relay:deepening | af7e196e4bafdf09d | 12 | 27,162 | 373,949 | 2,204 | 403,327 | 6 | 6 | 14:38:42 | 14:39:04 | 22s | claude-opus-5-5 |
| 14 | worker:plan-light | a3659d1cb2a558738 | 34 | 63,111 | 1,451,467 | 11,830 | 1,526,442 | 17 | 18 | 14:54:31 | 14:56:17 | 106s | claude-opus-5-5 |
| 15 | worker:ship-light | ada7035eae3da761b | 88 | 111,043 | 5,139,968 | 24,338 | 5,275,437 | 44 | 45 | 14:56:21 | 15:01:13 | 291s | claude-opus-5-5 |
| 16 | worker:review-loop | a80c8ade5eb72ab07 | 68 | 90,809 | 3,503,820 | 21,042 | 3,615,739 | 33 | 33 | 15:01:19 | 15:08:33 | 434s | claude-opus-5-5 |
| 17 | worker:apply-loop | a19bcf79994f14b4e | 98 | 226,471 | 5,101,204 | 26,146 | 5,353,919 | 47 | 48 | 15:01:19 | 15:18:16 | 1017s | claude-opus-5-5 |
| 16 | relay:thermo | a642a4074adf932a4 | 18 | 32,825 | 608,941 | 3,731 | 645,515 | 9 | 9 | 15:02:50 | 15:03:27 | 37s | claude-opus-5-5 |
| 16 | relay:deepening | a35f20ee0855a2bd2 | 20 | 36,588 | 693,633 | 5,080 | 735,321 | 10 | 10 | 15:02:50 | 15:03:40 | 50s | claude-opus-5-5 |
| 19 | worker:plan-light | a904c43834e5ac0a8 | 34 | 53,838 | 1,398,925 | 8,081 | 1,460,878 | 17 | 18 | 15:18:22 | 15:19:36 | 73s | claude-opus-5-5 |
| 20 | worker:ship-light | a9035425cf590f9ae | 72 | 101,263 | 4,008,672 | 17,975 | 4,127,982 | 36 | 39 | 15:19:40 | 15:23:13 | 213s | claude-opus-5-5 |
| 21 | worker:review-loop | a00e72c70cb4a520b | 58 | 68,485 | 2,491,265 | 15,769 | 2,575,577 | 27 | 26 | 15:23:19 | 15:26:54 | 214s | claude-opus-5-5 |
| 22 | worker:apply-loop | a4a0568941625a75f | 48 | 144,449 | 1,921,791 | 9,028 | 2,075,316 | 24 | 26 | 15:23:19 | 15:36:37 | 797s | claude-opus-5-5 |
| 21 | relay:thermo | ab5e44225b3e903fd | 12 | 23,967 | 367,557 | 1,763 | 393,299 | 6 | 6 | 15:24:51 | 15:25:09 | 18s | claude-opus-5-5 |
| 21 | relay:deepening | a33eccdfc94482180 | 14 | 27,446 | 441,138 | 1,909 | 470,507 | 7 | 7 | 15:24:51 | 15:25:10 | 19s | claude-opus-5-5 |
| 24 | worker:plan-light | a511a9580539286c4 | 36 | 61,516 | 1,565,488 | 11,025 | 1,638,065 | 18 | 19 | 15:36:43 | 15:38:24 | 100s | claude-opus-5-5 |
| 25 | worker:ship-light | a9ee5fa63ed45c0b0 | 98 | 130,481 | 6,366,078 | 30,454 | 6,527,111 | 49 | 57 | 15:38:28 | 15:44:44 | 376s | claude-opus-5-5 |
| 26 | worker:review-loop | a5656d4cfddb32654 | 76 | 82,949 | 3,645,782 | 17,061 | 3,745,868 | 35 | 33 | 15:44:50 | 15:49:55 | 304s | claude-opus-5-5 |
| 27 | worker:apply-loop | aa0a94dff910b32a7 | 68 | 179,461 | 3,140,646 | 13,736 | 3,333,911 | 34 | 35 | 15:44:51 | 15:59:56 | 905s | claude-opus-5-5 |
| 26 | relay:thermo | a677bd5e7731e0ec4 | 14 | 32,781 | 454,827 | 3,040 | 490,662 | 7 | 7 | 15:46:23 | 15:46:52 | 29s | claude-opus-5-5 |
| 26 | relay:deepening | a45ba29ce830d7435 | 16 | 35,098 | 547,499 | 3,996 | 586,609 | 8 | 9 | 15:46:23 | 15:47:01 | 38s | claude-opus-5-5 |

### Per step (worker + the relays it dispatched; wall = worker's)

| step | agents | input | cache create | cache read | output | total | API calls | tool calls | wall |
|---|---|---|---|---|---|---|---|---|---|
| 01 triage-issue | 1 | 26 | 36,420 | 778,755 | 4,215 | 819,416 | 11 | 11 | 1m02s |
| 02 prd-from-grill-me | 5 | 216 | 281,805 | 9,388,887 | 80,353 | 9,751,261 | 101 | 104 | 11m24s |
| 03 prd-to-issues | 2 | 60 | 79,628 | 2,033,275 | 17,873 | 2,130,836 | 27 | 27 | 3m33s |
| 04 plan | 2 | 126 | 162,042 | 6,803,943 | 49,672 | 7,015,783 | 61 | 62 | 7m48s |
| 05 ship | 5 | 174 | 316,741 | 7,427,065 | 41,427 | 7,785,407 | 81 | 84 | 21m05s (13m53s merge wait) |
| 06 review-loop | 3 | 108 | 157,735 | 4,846,596 | 25,909 | 5,030,348 | 52 | 53 | 4m29s |
| 07 apply-loop | 1 | 52 | 152,443 | 2,140,598 | 10,620 | 2,303,713 | 26 | 26 | 13m33s |
| 09 plan-light | 1 | 36 | 55,556 | 1,501,014 | 9,422 | 1,566,028 | 18 | 19 | 1m24s |
| 10 ship-light | 1 | 62 | 99,303 | 3,479,376 | 15,746 | 3,594,487 | 31 | 32 | 2m56s |
| 11 review-loop | 3 | 112 | 141,670 | 5,199,141 | 28,750 | 5,369,673 | 53 | 54 | 7m51s |
| 12 apply-loop | 1 | 82 | 180,230 | 3,762,307 | 17,846 | 3,960,465 | 41 | 41 | 17m16s |
| 14 plan-light | 1 | 34 | 63,111 | 1,451,467 | 11,830 | 1,526,442 | 17 | 18 | 1m46s |
| 15 ship-light | 1 | 88 | 111,043 | 5,139,968 | 24,338 | 5,275,437 | 44 | 45 | 4m51s |
| 16 review-loop | 3 | 106 | 160,222 | 4,806,394 | 29,853 | 4,996,575 | 52 | 52 | 7m14s |
| 17 apply-loop | 1 | 98 | 226,471 | 5,101,204 | 26,146 | 5,353,919 | 47 | 48 | 16m57s |
| 19 plan-light | 1 | 34 | 53,838 | 1,398,925 | 8,081 | 1,460,878 | 17 | 18 | 1m13s |
| 20 ship-light | 1 | 72 | 101,263 | 4,008,672 | 17,975 | 4,127,982 | 36 | 39 | 3m33s |
| 21 review-loop | 3 | 84 | 119,898 | 3,299,960 | 19,441 | 3,439,383 | 40 | 39 | 3m34s |
| 22 apply-loop | 1 | 48 | 144,449 | 1,921,791 | 9,028 | 2,075,316 | 24 | 26 | 13m17s |
| 24 plan-light | 1 | 36 | 61,516 | 1,565,488 | 11,025 | 1,638,065 | 18 | 19 | 1m40s |
| 25 ship-light | 1 | 98 | 130,481 | 6,366,078 | 30,454 | 6,527,111 | 49 | 57 | 6m16s |
| 26 review-loop | 3 | 106 | 150,828 | 4,648,108 | 24,097 | 4,823,139 | 50 | 49 | 5m04s |
| 27 apply-loop | 1 | 68 | 179,461 | 3,140,646 | 13,736 | 3,333,911 | 34 | 35 | 15m05s |

### Per skill (workers only; wall = sum over runs)

| skill | runs | input | cache create | cache read | output | total | API calls | tool calls | wall |
|---|---|---|---|---|---|---|---|---|---|
| triage-issue | 1 | 26 | 36,420 | 778,755 | 4,215 | 819,416 | 11 | 11 | 1m02s |
| prd-from-grill-me | 1 | 108 | 117,646 | 5,489,914 | 43,816 | 5,651,484 | 47 | 46 | 11m24s |
| prd-to-issues | 1 | 40 | 51,219 | 1,378,225 | 13,768 | 1,443,252 | 17 | 17 | 3m33s |
| plan | 1 | 102 | 120,307 | 5,924,266 | 44,053 | 6,088,728 | 49 | 50 | 7m48s |
| ship | 1 | 106 | 192,541 | 5,084,034 | 23,680 | 5,300,361 | 47 | 47 | 21m05s |
| review-loop | 5 | 362 | 417,525 | 17,681,605 | 97,616 | 18,197,108 | 170 | 167 | 28m14s |
| apply-loop | 5 | 348 | 883,054 | 16,066,546 | 77,376 | 17,027,324 | 172 | 176 | 76m10s |
| plan-light | 4 | 140 | 234,021 | 5,916,894 | 40,358 | 6,191,413 | 70 | 74 | 6m04s |
| ship-light | 4 | 320 | 442,090 | 18,994,094 | 88,513 | 19,525,017 | 160 | 173 | 17m37s |

Average per run: plan-light 1.55 M, ship-light 4.88 M, review-loop 3.64 M (worker only), apply-loop 3.41 M. On the heavy route, plan cost 6.09 M and ship 5.30 M (workers only).

### Per role (wall = sum of agent walls)

| role | agents | input | cache create | cache read | output | total | API calls | tool calls | wall |
|---|---|---|---|---|---|---|---|---|---|
| worker | 23 | 1,552 | 2,494,823 | 77,314,333 | 433,395 | 80,244,103 | 743 | 761 | 173m01s |
| relay | 20 | 374 | 671,331 | 12,895,325 | 94,442 | 13,661,472 | 187 | 197 | 14m44s |
| owner | 1 | 42 | 222,944 | 630,371 | 3,359 | 856,716 | 12 | 12 | 80m22s (mostly idle) |
| **all subagents** | 44 | 1,968 | 3,389,098 | 90,840,029 | 531,196 | **94,762,291** | 942 | 970 | – |

Relays by type:

| relay type | agents | total | API calls | tool calls |
|---|---|---|---|---|
| explore | 3 | 3,055,150 | 40 | 40 |
| lens (design, strategy, precedent) | 3 | 2,659,266 | 36 | 40 |
| implementer (T10, T20, T30) | 3 | 1,973,493 | 27 | 28 |
| refactor | 1 | 511,553 | 7 | 9 |
| thermo | 5 | 2,432,068 | 35 | 36 |
| deepening | 5 | 3,029,942 | 42 | 44 |

### Per slice (workers + relays; owner and coordinator listed separately)

| slice | workers | relays (overhead) | relay share | workers + relays | owner tokens | owner answers | API calls | tool calls | span |
|---|---|---|---|---|---|---|---|---|---|
| setup | – | – | – | – | 127,765 | 1 ("ready") | 2 | – | – |
| before slicing (01–03) | 7,914,152 | 4,787,361 | 38% | 12,701,513 | 493,783 | 7 | 139 | 142 | 13:46:53..14:03:06 (16m13s) |
| #4 heavy (04–07) | 17,381,130 | 4,754,121 | 21% | 22,135,251 | 77,643 | 1 | 220 | 225 | 14:03:18..14:32:19 (29m01s, incl. 13m53s merge wait) |
| #5 lite (09–12) | 13,692,576 | 798,077 | 6% | 14,490,653 | 0 | 0 | 143 | 146 | 14:32:29..14:54:21 (21m52s) |
| #6 lite (14–17) | 15,771,537 | 1,380,836 | 8% | 17,152,373 | 157,525 | 1 | 160 | 163 | 14:54:31..15:18:16 (23m45s) |
| #7 lite (19–22) | 10,239,753 | 863,806 | 8% | 11,103,559 | 0 | 0 | 117 | 122 | 15:18:22..15:36:37 (18m14s) |
| #8 lite (24–27) | 15,244,955 | 1,077,271 | 7% | 16,322,226 | 0 | 0 | 151 | 160 | 15:36:43..15:59:56 (23m13s) |

The lite route averages 14.77 M tokens per slice (workers + relays) and 21m46s per slice. The heavy route's slice #4 cost 22.14 M, which is 1.50× the lite average. The owner's cost is dominated by re-creating its prompt cache after idle gaps: 68,022 tokens at 13:55:16 and 77,799 at 15:06:58 (a cache miss after 1 h idle).

### Per review cycle

| PR (slice) | review passes | threads | review-loop | apply-loop | thermo + deepening relays | cycle total | per pass | cycle span | apply-loop idle on convergence marker |
|---|---|---|---|---|---|---|---|---|---|
| PR #9 (#4) | 2 | 1 | 3,688,328 | 2,303,713 | 1,342,020 | 7,334,061 | 3,667,030 | 13m33s | 547 s |
| PR #10 (#5) | 3 | 4 | 4,571,596 | 3,960,465 | 798,077 | 9,330,138 | 3,110,046 | 17m16s | 587 s |
| PR #11 (#6) | 2 | 4 (1 left open) | 3,615,739 | 5,353,919 | 1,380,836 | 10,350,494 | 5,175,247 | 16m57s | 600 s |
| PR #12 (#7) | 2 | 1 | 2,575,577 | 2,075,316 | 863,806 | 5,514,699 | 2,757,349 | 13m17s | 588 s |
| PR #13 (#8) | 2 | 3 | 3,745,868 | 3,333,911 | 1,077,271 | 8,157,050 | 4,078,525 | 15m05s | 590 s |
| **total** | 11 | 13 | 18,197,108 | 17,027,324 | 5,462,010 | 40,686,442 | 3,698,768 avg | 76m08s | 2,912 s (48m32s) |

Thermo and deepening run only on the first pass of each cycle, so the relay column is a per-cycle cost, not a per-pass cost. The idle column is taken from the transcript gaps (S07-1, S12-1, S17-1, S22-1, S27-1). It sits on the critical path: the next slice was dispatched only after apply-loop finished. It amounts to about 36% of the run's wall-clock span.

### Run totals

- **Wall-clock span:** 13:46:32 → 16:00:29 by the journal, which is 2h13m57s (8,037 s). The agents were active from 13:46:38 to 15:59:56.
- **Subagents (44):** 94,762,291 tokens:
  - input 1,968;
  - cache creation 3,389,098;
  - cache read 90,840,029 (95.9%);
  - output 531,196.
  - These came from 942 API calls and 970 tool calls.
- **Shares:** workers account for 84.7% of the tokens, relays for 14.4%, and the owner for 0.9%.
- **Coordinator (main session, in the run window):** 65,829,195 tokens (input 546; cache creation 224,185; cache read 65,523,409; output 81,055) from 203 API calls and 200 tool calls. This is not part of the subagent total.
- **Grand total including the coordinator:** 160,591,486 tokens.
- **Model:** claude-opus-5-5 for every API call (subagents and coordinator).
- **Calls and outcome:** gh.log has 1,469 calls, 44 of them with a non-zero exit (42 from the host app's polling, see H14, and 2 from ad-hoc graphql, see H10). PRs #9–#13 are merged, slices #4–#8 are closed, PRD #3 is still open (R-1) and follow-up #2 is open.
