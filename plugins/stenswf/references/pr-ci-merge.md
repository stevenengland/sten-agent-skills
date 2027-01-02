# Delivery checkpoint, PR, CI loop and merge wait (shared sub-procedure)

Reused by `ship` Phase 4, `ship-light` Phase 4-5, and `apply` PRD-mode
Phase 3. Slice-mode `apply` runs the
[delivery checkpoint](#delivery-checkpoint) and the deferred-check rule
of the [CI loop](#ci-loop) only.

## Parameters

| Var | `ship` | `ship-light` | `apply` PRD-mode |
|---|---|---|---|
| `CI_MAX_CYCLES` | 3 | 2 | 3 |
| `WAIT_FOR_MERGE` | yes | no | yes |
| `PR_TITLE` | `<type>(<scope>): <subject> (#$ARGUMENTS)` | `<type>(<scope>): <subject> (#$ARGUMENTS)` | `PRD #$ARGUMENTS cleanup — capstone findings` |
| `PR_BODY_FILE` | see caller | see caller | see caller |

The `<subject>` names the whole slice's change, usually its issue title
reworded to the
[subject discipline](conventional-commits.md#subject-discipline); `<type>`
is the type of its main change. In [PRD scope](#prd-scope) the PR is titled
after the PRD, `<type>(<scope>): <subject> (#<PRD>)`, the subject made the
same way from the PRD title with any leading `PRD:` dropped.

`PR_BODY_FILE` is a **path**, not the body text — the `pr_open` effect below
consumes it, and the decision block is appended to it.
Building the body inline breaks both: the append
lands nowhere and the PR publishes silently without its decisions.

Every caller appends the rendered decision block to `$PR_BODY_FILE`
**before** the PR is opened below, except in PRD scope, so the PR carries it
from the first render instead of needing a follow-up edit:

```bash
PR_BODY_FILE=<the body file the caller built>
bash "{plugin}/scripts/publish-decisions.sh" pr-body "$ARGUMENTS" >> "$PR_BODY_FILE"
```

The block is short: one line per decision the slice made itself, and one
count line for the PRD's. The issue's decisions comment holds the full
entries. Empty anchor or `publishPrBody=false` → nothing appended. Refreshes
after the PR exists go through `publish-decisions.sh pr <issue> <pr>`, which
upserts in place, and only on a slice-scope PR that closes exactly `<issue>`.
Rules: [decision-anchor-link.md](decision-anchor-link.md).

### PR body budget

A PR body is short by design. GitHub refuses a body over 65,536
characters, and a PRD-scope PR collects up to ten slices in one body.
`visual-pr`'s `scripts/pr-body.sh` caps each section an agent writes:

| Section | Written by | Cap |
|---|---|---|
| visual-pr region (Why, Special things, Change outline) | `visual-pr` | 5,000 bytes |
| Evidence (`pr-evidence.md`), per slice | the shipper | 2,500 bytes |
| `## Decisions` | `publish-decisions.sh` | one line per decision, by design |
| `## Parked` | `scripts/park.sh` | one line per park; its `Decision:` is capped at 200 bytes |
| The final PR's summary of its slices | `feature_final` | 45,000 bytes |
| A PARK write-up (a comment, not the body) | `scripts/park.sh` | 6,000 bytes |

Over a cap, `compose`, `file`, `pr`, `prd_pr_close` and `park.sh post`
refuse before they read or write anything on GitHub: `pr-body: <section> is N
bytes; the cap is M — shorten it`. Shorten the file and run the step again.
The final PR's summary shortens itself: first what is answered, then the
excerpts, then the links; last, open items become a number with their PRs. What
nobody answered keeps its key and version. When even that is too long,
`feature_final` and the route end in `blocked`, saying what to delete or answer.
No body section spills into comments. A
[PARK write-up](decision-escalation.md#park--heavy-decision-no-answer-obtainable)
is a comment by design, so parks never grow the body. Check the evidence
before composing, and a write-up before parking. The script path is relative
to the shipper's skill folder; give file paths from the repo root:

```bash
bash "{plugin}/skills/visual-pr/scripts/pr-body.sh" check evidence "$(git rev-parse --show-toplevel)/.stenswf/$ARGUMENTS/pr-evidence.md"
bash "{plugin}/skills/visual-pr/scripts/pr-body.sh" check park <write-up-file>
```

Rules for the evidence:

- One line per item. Keep the section headings (`## Validation`,
  `## Tests added (red → green)` and so on); only their content is short.
- Tests: a count per test file, `` `<test file>` — <n> tests ``, not one
  line per test.
- Commands: the command name and its result, not the full invocation.
- No Before/After blocks, and nothing that repeats the diff: the reviewer
  has it one tab away.

## Delivery checkpoint

The before-delivery checkpoint of
[behavior-change-signal.md](behavior-change-signal.md#verification-checkpoints).
Run it before every push, CI repairs included, and before reporting
work complete, in whatever session does that. It checks the change
that will actually ship:

1. Establish the base: the branch the change goes into, a PRD's
   [feature branch](#feature-branch) or the default one. This holds in a
   fresh session and in every caller (`$ARGUMENTS` is the issue it ships):

   ```bash
   TARGET=$(bash "{plugin}/scripts/feature.sh" slice_base "$ARGUMENTS") || exit 1
   git fetch origin "$TARGET"
   BASE_SHA=$(git merge-base HEAD "origin/$TARGET")
   echo "BASE_SHA=$BASE_SHA"
   ```

2. Stage every intended change by explicit path, new files included
   (a recovered test is often a new untracked file). Never stage
   unrelated files; never `git commit -am`, which skips untracked
   files.
3. Make the working tree the candidate, so checks test what ships:
   `git diff --quiet` passes (no unstaged edits) and
   `git ls-files --others --exclude-standard` names nothing. Otherwise
   stage what is intended and repeat from step 2. Anything left is the
   user's: stop and name each entry, ASK when attended and PARK when
   unattended, per [decision-escalation.md](decision-escalation.md).
   Never stash, move, restore or delete it.
4. **Semantic backstop.** Review the whole candidate,
   `git diff --cached "$BASE_SHA"`, against the
   [classifier](behavior-change-signal.md#classifier). A change that
   adds, changes or removes a guarantee without
   [behavioral completion](behavior-change-signal.md#behavioral-completion)
   fails the checkpoint, whatever its AC tag; an undecidable change
   counts as `(behavior)`. Recover per
   [Missed-RED recovery](behavior-change-signal.md#missed-red-recovery);
   the [coverage invariant](behavior-change-signal.md#coverage-invariant)
   holds. Grepping for new symbols, error exits, endpoints, flags,
   config keys and persisted shapes finds candidates but is not the
   boundary: a removed guard, a `>` → `>=` or a changed release
   trigger may match no token.
5. Commit anything staged with the caller's message and trailers, then
   verify: `git diff "$BASE_SHA" HEAD` is the candidate you checked
   and `git status` shows no intended change left out.
6. Pass the [clean-tree gate](#clean-tree-gate) on that commit: the
   full suite, lint and every applicable check, structural validators
   included
   ([Structural completion](behavior-change-signal.md#structural-completion)).
   Let the runner report [slow tests](#slow-tests) in that same run.
7. The full suite runs once per candidate commit: after any fix, CI
   repairs included, run again from step 2 on the new commit.

### Clean-tree gate

```bash
bash "{plugin}/scripts/clean-tree-gate.sh" sh -c '<lint> && <each applicable check> && <suite>'
```

Read-only checks come first and the suite, which may write, last, so
every check sees the committed bytes. The script runs whatever command
it is given; this order is the only guard, so keep it.
`scripts/clean-tree-gate.sh`:

- refuses, and runs nothing, unless `git status --porcelain` is empty
  (`gate: refused dirty tree`, each entry named as `gate: dirty <entry>`);
- runs the command at the repo's top level;
- saves what the run changed, before it overwrites anything, in a new
  folder under `$(git rev-parse --git-common-dir)/stenswf-gate/`
  (`gate: saved <dir>`): the index as `staged.patch` and the worktree
  against the commit as `worktree.patch` (`git diff --binary`);
- moves every untracked file into that folder's `created/`, each named
  as `gate: moved <path>`, including one that took a tracked path's place;
- restores every tracked file to the commit, index included, each named
  as `gate: restored <status> <path>`;
- ends `gate: pass`, `gate: fail <rc>`, `gate: fail head moved` when
  the run moved `HEAD` (then it restores nothing), or
  `gate: fail restore` when it could not save or restore everything.
  It stops before overwriting what it could not save, such as an
  ignored file where a tracked file was.

The save folders stay until someone removes them by hand. Empty
directories the run left are left alone.

Only `gate: pass` passes. Name each restored and moved file and the
saved folder in the run's report: a test that writes into the tree is a
finding, even on a pass. Never commit a restored rewrite to quiet the
gate; an intended update is a change like any other, made before step 2.

### Slow tests

A test that takes over 10 % of its per-test timeout passes today and
fails on a slower runner. In the gate command, let the runner report such
tests with its own option; send jest `--verbose` or go `-v` to a file.
Take each test's effective timeout: its own override, else its file's
(`jest.setTimeout`), else the repo's config, else the runner default (jest
and vitest 5 s, vitest browser mode 15 s, mocha 2 s); go's `-timeout`
covers the whole binary, so it does not count. Never add a package for
this. Write one line under `## Validation` in `pr-evidence.md` and, when
the caller has already built `$PR_BODY_FILE`, in it too, so the published
body carries it: `slow-tests: <n> slow (<test> <t>s of <timeout>s, …)` or
`slow-tests: skipped (no durations | no timeout)`. It never fails the
checkpoint. Never raise a suite-wide timeout to quiet it.

## Feature branch

In slice scope, a PRD of two or more slices that
[the driver](coordination-route.md#feature-branch) starts with
`ownerReview=capstone` has a **feature branch** on origin,
`prd/<PRD>-integration`. Its slices' PRs go into it, and one **final PR** takes
it to the default branch. Nothing records it: `slice_base <issue>`
([scripts/feature.sh](../scripts/feature.sh)) finds it on origin and prints the
branch a slice's PR goes into, that one or else the default branch. Every step
that needs the target asks it: the planner's read ref
([base ref](coordination.md#base-ref)), the shipper's new branch, the delivery
checkpoint, visual-pr's diff and the PR itself. So a manual `ship` or
`ship-light` joins a feature branch that exists. Neither ever starts one or
merges into one.

- **Whose it is.** Its first commit carries the trailer
  `Stenswf-Integration: #<PRD>`. A branch of that name without it, one that is
  gone although PRs merged into it, one moved back so that it no longer holds
  the merge of a PR that closed a slice, or an origin that cannot be read fails the
  lookup, naming why: work is never sent to the default branch instead. A merged or
  closed PR from an earlier, unrelated branch of that name, told by the same
  trailer at its head, is not the PRD's final PR.
- **What a merged PR counts for.** The one slice of the PRD that its body names,
  read anew each time. An issue beside it that is no slice of the PRD is ignored. A
  body that names several slices counts for none and fails the lookup until
  only the one it shipped is left in it. So does one that no longer names the slice
  it shipped, by the record `integration.sh` left on that closed slice, until its
  closing line is back; abandoning the branch opens that slice again too. A slice
  closed by hand has no such record.
- **Closing.** GitHub closes an issue only for a merge into the default
  branch. A slice PR still says `Closes #<slice>`, which is how every reader
  finds its slice; `integration.sh` says on the slice that its PR has merged, and
  then closes it, and that slice only: the driver at once, `feature_reconcile` at a manual
  shipper's next start for a merge nobody waited for. The close comes last, so a
  slice that is still open is not done, and one closed by `integration.sh` is. A
  slice reopened after that merge, by the issue's history, stays open: the owner wants
  more from it. `feature_reconcile` says so and goes on, without a failure.
- **Dependencies** (`blocker_met`). A blocker in the same PRD counts once its
  PR has merged into the feature branch. A slice of another PRD counts only
  once that PRD's final PR has merged, though its issue is closed already.
- **The PRD** and the request it came from (`request_ref`) stay open until the
  final PR merges, which closes both.
- **Abandoning it** is the owner's call alone:
  `bash "{plugin}/scripts/integration.sh" feature_abandon <PRD> "<reason>"`
  opens again each of the PRD's slices whose code is only there and archives its
  plan, leaves those closed as not planned or delivered to the default branch,
  and records it on the PRD. Until that record is there, the same call goes on
  where it stopped. It deletes nothing. The slices then ship to the default branch.
  The record counts also once the branch is deleted, whether or not anything had
  merged into it: a PRD's feature branch is never started a second time.

`ownerReview` decides how a PRD starts and, each time anew, who merges its slice
PRs. One that has a feature branch keeps it, also with `ownerReview=slice`: the
slice PRs still go there, but the owner merges them. One whose slices already
ship to the default branch goes on there. `prScope=prd`, a slice without a PRD and bug briefs have none.

## PRD scope

With `stenswf_config prScope` = `prd`, a slice with a `prd_ref` ships on its
PRD's branch and PR; otherwise nothing below applies. `prd_target`
(`{plugin}/scripts/pr-threads.sh`) resolves `{prd, branch, pr, closes}`: the
PRD's open PR (an `impl/<PRD>-*` PR into the default branch that closes the PRD
or a slice of it) or a new `impl/<PRD>-<slug>[-<k>]`, never a branch whose PR
merged, and the issues this slice
adds to its closing references: itself, plus the PRD once no other slice is
open (never when the PRD has no sub-issues), so the PRD's last PR closes it.
The PR still targets the default branch, the only one whose closing keywords
GitHub reads. It refuses another PRD's branch and an eleventh closing
reference (GitHub links at most ten), several open PRs of the PRD, and a PR
that also closes another parent's issue (the check `pr_context` shares), each
with a `BLOCKED:` message before any checkout or push.

Establish the branch in place of the caller's slice-scope one. `prd_scope`
prints the target in PRD scope and nothing otherwise; `prd_checkout`
fast-forwards the branch to origin, reuses a local one or branches from
`origin/$DEFAULT`. It never takes in `origin/$DEFAULT` later, so a long PRD
run can end in a PR that conflicts with it. The driver then hands back
`blocked`, never `merge`
([merge check](coordination-route.md#merge-check)):

```bash
DEFAULT=$(bash "{plugin}/scripts/base-ref.sh" fetch_default) || exit 1
source "{plugin}/scripts/pr-threads.sh"
T=$(prd_scope "$ARGUMENTS") || exit 1
[ -z "$T" ] || prd_checkout "$T" "$DEFAULT" || exit 1
```

The PR body's closing lines are one `Closes #<n>` per `.closes[]`. With an
open PR (`.pr`), the push step below appends them with `prd_pr_close` and
opens no PR; the slice adds its own
[evidence](behavior-change-signal.md#no-meaningful-automated-test)
as a `## Evidence — #<slice>` section in the same guarded edit (replaced on
retry; a failed or empty body read aborts before any edit; evidence over the
[budget](#pr-body-budget) is refused first).

A PRD-scope PR carries no decisions block, not even the first slice's. Each
slice's decisions stay on its issue's decisions comment, and the `Closes`
lines link each issue. `publish-decisions.sh pr` leaves a PRD-scope PR
alone, also while it closes only its first slice.

With an open PR the caller's PR step runs in this order, in place of its
own body build:

1. Write `.stenswf/<slice>/pr-evidence.md`.
2. Pass the [delivery checkpoint](#delivery-checkpoint).
3. [Push](#push-and-open-pr): `prd_push` adds the evidence and `Closes` lines.
4. visual-pr writes `pr-region.md` only, and the `pr_region` refresh
   publishes it.

No `PR_BODY_FILE` is built and no decision block is appended; this slice's
decisions reach its issue comment instead. The first slice, which opens the
PR, builds `PR_BODY_FILE` but appends no decision block either.

## Push and open PR

Pass the [delivery checkpoint](#delivery-checkpoint) first. In
[PRD scope](#prd-scope), the block re-runs the `T=` line above (it is
idempotent); with an open PR, `prd_push` pushes and runs `prd_pr_close`,
and the block prints the PR's URL, or an empty `PR_URL=` when there is no PR
yet. The push, the PR and the body edits are the run's
[effects](coordination.md#intake) (`$RUN` is empty outside a coordinated run):

```bash
source "{plugin}/scripts/pr-threads.sh"
RUN=<run ID, empty when uncoordinated>
T=$(prd_scope "$ARGUMENTS") || exit 1
PR_URL=""; [ -z "${T:-}" ] || PR_URL=$(prd_push "$T" "$ARGUMENTS" ".stenswf/$ARGUMENTS/pr-evidence.md" "${RUN:-}") || exit 1
echo "PR_URL=$PR_URL"   # empty: no PR yet, open one below
```

With an open PR the slice's description covers the whole PR: visual-pr writes
only `pr-region.md`, from `git diff "origin/$DEFAULT...HEAD"`, and skips its
compose (`prd_push` already added the evidence). The refresh keeps every
evidence block and `Closes` line, and saves the PR body as `pr-description.md`:

```bash
RUN=<run ID, empty when uncoordinated> PR_URL=<the PR_URL the push printed, empty when none>
[ -z "$PR_URL" ] || bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" pr_region "${PR_URL##*/}" \
  ".stenswf/$ARGUMENTS/pr-region.md" ".stenswf/$ARGUMENTS/pr-description.md" >/dev/null || exit 1
```

When `$PR_URL` is still empty:

```bash
RUN=<run ID, empty when uncoordinated>
PR_BODY_FILE=<the body file the caller built>
PR_TITLE=$(cat <<'END_TITLE'
<the PR title from the caller>
END_TITLE
)
set -euo pipefail
DEFAULT=$(bash "{plugin}/scripts/forge.sh" default_branch)
BR=$(git branch --show-current)
[ "$BR" != "$DEFAULT" ] || {
  echo "BLOCKED: refusing to push to default branch ($DEFAULT)"
  exit 1
}
[[ $BR != prd/*-integration ]] || {
  echo "BLOCKED: refusing to push to a feature branch ($BR)"
  exit 1
}
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" push "$BR" >/dev/null || {
  echo "BLOCKED: git push failed (network or branch protection rejected)"
  exit 1
}
TARGET=$(bash "{plugin}/scripts/feature.sh" slice_base "$ARGUMENTS") || {
  echo "BLOCKED: cannot tell which branch #$ARGUMENTS ships into"
  exit 1
}
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" pr_open "$BR" "$TARGET" "$PR_TITLE" "$PR_BODY_FILE" >/dev/null || {
  echo "BLOCKED: creating the PR failed"
  exit 1
}
# $PR_URL is read back from the host, never taken from create's output, which a
# replayed or skipped pr_open does not print.
PR_URL=$(bash "{plugin}/scripts/forge.sh" pr_get url "$BR" 2>/dev/null) || {
  echo "BLOCKED: no PR resolves for $BR"
  exit 1
}
echo "PR_URL=$PR_URL"
```

`$PR_URL` is the canonical variable for downstream envelope emission.
Never re-derive from stderr or `git` output.

Record the PR URL in manifest when a manifest exists:

```bash
D=.stenswf/$ARGUMENTS PR_URL=<the PR URL>
jq --arg u "$PR_URL" '.pr.status="open" | .pr.url=$u' \
  "$D/manifest.json" > /tmp/m.json && mv /tmp/m.json "$D/manifest.json"
```

## CI mode

`stenswf_config ciMode` (`{plugin}/scripts/config.sh`) sets how much CI is watched:

| Mode | `ship`, `ship-light` | `apply-loop` |
|---|---|---|
| `watch` (default) | the [CI loop](#ci-loop) | unchanged |
| `final-only` | no CI loop; the report says CI is watched by `apply-loop` | after convergence, `final_checks_save "$PR" <head>` (`{plugin}/scripts/pr-threads.sh`), which keeps the outcome as that head's verification |
| `skip` | no CI loop | no watch |

`final_checks "$PR" <head> [<deferred>...]` watches the converged head's
required checks and each deferred CI-only check from a `tests:` line
([CI loop](#ci-loop)). Only `ci-green` is green: every one concluded success
on that head. Otherwise report the outcome as is: `ci-failed <checks>` (the
failure outcome, naming them), `ci-unconfirmed <check: state>` (pending,
skipped, neutral, missing, or `expected`: required but never reported; nothing failed, nothing is confirmed),
`ci-no-checks` (no required and no deferred check: nothing to confirm),
`ci-discarded` when the head moved (drop the result), or `ci-unknown <reason>`
when the checks cannot be read. With `skip`, stenswf never reports green:
every final report says `CI is left to the caller` and lists the deferred
checks as unconfirmed, and completion waits for the coordinator to confirm
them. No mode cancels a workflow run; superseded runs are the
workflow's `concurrency` to cancel.

## CI loop

Wait for the checks, then read how each ended:

```bash
WAITED=0; bash "{plugin}/scripts/forge.sh" pr_checks_wait || WAITED=$?
bash "{plugin}/scripts/forge.sh" pr_checks && exit "$WAITED"
```

`req` lists the required checks, `all` every one that reported. The wait
fails with exit 3, naming it, when a required check never reports; a check
that failed meanwhile still takes the red path below. Both lists can still be
empty right after a push: ask again before you take that for "no CI". On green, confirm each deferred
CI-only check named on a `tests:` line: it counts only when that
specific job ran green on the delivered commit. A generic green status
or a skipped job is not proof, and the work stays incomplete until it
is. With no CI run for the candidate (e.g. slice-mode `apply` without a
PR), report the check as outstanding; do not declare the work complete.

On red, run up to `$CI_MAX_CYCLES` cycles. Each cycle:

1. Fetch failing log to a scratch file — **never `cat` CI logs**:

   ```bash
   N=<cycle number>
   bash "{plugin}/scripts/forge.sh" pr_failed_logs > /tmp/ci-fail-$ARGUMENTS-cycle$N.log
   wc -l /tmp/ci-fail-$ARGUMENTS-cycle$N.log
   ```

   It holds the log of each failed check under its name. A log it could not
   read is named on stderr: say so, with its link, never guess what it held.

2. Diagnose via `tail`/`grep` extracts only:

   ```bash
   N=<cycle number>
   tail -200 /tmp/ci-fail-$ARGUMENTS-cycle$N.log
   grep -nE 'FAIL|Error|^E |Traceback|##\[error\]|panic:' \
     /tmp/ci-fail-$ARGUMENTS-cycle$N.log | tail -60
   ```

3. Classify the fix with the
   [classifier](behavior-change-signal.md#classifier) before editing: a
   behavioral fix (e.g. a changed workflow trigger) goes RED-first, and
   one that alters a guarantee outside the approved scope is a heavy
   decision per [decision-escalation.md](decision-escalation.md). Fix
   (apply `clean-code` / `lint-escape` as needed), pass the
   [delivery checkpoint](#delivery-checkpoint) again, then push and
   re-watch.

Cycle 2+ runs in a fresh session where possible — reload only the log,
`git diff $BASE_SHA..HEAD` (base from checkpoint step 1), and
`CLAUDE.md` hard lines.

## CI cap reached

Post a `CI_BLOCKER` comment on the PR, ending in the line
`<!-- stenswf:ci-blocker -->`, and stop. Schema:

```
CI_BLOCKER (<skill-name> cap reached)
─────────────────────────────────────────────
Cycles: N of N exhausted.
Failing job: <name and step>
Error excerpt:
  <last ~10 lines from grep/tail extract>
Cycles tried:
  Cycle 1: <approach and outcome>
  ...
Suggested next steps:
  A) <concrete fix>
  B) <alternative>
─────────────────────────────────────────────
```

Log it to feedback before exit, as the calling skill:

```bash
STENSWF_SKILL=<ship or ship-light> STENSWF_ISSUE=$ARGUMENTS \
  bash "{plugin}/scripts/log-issue.sh" tool_failure "ci cap reached" "<pr-url>"
```

## Merge wait (`WAIT_FOR_MERGE=yes` only)

A [coordinated](coordination.md) run never waits, in either PR scope: the
coordinator owns the hand-back, so the run returns `PR_OPENED`. In
[PRD scope](#prd-scope), only the slice whose PR closes the PRD or now
closes ten issues waits; any other slice returns `PR_OPENED` and leaves its
plan tree to the [archive sweep](#archive). The block re-runs the `T=` line,
and prints `no merge wait` when the run does not wait:

```bash
source "{plugin}/scripts/pr-threads.sh"
RUN=<run ID, empty when uncoordinated>
D=.stenswf/$ARGUMENTS
T=$(prd_scope "$ARGUMENTS") || exit 1
if [ -n "${RUN:-}" ] || { [ -n "${T:-}" ] && ! prd_waits "$T"; }; then
  echo "no merge wait"; exit 0
fi
while true; do
  state=$(bash "{plugin}/scripts/forge.sh" pr_get state)
  [ "$state" = "MERGED" ] && break
  [ "$state" = "CLOSED" ] && { echo "PR closed without merge"; exit 1; }
  sleep 30
done
[ ! -d "$D" ] || { jq '.pr.status="merged"' "$D/manifest.json" > /tmp/m.json \
  && mv /tmp/m.json "$D/manifest.json"; }
```

For `ship-light` (`WAIT_FOR_MERGE=no`), stop after CI green. No
merge-wait — user handles merge asynchronously.

## Archive

A plan tree is archived once its issue is closed: `.stenswf/<n>/` moves to
`.stenswf/.archive/<n>-<date>/`. One sweep does it for every closed issue:

```bash
bash "{plugin}/scripts/archive-closed.sh"
```

**A slice's tree stays until its PRD is done.** A later slice may still use what
lies there, such as the scripts of a device check. So a closed slice with a
`prd_ref` is kept while that PRD or bug brief is open, and also when its state
cannot be read; `closed` lets the rules below decide. Once they would have let
the tree go, the sweep puts an empty file `spent` into it: the files are there
to read, but the plan is done with. The route takes a spent plan for none, and
`plan`, `plan-light`, `ship` and `ship-light` archive it by name before they look
for one, so a slice that is reopened is planned anew
([decision](../../../docs/stenswf/decisions/2026-12-22-reviewed-tree-sweep.md#amendment-165)).

`ship` runs the sweep after the merge wait, and `ship` and `ship-light` at their
start. A tree whose merge no run waited for (a `ship-light` slice, a
PRD-scope slice that did not wait, a PRD's slices once it is closed) is therefore **deferred cleanup**: it
stays live after the merge, until the next `ship` or `ship-light` starts and
its sweep archives it. After a PRD's final merge with a light last slice,
that is the next shipping run of any issue; until then the plan trees stay
in `.stenswf/`.

The sweep keeps a tree whose issue state cannot be read. A closed tree
holding `review/` goes only when a merged PR into GitHub's default branch, or
into its PRD's [feature branch](#feature-branch) unless that one is abandoned, closes its issue, and either
the review was written before that PR's `mergedAt` or its apply is finished: `apply-state.json` is newer than the
review, and every entry is applied or skipped. On any doubt it stays, and
stderr says why ([decision](../../../docs/stenswf/decisions/2026-12-22-reviewed-tree-sweep.md)).

The merge closes the issue first, so a sweep may take a tree while its run
still waits for the merge. The [merge-wait](#merge-wait-wait_for_mergeyes-only)
block then skips the manifest, and `apply` writes its wrap-up before the
wait; `ship` Phase 5 still reads the manifest after it, an accepted race.

`apply`, and `ship` for a slice with no PRD, archive their own tree by name, once
they merged or closed its issue. `feature_abandon` does the same to each slice it
opens again, the PRD open or not, since its plan was written for the abandoned
branch:

```bash
bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
```

It reads no issue state and moves the tree, `review/` and all. It never
nests a tree into a taken name, and neither does the sweep:
`.archive/<n>-<date>/<n>/` would hide its `decisions.md` from every
`.stenswf/.archive/*/decisions.md` reader. On any non-zero exit the caller
relays the script's stderr (a taken name keeps the tree and names both
paths); coordinated, it appends that stderr to its `DONE:` line.

A kept tree is archived on a later date, by a later sweep. When its kept
line names `archive-closed.sh <n>`, first confirm the merge and whatever else
the line asks, since the named run checks nothing; then run
`bash "{plugin}/scripts/archive-closed.sh" <n>`, never `mv` by hand.

## Last slice of a PRD

Once a shipping run has its PR, it checks whether its slice was the PRD's
last: no open sub-issue of the PRD is left outside the PR's closing
references. A PR whose closing references include the PRD delivers it (PRD
scope): no capstone follows, so the check prints nothing. Then it prompts the
capstone review, whose `apply` closes the PRD; for a PR into a
[feature branch](#feature-branch), the driver, which opens the final PR. Print the line before any
envelope. `<prd>` is the slice's PRD: `.prd` in `ship`'s manifest,
`prd_ref` in `ship-light`'s front-matter; none, no check:

```bash
source "{plugin}/scripts/pr-threads.sh"
last_slice_hint <prd> "$ARGUMENTS" || true
```

`last_slice_hint` (`{plugin}/scripts/pr-threads.sh`) reads the PRD's
sub-issues, every page, as `prd_target` does. When it cannot know the
membership (a failed lookup, a PRD without sub-issues, or this slice missing
from them) or the branch the PR goes into, it prints a diagnostic instead of the prompt; pass it on to the
user as it is. A slice still left prints nothing.

## Envelope (when dispatched as a subagent)

Final line must be exactly one of:

```
MERGED <pr-url>          # the merge wait ran (ship, apply PRD-mode)
PR_OPENED <pr-url>       # no merge wait (ship-light; ship in PRD scope when it did not wait)
CI_BLOCKER <pr-url> <sha>
ROUTE_HEAVY: <one-sentence reason>
BLOCKED: <one-sentence reason>
```

**[Coordinated](coordination.md):** after `PR_OPENED`, `ship`, `ship-light` and
`apply` (PRD mode) run `run_close "$RUN"` and end with `NEXT_STEP: /stenswf:review-loop <pr-url>`;
after `CI_BLOCKER`, run `run_close "$RUN"` and end with it: the CI budget is spent.
Its `<sha>` is the head whose checks spent the budget, the commit the last
watch ran on (`git rev-parse HEAD` after the last push), never a head read
afterwards: the driver settles that PR at that SHA, so a later push gets the
pair again ([settled](coordination-route.md#settled)).

`<pr-url>` MUST be the `$PR_URL` validated above by reading it
back. Do not emit an envelope if `$PR_URL` is unset.
