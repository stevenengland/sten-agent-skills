# stenswf tests

Dev-only. Not packaged for end users.

## Running the suites

```bash
bash plugins/stenswf/tests/run.sh                      # all of them
bash plugins/stenswf/tests/run.sh 'route*' forge       # some, by name or glob
bash plugins/stenswf/tests/run.sh --changed            # those that reach a changed file
bash plugins/stenswf/tests/route.test.sh               # one, by itself
```

[`run.sh`](run.sh) runs them in parallel, each in a clean environment and with a
time limit, stops what a suite leaves running, and prints one line per suite.
`run.sh --help` has the options.

| When | What to run |
|---|---|
| while working | the suite you change, or `--changed` |
| before a push | all of them, on jq 1.7 or later |
| before a release | all of them, on jq 1.6 too: `run.sh --jq <path of a jq 1.6>` |

**Use jq 1.7 or later.** jq 1.6 takes about 23 ms to start and 1.7 about 2 ms, and
the suites start it tens of thousands of times: on 1.6 a run takes several times as
long. Ubuntu 22.04 and Debian 12 install 1.6. To keep that one and test with a newer
one, get a build from <https://github.com/jqlang/jq/releases> and name it once per
clone:

```bash
git config stenswf.testJq ~/.local/bin/jq-1.8.2     # or STENSWF_TEST_JQ for one run
```

Users have jq 1.6 too, which is what the run before a release is for.

**Keep suites short.** A run can't be shorter than its slowest suite. Aim for a
minute and a half on jq 1.7, and let a suite build the state it needs itself, so
that it runs alone: [lib/feature-fixture.sh](lib/feature-fixture.sh) and
[lib/route-fixture.sh](lib/route-fixture.sh) have what the long ones share.

## The suites

- [`run.test.sh`](run.test.sh) — the runner itself, on made-up suites: what counts
  as a failure, the clean environment, the time limit, processes left behind, and
  the choice of jq and of suites.

- [`forge.test.sh`](forge.test.sh) — the forge's operations
  (`scripts/forge.sh`) over canned REST answers: closing keywords, checks,
  review decision, pages, failed reads, both routes to a review thread's
  resolved flag, the preflight; and the guard that nothing else calls `gh`.
- [`pr-threads.test.sh`](pr-threads.test.sh) — behavior tests for the PR
  conversation loop's plumbing (`scripts/pr-threads.sh`).
- [`pr-threads-no-graphql.test.sh`](pr-threads-no-graphql.test.sh) — that suite
  again on a host that refuses GraphQL (`FAKE_NO_GRAPHQL`), as a Claude Code
  cloud session does.
- [`apply-loop-restart.test.sh`](apply-loop-restart.test.sh) — restart
  scenarios for `apply-loop` with real git and a local remote, running the
  skill's own commit and push blocks: a run stopped before its push gets its
  fix published even when the next pass commits nothing, and a human's
  staged edit stays staged and out of every fix and decision commit.
- [`wayfinder.test.sh`](wayfinder.test.sh) — behavior tests for the
  wayfinder tracker plumbing (`scripts/wayfinder.sh`).
- [`inherit-decisions.test.sh`](inherit-decisions.test.sh) — behavior tests
  for copying active PRD decision stubs into slices
  (`scripts/inherit-decisions.sh`).
