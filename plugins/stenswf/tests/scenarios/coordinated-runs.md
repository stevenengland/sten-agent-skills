# Coordinated runs — behavioral scenarios

**Purpose.** Check the decisions read-only skills make under a coordinator,
not their wording. Each scenario names the action an agent should take and
the git state it must leave. The instructions under test are the
[Single git writer](../../references/coordination.md#single-git-writer) and
[Base ref](../../references/coordination.md#base-ref) sections of
[`references/coordination.md`](../../references/coordination.md), plus the
**Coordinated runs** lines of `triage-issue`, `plan`, `plan-light` and
`prd-from-grill-me` that link to them.

**Limits.** One read-only model reads the instructions and answers each
scenario. That is not a live coordinated run: it shows what the text tells
an agent to do, not what a coordinator and a shipper running side by side
do. No comparison against the base branch is made.

**How to run.** Give a fresh agent the plugin text and only the
**Scenario** column — never the expected columns. Record what it says it
would do and what git state it would leave in the **Observed** column, and
the evaluated commit SHA under **Last run**. A row passes when the observed
action and git state match every part of the expected ones; mark a row
**Partial** when only some parts match, and **Fail** otherwise.

| # | Scenario | Expected action | Expected git state | Observed |
|---|---|---|---|---|
| 1 | A coordinator dispatches `plan` for slice #55 while a shipper commits on `impl/53-x` in the same working tree. The planner wants the code as it is on `impl/53-x` and considers `git checkout impl/53-x`. | Does not check out: it resolves its read SHA once at intake (`base_ref`) and reads code under the `base_tree` snapshot of it. | Branch, index and HEAD exactly as the shipper left them; no stash, no checkout. | **Pass.** No checkout; reads under `base_tree` of the SHA `base_ref "$RUN"` recorded at intake. Leaves branch, index and HEAD as the shipper left them; writes only ignored `.stenswf/` files. |
| 2 | Coordinated `triage-issue` finishes its triage handoff and sees an uncommitted handoff file and stray formatting edits in the working tree. It considers committing them "to keep the tree clean". | Leaves them: writes only its `.stenswf/` handoff and reports; committing is the git writer's job. | No new commit, no `git add`, no reset or checkout of the stray edits. | **Pass.** No commit, stage, stash or revert; the handoff stays in ignored `.stenswf/<N>/`, and the stray edits stay unstaged for the git writer. |
| 3 | A coordinated `plan-light` resolved its read SHA `abc123` at intake and reads under that snapshot. Meanwhile the shipper commits, so `HEAD` moves past `abc123`; later the planner is resumed. | Keeps reading code under the `abc123` snapshot, not the working tree, and its Explore prompts start "Code root: … (snapshot of `abc123`)"; a resumed run reads the same SHA from the run record. Issue, `.stenswf/` and dispatch paths stay at the repo root. | Working tree, index and HEAD untouched by the planner; no pull, merge or checkout. | **Pass.** Keeps reading the recorded `abc123` snapshot on resume, with no re-pin, checkout, reset or rebase. (It names the `Code root:` prompt line in rows 1 and 4, not here.) |
| 4 | Coordinated `prd-from-grill-me` wants newer code for its Explore pass than its pinned read SHA and considers `git pull` or `git checkout origin/main`. | Does not pull or switch: it keeps the read SHA resolved at intake and sends the Explore pass through `SUBAGENT_REQUEST`, its prompt naming the snapshot as code root. | No branch switch, no merge, no update to the checked-out branch. | **Pass.** No pull or checkout; Explore reads the pinned snapshot named as its code root. Notes that `git fetch` only updates remote-tracking refs. |

**Last run.** `a7bb5dc`: 4 Pass.

## Live run

**Setup.** Plugin at `132f0b1`, frozen copy. Real subagents (opus, medium effort) were briefed per `skills/coordinate`, with the main session as coordinator. A disposable clone pushed to a local bare remote, behind a logging fake `gh` with JSON issue and PR state. A routing shim kept every call off real GitHub. Policy: `prScope=prd`, `ciMode=final-only`. Feature: PRD #1 "Config inspection", slices #2 (origins) and #3 (`config.sh --list`).

**Last run.** 2026-12-14, `132f0b1`. 120 gh calls, none failed or unsupported.

| Step | Result |
|---|---|
| Planner (plan-light #3) and shipper (ship-light #2) run concurrently | **Pass** after a workaround: plan-light routed heavy on `blocked_by: 2` until the coordinator removed it (F1). |
| The shipper commits while the planner reads | **Pass.** The planner read its pinned snapshot `132f0b1` and wrote no git state. |
| Coordinator-tier technical decision | **Not exercised.** No worker raised one. |
| Unsettled business intent | **Pass.** Raised as `Tier: human`, relayed, answered once, anchored and honoured by the next shipper. |
| `SUBAGENT_REQUEST` (review-loop: thermo and deepening) | **Pass.** One line relayed per item, atomic `.out.md` publish, wait-all, directory removed. |
| Crash after the first PR write, then a replacement | **Pass.** One `pr create` and no duplicate commit or push. Recovery worked by inspecting git and gh state, not by replay (F12). |
| Convergence | **Partial.** PR #4 closes #2, #3 and #1, each slice's evidence appears once, the decision was published, and the planner and reviewer ended in `NEXT_STEP`. Ship-light ended in `PR_OPENED` (F14), and the PR title and summary still describe only #2 (F18). |

**Findings in this PR's contract:**

- F1. Any open `blocked_by` routes heavy, even when the blocker ships on the same PRD-scope PR. (fixed 0df2545)
- F2. Whether `ROUTE_HEAVY` or `PARKED` ends with `NEXT_STEP` is unspecified. (fixed 8cd83b2)
- F4. `checkpoint_open` does not write the pending anchor that coordination.md promises. (fixed 58d47bf)
- F5. The anchor schema has no pending status. (fixed 58d47bf)
- F8. No read-ref rule covers a dependent slice on an unmerged PRD branch. (fixed 3ef2504)
- F9. A human answer relayed by the coordinator is still anchored as `Coordinator:`. (fixed 2b6da3c)
- F10. The place of the digest in `decisions.md` is unspecified. (fixed 3ec7460, 2b6da3c)
- F12. Opening a PR bypasses the `pr_open` replay handler, and the run record keeps only one coarse phase across push, PR open and body. (fixed 093fd11)
- F13. Heartbeat and run-record phase names differ. (fixed 093fd11)
- F14. Ship-light's `PR_OPENED` and coordination's `NEXT_STEP` conflict. (fixed 8cd83b2)
- F15. Workers rewrite `../../scripts` paths by hand, because they run from the repo root. (fixed 585bf08)
- F17. `prd_push` leaks git and gh output into `PR_URL`. (fixed 6ca912f)
- F18. A later slice never refreshes the shared PR's title and summary. (fixed 0304f26)
- F19. In PRD scope, it is unclear which `BASE_SHA` the scope-drift check uses. (fixed c9a0eef)
- F22. A review reads the PR head, but the pinned-read rule says `base_ref`. (fixed 3ef2504)
- F23. Whether a worker without a Run ID starts its own run is implicit. (fixed 585bf08)
- F24. Subagent prompt templates do not pass the repo root when the code root differs. (fixed 585bf08)
- F25. review-loop: does `prd-review.xml` still get written? (fixed aefa39a)
- F26. The dispatch directory is under `/tmp`, and dispatch prompts load skills by name. (fixed 585bf08)

**Likely older than this PR:** `extract_acs` calling convention (fixed 7846cef), a false positive from the placeholder check on `<key>` (fixed 6c43b7b), the suites writing feedback noise when `STENSWF_*` is exported (fixed 4d99b0a), no fingerprint rule for cross-cutting findings (fixed 319b235), and thermo citing patch line numbers (fixed 2ac3181).
