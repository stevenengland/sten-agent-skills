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

`PR_BODY_FILE` is a **path**, not the body text — `gh pr create` below
consumes it via `--body-file`, and the decision block is appended to it.
Building the body inline (`--body "$(...)"`) breaks both: the append
lands nowhere and the PR publishes silently without its decisions.

Every caller appends the rendered decision block to `$PR_BODY_FILE`
**before** `gh pr create` below, except in PRD scope, so the PR carries it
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
| A PARK write-up (a comment, not the body) | `scripts/park.sh` | 6,000 bytes |

Over a cap, `compose`, `file`, `pr`, `prd_pr_close` and `park.sh post`
refuse before they write anything or call `gh`: `pr-body: <section> is N
bytes; the cap is M — shorten it`. Shorten the file and run the step again.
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

1. Establish the base. This holds in a fresh session and in every
   caller:

   ```bash
   DEFAULT=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name)
   git fetch origin "$DEFAULT"
   BASE_SHA=$(git merge-base HEAD "origin/$DEFAULT")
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
   When the runner can write JUnit XML, run the gate as in
   [slow tests](#slow-tests) to report tests close to their timeout.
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

A test that takes a large share of its timeout passes today and fails
later on a slower machine or a loaded CI runner. The checkpoint reports
such tests; it never blocks on them. Run the gate with the suite writing
JUnit XML to a file outside the work tree, so the gate does not move it:

```bash
JUNIT=$(mktemp "$(cd "$(git rev-parse --git-common-dir)" && pwd)/stenswf-junit-XXXXXX") || exit 1
trap 'rm -f "$JUNIT"' EXIT
TIMEOUT=<per-test timeout in seconds, 0 when there is none>
GATE_RC=0
bash "{plugin}/scripts/clean-tree-gate.sh" sh -c '<lint> && <each applicable check> && <suite writing JUnit XML to "$1">' sh "$JUNIT" || GATE_RC=$?
bash "{plugin}/scripts/slow-tests.sh" "$JUNIT" "$TIMEOUT" || true
exit "$GATE_RC"
```

The gate's lines and rules are unchanged, and the block ends with the
gate's exit status: the report is best-effort, so a reporter error never
changes the result, and the trap removes the JUnit file however the
block ends. The suite still runs once. Run one `slow-tests.sh` call per
JUnit file.

- **JUnit output.** Use what the runner already has.
  Never add a reporter package for it: a runner without native JUnit
  output leaves the file empty, and the report says `skipped (no junit)`.
  - pytest: `--junitxml="$1" -o junit_family=xunit1` (xunit1 writes the
    `file` attribute).
  - jest: only when `jest-junit` is already installed:
    `JEST_JUNIT_OUTPUT_FILE="$1" JEST_JUNIT_ADD_FILE_ATTRIBUTE=true` with
    `--reporters=default --reporters=jest-junit`.
  - vitest: `--reporter=default --reporter=junit --outputFile.junit="$1"`;
    the classname is the file path.
  - go: only when `go-junit-report` is already present; the file is the
    package path. go's `-timeout` bounds the whole test binary, not one
    test, so `TIMEOUT=0`.
- **Timeout.** Read the per-test timeout from the repo's runner config:
  jest `testTimeout` (default 5 s), vitest `testTimeout` (default 5 s),
  pytest-timeout `timeout`, mocha `timeout` (default 2 s). No per-test
  timeout and no runner default → `TIMEOUT=0`. One timeout per file is
  only a screening default: a per-test override (jest and vitest
  `test(name, fn, ms)`, `@pytest.mark.timeout`, mocha `this.timeout`)
  changes the effective timeout, so the report can flag a fast test with
  a raised override and miss one with a lowered override. `review` checks
  the effective timeout of every test the slice added or changed.
- **Threshold.** A test is slow when it takes more than 10 % of the
  timeout. The share is fixed in the script.

`scripts/slow-tests.sh` reads the file with python3's standard XML
reader (`python3 -I`, `xml.etree`). It prints, and exits 0 whatever it
finds:

- `slow: <file>::<classname>.<name> <t>s of <timeout>s (<pct>%)` for each
  slow test. The file comes from the `file` attribute, or from a
  classname that is a path; otherwise it says `file unknown`.
- `slow-tests: <n> slow`, counting only tests with a valid `time`, or
  `slow-tests: skipped (<reason>)` with `no junit`, `empty junit` (no
  testcase), `no timings` (no testcase with a valid `time`), `no
  timeout` or `no xml reader` (no python3).
- `slow-tests: cannot parse <path>` with exit 2, for an unreadable file,
  one that is not well-formed XML or one with no `<testsuite>` element,
  and a usage line with exit 2 for wrong arguments.

The `slow-tests:` line goes in the evidence under `## Validation`; the
`slow:` lines and an exit 2 go in the run's report. The evidence names no
test: `review` times the tests the slice added or changed itself
([review: slow tests](../skills/review/slice.md#slow-tests)). A slow test
or a parse error never fails the checkpoint. Never raise a suite-wide
timeout to quiet the report.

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
DEFAULT=$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name)
BR=$(git branch --show-current)
[ "$BR" != "$DEFAULT" ] || {
  echo "BLOCKED: refusing to push to default branch ($DEFAULT)"
  exit 1
}
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" push "$BR" >/dev/null || {
  echo "BLOCKED: git push failed (network or branch protection rejected)"
  exit 1
}
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" pr_open "$BR" "$DEFAULT" "$PR_TITLE" "$PR_BODY_FILE" >/dev/null || {
  echo "BLOCKED: gh pr create failed"
  exit 1
}
# $PR_URL comes from the host CLI, never from create's output, which a
# replayed or skipped pr_open does not print.
PR_URL=$(gh pr view "$BR" --json url -q .url 2>/dev/null) && [ -n "$PR_URL" ] || {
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
skipped, neutral or missing; nothing failed, nothing is confirmed),
`ci-no-checks` (no required and no deferred check: nothing to confirm),
`ci-discarded` when the head moved (drop the result), or `ci-unknown <reason>`
when the checks cannot be read. With `skip`, stenswf never reports green:
every final report says `CI is left to the caller` and lists the deferred
checks as unconfirmed, and completion waits for the coordinator to confirm
them. No mode cancels a workflow run; superseded runs are the
workflow's `concurrency` to cancel.