- [`publish-decisions.test.sh`](publish-decisions.test.sh) — behavior tests for
  rendering decision anchors to the PR body and issue comment
  (`scripts/publish-decisions.sh`). Targets three silent failures:
  inherited stubs publishing as dangling `#<PRD>/D<n>` pointers with no
  rationale, a non-idempotent upsert growing a second `## Decisions` block on
  every `apply-loop` pass, and superseded entries leaking into a surface that
  then contradicts the shipped code. Also covers the compact PR form (one
  line per own decision, the PRD's as a count, under 5,000 bytes at the
  schema's maximum lengths), the `pr` mode's scope check (a PR closing
  several issues is left alone), and the commit-trailer tier
  against a real throwaway git repo — re-emission (a ten-commit slice
  repeating D1 ten times) and under-emission (a sibling issue's `D1`
  suppressing this one's, silently) — plus wiring checks that the publishing
  skills call the script, that every commit site records, and that
  `review-loop` does neither; and the publishing and `idLabels` keys.
- [`capstone-summary.test.sh`](capstone-summary.test.sh) — the capstone
  review comment `apply` posts on a PRD cleanup PR
  (`scripts/capstone-summary.sh`): a fixture renders to the expected rows
  (counts line, one row per finding and coverage gap, `path:line`, the
  disposition from `apply-state.json`, no proofs, no XML); sixty findings at
  every field's maximum stay under the comment cap in `pr-body.sh`; an
  oversize comment is refused before any `gh` call; and `apply/prd.md` posts
  through the script, not the raw XML.
- [`config.test.sh`](config.test.sh) — the policy reader: precedence, defaults, refusals.
- [`ci-mode.test.sh`](ci-mode.test.sh) — `final_checks` outcomes and `ciMode` wiring.
- [`run-record.test.sh`](run-record.test.sh) — run record: IDs, resume, answer once, default-deny replay of external actions, finding a skill's open run by issue (`run_find`), a driver's notes for later sessions (`run_note`), and a driver run's goal (`run_goal`, `run_find_goal`).
- [`base-ref.test.sh`](base-ref.test.sh) — pinned reads: read ref, snapshot, integration base.
- [`heartbeat.test.sh`](heartbeat.test.sh) — the per-role heartbeat line.
- [`repo-root.test.sh`](repo-root.test.sh) — scripts called from anywhere in the repo, or outside git; every state-writing script refuses, writing nothing, inside the plugin root (installed, inside a git checkout, or through a symlink), while a checkout that holds the plugin stays a target repo from its root (#127).
- [`plan-self-review.test.sh`](plan-self-review.test.sh) — plan's and plan-light's self-review validator: every AC on exactly one task, `Done when: (ACn)` IDs match the manifest, duplicates included, a final docs task with an unnumbered `Done when`, a `Prototype:` line of fixed form in `design-summary.md`, and each conflict record a decision names: one conflict, three failed checked attempts or a structural reason with its tool constraint (#140). It refuses a patch in `evidence/`, by name or content, and any evidence or task file over 200 lines; probes pass (#164).
- [`dispatch.test.sh`](dispatch.test.sh) — dispatch directories, the wait-all check, and `dispatch_output`: a failed, timed-out, empty or unpublished item gives no result; a `No changes.` review is usable; plus `ship`'s batches, worker to router to worker, each block in a fresh shell.
- [`delivery.test.sh`](delivery.test.sh) — shipping scripts: the branch slug, the archive sweep, and the clean-tree gate (`scripts/clean-tree-gate.sh`: a dirty start refused, and the run's changes saved as binary patches that re-apply, restored and named, created files moved and named — `git mv`, an index-only change, a staged new file, a binary rewrite, a deletion, a created directory, a path with a space, a concurrent edit, a file the run untracked and replaced, a directory where a tracked file was and a file where a tracked directory was, each recoverable from the save folder; ignored content in a tracked path's place, a held index lock and a moved `HEAD` fail), plus wiring: the checkpoint commits before the gate, checks run read-only first, and earlier steps, older Phase 3 checklists included, run only the affected tests. A closed slice's tree kept while its PRD is open, and its plan marked spent (#165). A check still to be run, by the documented commands, in the PR's evidence.
- [`log-issue.test.sh`](log-issue.test.sh) — the feedback boundary ping counts only its own session's entries; the run-wide trace is recorded and selects one run's entries; any text, ANSI escapes and control characters included, comes back intact; parallel writers keep every record whole, once; an unreadable day log fails `--trace` and flags the report incomplete; the driver's logging block and friction report, replayed; the report shows at the merge and capped hand-backs only; each coordinator event's category; "Who must log" names every skill that logs.
- [`plugin-paths.test.sh`](plugin-paths.test.sh) — script calls name the
  plugin root as `{plugin}` (#127, `references/paths.md`): no skill,
  reference, README or harness manual calls a script by a path relative to
  the skill directory (links are reads and stay relative; recorded
  transcripts under `scenarios/` are left alone), every `{plugin}` path
  exists, every SKILL.md that runs a script, itself or through a reference it
  links, opens with the identical Paths header, and briefs spell the root
  `{plugin}`.
- [`skill-arguments.test.sh`](skill-arguments.test.sh) — no SKILL.md in the repo holds `$<digit>` or `${<digit>`, which the skill loader replaces with arguments (#30); text typed after `coordinate`'s issue number leaves its brief and driver steps intact (#163).
- [`coordination.test.sh`](coordination.test.sh) — structural guards for coordinated runs; that
  `scripts/route.sh`'s edge table agrees with every `NEXT_STEP` line in the skills; and the
  plan review: gated on the driver's `Plan review: required` brief line, run
  before each planner's handoff, a failure ending `BLOCKED: plan review
  failed`, owner questions before any edit, and a changed slice set re-quizzed.
- [`delivery-state.test.sh`](delivery-state.test.sh) — delivery discovery (`scripts/delivery.sh`), on a fake `gh`: a parent's members (sub-issues and manifest slices, open or closed), one observation of each slice's state, blockers, plans and HITL, the one definition of a slice PR (no stacked PR counts), the PRD-scope PR, the cleanup PR and the merged PR that closed a slice; a read that fails fails the whole call; and the capstone gates read members here, never by searching issue bodies.
- [`writer-checkout.test.sh`](writer-checkout.test.sh) — branch transitions between coordinated git writers (`scripts/writer-checkout.sh`), with real git and a local remote: two independent heavy slices end to end — ship A on its own branch, then the driver's checkout for B, after which `ship`'s own adopt-or-create step (read from its SKILL.md) succeeds where without it it refuses A's branch — then PR-A's branch for the loop pair, fast-forwarded; a dirty tree and a diverged branch refused, the checkout untouched; an interrupted writer's unpushed commits kept; and the worker's `Branch:` intake check.
- The driver's routing (`scripts/route.sh`) on real git with a fake `gh` ([lib/route-fixture.sh](lib/route-fixture.sh)): [`route.test.sh`](route.test.sh), one slice from entry to its loop pair's outcome; [`route-prd.test.sh`](route-prd.test.sh), a PRD in PRD scope, re-routes and blockers; [`route-parks.test.sh`](route-parks.test.sh), parked questions, unfinished planners and the PR scope; [`route-slices.test.sh`](route-slices.test.sh), one PR per slice; [`route-runs.test.sh`](route-runs.test.sh), run goals, writers' branches and recovery; [`route-capstone.test.sh`](route-capstone.test.sh), once every slice is closed; [`route-workers.test.sh`](route-workers.test.sh), the lite workers' own blocks. They go from any entry point and on re-entry, plus replays of real worker output to the hand-back, every terminal line also under `bash -e`. A PR GitHub reports as conflicting never gets the merge hand-back, whatever its checks; mergeability not computed yet is read again. Also #126's review: one delivery read per call, a failed read blocked and reported nowhere, the PRD-scope guard on slice entry, each writer's `@<branch>`, run goals (a slice-only run never takes the PRD's run, and a park outlives the run that posted it), the driver's fetch, budgets settled at the reported SHA, missing final-only evidence regenerated (`VERIFY`), the capstone applied only while fresh, and a one-slice bug brief closed only on merged PRs. #130: a bug brief whose delivered slice PRs' markers lack thermo routes the capstone as a PRD. #139: an evidence line the ended skill owes and did not repeat is printed and logged on the worker's issue, and never changes the route.
- Read-only skills under a coordinator — checked by [`scenarios/coordinated-runs.md`](scenarios/coordinated-runs.md), not a shell test.
- Full PRD dry runs through every workflow skill, attended and coordinated (#86) — recorded in [`scenarios/full-prd-runs.md`](scenarios/full-prd-runs.md), with the evidence in [`scenarios/full-prd-runs/`](scenarios/full-prd-runs/).
- A coordinated driver run from one request to the merge hand-back (#107, before #119 merged) — recorded in [`scenarios/coordinated-driver-run/report.md`](scenarios/coordinated-driver-run/report.md), with its evidence beside it.
- [`deliberation.test.sh`](deliberation.test.sh) — behavior tests for the peer
  deliberation protocol (`scripts/deliberation.sh`): moves are immutable and
  taken in order, whose move it is, every way a deliberation ends (`agreed`,
  `parked`, `escalated`, `cancelled`), a round cap that counts every move,
  role-aware waits that never wake on their own move, a stale acceptance, the
  PR-loop shared-checkout gate, the installed-skill bootstrap, and a
  contradiction gate that matches literally, reaches root-level names, and drops
  nothing silently — plus the skills' wiring to all of it.

  **Not covered — by design:** the research, the argument, the convergence, and
  the contradiction judgement. No shell assertion distinguishes a restatement
  from an argument, which is also why the two-stall rule is documented as the
  agents' judgement rather than claimed as enforcement.
- [`issue-comments.test.sh`](issue-comments.test.sh) — behavior tests for
  `get_comments` (`scripts/extractors.sh`): every comment prints, compact and
  in order — none filtered, since any comment may carry a design marker — and
  nothing prints when there are none. Plus wiring checks that every content
  read of an issue calls it, that no hashed body file (`concept.md`, drift
  check) receives comments, and that the conflict rule the header names exists
  in `references/decision-escalation.md`.
- [`apply-verification.test.sh`](apply-verification.test.sh) — wiring checks
  that `apply`/`apply-loop` load `references/review-finding-validation.md`
  and that its links resolve.
- [`review-proof.test.sh`](review-proof.test.sh) — guards for "no proof,
  no finding" (#87) and the review severity floor (#49): the shared contract
  in `references/review-proof.md` (a runtime claim needs a run whatever its
  class), its wiring in slice, PRD, bug-brief and `review-loop` mode, Low for
  docs only, thermo and deepening without `low`, the security pass alone
  with `critical`, a static security proof that never quotes a secret, the
  implementer never told to run a reviewer's proof, and `review-loop` converging through
  `converge_or_hold` with clearable unverified claims. The slice and PRD
  schema checks, one non-blank proof per finding included, are extracted and
  executed on sample artifacts. A guard (#96) fails when a skill or reference documents a
  proof or evidence filename under `.stenswf/` that does not end in `.txt`.
  The review rubric (#109): one section, linked from every review mode and
  asked by `review-loop` once per PR, restated by no other file; a
  redundant or misplaced ADR is a provable Low `docs` finding and a note
  stays uncounted, through the extracted schema checks.

  **Not covered — by design:** whether a reviewer's proof is sound or its
  entry point really user-reachable. That is judgment, checked by the
  proof scenarios in [`review-scenarios/`](review-scenarios/README.md).
- [`extra-reviews.test.sh`](extra-reviews.test.sh) — the extra-reviewer slot
  in `review-loop` (#141): own findings queued, then reports read, then the
  post, then each report moved to `read/`; the listing block, run, finds a
  report under any issue folder of the PR and skips other PRs and `read/`;
  a claim `list_unverified` still lists is merged, never noted again.

  **Not covered — by design:** whether the reviewer judges a report's
  findings well. That is the
  [`extra-reviewer-reports`](review-scenarios/extra-reviewer-reports/expected.md)
  review scenario.
- [`code-drift.test.sh`](code-drift.test.sh) — the heavy path adapts to code
  drift (#51): the DRIFT RULE is one section of `references/drift-check.md`,
  reaches every executor through the stable-prefix template or `ship`'s
  legacy fallback, and replaces the house rule's blanket pause. `ship`'s
  already-on-the-base acceptance, run on real git, takes a SHA only when it
  is on an unmoved HEAD; 1c records it with the `adapted` note.
- [`hitl-escape-hatch.test.sh`](hitl-escape-hatch.test.sh) — behavior tests
  for the HITL escape hatch's silent-failure modes: `source_signature`
  drifting apart across its four computation sites (the lite check in
  `references/drift-check.md` included), the Phase-0 gate missing
  a dash variant of `type:`, a half-attestation opening the gate, and the gate
  overwriting `LITE` instead of setting `HITL_CLEARED`. Plus wiring checks, and
  that `files>15` and `cross-module` are defined once and linked (#164).

  **Covered:** the Phase-0 gate predicate (extracted from each `SKILL.md` and
  executed), signature parity and backward-compatibility, front-matter and
  section contracts, producer wiring.
  **Not covered — prose only:** the attended interview itself, unattended
  routing, the atomic `gh issue edit` write-back, and the hatch's bail-outs.
  These need a real issue and a `gh` fake; the suite does not assert them, so
  do not read a green run as evidence that they work.
- [`show-me.test.sh`](show-me.test.sh) — shared scripts for show-me /
  visual-pr: `ensure-stenswf-dir.sh` (local state ignored before the first
  write, also without bootstrap and in worktrees; refused, writing nothing,
  outside git and inside the plugin root) and `open-html.sh` (opener
  chosen by platform; path printed, exit 0 when nothing opens).
- [`visual-pr.test.sh`](visual-pr.test.sh) —
  `skills/visual-pr/scripts/pr-body.sh` (compose with byte-exact evidence,
  in-place refresh with the saved body published, legacy migration, refusal
  on malformed markers, idempotence, coexistence with `## Decisions`, the
  region, evidence and park caps), the PR body budget docs, that
  standalone mode accepts any branch, and all show-me / visual-pr wiring,
  including the HTML folder steps run as written: `.stenswf/.show-me` in a
  repo, `${TMPDIR:-/tmp}/stenswf-show-me` without one.
- [`park.test.sh`](park.test.sh) — parked write-ups (`scripts/park.sh`,
  #51), against the harness's fake `gh`: a write-up over its cap, or without
  a short `Decision:` line, is refused before any `gh` call; each write-up is
  its own comment and the PR body gets one line per park, so 20 max-size
  parks add 20 short lines; a rerun edits the same comment and line, never a
  human's comment quoting the marker; a failed listing posts nothing;
  `clear` drops the line and keeps the comment; the driver's park block
  checks before it posts; and no skill or reference still parks into the PR
  body.
- [`strategic-programming.test.sh`](strategic-programming.test.sh) — presence
  tests for the strategic-over-tactical rule
  (`references/decision-weighting.md`): the verbatim question on one line, the
  nine planning skills in order and no execution skill, the rejection phrase,
  the reversibility proviso, the four tactical-exception elements, the
  16-line cap, and the loader list. Plus the shared justification clause in
  the PRD template, the design-summary schema and the plan-light Context,
  and the review rubric linking the rule rather than restating it.

  **Not covered — by design:** it guards that the instructions are present,
  not the quality of planning judgment. A green run says the planning skills
  are told to ask the question, never that they answer it well.
- [`deepening-trigger.test.sh`](deepening-trigger.test.sh) — extracts the
  deepening and security trigger blocks (`DEEPEN_HIT`, `SECURE_HIT`) from
  `skills/review/slice.md` and runs them in throwaway repos, against staged
  changes and against a committed `DIFF_RANGE` with an empty index and the
  checkout at the base, as `review-loop` runs it: production code turns it on (indented methods and
  removals included); docs, data files and test paths keep it off. The
  security trigger reads the whole PR (`PR_RANGE`) and also fires on config,
  lockfiles and `requirements*.txt`. It also runs Step 1's patch command on a
  committed range and checks the patch carries the change.
- [`codebase-design.test.sh`](codebase-design.test.sh) — structural smoke
  check for the deepening lens: files and front-matter exist, relative links
  resolve, the review callers link the shared contracts, the output tokens
  other code parses are present, CDN scripts are version-pinned, the replaced
  artifacts are gone, `sources.yaml` pins a full upstream commit, the review
  scenarios are complete, and every test here is registered.

  **Not covered — by design:** the wording of the rules, and the quality of
  the judgments the instructions produce — that is what `review-scenarios/`
  is for. A green run says the lens is wired up, never that its rules are
  right.
- [`interview-lenses.test.sh`](interview-lenses.test.sh) — structural smoke
  check for the interview lens pass: the shared reference and its three lens
  blocks exist, the result and summary tokens are present, `plan` and
  `prd-from-grill-me` run the pass in the right place and no longer confirm
  settled decisions unconditionally, `decision-weighting` carries the
  business-logic question, and out-of-scope files stay off it. Also runs
  `scripts/subagent-prompt.sh`: its gate check refuses a `gate.md` that
  misses a drafted question, settles a `[business]` one or routes an angle to
  the wrong lens, prints the `Gate:` line, and writes a lens prompt file
  from the reference's blocks with only that lens's routed questions. It pins the one definition of business intent in
  `decision-escalation` (owner-facing defaults, kept automatic behaviour) that
  the lens pass and `plan-light` link to.

  **Not covered — by design:** whether a lens judges well, whether fewer
  questions reach the user, and whether escalation behaves as before. A few
  acceptance-criteria phrases are pinned on purpose; the rest of the wording
  is free. A green run says the lens pass is wired up, never that
  its verdicts are right.
- [`reflection-lines.test.sh`](reflection-lines.test.sh) — structural
  check for the reflection evidence lines (#132): each prefix has exactly one
  line template, in the file the `Inlined-by` table of
  `references/reasoning-effects.md` names for it (seven, no more); in each
  file the reflection comes first, then the line, then the step it is printed
  before; `plan` and `plan-light` print the line before a PARK and end it with
  the ponytail text, which only `ponytail-pass.md` writes; triage's panel and
  `ship`'s all-done resume run the reflection first; `route.sh`'s edge table
  owes each skill run its prefixes, exactly the indexed ones; the decision record gives seven verdicts, all "line".

  **Not covered:** that an agent prints the line, or that its counts and
  named items are honest.
- [`subagent-prompt.test.sh`](subagent-prompt.test.sh) — the prompt builder
  (`scripts/subagent-prompt.sh`, #127): the thermo, deepening and security prompts are
  their reference's template block with every slot filled and nothing else,
  written to `<dir>/<name>.prompt.md` with the path printed; an unknown site,
  a bad argument or a missing input is refused with no file written;
  `--file-mode` adds the coordinated file-mode ending and `--code-root` the
  code-root line; and the lens, thermo, deepening and security references dispatch with
  "Read `<path>` and follow it exactly", never by pasting.
- [`subagent-tiers.test.sh`](subagent-tiers.test.sh) — structural smoke
  check for subagent tiers: the shared reference's rules and the tier link at
  each dispatch point. Whether callers pick sensible tiers, and whether
  quality holds at lower tiers, needs a live run.
- [`owner-questions.test.sh`](owner-questions.test.sh) — structural smoke
  check for owner questions: the shared guide's sections and links, the link
  to it at each site that words or relays a question, the `Context:` line in
  `DECISION_NEEDED`, `brevity` no longer compressing questions, every
  other question site still loading `brevity`, and every file that names the
  question dialog reaching the guide by a real link or by loading `brevity`.

  Use the [blind reading evaluation](harness/owner-questions.md) to check
  what an owner can understand from a rendered question alone.
- `integration*.test.sh` — a PRD's feature branch (#165), on a real git origin and
  the harness's fake GitHub ([lib/feature-fixture.sh](lib/feature-fixture.sh)):
  - [`integration.test.sh`](integration.test.sh): how it is started, found again and abandoned.
  - [`integration-ci.test.sh`](integration-ci.test.sh): the five CI cases before the driver's
    merge of a slice PR.
  - [`integration-holds.test.sh`](integration-holds.test.sh): what holds that merge back:
    threads, people, open questions.
  - [`integration-refusals.test.sh`](integration-refusals.test.sh): settled verdicts, and what the
    host and `feature_merge` refuse.
  - [`integration-merge.test.sh`](integration-merge.test.sh): `ciMode=skip`, an owner who merges
    the slices, and the merge itself.
  - [`integration-blockers.test.sh`](integration-blockers.test.sh): a blocker that is open again,
    and a loop's question on a slice.
  - [`integration-questions.test.sh`](integration-questions.test.sh): such a question before the
    owner gets the final, cleanup or PRD-scope PR.
  - [`integration-close.test.sh`](integration-close.test.sh): a close interrupted at every point,
    a reopened slice, and a question parked on the PRD.
  - [`integration-final.test.sh`](integration-final.test.sh): what the final PR closes, and a
    merged slice PR whose closing line changed.
  - [`integration-feedback.test.sh`](integration-feedback.test.sh): what it carries over from the
    slice PRs, bodies too long for an argument or a PR body, and the archive sweep.
  - [`integration-guards.test.sh`](integration-guards.test.sh): lines replayed after something
    changed, a PR that names two slices, another app's check.
  - [`integration-lookalikes.test.sh`](integration-lookalikes.test.sh): an unrelated PR from a branch
    of that name, a quoted marker, and a check still to be run.
  - [`integration-edges.test.sh`](integration-edges.test.sh): CRLF bodies, a branch abandoned while
    empty, a check only the default branch requires, a tree kept for a reopened slice.
  - [`integration-run.test.sh`](integration-run.test.sh): A → B → C to one owner merge, with a
    crash, late comments and a moving default branch
    ([lib/feature-drive.sh](lib/feature-drive.sh) plays the workers).
  - [`integration-takeover.test.sh`](integration-takeover.test.sh): eleven slices, one started by
    hand, and a real conflict.

  **Not covered:** that an agent follows `coordinate`'s instructions for these
  actions, or GitHub's own answers to a merge.
- [`live-check.test.sh`](live-check.test.sh) — guards the live-check rules
  (#143): every planning skill links `references/live-check.md` by a link
  that resolves, and the reference's own links resolve; the reference calls
  no script, keeps raw output out of artifacts, leaves a fresh live query
  with the owner even when a connector could run it, and never recommends a
  "best estimate" of the fact.

  **Not covered — by design:** whether an agent asks only as a last resort.
  That needs a live run.
- [`shell-state.test.sh`](shell-state.test.sh) — every bash block in the
  skills and references stands on its own, since a variable, an export or a
  sourced function does not survive into the next shell call (#131,
  `references/paths.md`): a read of `$NAME` needs a set of `NAME` before it
  in its block; a call of a library function a `source` of its script
  (directly or through a library that sources it) unless the block runs it
  as `<lib>.sh <function>`; a step that can log (`log-issue.sh`,
  `hitl_status`, `extract_acs`, `delivery_state`, `capstone_fresh`, a source
  of `route.sh`) `STENSWF_SKILL` and `STENSWF_ISSUE` exported before it or
  set on its command, matching the skill's name and its Feedback section's
  issue; and a variable an assignment sets is read or printed after it, or
  its value is lost. Allowed: `$ARGUMENTS`, the shell's own variables,
  three tunables read with a default, and two excerpts of a library
  function's body. A sample file shows each rule bites; apply-loop stripped
  of its placeholders and sources, ship-light and the driver stripped of
  their identity, and ship-light logging under another name fail.
  plan-light's HITL block, run alone in a fresh shell, logs as plan-light
  on its issue and the boundary ping counts it.

  **Not covered — by design:** whether a later step needs a value the block
  uses but does not print (that is prose), and whether a `source` comes
  before the call it serves.
- [`feedback-isolation.test.sh`](feedback-isolation.test.sh) — no suite
  writes into the repo's real `.stenswf/_feedback`, even with `STENSWF_*`
  exported: every suite sources `lib/sandbox.sh`, which reruns it from a
  throwaway repo. Also: no `.stenswf/` directory under `plugins/`.
- Behavior-change classifier and tdd scope — no shell test. The classifier
  (`references/behavior-change-signal.md`) and the tdd `## Scope` and
  `## Anti-Pattern: Ceremony tests` sections change agent decisions, so
  they are checked by [`scenarios/tdd-scope.md`](scenarios/tdd-scope.md):
  eighteen scenarios with the expected tag and verification, answered by a
  read-only model reading of the instructions.

  **Not covered:** a live workflow run. Pinning the wording in a shell test
  would be the ceremony test the section warns against.
- [`review-scenarios/`](review-scenarios/README.md) — sample diffs with the
  verdict a good reviewer should reach. Not part of the bash suite: run them
  by hand, per their README, whenever the reviewer instructions change.
- [`harness/`](harness/README.md) — a manual acceptance tool for full-run
  dry runs: a fake `gh` that only shells sourcing the harness's `env.sh`
  reach (checked by `preflight.sh` before every dispatch), a local bare remote
  and clone, a frozen plugin copy, plus `merge.sh`, `capture.sh` and
  acceptance fixtures (`fixtures.sh`). Not a per-commit test and not part of
  the bash suite: build it with `setup.sh <dir>` and check it with its own
  `selftest.sh`. [`harness/GAP-CHECK.md`](harness/GAP-CHECK.md) maps the
  skills' `gh` calls to the fake;
  [`harness/run-kit/RUNBOOK.md`](harness/run-kit/RUNBOOK.md) runs the
  workflow on it (worker, relay and owner briefs, stall watch, acceptance
  and audit prompts); [`harness/MANUAL.md`](harness/MANUAL.md) says how to
  ask for a run and what to provide.
- [`fixtures/`](fixtures/) — hand-authored issue bodies exercising the
  front-matter parser (`references/extractors.md`) and the
  route-selection gates in `plan-light`, `ship-light`, `plan`,
  `review`, `apply`. See [fixtures/README.md](fixtures/README.md) for
  re-run instructions.

A new suite needs no entry anywhere to be run: `run.sh` takes every `*.test.sh`.

The GitHub-facing suites inject a fake `gh` on `PATH` rather than calling
GitHub; the driver's suites share one, [`lib/fake-gh.sh`](lib/fake-gh.sh),
which answers from a JSON state file. The fake keeps mutable state — threads, comments, assignees, issue
bodies — so a write is observable by a **later** read, which is the property
the loops actually depend on. A fake that only recorded what was sent would
pass while the real protocol failed to converge.

Fixtures are piped through the canonical extractor helpers (`get_fm`,
`extract_section`) manually during development. `hitl-escape-hatch.test.sh`
is the exception that also drives them from a runner.

Where a skill's logic lives in a bash block inside its `SKILL.md` rather than
in `scripts/`, the test **extracts that block and executes it** instead of
restating the predicate. A restated predicate keeps passing while the skill it
guards regresses — that failure was observed and fixed during this suite's
development, so prefer extraction whenever the block is the thing under test.
