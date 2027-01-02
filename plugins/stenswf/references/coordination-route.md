# Coordination route — what the driver does next

The rules `/stenswf:coordinate <issue>` follows between workers, run by
[scripts/route.sh](../scripts/route.sh). The envelopes are
[coordination.md](coordination.md)'s; the driver loop is
[coordinate](../skills/coordinate/SKILL.md#driver).

## Actions

`route_next <issue> [<envelope-file> <skill>]` prints one line. `<issue>` is
the issue the envelope's worker ran on, or, with no envelope, the issue to
enter. The envelope's last non-empty line is the terminal line. `<skill>` is
the skill you dispatched that worker for, as its `DISPATCH` step names it,
required with an envelope: a name the route does not know exits 2 with a
usage error and routes nothing, so call again with the right one.
`STENSWF_ROUTE_ENTRY` names the issue the driver was started on (unset:
`<issue>`). In slice scope it decides what the run drives: started on a
slice, that slice alone; started on a PRD, a bug brief or a request that
became one, every slice of it.

- `DISPATCH <skill> <args>` — run `/stenswf:<skill> <args>` as a worker. A
  git writer's step (`ship`, `ship-light`, `apply`) ends ` @<branch>`, the
  branch it starts on ([branch transitions](#branch-transitions)); the
  `@` token is never one of the skill's args.
- `DISPATCH <skill> <args> & <skill> <args>` — steps that can start
  together: at most one shipper, first, then planners
  ([A PRD's slices](#a-prds-slices)).
- `DISPATCH review-loop+apply-loop <pr-url> @<branch>` — run both loops on
  that PR, `apply-loop` as the git writer, on the PR's head branch.
- `WAIT checks <pr-url>` — checks still run: wait, then route the same
  envelope again.
- `VERIFY <pr-url> <sha>` — in `final-only`, no verification is kept for the
  converged head: run `final_checks_save`, which writes no git state, then
  route the entry again, with no envelope ([Checks](#checks)).
- `SETTLE <pr-url> <sha> <kind>[ — <reason>]` — record that PR's verdict at
  `<sha>` in the driver's run, then route the entry again, with no envelope
  ([Settled](#settled)).
- `CLOSE <N> — <reason>` — close bug brief N, which has no capstone, as
  completed, with a comment naming each slice and the PR that merged it, as
  the reason lists them, as run effects; then route the entry again, with no envelope
  ([Capstone](#capstone)).
  A request whose PRD was delivered while it stayed open closes the same way.
- `START_FEATURE <prd>`, `MERGE_SLICE <pr-url> <sha> <feature-branch>`,
  `CLOSE_SLICE <slice> <pr-url>`, `SYNC_FEATURE <prd>`, `FINAL_PR <prd>` — the
  driver's own steps on a PRD's [feature branch](#feature-branch): run the
  function of [scripts/integration.sh](../scripts/integration.sh) that is named
  there, then route the entry again, with no envelope.
- `HANDBACK <kind> <url>` — stop; a reason may follow after ` — `.

Every call takes one observation of the parent's
[delivery](#delivery) and decides from it alone; nothing is stored. So a
re-run after an interruption gives the next undone step and never repeats a
done one. The PR scope is
`stenswf_config prScope` ([scripts/config.sh](../scripts/config.sh): env,
the clone's git config, the global one, then `slice`), as the driver's
[brief](../skills/coordinate/SKILL.md#brief) names it. An invalid value
gives `HANDBACK blocked`, naming it.

## Delivery

Delivery is its own concept, owned by
[scripts/delivery.sh](../scripts/delivery.sh), independent of the PR scope.
The route, the capstone gates of `review` and `apply`, and the driver read
it there, so each fact has one definition:

- **Members:** a PRD's or bug brief's slices are its sub-issues and the
  slices its manifest lists (`delivery_members <parent> [open|closed]`).
- **A slice PR:** the open PR into the default branch whose closing
  references include the slice. No PR is stacked on another.
- **The PRD-scope PR:** an `impl/<PRD>-*` PR into the default branch that
  closes the PRD or a slice of it (`prd_target`'s).
- **The cleanup PR:** the open `prd/<N>-cleanup` PR that closes the parent.
- **The feature branch** (`parent.feature`): `prd/<PRD>-integration` on
  origin, when a driver started it ([feature branch](#feature-branch)). Then a
  slice PR is one into that branch, and a slice's `integrated_by` is the PR
  that merged there: its code is integrated, not delivered.
- **Merged by:** for a slice closed as completed, the merged PR into the
  default branch that closes it, or none when it was closed by hand.

`delivery_state <issue>` prints one observation of all of it as JSON: the
parent (state, type, its PRD-scope and cleanup PRs) and each slice (state,
blockers, plans, `lite_eligible`, HITL, its PR, `merged_by`), plus the state
of each blocker outside the parent. From a slice it covers the slice's
parent and every member. A read that fails fails the whole call: the route
hands back `blocked`, naming what could not be read, and never routes a
partial view. So does a full page of merged-PR search hits that holds no PR
closing the slice.
An unreadable manifest fails too, never leaving only the sub-issues as
members. A slice with several open PRs, or a parent with several open
PRD-scope PRs, has none chosen: the PRs are named instead
(`several_prs`, `several_prd_scope_prs`), and the route blocks on them. So
does a PR on a slice's own branch (`impl/<slice>-*`) that does not close it
(`unlinked_pr`): add `Closes #<slice>` to its body, or the slice would ship
again.
Dependencies still count a slice closed as completed as met;
only completion claims (a bug brief's close) need `merged_by`.
`capstone_due <parent>` says whether the parent gets the
[capstone](#capstone): a PRD always, a bug brief by its delivered slice
PRs' thermo markers, never by count
([the rule](bug-brief-class.md#why-bug-brief-is-not-just-type-prd)), or
once started (`capstone_started <bug-brief>`).

## Entry

The first row that fits decides. A shape no row fits stops with its reason,
and so does an issue the route leads back to.

| The issue | Action |
|---|---|
| No `stenswf:v1` front-matter, and a comment `Triaged → PRD #<p>` or `Triaged → bug-brief #<p>`, or a bug brief whose manifest has `bug_ref: <N>` | #p's entry |
| No front-matter, closed | `HANDBACK stopped`: rejected, or closed by hand |
| No front-matter, with a [triage handoff](coordination-triage.md#triage-handoff) | `DISPATCH prd-from-grill-me <N>` |
| No front-matter | `DISPATCH triage-issue <N>` |
| A wayfinder map or ticket | `HANDBACK stopped` |
| A PRD or bug brief | [Its slices](#a-prds-slices); in slice scope, once every slice is closed, the [capstone](#capstone) |
| A slice with both a lite and a heavy plan (`plan-light.md` and `manifest.json`) | `HANDBACK stopped`; after a [re-route](#re-route) applied in a driver run, the heavy plan counts |
| A slice whose PRD's slicing is unfinished | As the PRD: [no slices](#a-prds-slices) |
| In slice scope, a slice of the PRD or bug brief the driver drives | [Its PRD's slices](#slice-scope) |
| In slice scope, a slice whose PRD has an open PRD-scope PR | `HANDBACK stopped`, naming it ([slice scope](#slice-scope)) |
| In slice scope, the slice the driver was started on, closed as completed | `HANDBACK done`: it has shipped |
| A slice that has pushed, or whose blocker has not | [Its PRD's slices](#a-prds-slices) (in slice scope, as `BLOCKED: blocked by #<n>` below); with no PRD, as `BLOCKED: blocked by #<n>` below |
| An unresolved HITL slice without a plan | `HANDBACK blocked`: only the owner can resolve it |
| Any other slice | Its next step: `plan-light` or `plan` by `lite_eligible`, then the shipper its plan names (`ship-light` or `ship`). A plan whose planner's run is still open (`run_find`) is a draft, its plan review maybe not run: that planner resumes. In slice scope, a slice with its own open PR has pushed: that PR's loop pair, or its checks once converged |
| Any other type | `HANDBACK stopped`, naming it |

A slice entry applies the same per-slice rule as a PRD's route, to a
one-slice view of the same observation. A slice has pushed once it is
closed as completed or, in PRD scope, once the PRD's open PR closes it: the
rule `blockers_unmet` applies
([pr-threads.sh](../scripts/pr-threads.sh)).

## A PRD's slices

A PRD's or bug brief's slices are its sub-issues and the slices its manifest
lists. In either scope:

- **No slices:** `DISPATCH prd-to-issues <N>`. So too while an open
  `prd-to-issues` run names it (`run_find`): slicing was interrupted. A
  slicing run that cannot be read gives `HANDBACK blocked`.
- **Planned just in time:** a slice's planner (`plan-light` or `plan`, by
  its `lite_eligible`) starts once every slice it is blocked by has pushed,
  so it reads the code it ships onto. Slices with no blocker relation plan
  together.
- **Shipped one at a time, in blocker order:** the lowest ready slice with a
  plan.
- Every step that can start now is on the one `DISPATCH` line: the shipper,
  then each planner. An unresolved HITL slice holds back nothing else; when
  only it is left, `HANDBACK blocked`. A slice whose blocker no ready slice
  ships (a cycle, another PRD's issue) gives `HANDBACK blocked`, naming both.

### Slice scope

The default. Each slice ships on its own branch and PR, which closes that
slice alone, and each PR gets the full treatment: the loop pair until it
converges, then the [checks](#checks) and the [merge check](#merge-check).
A slice has pushed once it is closed as completed, which in practice means
merged, so a slice whose blocker is not merged waits; no branch is stacked
on another.

- **Depth first:** an open slice PR that still needs work comes before a new
  shipper, lowest slice first: `DISPATCH review-loop+apply-loop <pr-url>`
  until the pair has converged on the PR's head, then `WAIT checks <pr-url>`
  while its checks run. Planners join a shipper's line, never the pair's.
- **Each PR's verdict:** converged, its checks green (or none) and GitHub
  saying `MERGEABLE`: ready. Red, unconfirmed or unreadable CI, a conflict,
  mergeability unknown, or PR comments that cannot be read for the
  convergence marker: blocked, with the reason. A
  [settled](#settled) PR is capped or blocked at that head.
- **One hand-back:** when nothing else can start,
  `HANDBACK <kind> <PRD-url>`, its reason the counts (`2 PRs ready, 1 slice
  waits`). The most urgent kind wins: `parked`, then `blocked` (a PR
  blocked, an unresolved HITL slice, or a slice whose blocker no slice
  ships), then `capped`, then `merge`. A PR that ends blocked or capped
  stops only itself and the slices that wait for it, directly or
  transitively; the rest goes on. With no slice PR open yet, the reason is
  the one that stops it, as above.
- **On a feature branch** the driver merges a ready slice PR itself, so a
  ready PR never waits for the owner ([feature branch](#feature-branch)). The
  next point is for a PRD without one, and for one whose owner has set
  `ownerReview=slice` since.
- **The owner merges, then re-runs the same command.** The next invocation
  goes on from there: planners read the merged code. The driver fetches the
  default branch at the start of each invocation, and a new planner run
  fetches it again before it pins its read SHA (`base_ref`); a resumed
  planner keeps the SHA it recorded, and an explicit read ref
  (`STENSWF_BASE_REF`, `stenswf.baseRef`, a named ref) is never fetched over.
- **Started on one slice,** the driver drives that slice alone, to its own
  PR; a blocker not merged gives `HANDBACK blocked`, naming it.
- **An open PRD-scope PR** (an `impl/<PRD>-*` branch) gives
  `HANDBACK stopped`, from any entry, a slice entry included: finish it with
  `prScope=prd`, or close it. The driver never converts one scope into the
  other.

### Feature branch

With `ownerReview=capstone`, the default
([policy](../README.md#policy-configuration)) the owner of a PRD merges one PR:
the slices merge into a [feature branch](pr-ci-merge.md#feature-branch), and
the final PR takes it to the default branch. The route says which step comes
next; `bash "{plugin}/scripts/integration.sh" <function>` does it. Each function
checks everything it rests on again, and does only what is undone, so after an
interruption the same route and the same call finish it:

| Action | Function | When |
|---|---|---|
| `START_FEATURE <prd>` | `feature_start <prd>` | The driver was started on an open PRD in slice scope, two or more of its slices count, `ownerReview` is `capstone`, and no slice is closed as completed, has a PR into the default branch, or has a branch, local or on origin. Before any planner, so that planners and shippers read one starting commit: `stenswf.baseRef` when set, else the fetched default branch. `feature_start` asks the same again before it pushes, and says `RETRY` when it no longer holds |
| `CLOSE_SLICE <slice> <pr-url>` | `feature_close <slice> <pr-url>` | A slice PR has merged into the branch and its issue is still open: after a crash, or a merge by hand. Before anything else, so the slice never ships twice |
| `MERGE_SLICE <pr-url> <sha> <feature-branch>` | `feature_merge <pr-url> <sha> <feature-branch>` | A slice PR is [ready to integrate](#ready-to-integrate). It merges at that head and closes its slice |
| `SYNC_FEATURE <prd>` | `feature_sync <prd> "<checks>"` | Every slice is closed and the branch lacks commits of the default branch: also when that one moves again after the final review. `<checks>` is the repo's lint, checks and full suite; the merge is pushed only when they pass |
| `FINAL_PR <prd>` | `feature_final <prd>` | No final PR is open, or what it says about its slice PRs is out of date |

`ownerReview` is read again before every merge: merging is the owner's
permission, as it stands now. Set to `slice` on a PRD that has a feature branch,
the slices go on shipping into that branch, but the driver merges none of them:
ready slice PRs are handed back (`HANDBACK merge`, with the usual counts), and
`feature_merge` refuses. An invalid value merges nothing and gives
`HANDBACK blocked`, naming it. Set back to `capstone`, the driver merges again.

A slice the driver was started on alone keeps its PR's merge with the owner. A
feature branch that cannot be told apart from somebody else's, or is gone
though PRs merged into it, gives `HANDBACK blocked`, naming it, and so does a PR
merged into it whose body names several slices, until the body is corrected; `prScope=prd`
on a PRD that has one gives `HANDBACK stopped`.

#### Ready to integrate

What makes a slice PR [ready](#slice-scope), and because nobody else looks
before the merge, also these. The route and `feature_merge` ask one function,
`_route_eligible`, with the driver's [settled](#settled) verdicts, the parks and
the open questions as they are at that moment, so a `MERGE_SLICE` line replayed
after one of them changed merges nothing:

| Situation | Action |
|---|---|
| Dropped since (the slice closed or its PRD closed), or no longer the slice's one open PR into the feature branch | No merge: for a closed PRD the slice is held, else `feature_merge` says `RETRY` |
| CI red or unconfirmed, a conflict, a settled verdict (capped or blocked), or changes requested by a reviewer | The slice is held; independent slices go on |
| A question still open: a checkpoint of a worker on the slice or its PRD that is pending, parked or not. The driver's own do not count, nor an effect `run_effect` opened and marked as one, or one an older version left unmarked in that form; any other does, whatever its title, or its tier, which the record does not hold | Attended, its worker resumes; unattended, the slice is held. Independent slices go on |
| A blocker that is not done as it stands now: added to the slice after its PR was opened, or reopened | The slice is held, naming the blocker; independent slices go on |
| An unhandled thread, or a check still running | The pair, or `WAIT checks`; then again |
| A thread left open on purpose, or an unverified claim, a [pending check](behavior-change-signal.md#a-check-still-to-be-run) included | No reason to hold: the final PR lists it, with its source |
| Checks are missing that PRs into the default branch have | Held, naming them: run that CI for PRs into `prd/**` too, or merge the PR by hand. Checks that are only starting get `STENSWF_CHECKS_TRIES` reads (3), `STENSWF_CHECKS_WAIT` seconds apart (20) |
| No check reported, and none to be expected | Merge |
| A failed read | Held, never taken for "no threads", "no question" or "no checks" |

The checks are read at the PR's head in every `ciMode`: `skip` and `final-only`
spare the workers, not this merge. Where the owner merges (the final PR, a slice
driven alone, `ownerReview=slice`), `skip` leaves CI to the owner, and the
hand-back says so.

Which checks are missing (`_route_ci_expected`):

- **Required** by the default branch: each must have succeeded, as if the feature
  branch required it too; skipped or neutral does not count, nor does a check of the
  same name from another app than the one the requirement names.
- **Habitual**, had by each of its last three merged PRs: one must have
  reported, since a path filter may rightly leave out the others. Only CI counts,
  so that a review bot, which reports everywhere, does not stand in for it: the
  GitHub Actions checks; if there are none, the check runs of any app. In that
  last case a bot that posts check runs cannot be told from CI: make the real
  check required.
- **Habitual commit statuses, with no check run among the habits:** each must
  have reported. A status does not say whether CI or a bot posted it. So with a
  review bot as the only habit, a slice PR it skips is held too.

The merge is a merge commit, or a squash where the repository allows no merge
commits; where it allows only rebase merges, the PR is handed back. The
operation itself (`forge.sh pr_merge`) refuses the default branch as the base,
any base but the feature branch, which it compares with the head on its last read,
a head that is not `<sha>`, and a PR that a rule of the repository holds back:
nobody's right to override a rule is used.

#### The final PR

Its loop pair, checks and merge check are the PRD's capstone, also when they
find nothing: `review` and `apply` are not routed, and no cleanup PR follows.
The pair reviews the whole feature in
[PR scope](../skills/review/prd.md#pr-scope-review-loop), with the thermo pass
the slice PRs deferred. Its summary, which `feature_final` keeps between two
markers and nobody edits, holds the closing lines of the PRD and the request it
names now (`request_ref`), and lists the slices and their PRs, what those PRs left
open or could not verify, and what people wrote on them. That last part is work
for the pair: `feedback_open <pr>` lists what is not answered yet, and
`feedback_handled` answers it
([pr-conversation-loop.md](pr-conversation-loop.md#feedback-on-merged-slice-prs)).
The route reads the PRD and the slice PRs again on each call: something new, a
changed text, or another request, gives `FINAL_PR` and then the pair, at an unchanged head too. Between two
runs of the driver nobody watches them. A closing reference that stands beside the
summary and names any other issue gives `HANDBACK blocked`, naming it: whose
text that is cannot be told, so the owner takes it out.

Then `HANDBACK merge <final-pr-url>`. The owner merges it, which closes the PRD
and its request. Closed without a merge, it gives `HANDBACK blocked`: the owner
reopens it, or has the branch
[abandoned](pr-ci-merge.md#feature-branch).

### Capstone

This is for a PRD without a feature branch; one that has it ends in its
[final PR](#the-final-pr).

Slice PRs close only their slice, so the PRD stays open once every slice is
closed (as completed or not planned). In slice scope the driver then routes
the PRD-mode capstone; so it does for a bug brief when `capstone_due`
([delivery](#delivery)) says so, its review and apply in PRD mode with the
bug brief as the parent; once started, it stays there
(`capstone_started`). The first that fits decides:

- an open PR that closes the PRD (the cleanup PR, `prd/<PRD>-cleanup`): its
  loop pair, then its [checks](#checks) and [merge check](#merge-check),
  then `HANDBACK merge <cleanup-pr-url>`;
- an open `review` run on the PRD (`run_find`): that worker resumes;
- no fresh capstone review on disk: `DISPATCH review <PRD>`, whose
  coordinated end names `apply`. So too while an `apply` run is open: a
  stale review is never applied. A review is fresh (`capstone_fresh`,
  [delivery](#delivery)) when its `.stenswf/<PRD>/review/prd-review.xml` is
  for this PRD, from its `prd_base_sha`, and reviewed at a commit that holds
  every merged slice PR's merge commit. The review pins that commit itself:
  a freshly fetched `origin/<default>`, never the checkout's `HEAD`;
- otherwise `DISPATCH apply <PRD> @<default>`, which resumes an open
  `apply` run. With findings it opens the cleanup PR; with none it checks
  freshness again, then closes the PRD with
  no PR and ends `DONE:`, which gives `HANDBACK done`. Stale by then, it ends
  `BLOCKED:` and closes nothing; the next route reviews again.

A bug brief without the capstone: once every slice is closed as completed by
a merged PR (its `merged_by`), `CLOSE <N>`: the driver closes it, its
comment naming the merged PR, and the next route gives `HANDBACK done`. A slice closed as not planned, or closed as completed
by hand with no merged PR, leaves that to the owner: `HANDBACK blocked`,
naming it.

A closed PRD or bug brief whose slices are all closed gives
`HANDBACK done`. In PRD scope the capstone is never routed: the PR's
closing references close the PRD.

### PRD scope

With `prScope=prd` (`STENSWF_PR_SCOPE=prd` or `git config stenswf.prScope
prd`), the slices ship into the PRD's one PR, and a slice has pushed once
that PR closes it:

- **The loop pair, once:** after the last slice has pushed,
  `DISPATCH review-loop+apply-loop <pr-url>` on the PRD's PR. Once the pair
  has converged on the PR's head, the [checks](#checks) decide.
- **Several open PRD-scope PRs** give `HANDBACK blocked`, naming them, from
  any entry: which one delivers the PRD is ambiguous, as `prd_target` says.
  Close all but one.
- The capstone `review` / `apply` is never routed: the PR's closing
  references close the PRD.

## Settled

Execution limits and verification evidence have different lifetimes and
owners:

| Record | Lifetime | Keyed by | Written by |
|---|---|---|---|
| Loop budget spent (`LOOP_CAPPED <pr-url> <sha>`) | the invocation | PR and the envelope's SHA | the driver (`SETTLE`) |
| CI budget spent (`CI_BLOCKER <pr-url> <sha>`) | the invocation | PR and the SHA the worker reports | the driver (`SETTLE`) |
| Final-only verification that passed | until the PR's head or `ciMode` changes | PR, head and `ciMode` | whoever runs `final_checks_save` |
| Final-only verification that did not pass | the invocation | PR, head and `ciMode` | whoever runs `final_checks_save` |

A spent budget is known from the envelope alone. For a PR of a PRD driven in
slice scope the route answers it with
`SETTLE <pr-url> <sha> <kind>[ — <reason>]`, `capped` or `blocked` with its
reason, at the SHA the envelope names, never at a head read afterwards. The
driver records it and routes its entry again:

```bash
RUN=<driver run ID>
bash "{plugin}/scripts/run-record.sh" run_settled "$RUN" <pr-url> <sha> <kind> [— <reason>]
```

The record is that PR's verdict while its head is `<sha>`. A new head (the
owner pushed) makes it stale, and the pair runs again. The driver clears its
records at the start of every invocation, so a re-run starts each settled
PR's pair afresh. A `CI_BLOCKER` that names no head (an older worker)
settles nothing: the route hands that PR back `blocked`.

A final-only verification is evidence, not a limit: `final_checks_save`
([scripts/pr-threads.sh](../scripts/pr-threads.sh)) keeps its outcome under
`.stenswf/_checks/`, outside any run, and `final_checks_evidence` reads it
back for that head and mode only. `apply-loop` writes it when it runs
`final_checks`; the driver writes it on `VERIFY`. One that did not pass
(`ci-failed`, `ci-unconfirmed`, `ci-unknown`) decides for the rest of the
invocation, so routing again never loops on it; the driver's step 1 drops
it (`final_checks_drop_failed`), so the next invocation verifies that head
again: a deferred check may have succeeded since.

## Hand-back

`route_next` prints one line. When it hands back a PRD or bug brief driven in
slice scope, it also writes the detail of that hand-back to the file
`STENSWF_ROUTE_REPORT` names, from the same observation: a line per slice
PR, `#<slice> <pr-url> at <head>: <verdict>`, then each slice that waits and
what must happen first, such as
`#13 blocked by #11 → merge <pr-url>, then re-run /stenswf:coordinate 10`.
When the survey stops at a slice (several open PRs, say), the report keeps
what it saw before, and names each open slice it never reached
(`#<slice> not inspected: the route stopped first`). Every call empties the
file first, so it never holds an older call's detail.

## Branch transitions

Each git writer starts on the branch its `DISPATCH` step names, which the
route reads from the same observation:

- a shipper: the branch its slice's manifest records (`ship`), else its open
  PR's, else, in PRD scope, the PRD-scope PR's, else the one `impl/<N>-*`
  branch an earlier run left, else the PRD's open
  [feature branch](#feature-branch) or the default branch for a new slice (its
  own adopt-or-create step then branches off it, freshly fetched);
- the capstone's `apply`: its `prd/<PRD>-cleanup` branch if one is left,
  else the default branch;
- the loop pair: the PR's head branch.

A parked writer that resumes names its branch the same way. A question of the
loop pair resumes the pair on the PR: the slice's, or, when it was asked on the
PRD, the open final, cleanup or PRD-scope PR. When the route
cannot read a writer's branch, it hands back `blocked` and dispatches
nothing: a writer never starts on whatever branch is checked out.

Before it dispatches the writer, the driver runs `writer_checkout <branch>`
([scripts/writer-checkout.sh](../scripts/writer-checkout.sh)). It refuses a
dirty tree (it never stashes or discards), fetches `origin/<default>` and
the branch, checks the branch out, from origin when it is only there, and
fast-forwards it to origin. Commits on top of origin stay: they are an
interrupted writer's unpushed work. A diverged branch, one found nowhere, or
origin's branches that cannot be read give `BLOCKED:`, naming it, and the
checkout stays where it was: a branch origin may have is never taken from
a stale local copy. The brief
then names the branch (`Branch:`), and the worker checks it at
[intake](coordination.md#intake). The workers keep their own guards: `ship`
still refuses another issue's branch, and `sync_to_pr_head` refuses to move
any branch but the PR's.

## Run goal

A driver run drives one goal, recorded once with `run_goal`: `parent
<issue>...`, the PRD or bug brief and the request it came from, or `slice
<N>`, for a slice entry in slice scope (in PRD scope a slice entry drives its
PRD). `route_goal <issue>` prints the goal an entry has, and `route_run
<issue>` finds the open run with that goal. A slice-only invocation never
finds, resumes or closes a parent run, and the other way round. A run an
older driver left open has no goal; it drove its PRD, so a parent goal
adopts it by its recorded issues, and the driver then records its goal.

## Unattended

With `STENSWF_UNATTENDED` set when the owner starts the driver, a human-tier
checkpoint is parked rather than asked. Write
[PARK step 1](decision-escalation.md#park--heavy-decision-no-answer-obtainable)'s
comment to a file and post it on the checkpoint's issue, keyed by its ID:

```bash
RUN=<driver run ID>
bash "{plugin}/skills/visual-pr/scripts/pr-body.sh" check park <comment-file> \
  && bash "{plugin}/scripts/run-record.sh" run_effect "$RUN" issue_comment "park-<checkpoint-id>" <issue> <comment-file>
```

The check refuses a comment over the write-up cap, or one without its
`Decision:` line, before anything is posted
([PR body budget](pr-ci-merge.md#pr-body-budget)); shorten it and post again.

The worker's pending anchor is step 2; its run stays open for the answer.
Then route that issue again, with no envelope. While the worker's checkpoint
is pending, whatever became of the driver run that posted the park, its issue and every slice blocked by it, directly or transitively,
wait, whether or not they have pushed; a park on the PRD holds back every
slice. The rest goes on. When nothing else can start: `HANDBACK parked`,
listing each checkpoint ID and the issue it is posted on.

The owner answers by re-running the same command without
`STENSWF_UNATTENDED`; an answer left on the issue is not read. That re-run
resumes each parked worker first, even on an issue that has pushed, and its
question goes to the owner in chat. What waits for it still waits.

## Terminal lines

A skill's `NEXT_STEP` decides the edge it names. `route_edges` prints the
edge table; a test fails when it contradicts a skill's `NEXT_STEP` line.

The table also holds the [evidence lines](reasoning-effects.md#evidence-line)
each edge owes (`route_owed <from> <to>`). When an envelope ends in
`NEXT_STEP`, `route_next` checks that each owed prefix starts a line of it,
with text after the prefix. It prints a missing one on stderr and logs it as
[coordinator friction](feedback-log.md#coordinator-friction) on the worker's
issue. The action line and the exit status stay the same. Any other ending,
and an edge that owes nothing, is not checked.

| Terminal line | Action |
|---|---|
| `NEXT_STEP` naming `<skill> <args>` | `DISPATCH <skill> <args>`. A planner (`plan`, `plan-light`) of a slice with a PRD, as slicing ends: [its PRD's slices](#a-prds-slices), as at entry. `review-loop` dispatches the pair, held in PRD scope while a slice of the PRD has not pushed: [its slices](#a-prds-slices) instead |
| `LOOP_CONVERGED <pr-url> <sha>` | The [checks](#checks) at `<sha>` decide. For a PRD driven in slice scope, [its slices](#slice-scope) decide |
| `LOOP_CAPPED <pr-url> <sha>` | `HANDBACK capped <pr-url>`; a re-run after `capped` starts a fresh pair. For a PRD driven in slice scope, `SETTLE <pr-url> <sha> capped` |
| `CI_BLOCKER <pr-url> <sha>` | `HANDBACK blocked <pr-url>`. For a PRD driven in slice scope, `SETTLE <pr-url> <sha> blocked`, at the head the worker reports; with no `<sha>` (an older worker), `HANDBACK blocked <pr-url>` |
| `ROUTE_HEAVY: <reason>` | `DISPATCH plan <N>` after the [re-route](#re-route) confirmation; an unresolved HITL slice, or a HITL status that cannot be read or validated, gives `HANDBACK blocked` |
| `BLOCKED: blocked by #<n>` | In PRD scope, #n's entry action when #n is a slice of the same PRD and can start; once #n has pushed, its shipper's review is held and the blocked slice retried ([A PRD's slices](#a-prds-slices)). In slice scope, for a PRD the driver drives: [its slices](#slice-scope), where #n's own verdict says what waits. Otherwise (#n is met only once closed as completed), `HANDBACK blocked`, naming #n and what must happen before the slice is retried |
| `BLOCKED: <reason>` | `HANDBACK blocked`, with the reason |
| `PARKED: <decision>` | `HANDBACK parked`, with the decision |
| `DONE: <reason>` | `HANDBACK done`, with the reason: the issue is closed with no PR ([Capstone](#capstone)) |
| Anything else (`ABORT_NOT_SLICE`, a bare `READY`, no line) | `HANDBACK stopped`, quoting it |

## Checks

After `LOOP_CONVERGED <pr-url> <sha>`, by
[CI mode](pr-ci-merge.md#ci-mode). The checks are read once by
`ci_snapshot` ([scripts/pr-threads.sh](../scripts/pr-threads.sh)), which
`final_checks` shares, between two head reads that must both name `<sha>`.

- `skip`: CI is not read. `HANDBACK merge` says CI is left to the caller. The
  driver's own merge reads it all the same
  ([ready to integrate](#ready-to-integrate)).
- A head past `<sha>`, before or during the read: the pair runs again.
- A read that fails or a malformed check list: `HANDBACK blocked`.
- A review thread not handled (`unhandled_count`: no disposition, or
  disputed): the pair runs again, also at the same head. The threads are read
  again after convergence, on re-entry and on the loop's own result, in every
  CI mode: the owner may open one while the head stands still. One left open
  on purpose is handled and never starts the pair. Threads that cannot be
  read: `HANDBACK blocked`.
- Any check failed or cancelled: `HANDBACK blocked`, naming them.
- Any check pending: `WAIT checks <pr-url>`.
- A required check not successful (skipped, neutral): `HANDBACK blocked`.
- `final-only`: `apply-loop`'s `final_checks` outcome for `<sha>` must be
  `ci-green` or `ci-no-checks`: its line in the envelope, else the
  verification kept for that head ([Settled](#settled)). Any other gives
  `HANDBACK blocked`, quoting it. With neither, `VERIFY <pr-url> <sha>`: the
  driver regenerates it, so a green PR is never left blocked for want of
  evidence.
- Otherwise, the [merge check](#merge-check) decides. With no checks at
  all, its `HANDBACK merge` says `no checks reported at <sha>`.
- Before any `HANDBACK merge`, on re-entry and on the loop's own result, a question
  a worker still waits for on the issue, its PRD or, in PRD scope, one of its
  slices, parked or not: attended, that worker resumes; unattended,
  `HANDBACK parked`. Runs that cannot be read: `HANDBACK blocked`. The final PR,
  a cleanup PR and a slice PR the owner merges are no exception.

## Merge check

Before any `HANDBACK merge`, also with `skip`, the route reads the PR's
`mergeable` and head once.
GitHub runs no `pull_request` CI on a PR that conflicts with its base and
cannot merge it, so no checks and green checks prove nothing there.

- A head past `<sha>`: the pair runs again.
- `MERGEABLE`: `HANDBACK merge <pr-url>`. It says the PR is conflict-free
  at the reviewed SHA, nothing more. Branch protection (required reviews,
  a rule that the branch be up to date) is still the owner's to check.
- `CONFLICTING`: `HANDBACK blocked`, naming the fix: merge `origin/<base>`
  into the PR's branch and push. The pushed head was never reviewed, so the
  re-run starts the pair. A PRD branch only fast-forwards to its own origin
  ([PRD scope](pr-ci-merge.md#prd-scope)), so a long PRD run can drift into
  a conflict this way.
- `UNKNOWN`: GitHub has not computed it yet. Read again, up to
  `STENSWF_MERGEABLE_TRIES` reads (default 3), `STENSWF_MERGEABLE_WAIT`
  seconds apart (default 5); still unknown, or unreadable: `HANDBACK blocked`.

The route never merges the base into a PR itself: reconciling two lines of
history is a merge decision, and it belongs to the owner, as `sync_to_pr_head`
refuses to rebase
([apply-loop](../skills/apply-loop/SKILL.md)). The one exception is
`SYNC_FEATURE`, on a PRD's feature branch, and only for a merge without
conflicts whose checks pass.

## Re-route

Before it dispatches `plan` after a `ROUTE_HEAVY`, the driver records the
re-route in its own run as a confirmation it answers itself (`Kind: confirm`,
`Tier: coordinator`;
[Decided by coordinator](coordination.md#decided-by-coordinator)):

```bash
RUN=<driver run ID>
C=$(bash "{plugin}/scripts/run-record.sh" checkpoint_open "$RUN" "Re-route #<N> to plan and ship
<the ROUTE_HEAVY reason>" <N>)
bash "{plugin}/scripts/run-record.sh" checkpoint_answer "$C" "plan and ship" "Coordinator: <why a full re-plan fits>"
bash "{plugin}/scripts/run-record.sh" checkpoint_applied "$C"
```

## Friction report

Only the `HANDBACK merge`, `HANDBACK capped` and `HANDBACK done` summaries
end with this report; after any other hand-back the entries wait in the
log, under the trace.

```bash
RUN=<driver run ID>
ERR=$(mktemp)
if E=$(bash "{plugin}/scripts/log-issue.sh" --trace "$RUN" 2>"$ERR"); then OK=true; else OK=false; fi
printf '%s\n' "$E" | jq -Rrn --argjson ok "$OK" --rawfile err "$ERR" '[inputs | fromjson? | objects] |
  (if $ok then empty else "INCOMPLETE: the friction log could not be read ("
    + ($err | rtrimstr("\n") | gsub("\n"; "; ")) + "); this report is partial." end),
  (if length == 0 then (if $ok then "No friction logged." else empty end) else
    (group_by(.category)[] | "\(.[0].category): \(length)"),
    (group_by([.category, .skill, .issue, .summary])[]
      | .[0] as $e | ([.[].evidence // "" | select(. != "")][0] // "") as $ev
      | "- \($e.category) — \($e.skill)\(if $e.issue then " #\($e.issue)" else "" end): \($e.summary)"
        + (if $ev != "" then " (\($ev))" else "" end)
        + (if length > 1 then " ×\(length)" else "" end))
  end)'
rm -f "$ERR"
echo "Log: .stenswf/_feedback/ (log-issue.sh --trace $RUN)"
```
