---
name: coordinate
description: Teach a coordinator session how to brief stenswf workers by SKILL.md path and answer their coordinated envelopes, or drive one issue to a reviewed PR with no merge conflicts.
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).

You coordinate stenswf workers: you dispatch each skill as a subagent and
answer what it returns. The contract — envelopes, heartbeats, requests,
failure markers, run record — is
[references/coordination.md](../../references/coordination.md); which skill
to run is the
[README routing table](../../README.md#four-tracks-at-a-glance). Without an
argument this skill does not drive the pipeline (#50); with an issue argument
it drives that issue ([Driver](#driver)).

## Arguments

Typed after the skill's name, inserted here by the loader:

<arguments>
$ARGUMENTS
</arguments>

The first word is the issue number (drop a leading `#`), the `<issue>` of the
[Driver](#driver). The rest is owner context for this run: put it, word for
word, joined into one line, on the `Owner context:` line of each
[brief](#brief). With nothing typed, take it from the run's notes; with
neither, leave the line out. When the first word is no issue number, drive
nothing: the text says what guidance the owner wants.

## Live copy

The skill loader's base directory for this skill names the live plugin copy,
`{plugin}/skills/coordinate`: every skill is `{plugin}/skills/<skill>/SKILL.md`.
Never use a cached or repo-local copy. Write `{plugin}` out as that absolute
path in every brief ([paths](../../references/paths.md)).

## Preflight

Before the first worker you dispatch, run the `forge.sh check` command that
opens the block in [Driver](#driver) step 1, once, also when you do not drive
an issue. A `BLOCKED:` line names what this host cannot do: stop and pass it
on. It only reads, so it does not certify writes. A call that asks for
guidance alone needs none.

## Brief

```
You are running coordinated per {plugin}/references/coordination.md.
Working directory: <absolute repo root>
READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md with ARGUMENTS=<args>
SKILLS TO LOAD: {plugin}/skills/tdd/SKILL.md, {plugin}/skills/brevity/SKILL.md
Model policy: <owner entries>
Owner context: <what the owner typed after the issue number>
Environment: STENSWF_PR_SCOPE=<scope> (export it at the top of every shell call)
Branch: <branch>
Envelope: <absolute path>
Trace: <run-id>
```

`Model policy:` is optional: the owner's tier choices, resolved into entries
per [Overrides](../../references/subagent-tiers.md#overrides); add none of
your own. Dispatch each worker at its role's resolved tier and announce it.

`Plan review: required` is optional too. Only the driver (`coordinate
<issue>`) adds it, to every `plan`, `plan-light` and `prd-to-issues` brief;
the planner then requests a [plan review](../../references/plan-review.md).

`Environment:` is the driver's only ([Driver](#driver)): the PR scope it
resolved at step 1 with `stenswf_config prScope`, by the plugin's one
precedence rule (env, the clone's git config, the global one, then `slice`).
Every brief carries it, so every worker ships in the driver's scope. This
prints the line from the scope the driver resolved:

```bash
S=$(bash "{plugin}/scripts/config.sh" prScope) && echo "Environment: STENSWF_PR_SCOPE=$S (export it at the top of every shell call)"
```

`Branch:` is the driver's only, for a git writer: the branch its `DISPATCH`
step names, which the driver checked out before it dispatched the writer.
The worker checks it at [intake](../../references/coordination.md#intake).

`Envelope:` is the driver's only too: the file this worker writes its
[final output](../../references/coordination.md#final-output) to. This prints
the line, one file per skill and issue, and first removes what an earlier
worker left there. Run it once per worker, right before you dispatch it, a
replacement included, and dispatch only when it prints the line:

```bash
RUN=<driver run ID>
E=$(git rev-parse --show-toplevel)/.stenswf/_runs/$RUN/envelope-<skill>-<issue>.txt
rm -f "$E" "$E.tmp" && echo "Envelope: $E"
```

`Trace:` is the driver's only too: its run ID. Every worker exports it as
`STENSWF_TRACE` in every shell call that logs
([feedback-session.md](../../references/feedback-session.md#during-the-session-logging)).
It is never `Run ID:`, which marks a replacement worker.

`SKILLS TO LOAD` adds to the skills the workflow SKILL.md tells the worker to
load (ship-light's `clean-code` and `lint-escape`), never replaces them: list
those too, in the same path form.

Workflow skills keep `disable-model-invocation`, so a worker reads them by
path, never loads them by name; `{plugin}` in them is the plugin root two
levels above that SKILL.md, and every other relative path resolves against
the repo root ([path rule](../../references/coordination.md#path-rule)). A worker whose
brief has no `Run ID:` starts its own run (`run_start`); a replacement
worker's brief adds `Run ID: <run>`.

## Envelopes

- **`DECISION_NEEDED`** — answer `Tier: coordinator` yourself, naming its
  checkpoint ID, and record it per
  [Decided by coordinator](../../references/coordination.md#decided-by-coordinator).
  Take `Tier: human` to the human as a relayed decision per
  [owner-questions.md](../../references/owner-questions.md#dialogs-parked-decisions-and-relays),
  worded from the envelope's `Context:` and the checkpoint's recorded
  context. Retrieve missing evidence from the worker before asking or
  parking. Include the explanation and side effects in the visible question,
  even in a standalone dialog or when reopening a checkpoint.
  Keep the checkpoint ID to record the answer. You may raise a tier, never lower it.
  With `STENSWF_UNATTENDED` set when the owner started you, PARK it instead
  ([decision-escalation](../../references/decision-escalation.md#park--heavy-decision-no-answer-obtainable));
  as the driver, per [unattended](../../references/coordination-route.md#unattended).
  Before you approve an artifact, check it for
  [business intent](../../references/decision-escalation.md#business-intent)
  that no source settles, such as a default kept from existing code. Check the
  values it lists as interpreting the owner's intent and each
  `Decided without asking` line. Then read its design and module sketch
  against the original request: for each owner-facing default and automatic
  caller the change affects, cite the source that settles it. A line the
  worker logged from precedent is no source. Take every unresolved choice to
  the human together, before the approval
  ([human-tier precedence](../../references/decision-escalation.md#checkpoint-tiers-coordinated-runs)).
- **`SUBAGENT_REQUEST`** — run every item at its `tier:` on an agent that can
  write its output ([agent type](../../references/coordination.md#subagent_request)),
  with only this dispatch message: "Read `<prompt>` and follow it exactly."
  (`<prompt>` is the item's `prompt:` path). Then answer; write
  `<name>.failed` for one that errors or returns nothing.
- **`NEXT_STEP`** — dispatch that skill next, or stop. A PRD's slices follow
  [A PRD's slices](../../references/coordination-route.md#a-prds-slices):
  one PR per slice in slice scope, the default; one PR per PRD with
  `prScope=prd`.
- **Overdue or dead worker** —
  [overdue and dead workers](../../references/coordination-monitor.md#overdue-and-dead-workers).

## Single git writer

A run has exactly one git writer: one worker at a time branches, commits or
pushes. Read-only workers run in parallel; you write no git state while a
writer runs. Before you start a writer, confirm the previous one has ended, by
its agent status ([reading a heartbeat](../../references/coordination-monitor.md#reading-a-heartbeat)):
where the harness can deliver a worker's output before it ends, wait on that
worker's handle.

## Friction

Log your own friction per
[Coordinator friction](../../references/feedback-log.md#coordinator-friction).

## Driver

With an issue argument ([Arguments](#arguments)), you drive that issue to a merge
hand-back: a request, a PRD, a bug brief, a slice, or an issue whose PRD's PR
is open. Without one, skip this section. You stay the coordinator
above. In slice scope, the default, a PRD of several slices is delivered by
one final PR: you merge its reviewed slice PRs into a
[feature branch](../../references/coordination-route.md#feature-branch) and
hand back once. With `ownerReview=slice` it takes several invocations: each
ships what can start and hands back; the owner merges and re-runs you. So it
does when the owner sets it on a PRD already under way. The actions and what each terminal line routes to:
[coordination-route.md](../../references/coordination-route.md).

1. Find your run by its goal, or start one and record its goal
   ([run goal](../../references/coordination-route.md#run-goal)), record the
   route's issues and route it
   ([re-entry](../../references/coordination-recovery.md#re-entry)):

   ```bash
   export STENSWF_SKILL=coordinate STENSWF_ISSUE=<issue>   # the route logs a slice's invalid HITL state
   bash "{plugin}/scripts/forge.sh" check || exit 1   # [Preflight](#preflight)
   source "{plugin}/scripts/route.sh"
   SCOPE=$(bash "{plugin}/scripts/config.sh" prScope) || exit 1   # an invalid value stops here, naming it
   export STENSWF_PR_SCOPE=$SCOPE
   bash "{plugin}/scripts/writer-checkout.sh" writer_fetch || exit 1   # GitHub's view and origin/<default> agree
   GOAL=$(route_goal <issue>) && RUN=$(route_run <issue>) || exit 1
   [ -n "$RUN" ] || RUN=$(bash "{plugin}/scripts/run-record.sh" run_start coordinate)
   export STENSWF_TRACE=$RUN   # the route's entries land in this run's friction report
   bash "{plugin}/scripts/run-record.sh" run_goal "$RUN" $GOAL || exit 1
   bash "{plugin}/scripts/run-record.sh" run_settled "$RUN" -   # settled verdicts hold for one invocation
   final_checks_drop_failed   # a final-only verification that did not pass is retried
   export STENSWF_ROUTE_ENTRY=<issue> STENSWF_ROUTE_REPORT=.stenswf/_runs/$RUN/report.txt
   bash "{plugin}/scripts/run-record.sh" run_issues "$RUN" $(route_issues <issue>)
   echo "RUN=$RUN STENSWF_PR_SCOPE=$SCOPE"
   NOTES=$(bash "{plugin}/scripts/run-record.sh" run_note "$RUN") || exit 1
   [ -z "$NOTES" ] || printf 'Notes of this run:\n%s\n' "$NOTES"
   route_next <issue>
   ```

   The notes are what earlier sessions of this run kept for its briefs: use
   them as if you had just learned them; of two that differ, the later holds.
   Keep a fact the moment you learn that a later brief needs it, one line per
   note: the [owner context](#arguments), the owner's model policy, how to run
   the suite here. Decisions stay in `decisions.md`.

   ```bash
   RUN=<driver run ID>
   NOTE=$(cat <<'EOF'
   <one line>
   EOF
   )
   bash "{plugin}/scripts/run-record.sh" run_note "$RUN" "$NOTE"
   ```

   Every later shell that routes sets the same values again:

   ```bash
   RUN=<driver run ID>
   export STENSWF_TRACE=$RUN STENSWF_SKILL=coordinate STENSWF_ISSUE=<issue> STENSWF_PR_SCOPE=<the scope printed in step 1>
   export STENSWF_ROUTE_ENTRY=<issue> STENSWF_ROUTE_REPORT=.stenswf/_runs/$RUN/report.txt
   source "{plugin}/scripts/route.sh"
   route_next <the worker's issue> .stenswf/_runs/$RUN/envelope-<skill>-<issue>.txt <the worker's skill>   # no envelope: route_next <issue>
   ```

2. Act on the line it prints, then route again as above, with
   `route_next <the worker's issue> <its envelope file> <the worker's skill>`,
   the skill as its `DISPATCH` step names it. The envelope file is the one its
   brief's `Envelope:` line named; pass it on
   [unread](../../references/context-hygiene.md#6-the-coordinator). Only when it
   is missing once the worker has ended, write the worker's final message there
   yourself, whole:
   - `DISPATCH <skill> <args>` — brief a worker per [Brief](#brief), with
     `Trace: $RUN`, its `Environment:` line, for `plan`,
     `plan-light` and `prd-to-issues` with [`Plan review: required`](#brief),
     its `Envelope:` line, and answer its envelopes per [Envelopes](#envelopes). First record its route's issues with
     `run_issues "$RUN" $(route_issues <issue>)`, and resume its worker's
     open run ([re-entry](../../references/coordination-recovery.md#re-entry)).
     Record a `DISPATCH plan` after `ROUTE_HEAVY` first, with the reason from
     the envelope file's last non-empty line ([re-route](../../references/coordination-route.md#re-route)).

     A git writer's step (`ship`, `ship-light`, `apply`, the loop pair) ends
     ` @<branch>`: the branch it starts on, not one of its args. Once the
     previous writer has ended, check that branch out
     ([branch transitions](../../references/coordination-route.md#branch-transitions)),
     then brief the writer with `Branch: <branch>`. A refusal is the
     hand-back: `HANDBACK blocked <issue-url>` with its `BLOCKED:` reason.

     ```bash
     bash "{plugin}/scripts/writer-checkout.sh" writer_checkout <branch>
     ```
   - `DISPATCH <skill> <args> & <skill> <args>` — steps that can start
     together: dispatch each, and route each envelope as it comes back.

     For any `DISPATCH`, skip a step whose issue already has a worker
     running; its envelope comes back to you. A shipper (`ship`, `ship-light`)
     that [Single git writer](#single-git-writer) does not let start yet is
     dropped: the route gives it again once the running writer ends.
   - `DISPATCH review-loop+apply-loop <pr-url> @<branch>` — check out the
     PR's branch as above, then dispatch both loops, each with its own
     `Envelope:` line. Once both have ended, join their files, `apply-loop`'s
     first, and route the joined file with the skill `review-loop+apply-loop`.
     A `MISSING:` line names a loop without a file: write that one as above,
     then join again. Any other failure is not the reports': leave both as they
     are and hand back `HANDBACK blocked <pr-url>` with the error.

     ```bash
     RUN=<driver run ID>
     A=.stenswf/_runs/$RUN/envelope-apply-loop-<issue>.txt
     R=.stenswf/_runs/$RUN/envelope-review-loop-<issue>.txt
     E=.stenswf/_runs/$RUN/envelope-review-loop+apply-loop-<issue>.txt
     rm -f "$E"
     if [ ! -e "$A" ]; then echo "MISSING: apply-loop"; false
     elif [ ! -e "$R" ]; then echo "MISSING: review-loop"; false
     else { cat "$A" && echo && cat "$R"; } > "$E.tmp" && mv "$E.tmp" "$E"; fi
     ```
   - `WAIT checks <pr-url>` — run `bash "{plugin}/scripts/forge.sh" pr_checks_wait <pr-url>`, then
     route the same envelope again, also when the wait failed. Hand back
     `HANDBACK blocked <pr-url>` with the reason it prints after its exit 3, a
     required check that never reported, or after three failed waits in a row.
     Name each failed check too that `forge.sh pr_checks <pr-url>` shows.
   - `VERIFY <pr-url> <sha>` — no `final-only` verification is kept for that
     head: run it, with each deferred CI-only check named on a `tests:` line
     of the PR's slices, as `apply-loop` does; it waits for the checks, keeps
     its outcome and writes no git state
     ([settled](../../references/coordination-route.md#settled)). Then
     `route_next <issue>` again, with no envelope:

     ```bash
     source "{plugin}/scripts/pr-threads.sh" && final_checks_save <pr-url> <sha> [<deferred-check>...]
     ```
   - `SETTLE <pr-url> <sha> <kind>[ — <reason>]` — record it with
     `bash "{plugin}/scripts/run-record.sh" run_settled "$RUN" <pr-url> <sha> <kind> [— <reason>]`,
     then `route_next <issue>` again, with no envelope
     ([settled](../../references/coordination-route.md#settled)).
   - `CLOSE <N> — <reason>` — every slice of bug brief N has merged and no
     capstone is due (`capstone_due`,
     [capstone](../../references/coordination-route.md#capstone)), or N is the
     request a delivered PRD came from: the driver posts the comment and closes the issue as run effects:

     ```bash
     RUN=<driver run ID>
     bash "{plugin}/scripts/run-record.sh" run_effect "$RUN" issue_comment "close-<N>" <N> <comment-file> >/dev/null \
       && bash "{plugin}/scripts/run-record.sh" run_effect "$RUN" issue_close <N> completed >/dev/null
     ```

     The comment gives the reason: for a bug brief, each slice and the PR that
     merged it, as the reason lists them. Then `route_next <issue>` again, with no envelope.
   - `START_FEATURE <prd>`, `MERGE_SLICE <pr-url> <sha> <feature-branch>`,
     `CLOSE_SLICE <slice> <pr-url>`, `SYNC_FEATURE <prd>`, `FINAL_PR <prd>` —
     your own steps on the PRD's
     [feature branch](../../references/coordination-route.md#feature-branch),
     once no git writer runs. Run the line's function, then `route_next <issue>`
     again, with no envelope:

     ```bash
     bash "{plugin}/scripts/integration.sh" feature_start <prd>
     bash "{plugin}/scripts/integration.sh" feature_merge <pr-url> <sha> <feature-branch>
     bash "{plugin}/scripts/integration.sh" feature_close <slice> <pr-url>
     bash "{plugin}/scripts/integration.sh" feature_sync <prd> "<the repo's lint, checks and full suite>"
     bash "{plugin}/scripts/integration.sh" feature_final <prd>
     ```

     `RETRY:` (exit 3) means that things moved: route again. A `BLOCKED:` line
     from `feature_merge` holds that PR for this invocation: record it with
     `run_settled "$RUN" <pr-url> <sha> blocked — <its reason>` and route again,
     so independent slices go on. From any other function it is the hand-back:
     `HANDBACK blocked <prd-url>` with its reason. Never merge, push or resolve
     a conflict by other means.
   - `HANDBACK <kind> <url>` — stop routing and hand back (step 3). For
     `merge` and `done` the run closes once the summary is written; any
     other kind leaves the run open, so the re-run after the owner acts
     reuses it. After a close, the next invocation starts a new run.

   The route itself logs an evidence line the worker left out and prints it
   on stderr ([terminal lines](../../references/coordination-route.md#terminal-lines)):
   log nothing for it, and act on the action line as usual.

   Before each wait on a worker or on checks, beat as `driver`, naming what
   you wait on (the worker's skill, or `checks`):

   ```bash
   RUN=<driver run ID>
   bash "{plugin}/scripts/heartbeat.sh" <issue> driver "$RUN" coordinate <skill-or-checks>
   ```

   Keep your own session small, and never stop only to get a fresh one, per
   [the coordinator's context hygiene](../../references/context-hygiene.md#6-the-coordinator).

3. Hand back. The first line is
   `HANDBACK <merge|parked|blocked|capped|stopped|done> <issue-or-pr-url>`: the
   `HANDBACK` line without its reason. The routed issues are those
   `bash "{plugin}/scripts/run-record.sh" run_issues "$RUN"` prints: each issue the
   run entered or dispatched, with its PRD.

   For `merge`, first read each PR as it is now, then route once more, last:

   ```bash
   <the exports and the source line of step 1's later shells>
   for PR in <pr-url>...; do
     echo "$PR"; read_convergence "$PR" && needs_a_human "$PR" && open_thread_summary "$PR" || echo "FAILED: $PR"
   done
   route_next <issue>
   ```

   Write the summary only when the route prints `HANDBACK merge` with the same
   URL again. Act on any other line (step 2): the PR has changed. A `FAILED:`
   line is `HANDBACK blocked <pr-url>`, naming the read. The summary gives,
   per PR (for a PRD driven in slice scope, one block per slice PR):
   - the PR and head: its URL and the converged SHA;
   - the loop outcome, from these reads: approved or converged, each
     `Needs a human` claim, and each open thread with the reason it was left
     open. `review-loop`'s envelope file, when there is one, adds only what
     never reaches the PR: the rubric note and pre-existing security lines;
   - CI at that head, with the reason when it was not checked;
   - mergeability: conflict-free at the reviewed SHA, and no more. Branch
     protection (required reviews, an up-to-date rule) is the owner's to
     check;
   - its verdict, for a slice PR: ready, blocked or capped, with the reason;

   then, once for the run:
   - what waits: each slice not started and what it waits for;
   - parked items: each pending `parked` anchor in the routed issues'
     `decisions.md`, or none;
   - the `Decided by coordinator` digest: the lines of that section in each
     routed issue's `decisions.md`;
   - the [friction report](../../references/coordination-route.md#friction-report).

   For a PRD or bug brief driven in slice scope, take each slice PR's verdict
   and what waits from `$STENSWF_ROUTE_REPORT`, which the route wrote with
   its hand-back, from the same observation
   ([hand-back](../../references/coordination-route.md#hand-back)), with the
   same blocks for `blocked` and `capped`.

   For a PRD's final PR, run `feature_final <prd>` once more right before you
   write: it reads the slice PRs again and records when. On `changed`, route
   again instead of handing back. Then give, from the PR's summary, every item
   under **For your attention** and each answered feedback, and which checks and
   verifications passed at that head. Name one that is still pending as pending.

   For `done` (the issue is closed: a clean capstone, a merged cleanup PR,
   or a bug brief without a capstone whose slices have merged), the summary gives the
   reason and ends with the friction report.

   For any other kind, the summary gives the reason and what waits, and where;
   for `capped` it also ends with the friction report.

   For `merge` and `done`, close the run only after the summary is written,
   so nothing it reads from the run or the report is gone first:

   ```bash
   RUN=<driver run ID>
   bash "{plugin}/scripts/run-record.sh" run_close "$RUN"
   ```

   You never merge into the default branch: that merge is the owner's, also
   when the review found nothing. You merge in two places only, both on a
   PRD's feature branch: a slice PR on `MERGE_SLICE`, only while `ownerReview` is
   `capstone`, and the default branch on
   `SYNC_FEATURE`.

   When the owner says to give the feature branch up, and only then, run
   `bash "{plugin}/scripts/integration.sh" feature_abandon <prd> "<reason>"`
   ([what it does](../../references/pr-ci-merge.md#feature-branch)).
