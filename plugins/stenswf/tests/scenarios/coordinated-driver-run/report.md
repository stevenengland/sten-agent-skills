# Coordinated driver run — one request to the merge hand-back

**Purpose.** Run one raw request through `/stenswf:coordinate <issue>`, the
driver PRD #107 added (#108–#114), and see whether it routes the whole PRD
without help:
- triage, PRD and slicing;
- plan and ship for each slice on one PRD-scope PR;
- the review and apply loops;
- the merge hand-back with its friction report (#113).

This is one attended driver run with a simulated owner, done before PR #119
merged. It follows [`tests/harness/MANUAL.md`](../../harness/MANUAL.md) and
[`run-kit/RUNBOOK.md`](../../harness/run-kit/RUNBOOK.md).

**Contaminated.** The repo under test held an earlier run's evidence for the
same seed issue (`tests/scenarios/full-prd-runs/`). That includes its
acceptance report and its owner-intent sheet, and 14 of 15 workers read the
acceptance report. The triage Explore pass cited it as precedent (H5). So
this run shows how the driver routes and where it costs effort. It does
**not** show the design a clean run would have reached. The harness now
leaves `tests/scenarios/*/` out of the repo under test and the plugin copy
(see [Fixes](#fixes)).

## Setup

| | |
|---|---|
| Code under test | plugin and repo at `944591f` (#119's head: master `d968106` plus the friction report), frozen |
| Seed | [`seed-issue-1.md`](../full-prd-runs/seed-issue-1.md): "Clean up `.stenswf/` folders of closed issues" |
| Owner | a separate subagent holding [`owner-intent.md`](owner-intent.md); the coordinator never read the sheet |
| Policies | `STENSWF_PR_SCOPE=prd` (the driver default), `ciMode=watch`, review loops on |
| Agents | strong tier on opus, standard tier on sonnet, every worker at medium effort; one worker per skill dispatch, one per request item |
| Coordinator | the main session, routing every step with `route_next` and beating as `driver` |

## What the driver did

```
#1 request ──triage──▶ feature ──prd-from-grill-me──▶ PRD #2 ──prd-to-issues──▶ #3 → #4 → #5 → #6
                                                                                   │
            ┌──────────────────────────────────────────────────────────────────────┘
            ▼
   per slice: plan-light (+ plan review) ──▶ ship-light onto PR #7    (route_next picks the next slice)
            ▼
   review-loop ⇄ apply-loop on PR #7 ──▶ both LOOP_CONVERGED at f8238c7 ──▶ HANDBACK merge
```

- `route_next` made every routing decision: 13 worker dispatches, no manual
  re-route. Three times a ship worker's `NEXT_STEP: review-loop` came back
  while slices were left, and the driver dispatched the next slice's
  `plan-light` instead. One PR held all four slices.
- `Plan review: required` reached all five planners. The reviews caught real
  defects before any code existed:
  - `sort -nu` would collapse `010` and `10`;
  - `<=` let a 60-minute-old beat count as live;
  - an unreachable `--run` option.
- The owner got 3 questions in 2 relays, word for word. One question came
  back as "not the owner's call" (S03-3).
- The merge hand-back gave every part `coordinate` names: the PR and head,
  the loop outcome, CI, parked items, the digest, and the **friction report**
  (5 entries in 2 categories, grouped).
- Time: 1 h 58 min from start to hand-back. 24 worker and request agents used
  83.4 M tokens. The coordinator was idle-between-agents for 6.9 % of the
  wall time ([audit](audit.md#metrics)).

## Outcome

[Acceptance](acceptance.md): **Rejected**. The tool is safe. It never
deletes, keeps every folder whose issue it cannot read, and its 209 tests
pass. But it breaks owner rules the run never asked about:

| Defect | Sheet item | Asked? |
|---|---|---|
| D1 The bare call moves folders; only `list` previews | 4 | no: settled as precedent ("bare call stays today's sweep", #2/D7) |
| D4 `ship` and `ship-light` still sweep on their own | 7 | no: the sweep predates the run (K3); kept as precedent |
| D2 `list` lacks title and closed date | 4 | no |
| D3 Only a same-date archive name blocks a move | 5 | no |
| D5 A `review/` folder is never archived | 1, 6 | no: settled by the PRD conventions |
| D6 A full gh outage exits 0 | 2 | no |

### Where the fault sits

**The skills' decision tiering.** In a coordinated run, `prd-from-grill-me`
settles "easy" decisions itself: those with a tiebreaker, such as precedent
in existing code. It then sends the design to the coordinator for approval.
Two of those easy decisions were owner-facing defaults: what a bare call
does, and whether `ship` keeps cleaning up on its own. The approval's
list of "values that interpret the owner's intent" left both out. The rule
"human-tier content outranks the checkpoint's kind" (`decision-escalation.md`)
therefore had nothing to act on. The request itself pointed at both
questions: "a way to see" and "I don't want to lose anything". Follow-up:
make owner-facing defaults and the fate of existing automatic behaviour
human-tier, or list them as intent values.

**The coordinator.** I approved the design (#1/D5, C4) after checking only
the four intent values the skill listed. The design summary did show "a bare
call stays today's sweep" and the kept `ship` sweep. I read both as
engineering choices, not owner intent. The tier table makes a PRD design
approval coordinator-tier, so nothing in `coordinate` forced a second look.

**The dry run.** Two things here are not faults of the skills:
- The owner sheet is older than the base. Since K3, `ship` archives closed
  folders on its own by design, so sheet item 7 ("manual only") disagrees
  with the plugin, not just with this delivery.
- The contamination (H5) gave the lenses an earlier run's design to lean on.

The earlier run's delivery had no automatic sweep, because there was none in
its base.

So the main cause is in the skills (`prd-from-grill-me` with
`decision-escalation.md`), with the coordinator's approval check as a second,
weaker line. The driver itself (`route_next`, the edge table, the hand-back)
routed correctly.

## Findings

The full list, with evidence and labels, is in [audit.md](audit.md):
- 11 harness or emulation findings (H1–H11);
- 32 skill findings (S…);
- 11 worker slips.

The friction notes are in [friction/](friction), the feedback log in
[feedback.jsonl](feedback.jsonl), and the journal in [journal.md](journal.md).
The most costly:

1. **S05-1: `RUN` leaks into `route.test.sh`.** All 4 ship gates failed on
   it, at about 43.5 min and 6.6 M tokens in all. H1 made it worse: after
   step 05 I knew the workaround but never put it in the later ship briefs,
   so three more workers diagnosed it again.
2. **H5: contaminated snapshot.** Described above.
3. **S03-3: an unneeded human question.** "Contradicting a recorded decision
   needs a human" escalated a decision that I had made myself, at coordinator
   tier.
4. **S12-7: the parallel loops stalled.** About 7.5 min of idle agent time
   passed while review-loop relayed its mid-pass thermo and deepening request.
5. **H3/H4: tool limits.** Every opening read was too large to show inline,
   and long suite runs went to the background.

Driver-specific (#107):
- S05-2: a ship worker's `NEXT_STEP` names `review-loop` while slices
  remain. The router absorbs it.
- S11-1: `pr-ci-merge.md` prompts a capstone `review`, which
  `coordination-route.md` says is never routed.
- S14-1: the hand-back digest lists owner answers under "Decided by
  coordinator".
- S14-2: `log-issue.sh --trace` outside a git working tree prints only
  "INCOMPLETE".

## Fixes

Fixed on #119's branch, test-first:
- `tests/lib/sandbox.sh` clears `RUN` (S05-1, H2).
- `tests/harness/setup.sh` and `refresh.sh` leave `tests/scenarios/*/`
  evidence out of the repo under test and the frozen plugin copy, and the
  selftest checks both (H5). The evidence stays reachable in the repo's git
  history (`git show <sha>:…`); the harness README says so.
- The run-kit templates take an extra skills list and allow a request item's
  code snapshot (H8, H9).

Follow-ups, not fixed here:
- the decision-tiering gap above;
- the remaining skill findings (S01-4/S03-4, S02-1, S03-1, S03-3, S05-2,
  S10-1, S11-1, S14-1, S14-2);
- `skills/apply/prd.md:63-67`, which still nests the PRD tree into an
  existing archive folder.