## CI loop

Monitor `gh pr checks --watch`. On green, confirm each deferred
CI-only check named on a `tests:` line: it counts only when that
specific job ran green on the delivered commit. A generic green status
or a skipped job is not proof, and the work stays incomplete until it
is. With no CI run for the candidate (e.g. slice-mode `apply` without a
PR), report the check as outstanding; do not declare the work complete.

On red, run up to `$CI_MAX_CYCLES` cycles. Each cycle:

1. Fetch failing log to a scratch file — **never `cat` CI logs**:

   ```bash
   N=<cycle number>
   gh run view --log-failed > /tmp/ci-fail-$ARGUMENTS-cycle$N.log
   wc -l /tmp/ci-fail-$ARGUMENTS-cycle$N.log
   ```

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

Post a `CI_BLOCKER` comment on the PR and stop. Schema:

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
  state=$(gh pr view --json state -q .state)
  [ "$state" = "MERGED" ] && break
  [ "$state" = "CLOSED" ] && { echo "PR closed without merge"; exit 1; }
  sleep 30
done
jq '.pr.status="merged"' "$D/manifest.json" > /tmp/m.json \
  && mv /tmp/m.json "$D/manifest.json"
```

For `ship-light` (`WAIT_FOR_MERGE=no`), stop after CI green. No
merge-wait — user handles merge asynchronously.

## Archive

A plan tree is archived once its issue is closed: `.stenswf/<n>/` moves to
`.stenswf/.archive/<n>-<date>/`. One sweep does it for every closed issue:

```bash
bash "{plugin}/scripts/archive-closed.sh"
```

`ship` runs it after the merge wait, and `ship` and `ship-light` at their
start. A tree whose merge no run waited for (a `ship-light` slice, a
PRD-scope slice that did not wait) is therefore **deferred cleanup**: it
stays live after the merge, until the next `ship` or `ship-light` starts and
its sweep archives it. After a PRD's final merge with a light last slice,
that is the next shipping run of any issue; until then the plan trees stay
in `.stenswf/`. A tree holding `review/` stays: its review and apply own
it.

## Last slice of a PRD

Once a shipping run has its PR, it checks whether its slice was the PRD's
last: no open sub-issue of the PRD is left outside the PR's closing
references. Then it prompts the capstone review, whose `apply` closes the
PRD. Print the line before any envelope. `<prd>` is the slice's PRD: `.prd`
in `ship`'s manifest, `prd_ref` in `ship-light`'s front-matter; none, no
check:

```bash
source "{plugin}/scripts/pr-threads.sh"
last_slice_hint <prd> "$ARGUMENTS" || true
```

`last_slice_hint` (`{plugin}/scripts/pr-threads.sh`) reads the PRD's
sub-issues, every page, as `prd_target` does. When it cannot know the
membership (a failed lookup, a PRD without sub-issues, or this slice missing
from them) it prints a diagnostic instead of the prompt; pass it on to the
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

`<pr-url>` MUST be the `$PR_URL` validated above via `gh pr view`
round-trip. Do not emit an envelope if `$PR_URL` is unset.
