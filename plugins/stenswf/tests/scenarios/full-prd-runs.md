# Full PRD runs — dry run through every workflow skill

**Purpose.** Run one raw issue through the whole stenswf route — triage,
PRD, slicing, planning, shipping, review and apply — and record where the
skills stall, misread, need a workaround or ask the human a question they
should have settled. Issue #86. Two operating modes were run on the same
seed:

- **Run A, attended.** Repo defaults (`prScope=slice`, `ciMode=watch`): one
  PR per slice. A human answers every question.
- **Run B, coordinated.** `prScope=prd`, `ciMode=watch`: one PRD-scope PR for
  all slices. The main session coordinates per
  [`skills/coordinate`](../../skills/coordinate/SKILL.md).

This is **not a controlled comparison.** The runs differ in mode, PR scope,
review frequency, slice count and planning concurrency, and the PRDs came
out different. The metrics below give normalized measures next to the
totals and do not attribute differences to coordination alone.

## Setup

- **Code under test:** plugin and repo at `f5838a2`, a frozen copy. The
  harness came later (`056e96b`, [`tests/harness/`](../harness/README.md)) and
  is not part of the code under test. The frozen plugin is identical to
  `plugins/stenswf/` at `056e96b` apart from the harness, so every
  `file:line` below points into the code under test. The fixes listed
  under [Fixes](#fixes) moved some of those lines since.
- **Harness:** a disposable clone pushed to a local bare remote, a fake `gh`
  with JSON state behind a fail-closed routing shim, `merge.sh` for the
  human merge, `capture.sh` for the artifacts. No real GitHub call was made
  (H17). Run A's 44 non-zero exits in `gh.log` are 42 host-app polls the
  shim refused (H16) and 2 ad-hoc graphql calls the fake does not support
  (H10).
- **Model:** `claude-opus-5-5` for every API call, workers at medium effort.
  Every relay or request item also ran on opus/medium, whatever tier the
  skill named (H11).
- **Policies:** run A repo defaults; run B `prScope=prd` in the clone's local
  git config, `ciMode=watch`.
- **Roles:**
  - **Simulated owner:** a separate subagent per run, the only agent given
    the [owner-intent sheet](full-prd-runs/owner-intent.md). It answered every
    attended question in run A and every `Tier: human` question in run B,
    and labelled each answer *in sheet*, *not covered* or *not the owner's
    call*.
  - **Relay (run A):** the main session passed `HARNESS_ASK` blocks to the
    owner and ran `HARNESS_DISPATCH` prompts as fresh subagents, unchanged.
  - **Coordinator (run B):** the main session answered `Tier: coordinator`
    checkpoints, relayed `Tier: human` ones, ran `SUBAGENT_REQUEST` items and
    followed `NEXT_STEP`.
  - **Workers:** one subagent per skill dispatch, reading the skill by path
    from the frozen copy and writing a friction note before its last line.
  - **Auditor and evaluator:** one independent read-only subagent per run for
    the friction audit and metrics, and one for functional acceptance on
    fixture copies.
- **Routing:** per the README table. Every slice came out lite-eligible in
  both runs, so the slice with the most ACs went through `plan` + `ship` as a
  coverage choice (run A #4, run B #3; H15). The other slices went through
  `plan-light` + `ship-light`.
- **Seed:** [issue #1](full-prd-runs/seed-issue-1.md), *"Clean up
  `.stenswf/` folders of closed issues"*.

**Last run.** 2026-12-14, `f5838a2`. Run A 13:46–16:00 UTC, 1,469 gh calls.
Run B 16:01–17:17 UTC, 792 gh calls, none failed.

## The feature under test

The seed asks for a way to see which `.stenswf/<N>/` folders belong to
closed issues and to clean them up without losing anything, and leaves open
whether the cleanup deletes or moves folders. Both runs chose archive, not
delete, and delivered a script, not a skill. Run A filed PRD #3, follow-up
#2 and slices #4–#8 and delivered `scripts/archive-closed.sh [--archive]`
(dry run by default) over PRs #9–#13. Run B filed PRD #2 and slices #3–#6
and delivered `scripts/archive-closed.sh list|archive [N...]` on PR #7.

## Limits

- **Emulated human and relay.** The owner is a subagent answering from a
  sheet. In run A, subagents cannot ask the user or dispatch subagents, so
  workers ended turns with `HARNESS_ASK` / `HARNESS_DISPATCH` and the main
  session relayed them. In run B the relay is the coordination contract
  itself.
- **The coordinator wrote the owner sheet**, so its run-B coordinator-tier
  answers are not blind to owner intent. It logged one bias note (journal B
  16:15:08) and did not act on it (H14).
- **Owner-sheet item 5 is inconsistent.** It names `.archive/<N>/` and also
  "the place `ship` already archives to", which is `.archive/<N>-<date>`
  (`plugins/stenswf/skills/ship/post-dispatch.md:216`). Run B's contradiction
  checkpoint C3 is harness-induced, and acceptance fixture `.archive/106/`
  tests the bare name (H13, P1).
- **Journal leak in run B.** Workers 01–04 read the coordinator's journal,
  including owner answers tagged with sheet item numbers and the schedule;
  worker 04 took its `NEXT_STEP` from it. The journal was moved at 16:34:55
  (H3).
- **Observer effect.** Every worker wrote a friction note, and several read
  earlier steps' notes, so recurring findings are not all independent (H4).
  In run B the notes displaced the skills' own feedback log: 1 entry for
  about 70 findings (H23).
- **One model**, and every relay ran on opus regardless of the tier the
  skill named, so relay token figures overstate cheaper tiers (H11).

## Outcome per run

*Passed with intervention* means the skill reached its outcome only because
the worker or the main session did something the skill does not say, on the
critical path. Workarounds off the critical path are in the catalogue, not
in the status.

### Run A (attended, slice scope)

| Skill | Status | Why |
|---|---|---|
| triage-issue | **Passed** | Class confirmed by the owner (by design); exit to `prd-from-grill-me 1`. |
| prd-from-grill-me | **Passed** | PRD #3 and follow-up #2 filed, #1 closed. 4 owner answers, 2 of them partly "not the owner's call" (K24). |
| prd-to-issues | **Passed** | Slices #4–#8 filed, all lite AFK. Both questions were handed back as "not the owner's call" (K22). |
| plan | **Passed with intervention** | `plan-self-review.sh` passed only after the worker wrote one `Done when` per AC, against the template (K21). |
| ship | **Passed** | PR #9 merged, `.stenswf/4` archived. |
| plan-light | **Passed** | ×4 (#5–#8), READY each time. |
| ship-light | **Passed** | ×4, `PR_OPENED` #10–#13, CI green. |
| review-loop | **Passed with intervention** | Converged on all 5 PRs, but each worker had to copy `/tmp/rl-N.md` to `/tmp/slice-N.md` for the engine to read the issue (K6). |
| apply-loop | **Passed** | Converged on all 5 PRs; 48m32s idle on the convergence marker (K1). |
| Route end | **Failed** | PRD #3 stays open and no PRD review is prompted after the last ship-light slice (K4). |

### Run B (coordinated, PRD scope)

| Skill | Status | Why |
|---|---|---|
| triage-issue | **Passed with intervention** | The coordinator ran the `Explore` request as general-purpose so it could write its `.out.md` (K15); the anchor was completed by hand (K9). |
| prd-from-grill-me | **Passed with intervention** | PRD #2 filed. Anchors completed by hand (K9); intake comment, close and digest posted by plain `gh` (K13). |
| prd-to-issues | **Passed with intervention** | Slices #3–#6 filed, but issue numbers were recovered by extra `gh` searches (K14) and `NEXT_STEP` was inferred (K10). |
| plan | **Passed with intervention** | The task list changed after approval and the coordinator accepted it after the fact (K21); `NEXT_STEP` came from the coordinator's journal (K10, H3). |
| ship | **Passed** | `PR_OPENED` #7 on the PRD branch plus `NEXT_STEP` (F14). Its deferred archive never ran (K3, route end). |
| plan-light | **Passed with intervention** | ×3. Each worker re-pinned the run's read SHA by hand to read the PRD branch (K2). One worker (07) died on a harness artifact and was replaced (H19). |
| ship-light | **Passed** | ×3 on PR #7, one writer at a time, PR body refreshed (F18). Read SHA wrong or missing, without effect (K2). |
| review-loop | **Passed with intervention** | Converged on `c3258a8` (F22); the PRD-mode delta patch was written by hand (K20). |
| apply-loop | **Passed** | Converged; 588 s idle on the convergence marker (K1). Its final refresh dropped slice #3's decisions from the PR body (K5). |
| Route end | **Failed** | PR #7 merged and closed #2–#6, but `.stenswf/1`–`6` were never archived (K3). |

No skill was blocked and no track went unexercised: both runs covered the
heavy and the lite route.

## #85 regression checks (run B)

From [audit-run-b.md](full-prd-runs/audit-run-b.md), Part 2.

| Check | Verdict | Evidence |
|---|---|---|
| F1: a slice blocked by a slice on the same PRD PR is not routed heavy | **Pass** | plan-light #4–#6 and ship-light ×3 routed lite while #3 was open and closed only by PR #7. |
| F8: reading from the unmerged PRD branch | **Fail** | `base_ref "$RUN" "origin/<branch>"` is a no-op once intake pinned; three planners overwrote the record by hand (K2). The coordinator had called it Partial; the audit corrected it. |
| F14: `PR_OPENED` vs `NEXT_STEP` | **Pass** | ship and ship-light ×3 end `PR_OPENED <url>` then one `NEXT_STEP: /stenswf:review-loop <url>`. Caveat: ship has no coordinated end line of its own (K10). |
| F18: shared PR title and summary refreshed | **Pass** | Title PRD-shaped from creation; the visual-pr region refreshed by each ship-light (16:46:33, 16:51:15, 16:56:30). Caveat: the decision block regressed at 17:16:42 (K5). |
| F22: review reads the actual PR head | **Pass** | `fetch_pr_head` 270f23c, `base_tree $HEAD_SHA`; pass 2 woke on `head-advanced c3258a8`. |

## Functional acceptance

An evaluator that implemented nothing ran the delivered `master` against the
owner-intent sheet on fixture copies
([acceptance-run-a.md](full-prd-runs/acceptance-run-a.md),
[acceptance-run-b.md](full-prd-runs/acceptance-run-b.md)).

| Owner item | Run A (`569968d`) | Run B (`c3258a8`) |
|---|---|---|
| 1. Stale = closed issue; open never touched | Pass | Pass |
| 2. Unknown reported and kept; one failure does not stop others | Pass | Pass |
| 3. Protected and non-numeric folders untouched | Pass | Pass |
| 4. Dry run by default, with number, title, closed date | Pass | **Partial** (no title, no closed date; no-argument run is a usage error) |
| 5. Archive, never delete; skip an existing copy | **Partial** (bare `.archive/<N>/` not detected) | **Partial** (bare or earlier-dated copy not detected) |
| 6. Closed issue with unfinished work still archived | Pass | **Partial** (extra guards keep some such folders) |
| 7. Manual only | Pass | Pass |
| 8. Documented in the plugin README | Pass, 2 mismatches | Pass, 4 mismatches |
| 9. A script, no skill | Pass | Pass |
| 10. Out-of-scope items absent | Pass | Pass |
| Verdict | Accepted with defects (9/10 pass) | Accepted with defects (7/10 pass) |
| Feature test suite | 78/78 | 99/99 |

The defects are catalogued as P1–P6.

## Metrics

From the audits' Part 2 / Part 3. Tokens are input + cache creation + cache
read + output, de-duplicated per API message. Cache reads are 95.9% (A) and
96.7% (B) of subagent tokens.

| Measure | Run A (attended) | Run B (coordinated) |
|---|---|---|
| Slices (heavy / lite) | 5 (1 / 4) | 4 (1 / 3) |
| PRs / review cycles / review passes | 5 / 5 / 11 | 1 / 1 / 2 |
| Wall-clock span | 2h13m57s (8,037 s) | 76m11s (4,571 s) |
| Subagent tokens (agents) | 94,762,291 (44) | 79,919,072 (24) |
| — workers | 80,244,103 (84.7%) | 69,327,684 (86.7%) |
| — relays (A) / request items (B) | 13,661,472 (14.4%, 20 agents) | 10,189,817 (12.8%, 9 items) |
| — owner | 856,716 | 401,571 |
| Main session (relay in A, coordinator in B) | 65,829,195 | 57,479,863 |
| Grand total | 160,591,486 | 137,398,935 |
| Subagent tokens per slice | 18,952,458 | 19,979,768 |
| Subagent tokens per worker dispatch | 4,120,100 (23) | 5,708,505 (14) |
| Tokens per review cycle | 8,137,288 | 13,111,643 |
| Tokens per review pass | 3,698,768 | 6,555,822 |
| Review tokens per slice reviewed | 8,137,288 | 3,277,911 |
| Lite slice, workers + relays, review excluded | — | 8,837,327 avg |
| Lite slice, workers + relays, review included | 14.77 M avg | — |
| Heavy slice vs lite average | 1.50× (review included) | 2.45× (review excluded) |
| Human interventions per slice (answers + merges) | 2.8 (9 + 5) | 1.25 (4 + 1) |
| Owner answers judged "not the owner's call", whole or part | 6+ | 2 |
| Coordinator-tier answers | — | 6 (1 borderline, K25) |
| apply-loop idle on the convergence marker | 2,912 s (36% of the span) | 588 s (+223 s on an empty PR) |
| Wall per slice | 1,607 s | 1,143 s |
| Skill-finding instances (both / self / audit only) | 74 (30 / 30 / 14) | 68 (43 / 17 / 8) |

Per skill invocation, workers only (run A averages are the audit's per-skill
totals divided by the run count):

| Skill | Run A | Run B |
|---|---|---|
| triage-issue | 819,416 | 2,271,461 |
| prd-from-grill-me | 5,651,484 | 7,018,652 |
| prd-to-issues | 1,443,252 | 3,702,668 |
| plan | 6,088,728 | 7,823,225 |
| ship | 5,300,361 | 10,407,618 |
| plan-light | 1,547,853 (×4) | 2,464,533 (×3, dead worker excluded) |
| ship-light | 4,881,254 (×4) | 6,333,393 (×3) |
| review-loop | 3,639,422 (×5) | 5,136,062 (×1, 4 slices) |
| apply-loop | 3,405,465 (×5) | 6,456,016 (×1, 4 slices) |

**Why the columns do not compare directly** (audit B, "Run A vs run B"):

1. **PR scope.** A had five review cycles and five merges, B one of each over
   four slices. B's per-cycle cost is higher and its per-slice review cost
   lower for that reason.
2. **Slice count and routing.** 5 vs 4 slices. Both heavy routes are coverage
   choices; B's overrode a `NEXT_STEP: plan-light` (H15). B ran its
   plan-lights in parallel and includes a dead worker.
3. **Human tier.** In B the coordinator answered 6 checkpoints itself, so B's
   human counts are lower by design, and the coordinator knew the sheet.
4. **In-session ship.** B's `ship` worked its tasks inline; A dispatched
   implementer and refactor relays (about 2.49 M tokens) and waited 833 s on
   the merge.
5. **Different PRDs and owner hand-backs.**
6. **Contamination.** B's workers 01–04 read the journal; both runs
   cross-read friction notes.
7. **Cache state.** B ran right after A in the same session.

## Fixes

The findings were fixed on this branch right after the runs, at the
owner's direction, instead of being filed as follow-up issues. Six fix
packages — PR loops and review engine; coordination contract and scripts;
delivery; planning and PRD skills; dry-run harness and run kit;
cross-package integration — were merged as merge commits, so the SHAs in
the status columns below stay valid. The plugin suites and the harness
selftest pass at the merged head. One more commit, `f7bcdc1`, fixes a
stderr leak in `publish-decisions.test.sh` that predates the runs and was
found while verifying the fixes. Product defects (P) are evidence about
the delivered feature, not plugin findings, and carry no fix.

The PR #88 review added three changes, each in the status column of its
row: harness routing by a checked harness-local PATH instead of a global
shim (H16), a last-slice check that tells an unknown membership from "none
left" (K4), and K3 named as deferred cleanup. K3 and K4 were then replayed
against the final code as focused scripted checks in the suites, not as
another full run.

## Findings catalogue

One row per distinct problem, deduplicated across both runs and all sources
(worker friction notes, audits, acceptance, journals). **Runs:** A, B.
**Source:** *self* (only a worker's note), *audit* (only the audit,
acceptance or journal), *both*. **Severity:** *high* — wrong result, data
loss, broken contract or a large time cost; *medium* — a workaround or
wasted cycle each time; *low* — cosmetic or rare. **Evidence:** `A:S07-1` is
row S07-1 of [audit-run-a.md](full-prd-runs/audit-run-a.md); `fA/07` is
[friction-run-a/07-….txt](full-prd-runs/friction-run-a/); `jA 14:22` is a
journal time. Paths are relative to the repo root. Rows are ordered by
severity, recurring first. **Status** names the commits that fixed a
finding (`fixed <sha>`), or says why it is not fixed (`no fix: …`).

### Skill and workflow findings (K)

| ID | Finding | Skill(s) and file:line | Runs | Source | Severity | Evidence | Status |
|---|---|---|---|---|---|---|---|
| K1 | `wait_for_change` does not wake on the reviewer's convergence marker, a plain PR comment; it watches only the head and the thread digest. apply-loop idles to its timeout after every converged review. | apply-loop: `plugins/stenswf/skills/apply-loop/SKILL.md:251`; `plugins/stenswf/scripts/pr-threads.sh:739-766`; `plugins/stenswf/references/pr-conversation-loop.md:240-251` | A ×5, B | both | high | A:S07-1, S12-1, S17-1, S22-1, S27-1 (2,912 s); B:S13-1 (588 s); gh.log A 14:22:15 marker | fixed 5b1085e, 68f97a7 |
| K2 | The read SHA is pinned "once, at intake", but whether a slice reads its PRD's open-PR branch is known only after the Phase 0 blocker check, and `base_ref "$RUN" "<ref>"` returns the recorded SHA and ignores `<ref>`. The PRD-branch rule cannot take effect; planners re-pinned with `run_read_sha` by hand, ship-light #4 kept master, ship-light #6 pinned nothing. | plan-light, ship-light: `plugins/stenswf/references/coordination.md:146-159`; `plugins/stenswf/scripts/base-ref.sh:30-37`; `plugins/stenswf/skills/plan-light/SKILL.md:37, 130-138` | B ×6 | both | high | B:S06-1/S07b-1/S08-1, S09-4, S10-1, S11-1; F8 Fail | fixed 4115d7d |
| K3 | In PRD scope a non-waiting slice defers its archive "to the slice that waits", but ship-light never waits, so when the later slices are lite no slice archives. After the merge `.stenswf/1`–`6` are all live and ship's run record is stuck at `phase5`. | ship, ship-light: `plugins/stenswf/references/pr-ci-merge.md:264-270`; `plugins/stenswf/skills/ship/post-dispatch.md:209-217` | B | audit | high | B:S05-7; jB 16:57:31, 17:17:26 | fixed 06b8e40, as **deferred cleanup**: every `ship` and `ship-light` sweeps closed issues' trees at its start, so after a PRD's final merge with a light last slice the plans stay live until another shipper starts ([pr-ci-merge.md#archive](../../references/pr-ci-merge.md#archive)). Replayed against the final code: `tests/delivery.test.sh` section 3, "K3 replay" (b4429e1): PRD scope, last slice ship-light, merge, trees still live, a later `ship` or `ship-light` start archives them; 9 of 9 checks pass. |
| K4 | In slice scope, only heavy `ship` prints "All slices of PRD #N shipped. Run /stenswf:review N". When the last slice runs ship-light, nothing closes the PRD or prompts its review; PRD #3 stayed open. | ship-light, ship: `plugins/stenswf/skills/ship/post-dispatch.md:221-229` vs `plugins/stenswf/skills/ship-light/SKILL.md:470-489` | A | audit | high | A:R-1; jA 16:00:29; state.json #3 open | fixed 9f383b0, c3b8712 (`last_slice_hint` in `scripts/pr-threads.sh`: paginated sub-issues minus the PR's closing references; an unknown membership prints a diagnostic, never the prompt). Replayed against the final code: `tests/pr-threads.test.sh`, the `last_slice_hint` checks (c3b8712): a remaining sibling (no prompt), all covered (prompt), failed sub-issue and closing-reference lookups, no sub-issues and a slice missing from them (diagnostic, no prompt); 13 of 13 checks pass. |
| K5 | apply-loop's end-of-session `publish-decisions.sh pr "$ISSUE" "$PR"` with `ISSUE` = the PRD replaced the shared PR's decision block with #2/D1–D12, dropping slice #3's D13–D17 (one human-delegated), although "that PR's decision block stays the first slice's". | apply-loop: `plugins/stenswf/skills/apply-loop/SKILL.md:264-269` vs `plugins/stenswf/references/pr-ci-merge.md:110-113` | B | audit | high | B:S13-4; gh.log B 17:16:42 `pr edit 7` | fixed aad3380 |
| K6 | review-loop writes the issue body to `/tmp/rl-$ISSUE.md`, but the slice engine reads `/tmp/slice-$ARGUMENTS.md` for `prd_ref`, conventions and inputs. Every worker copied the file. | review-loop, review: `plugins/stenswf/skills/review-loop/SKILL.md:57` vs `plugins/stenswf/skills/review/slice.md:41, 50, 75` | A ×5 | both | medium | A:S06-1, S11-1, S16-1, S21-1, S26-1; feedback A 14:22:21, 15:49:40 | fixed 74cdbc8 |
| K7 | The slice engine's Architect gate and freshness stamp use `git diff --staged` and `HEAD`, ignoring the `DIFF_RANGE` review-loop sets. Under review-loop the index is empty, so the gate is silently always off and the stamp hashes an empty diff. Workers recomputed both over the range. | review-loop, review: `plugins/stenswf/skills/review/slice.md:96-99, 256-260`; `plugins/stenswf/skills/review-loop/SKILL.md:106-108` | A ×5 | both | medium | A:S06-2, S11-3, S16-3, S21-2, S26-2, S26-3; feedback A 14:22:21, 15:49:40 | fixed 51b8bb8 |
| K8 | `source ../../scripts/…` in a SKILL.md resolves against the skill directory, but the scripts must run with the repo as cwd (`repo-root.sh`). The path rule that maps this to a `Scripts:` path covers coordinated briefs only; attended workers rewrote 2–16 calls each, and four literal calls failed. Run B's brief `Scripts:` line removed the problem. | all workflow skills; `plugins/stenswf/references/coordination.md:132-137`; `plugins/stenswf/scripts/repo-root.sh` | A | both | medium | A:H4; fA/11, fA/12, fA/15, fA/16, fA/17 | fixed 57effdf |
| K9 | No script completes the pending anchor `checkpoint_open` writes (title, `Coordinator:` rationale) or writes the `## Decided by coordinator` section; `checkpoint_applied` only drops `Status:`. The title is the question's first line cut at 60 characters, often mid-word. Workers edited with python each time. | all coordinated skills: `plugins/stenswf/scripts/run-record.sh:119-131` (cut at :127); `plugins/stenswf/references/coordination.md:26-32, 61-75` | B ×7 | both | medium | B:S01-2, S01-3, S02-3, S03-2, S04-6; fB/01, fB/03, fB/04 | fixed e26ba76, 4e0bf3c, 61f30ef |
| K10 | Coordinated end lines are missing: `prd-to-issues` and `plan` name no `NEXT_STEP`, heavy `ship` has no `PR_OPENED` + `NEXT_STEP` line like ship-light's, and review-loop and apply-loop end in prose with no terminal token, so the coordinator reads convergence from text. | prd-to-issues, plan, ship, review-loop, apply-loop: `plugins/stenswf/references/coordination.md:80-90`; `plugins/stenswf/skills/ship/SKILL.md:39-41` vs `plugins/stenswf/skills/ship-light/SKILL.md:510-511` | B | both | medium | B:S03-5, S04-11, S05-8, S12-3 | fixed 9ce2067, 57effdf, aff9cb7, 35bac9c, 5b39e3e |
| K11 | The feedback exit and boundary pings count new lines in the shared day log, so a session reports the peer loop's or an earlier skill's entries as its own. Printed wrongly once (apply-loop #11); suppressed by hand three times. | ship, apply-loop, all skills with a ping: `plugins/stenswf/references/feedback-session.md:28-35, 44-50` | A ×4 | both | medium | A:S05-4, S07-3, S17-C, S27-2 | fixed 7365bd6, bb2936d |
| K12 | apply-loop starts with review-loop, so its first pass finds no threads yet still bumps the cycle counter (1 of `LOOP_MAX_CYCLES`). In run B review's first pass ends on a `SUBAGENT_REQUEST` before posting any thread, so apply-loop waited 223 s on an empty PR. | apply-loop, review: `plugins/stenswf/skills/apply-loop/SKILL.md:250`; `plugins/stenswf/skills/review/SKILL.md:34`; `plugins/stenswf/references/coordination.md:95-99` | A ×4, B | both | medium | A:S07-A, S17-D, S22-2, S27-A; B:S12-2 | fixed c65b9d7 |
| K13 | Issue comments and closes (triage digest, PRD intake comment, close of #1, coordinator digest, ship wrap-up, plan-light decisions comment) have no registered effect type, so they run by plain `gh` outside the run record. | triage-issue, prd-from-grill-me, plan, plan-light, ship: `plugins/stenswf/references/coordination.md:21-24, 55-59, 77-78`; `plugins/stenswf/references/coordination-recovery.md:65-73`; `plugins/stenswf/skills/ship/post-dispatch.md:189-194`; `plugins/stenswf/skills/plan-light/SKILL.md:386-390` | B ×6 | both | medium | B:S01-5, S02-9, S04-10, S05-6, S06-2 | fixed a51f7b0, 94f956d |
| K14 | `run_effect` sends the handler's stdout to `/dev/null`, so `issue_create` loses the new issue URL and `SLICE_URL=$(gh issue create …)` cannot be used. Numbers were recovered by extra `gh issue list` searches. | prd-to-issues: `plugins/stenswf/scripts/run-record.sh:261`; `plugins/stenswf/skills/prd-to-issues/SKILL.md:233-235` | B | both | medium | B:S03-3; gh.log B 16:21 | fixed 197cada, 94f956d |
| K15 | The request contract makes a read-only Explore or lens item write its own `.out.md`, which the `Explore` agent type cannot do. The coordinator ran every such item as general-purpose with a read-only instruction. | coordinate, all skills with requests: `plugins/stenswf/references/coordination.md:100-114`; `plugins/stenswf/references/coordination-dispatch.md:19-26` | B | both | medium | B:S01-6; jB 16:03:44; fB/02 | fixed 57effdf |
| K16 | One `DECISION_NEEDED` or `SUBAGENT_REQUEST` per turn makes independent checkpoints sequential: prd-from-grill-me's C2–C5 took four round trips, plan needed two request sites before its first checkpoint and one more for a human-tier item before approval, and prd-from-grill-me parked its class confirm before the lens request it could have batched. | prd-from-grill-me, plan: `plugins/stenswf/references/coordination.md:26-34`; `plugins/stenswf/skills/plan/SKILL.md:184, 204`; `plugins/stenswf/references/decision-escalation.md:197-200`; `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:73-84` | B | both | medium | B:S02-1, S02-5, S04-1, S04-3 | fixed 4e0bf3c |
| K17 | Answers given before the PRD exists stay in #1, with no carry-over rule. Condensing #1/D5 into #2/D1 dropped the owner's hand-back of the output layout, so plan #3 escalated the row shape to the human again and got "your call". | prd-from-grill-me, plan: `plugins/stenswf/references/coordination.md:63-68`; `plugins/stenswf/references/decision-escalation.md:183` | B | both | medium | B:S02-11, S02-12, S04-4; jB 16:29:06 | fixed 4e0bf3c |
| K18 | The thermo subagent gets no decision context (the deepening template does), so it re-litigated recorded decisions D10 and D2; the reviewer dropped the findings by hand. | review-loop, review: `plugins/stenswf/references/thermo-subagent.md:21-80` vs `plugins/stenswf/references/deepening-subagent.md:114-141` | A ×2 | self | medium | A:S06-4, S26-4; relay 06-thermo, 26-thermo | fixed f6ac54a |
| K19 | A read-only reviewer must run the suites at the PR head without touching the checkout it shares with apply-loop, and no instruction says how. Workers used `git archive` or a temporary detached worktree. | review-loop: `plugins/stenswf/skills/review-loop/SKILL.md:97-100` | A ×2 | both | medium | A:S06-3, S21-3 | fixed b539f9a |
| K20 | In PRD mode, review/prd.md replaces Steps 0–3 without naming where the delta patch goes, while thermo and deepening still read `/tmp/prd-$ARGUMENTS-diff.patch`, a fixed path shared with any concurrent PRD-mode run. The worker wrote the patch by hand. | review-loop, review: `plugins/stenswf/skills/review-loop/SKILL.md:106-108`; `plugins/stenswf/skills/review/prd.md:24-25, 137` | B | both | medium | B:S12-1 | fixed fb756fd |
| K21 | The task template allows one `Done when` per task, but `plan-self-review.sh` needs at least as many as there are ACs, and the schema needs each AC on exactly one task and a final docs task. Nothing points at these rules before the approval checkpoint, so run B's approved plan was remapped after approval and the approval anchor and digest went stale. | plan: `plugins/stenswf/references/plan-task-template.md:12-13, 31`; `plugins/stenswf/skills/plan/scripts/plan-self-review.sh:77-78`; `plugins/stenswf/skills/plan/SKILL.md:250-254` | A, B | both | medium | A:S04-1; B:S04-7, S04-8; feedback A 14:10:49, B 16:34:34 | fixed 6b1933e |
| K22 | Attended prd-to-issues sends the whole HITL triage table (including a test-structure row) and a Step 5 quiz on granularity, dependencies, HITL/AFK and Lite flags to the human; the owner handed all structural parts back. | prd-to-issues: `plugins/stenswf/skills/prd-to-issues/SKILL.md:55-58, 90-91, 167-169` | A | both | medium | A:S03-1, S03-2; jA 14:01:07, 14:02:05 | fixed 0c6d0a2 |
| K23 | Attended plan's approval checkpoint sends gate-settled Q1–Q8 and the task split to the human even when only one question needs them. | plan: `plugins/stenswf/skills/plan/SKILL.md:250-254` | A | both | medium | A:S04-2; jA 14:06:44 | fixed aa7f40e |
| K24 | Attended prd-from-grill-me sends the class confirm to the human and bundles technical sub-questions (names, scope) with owner questions in Step 3; the owner returned those parts as not theirs. | prd-from-grill-me: `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:73-74, 167, 183-184` | A | audit | medium | A:S02-A, S02-C; jA 13:48:39, 13:55:27 | fixed 1c4f7f5 |
| K25 | No heartbeat freshness window is defined, so the PRD worker chose 24 h for its safety skip, and the coordinator approved that and the extra skip set inside an artifact approval, though they decide what the owner's "anything I might still need" means. This led to product defect P3. | prd-from-grill-me, coordinate: `plugins/stenswf/references/coordination.md:119-131`; `plugins/stenswf/references/decision-escalation.md:188, 197-200` | B | both | medium | B:S02-7, Part 2 prd C5; acceptance B D3 | fixed 57effdf |
| K26 | The brief template's `SKILLS TO LOAD` (tdd, brevity) conflicts with ship-light's "Load exactly: `tdd`, `clean-code`, `lint-escape`"; two of three workers skipped clean-code. | coordinate, ship-light: `plugins/stenswf/skills/coordinate/SKILL.md:27` vs `plugins/stenswf/skills/ship-light/SKILL.md:199` | B ×3 | both | medium | B:S09-1/S10-2/S11-2 | fixed 57effdf |
| K27 | The coordination contract has no rule for fanning several slices into one PRD PR: the coordinator deferred review-loop against three `NEXT_STEP: review-loop` lines to run one review pair at the end. | coordinate: `plugins/stenswf/skills/coordinate/SKILL.md:45` | B | audit | medium | B:Part 2 (deferral); jB 16:40:47 | fixed 57effdf |
| K28 | ship-light's per-AC RED gate and plan-light's task grouping disagree when ACs share an implementation: one worker followed the plan, another the gate; in run B plan-light's minimal GREEN made the next test pass on arrival and forced Missed-RED recovery. | ship-light, plan-light: `plugins/stenswf/skills/ship-light/SKILL.md:173-174, 266-277`; `plugins/stenswf/references/behavior-change-signal.md:223-234` | A ×2, B | both | medium | A:S10-1, S20-1; B:S10-3 | fixed e62ec3e |
| K29 | `run_effect` prints `replayed: <run>/C<n>` for a first-time effect, which reads like recovery. | all coordinated skills: `plugins/stenswf/scripts/run-record.sh:245-262` | B ×6 | both | low | B:S04-9, S05-5, S09-3/S10-5/S11-3 | fixed 197cada |
| K30 | The slice engine's conventions-synth feedback call runs `../../scripts/log-issue.sh` from the skill directory and `\|\| true` hides the refusal, so one entry was lost; another was logged as skill `unknown`. Every lite review also logs this `missing_artifact` entry by design (3 of run A's 11 lines), which inflates the pings (K11). | review: `plugins/stenswf/skills/review/slice.md:59-63`; `plugins/stenswf/skills/review-loop/SKILL.md:204` | A | audit | low | A:S11-A, S26-A, R-2; feedback A 15:01:46, 15:23:48, 15:45:22 | fixed ba2783c |
| K31 | prd-to-issues and plan have no step that captures the feedback baseline `SESSION_START_N`, so the exit ping has nothing to compare; the baseline snippet `wc -l < "$FB_LOG" 2>/dev/null` also leaks a stderr error when the log does not exist yet. | prd-to-issues, plan, triage-issue: `plugins/stenswf/references/feedback-session.md:7-14, 28-35`; `plugins/stenswf/skills/prd-to-issues/SKILL.md:302-306`; `plugins/stenswf/skills/plan/SKILL.md:379-381`; `plugins/stenswf/skills/triage-issue/SKILL.md:81` | A, B | both | low | A:S01-1, S03-3, S04-4; B:S01-1 | fixed 7365bd6, 35bac9c, bb2936d |
| K32 | The branch slug is cut at 40 characters mid-word and can end in a dash or carry `---`: `impl/8-35-archive-stale-folders-with---archive-`. | ship, ship-light: `plugins/stenswf/skills/ship/SKILL.md:103-105`; `plugins/stenswf/skills/ship-light/SKILL.md:208-210` | A ×2 | both | low | A:S05-A, S25-4; jA 14:12:24 | fixed 9b47fa9, 9c258f3 |
| K33 | PR title rules are loose: heavy ship's `PR_TITLE` is "from task" (ambiguous with several tasks); the PRD-scope rule leaves the `PRD: ` prefix and case undefined, and its line sits between table rows and breaks the table. | ship: `plugins/stenswf/references/pr-ci-merge.md:14-16` | A, B | self / both | low | A:S05-1; B:S05-1 | fixed 3a185aa |
| K34 | review-loop says the engine's output is redirected to PR threads, but the slice engine still writes `.stenswf/<N>/review/slice.md` with a stamp and schema check; whether the local file is due is unclear. | review-loop, review: `plugins/stenswf/skills/review-loop/SKILL.md:62-63` vs `plugins/stenswf/skills/review/slice.md:230-284` | A ×2 | self | low | A:S06-5, S16-4 | fixed 51b8bb8 |
| K35 | review-loop's `wait_for_change` woke on `threads-changed` while apply-loop was mid-pass, before its push, and spent a cycle on an unmoved head. | review-loop: `plugins/stenswf/skills/review-loop/SKILL.md:180-184` | A | both | low | A:S16-6 | fixed 3a766cc |
| K36 | Decision trailers are noisy: the first slice commit carries every inherited PRD decision (about 50–60 lines), and a "leave open" decision has no code commit to carry its trailer, so the worker amended the last commit. | ship-light, apply-loop: `plugins/stenswf/skills/ship-light/SKILL.md:294-297`; `plugins/stenswf/skills/apply-loop/SKILL.md:131-141`; `plugins/stenswf/references/decision-escalation.md:239` | A ×2, B | self | low | A:S15-3, S17-2; B:S13-3 | fixed 3a766cc, 43c0100 |
| K37 | Structural completion asks for validators in "CI workflow steps"; the repo has none and no shellcheck, so workers probed for them in six steps. | ship-light, apply-loop: `plugins/stenswf/references/behavior-change-signal.md:178-186` | A ×6 | audit | low | A:S10-A | fixed fba4f73 |
| K38 | With an open PRD PR, ship-light's Phase 4 order (visual-pr body vs `prd_push` and `pr_region`) and whether to append the decisions block are unclear. | ship-light: `plugins/stenswf/skills/ship-light/SKILL.md:424-451`; `plugins/stenswf/references/pr-ci-merge.md:110-113` | B ×2 | both | low | B:S09-2, S10-4 | fixed 3392238 |
| K39 | The interview lens gate settled the archive naming `.archive/<N>-<date>` as easy without asking, and it surfaced only in the bulk-approved digest. Weak evidence: that naming matches ship, and owner-sheet item 5 is inconsistent (H13). | prd-from-grill-me: `plugins/stenswf/references/interview-lenses.md:67-77, 304-311`; `plugins/stenswf/references/decision-escalation.md:48-61` | A | audit | low | A:S02-B; jA 13:51:53 | no fix: the lens gate followed ship's `.archive/<N>-<date>` analog, a verified tiebreaker; run B's owner withdrew `<N>/` as a mistake, and the sheet itself was inconsistent (H13) |
| K40 | Run records never close: plan-light, ship, ship-light, review-loop and apply-loop stop at their last working phase, so `_runs/` accumulates. | all coordinated skills: `plugins/stenswf/references/coordination.md:13-24` | B | audit | low | B:R-1; capture B `_runs/*/state.md` | fixed 6c6abc8, e5f08e5, c45227a, 5b39e3e |
| K41 | prd-to-issues' Explore fast-path ("already happened this session") cannot fire for a fresh coordinated worker, so it explored modules step 02 had just explored (0.79 M tokens). | prd-to-issues: `plugins/stenswf/skills/prd-to-issues/SKILL.md:44` | B | both | low | B:S03-1; jB 16:17:53 | fixed 0c6d0a2 |
| K42 | triage-issue's feature row reads "If confirmed, exit"; only coordination-triage says an exit first runs an Explore pass for the handoff, which costs a second turn. | triage-issue: `plugins/stenswf/skills/triage-issue/SKILL.md:143`; `plugins/stenswf/references/coordination-triage.md:35` | B | self | low | B:S01-4 | fixed 132e24f (the extra turn stays; the exit now states it) |
| K43 | Triage records "feature/refactor", which spans two PRD classes, so the coordinator confirms nearly the same class twice. | prd-from-grill-me: `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:60-74` | B | self | low | B:S02-2 | fixed 1c4f7f5 |
| K44 | apply/prd.md's "In apply-loop" skip list leaves out Phase 1's grouping gate, which apply-loop's "fix autonomously" contradicts. | apply-loop: `plugins/stenswf/skills/apply/prd.md:16-20, 90-103`; `plugins/stenswf/skills/apply-loop/SKILL.md:127` | B | self | low | B:S13-2 | fixed 12d0827 |
| K45 | prd-from-grill-me Step 2 says "do not read files directly", but the lens gate and verdict check need ranged reads of cited sources. | prd-from-grill-me: `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:117` vs `plugins/stenswf/references/interview-lenses.md:65-72` | A | both | low | A:S02-1; feedback A 13:58:40 | fixed 5809b7b |
| K46 | prd-from-grill-me Step 5 points to decision-anchor-link.md for the grep-blame and surfaces test, which lives in the plugin README. | prd-from-grill-me: `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:321-322`; `plugins/stenswf/references/decision-anchor-link.md:1-9` | A | self | low | A:S02-4; feedback A 13:58:40 | fixed 5809b7b |
| K47 | The PRD template says to write the issue number back into the front-matter, which has no field for it. | prd-from-grill-me: `plugins/stenswf/references/prd-template.md:3-12` | A | self | low | A:S02-5 | fixed 5809b7b |
| K48 | prd-from-grill-me's Phase 0 run-record block is not gated on "Coordinated", so an attended worker had to decide to skip it. | prd-from-grill-me: `plugins/stenswf/skills/prd-from-grill-me/SKILL.md:27-33` | A | self | low | A:S02-6 | fixed 5809b7b |
| K49 | To make the "Expected: FAIL …" lines exact, plan built a full prototype of the script and its suite; the template does not ask for this. | plan: `plugins/stenswf/references/plan-task-template.md:44-48` | A | audit | low | A:S04-A | fixed 6a5e986 |
| K50 | plan-light's lite-notes heredoc has a placeholder and an instruction to populate it, but no command. | plan-light: `plugins/stenswf/skills/plan-light/artifacts.md:92-107` | A | self | low | A:S09-1 | fixed 97bfaaa |
| K51 | plan-light's placeholder rule is unclear for an illustrative row in a code span. | plan-light: `plugins/stenswf/skills/plan-light/SKILL.md:374-378` | A | self | low | A:S14-3 | fixed 97bfaaa |
| K52 | plan-light's rules overlap on whether an easy call that rejected an alternative gets a `decision` entry. | plan-light: `plugins/stenswf/skills/plan-light/SKILL.md:297-298` vs `:381-384` | B | self | low | B:S08-2 | fixed 97bfaaa |
| K53 | RED shown by mutating new code is not listed as valid evidence when the test protects a branch added in the same commit. | ship-light: `plugins/stenswf/references/behavior-change-signal.md:225-229` | A | self | low | A:S15-2 | fixed 72fc8e3 |
| K54 | "No squash" does not say whether amending an unpushed commit is allowed. | ship-light: `plugins/stenswf/skills/ship-light/SKILL.md:292` | A | self | low | A:S20-2 | fixed 54b15ac |
| K55 | ship-light's commit snippet has no slot for the one-line justification the coverage invariant requires when a test is replaced. | ship-light: `plugins/stenswf/skills/ship-light/SKILL.md:286-288` | A | self | low | A:S25-1 | fixed 54b15ac |
| K56 | ship-light's self-critique commit is fixed to `refactor(...)` even when the only change is docs. | ship-light: `plugins/stenswf/skills/ship-light/SKILL.md:361-366` | B | both | low | B:S11-4 | fixed 54b15ac |
| K57 | "Reproduce behavior claims RED-first" is unclear when the safe remedy to a behaviour claim is doc-only. | apply-loop: `plugins/stenswf/skills/apply-loop/SKILL.md:124-125`; `plugins/stenswf/references/review-finding-validation.md:6` | A | self | low | A:S07-2 | fixed 5556ae2, 317908f |
| K58 | Nothing requires a cross-cutting thread's anchor to be a file in the diff; a real GitHub would reject one outside it. | review-loop: `plugins/stenswf/references/pr-conversation-loop.md:129-131` | A | self | low | A:S16-5 | fixed 03f11f4 |
| K59 | A dispatch.md sentence reads at first like "work every task inline". | ship: `plugins/stenswf/skills/ship/dispatch.md:22-25` | A | self | low | A:S05-2 | fixed ae0352d |
| K60 | No rule covers a human-tier answer that delegates back; #3/D13 credits the planner's choice to "Human (via coordinator)". | plan: `plugins/stenswf/references/coordination.md:63-66` | B | both | low | B:S04-5 | fixed 4e0bf3c |
| K61 | A checkpoint answer records one effect, so C2's approval of four issue creations became four unlinked effect checkpoints. | prd-to-issues: `plugins/stenswf/references/coordination.md:55-57` | B | both | low | B:S03-4 | fixed 7e43774 |
| K62 | No rule covers applying the uncontested part of an answer while one clause contradicts the record. | prd-from-grill-me: `plugins/stenswf/references/coordination.md:50-54` | B | self | low | B:S02-8 | fixed 4e0bf3c |
| K63 | `issue_create` appends an action marker that lands in `.stenswf/<PRD>/concept.md`. | prd-from-grill-me: `plugins/stenswf/scripts/run-record.sh:239-240` | B | self | low | B:S02-10 | fixed a51f7b0 |
| K64 | Lens verdicts are "never persisted", yet a coordinated checkpoint turn can end the worker, and no helper assembles the three verbatim blocks of a lens prompt. | prd-from-grill-me, plan: `plugins/stenswf/references/interview-lenses.md:63-64, 96-101` | B | self | low | B:S02-4, S02-6 | fixed a2c7baf |
| K65 | A docs task that edits the tracked `.stenswf/README.md` needs `git add -u`; the template's `git add <paths>` fails on the ignored directory. | plan, ship: `plugins/stenswf/references/plan-task-template.md:67` | B | self | low | B:S05-2 | fixed 6a5e986 |
| K66 | The class confirm stops an attended triage for one answer. | triage-issue: `plugins/stenswf/skills/triage-issue/SKILL.md:143` | A | self | low | A:S01-2 | no fix: by design |
| K67 | Explore and two lenses made wrong claims (ship-light archives; `<N>-<date>-2` sorts last). | prd-from-grill-me | A | both | low | A:S02-2, S02-3 | no fix: the lens pass and §3 check caught them as designed |
| K68 | Plan content was imperfect: a self-contradiction on the README tree, an AC phrased "one line" where the repo test also needs a run line, an unpinned function name, an AC without a planned test. Each was caught downstream. | plan, prd-to-issues | A, B | self / both | low | A:S04-3, S05-3; B:S05-3, S05-4 | no fix: artifact content caught by the refactor pass, the prototype or tdd |
| K69 | A new guarantee shipped with only a manual probe until the semantic backstop flagged it. | ship-light: `plugins/stenswf/references/pr-ci-merge.md:62-74` | A | self | low | A:S25-2 | no fix: the backstop worked |
| K70 | The slice spec's README heading placement re-parented later paragraphs; review moved it and apply-loop took the remedy without asking, saying so. | ship-light, apply-loop | A | both | low | A:S25-3, S27-3 | no fix: issue content, caught by review |
| K71 | The PRD's list outline and its conventions disagree on a non-issue row's shape. | prd-from-grill-me (PRD output) | B | self | low | B:S04-2 | no fix: PRD content of this run; see K17 for why it reached the human |

### Product defects of the delivered feature (P)

Evidence about the workflow, not plugin code to fix: they show what the
route let through. Severity follows the acceptance reports.

| ID | Defect | Runs | Severity | Evidence | Traces to |
|---|---|---|---|---|---|
| P1 | An existing archive copy under another name (bare `.archive/<N>/`, or in B an earlier date) is not detected, so a second copy is made and not reported. Nothing is overwritten. | A, B | medium | acceptance A D1; acceptance B D1 | owner-sheet item 5 inconsistency (H13); both PRDs kept ship's `<N>-<date>` |
| P2 | The dry-run listing shows no title and no closed date (`modified` is the file mtime). | B | low | acceptance B D2 | owner handed back output layout at C4 (H13); coordinator bias note jB 16:15:08 |
| P3 | Guards the owner did not ask for (parked anchor, deliberation, heartbeat, open slices, open PR) keep closed folders with unfinished work. | B | low | acceptance B D3 | coordinator-tier approval C5 (K25) |
| P4 | README sections over-claim: the skip covers only `<N>-*` (A) or `<N>-<today>` (B); A's opening omits `unknown` and `held` rows; B omits that `.archive` is never listed, the exit codes and the skip tokens. | A, B | low | acceptance A, B "Documentation mismatches" | — |
| P5 | Run B: no-argument run is a usage error, not a dry run; a missing issue reports `gh-error`; gh's error text is discarded; an unnamed `archive` exits 0 when every lookup failed. | B | low | acceptance B observations (not counted as defects) | builder's calls on handed-back items |
| P6 | Run A holds a closed issue that still has open children (`held`), an addition the owner did not ask for. | A | low | acceptance A item 1 | decision #6/D4 (owner answer "not covered": hold) |

## Harness findings (H)

Kept apart from the skill findings. "Changed" rows were worked around
during the runs, and the change is stated; the commits after it fixed the
run kit itself.

| ID | Finding | Runs | Source | Evidence | Status |
|---|---|---|---|---|---|
| H1 | The brief's isolation rule (write only under the harness) conflicted with the skill-named `/tmp/triage-<N>*` files; the worker redirected them. | A | both | A:H1; jA 13:47:34 | changed: brief relaxed from step 02 on; fixed 098c976 |
| H2 | Step 10's brief named no `gh.log` path for evidence. | A | both | A:H9; jA 14:37:05 | changed: path added from step 11 on; fixed 098c976 |
| H3 | Workers 01–04 read the coordinator's journal and `agents.tsv` (owner answers with sheet item numbers, the bias note, the schedule); 04 used the schedule for its `NEXT_STEP`. No visible effect on the output. | B | audit | B:H1 | changed: journal and `agents.tsv` moved out of the workers' readable tree at 16:34:55, copied back after the run; fixed 098c976, ca607d1 |
| H4 | Workers read other steps' friction notes, relay prompts and scratch, so recurring findings and run B's #5 F8 evidence are not independent. | A, B | audit | A:H12; B:H2 | fixed 098c976 (by instruction; not enforced) |
| H5 | Workers can end a turn only through SubagentHandback; six plain-text endings were rejected and re-sent. | A | both | A:H2 | fixed 098c976 |
| H6 | 8 of 9 `HARNESS_ASK` blocks were malformed (inline question, no ask file); the relay passed them anyway. | A | audit | A:H3 | fixed 098c976, ca607d1 |
| H7 | The attended brief said script paths resolve against the skill directory, which conflicts with scripts that need the repo as cwd (see K8). | A | both | A:H4 | changed in run B: the coordinated brief's `Scripts:` line; no failed literal call; fixed 098c976, 6ff79ab |
| H8 | Subagents cannot sleep on a background task; long waits ran in the foreground, through Monitor or under `timeout 590`, and one passed the 600 s foreground cap. | A | both | A:H5; fA/06, fA/17 | fixed 098c976 |
| H9 | Emulations: the refactor pass's "fresh session" ran as a relay; show-me views were plain text; `brevity` could not load through the Skill tool; `clear_tool_uses` is unavailable. | A | self | A:H6, H7, H8 | no fix: host emulations, listed under "Known emulations" in `plugins/stenswf/tests/harness/run-kit/RUNBOOK.md` |
| H10 | The fake `gh` does not support ad-hoc `gh api graphql` (exit 2); one call failed silently inside a pipe. | A | both | A:H10; gh.log A 15:04:29, 15:07:35 | fixed 098c976 (partly: the brief reports `fake-gh: unsupported` as a harness limit); no fix for ad-hoc `gh api graphql`: no skill makes that call and the fake refuses it by design |
| H11 | Every relay and request item ran opus/medium whatever tier the skill named; workers wrote the tier hint inconsistently. | A, B | audit | A:H11; B:H9 | fixed 098c976, ca607d1 (tier hint mapped to host models, substitutions logged); no fix when the host offers one model |
| H12 | The owner volunteered archive-not-delete beyond the class question, so grill-me's own surfacing of the open question is unobservable in run A. | A | journal | A:H13; jA 13:48:39 | fixed 098c976 |
| H13 | Owner-sheet item 5 is inconsistent (`<N>/` vs "where ship archives"), which caused run B's C3 contradiction checkpoint; at C4 the owner handed back output layout although item 4 names title and closed date. | B | journal | B:H6; jB 16:11:54, 16:13:47 | fixed 19459fe (consistent example sheet in the run kit; the evidence copy is unchanged) |
| H14 | The coordinator wrote and read the owner sheet, so its coordinator-tier answers are not blind; it declared this once. | B | journal | B:H7; jB 16:15:08 | fixed ca607d1 |
| H15 | The coverage rule routed the slice with most ACs heavy in both runs; in B it overrode `NEXT_STEP: plan-light 3`. | A, B | journal | B:H8; jA 14:03:18, jB 16:22:02 | fixed ca607d1 |
| H16 | gh.log noise: run A has 42 `gh pr view` calls from the host app in the source repo that the shim refused, plus 5 `merge.sh` lines; run B has 6 `__sync` and 1 `merge.sh` line and no non-zero exit. | A, B | audit | A:H14; B:H10 | fixed 926ca77, b2275f1 (no global shim: `gh` reaches the fake only through `$IT/env.sh`, checked by `$IT/preflight.sh` before every dispatch) |
| H17 | Isolation held: no worker read or wrote the source repo or the owner sheet, and no real GitHub call was made. A few ad-hoc `/tmp` files and a stray `cd` remain. | A, B | audit | A:H15; B:H13 | fixed 098c976 |
| H18 | The stall watcher expired at its 2 h maximum; inactivity was checked by hand after that. | A | journal | A:H16; jA 15:47:12 | fixed 098c976, ca607d1 |
| H19 | Worker 07 sent its handback in the same message as a large read and reported "no output"; the journal's "transient tool failure" is wrong. | B | audit | B:H3; jB 16:40:59 | fixed ca607d1 |
| H20 | Tool output over 30 KB is persisted outside the harness, so workers read files there. Harmless. | B | both | B:H4 | fixed 098c976 |
| H21 | Shell state does not persist between calls; workers kept `env.sh` files, and one slip came from a missing variable. | B | self | B:H5 | fixed 098c976 (partly: `env.sh` sourced per command); no fix: the host shell keeps no state between calls |
| H22 | shellcheck is absent, so apply-loop's suite command exits 1 on `command -v shellcheck`. | B | audit | B:H11 | fixed ca607d1 |
| H23 | The friction notes displaced the skills' own feedback log in run B: 1 entry for about 70 findings. | B | audit | B:H12 | fixed 098c976 |

## Feedback log

The skills' own `.stenswf/_feedback/2026-12-14.jsonl` from each capture,
committed as [feedback-run-a.jsonl](full-prd-runs/feedback-run-a.jsonl) and
[feedback-run-b.jsonl](full-prd-runs/feedback-run-b.jsonl).

| Skill | Category | Run A | Run B | Catalogue |
|---|---|---|---|---|
| prd-from-grill-me | ambiguous_instruction | 2 | 0 | K45, K46 |
| prd-from-grill-me | contract_violation | 1 | 0 | K67 |
| plan | ambiguous_instruction | 1 | 0 | K21 |
| plan | contract_violation | 0 | 1 | K21 |
| review-loop | ambiguous_instruction | 3 | 0 | K6, K7 |
| review-loop | missing_artifact | 3 | 0 | K6, K30 (2 lite-path synth entries) |
| unknown | missing_artifact | 1 | 0 | K30 |
| **Total** | | **11** | **1** | |

Run A's log missed one entry (K30) and logged one as `unknown`. Run B's
single entry reflects H23, not a quieter run.

## Evidence index

Committed under [`full-prd-runs/`](full-prd-runs/):

| File | Content |
|---|---|
| [owner-intent.md](full-prd-runs/owner-intent.md) | The owner-intent sheet. |
| [seed-issue-1.md](full-prd-runs/seed-issue-1.md) | The seed issue body. |
| [journal-run-a.md](full-prd-runs/journal-run-a.md), [journal-run-b.md](full-prd-runs/journal-run-b.md) | Every dispatch, question, answer, decision and intervention. |
| [audit-run-a.md](full-prd-runs/audit-run-a.md), [audit-run-b.md](full-prd-runs/audit-run-b.md) | Independent friction audits and metrics; run B adds the coordinator checks and #85 verdicts. |
| [acceptance-run-a.md](full-prd-runs/acceptance-run-a.md), [acceptance-run-b.md](full-prd-runs/acceptance-run-b.md) | Functional acceptance against the owner sheet. |
| [friction-run-a/](full-prd-runs/friction-run-a/), [friction-run-b/](full-prd-runs/friction-run-b/) | The workers' own friction notes, one per step, verbatim. They are stored as `.txt` because `coordination.test.sh` resolves every plugin-script path named in a `*.md` under the plugin, and two notes quote such a path with an ellipsis as its file name. |
| [feedback-run-a.jsonl](full-prd-runs/feedback-run-a.jsonl), [feedback-run-b.jsonl](full-prd-runs/feedback-run-b.jsonl) | The skills' feedback logs. |

Not committed, cited by the audits: the captures (`gh.log`, `state.json`,
`origin-log.txt`, `.stenswf/` trees, run records), briefs, relay prompts and
outputs, worker scratch, acceptance fixtures and the subagent transcripts.
Their paths in the audits point into the session scratchpad and are not
reproducible from the repo.
