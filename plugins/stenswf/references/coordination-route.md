# Coordination route — what the driver does next

The rules `/stenswf:coordinate <issue>` follows between workers, run by
[scripts/route.sh](../scripts/route.sh). The envelopes are
[coordination.md](coordination.md)'s; the driver loop is
[coordinate](../skills/coordinate/SKILL.md#driver).

## Actions

`route_next <issue> [<envelope-file>]` prints one line. `<issue>` is the
issue the envelope's worker ran on, or, with no envelope, the issue to
enter. The envelope's last non-empty line is the terminal line.

- `DISPATCH <skill> <args>` — run `/stenswf:<skill> <args>` as a worker.
- `DISPATCH <skill> <args> & <skill> <args>` — steps that can start
  together: at most one shipper, first, then planners
  ([A PRD's slices](#a-prds-slices)).
- `DISPATCH review-loop+apply-loop <pr-url>` — run both loops on that PR,
  `apply-loop` as the git writer.
- `WAIT checks <pr-url>` — checks still run: wait, then route the same
  envelope again.
- `HANDBACK <kind> <url>` — stop; a reason may follow after ` — `.

Every call reads GitHub and the `.stenswf/` files of the route's issues
again; nothing is stored. So a re-run after an interruption gives the next
undone step and never repeats a done one. The PR scope is
`stenswf_config prScope` ([scripts/config.sh](../scripts/config.sh): env,
the clone's git config, the global one, then `slice`), as the driver's
[brief](../skills/coordinate/SKILL.md#brief) names it. An invalid value
gives `HANDBACK blocked`, naming it.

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
| A PRD or bug brief | [Its slices](#a-prds-slices) |
| A slice with both a lite and a heavy plan (`plan-light.md` and `manifest.json`) | `HANDBACK stopped`; after a [re-route](#re-route) applied in a driver run, the heavy plan counts |
| A slice whose PRD's slicing is unfinished | As the PRD: [no slices](#a-prds-slices) |
| A slice that has pushed, or whose blocker has not | [Its PRD's slices](#a-prds-slices); with no PRD, as `BLOCKED: blocked by #<n>` below |
| An unresolved HITL slice without a plan | `HANDBACK blocked`: only the owner can resolve it |
| Any other slice | Its next step: `plan-light` or `plan` by `lite_eligible`, then the shipper its plan names (`ship-light` or `ship`). A plan whose planner's run is still open (`run_find`) is a draft, its plan review maybe not run: that planner resumes. In slice scope, a slice with its own open PR has pushed: that PR's loop pair, or its checks once converged |
| Any other type | `HANDBACK stopped`, naming it |

A slice has pushed once the PRD's open PR closes it, or it is closed as
completed: the rule `blockers_unmet` applies
([pr-threads.sh](../scripts/pr-threads.sh)).

## A PRD's slices

A PRD's or bug brief's slices are its sub-issues and the slices its manifest
lists. In PRD scope they ship into its one PR:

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
- **The loop pair, once:** after the last slice has pushed,
  `DISPATCH review-loop+apply-loop <pr-url>` on the PRD's PR. Once the pair
  has converged on the PR's head, the [checks](#checks) decide.
- The capstone `review` / `apply` is never routed: the PR's closing
  references close the PRD.

With `STENSWF_PR_SCOPE` set to `slice` by the owner, a PRD with several
slices gives `HANDBACK stopped`: the driver ships a PRD in one PR.

## Unattended

With `STENSWF_UNATTENDED` set when the owner starts the driver, a human-tier
checkpoint is parked rather than asked. Write
[PARK step 1](decision-escalation.md#park--heavy-decision-no-answer-obtainable)'s
comment to a file and post it on the checkpoint's issue, keyed by its ID:

```bash
bash ../visual-pr/scripts/pr-body.sh check park <comment-file> \
  && bash ../../scripts/run-record.sh run_effect "$RUN" issue_comment "park-<checkpoint-id>" <issue> <comment-file>
```

The check refuses a comment over the write-up cap, or one without its
`Decision:` line, before anything is posted
([PR body budget](pr-ci-merge.md#pr-body-budget)); shorten it and post again.

The worker's pending anchor is step 2; its run stays open for the answer.
Then route that issue again, with no envelope. While the checkpoint is
pending, its issue and every slice blocked by it, directly or transitively,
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

| Terminal line | Action |
|---|---|
| `NEXT_STEP` naming `<skill> <args>` | `DISPATCH <skill> <args>`. A planner (`plan`, `plan-light`) of a slice with a PRD, as slicing ends: [its PRD's slices](#a-prds-slices), as at entry. `review-loop` dispatches the pair, held in PRD scope while a slice of the PRD has not pushed: [its slices](#a-prds-slices) instead |
| `LOOP_CONVERGED <pr-url> <sha>` | The [checks](#checks) at `<sha>` decide |
| `LOOP_CAPPED <pr-url> <sha>` | `HANDBACK capped <pr-url>`; a re-run after `capped` starts a fresh pair |
| `CI_BLOCKER <pr-url>` | `HANDBACK blocked <pr-url>` |
| `ROUTE_HEAVY: <reason>` | `DISPATCH plan <N>` after the [re-route](#re-route) confirmation; an unresolved HITL slice, or a HITL status that cannot be read or validated, gives `HANDBACK blocked` |
| `BLOCKED: blocked by #<n>` | In PRD scope, #n's entry action when #n is a slice of the same PRD and can start; once #n has pushed, its shipper's review is held and the blocked slice retried ([A PRD's slices](#a-prds-slices)). Otherwise, and always in slice scope (#n is met only once closed as completed), `HANDBACK blocked`, naming #n and what must happen before the slice is retried |
| `BLOCKED: <reason>` | `HANDBACK blocked`, with the reason |
| `PARKED: <decision>` | `HANDBACK parked`, with the decision |
| Anything else (`ABORT_NOT_SLICE`, a bare `READY`, no line) | `HANDBACK stopped`, quoting it |

## Checks

After `LOOP_CONVERGED <pr-url> <sha>`, by
[CI mode](pr-ci-merge.md#ci-mode). The checks are read once by
`ci_snapshot` ([scripts/pr-threads.sh](../scripts/pr-threads.sh)), which
`final_checks` shares, between two head reads that must both name `<sha>`.

- `skip`: CI is not read. `HANDBACK merge` says CI is left to the caller.
- A head past `<sha>`, before or during the read: the pair runs again.
- A read that fails or a malformed check list: `HANDBACK blocked`.
- Any check failed or cancelled: `HANDBACK blocked`, naming them.
- Any check pending: `WAIT checks <pr-url>`.
- A required check not successful (skipped, neutral): `HANDBACK blocked`.
- `final-only`: the envelope must also carry `apply-loop`'s `final_checks`
  line for `<sha>`, `ci-green` or `ci-no-checks`; any other, or none, gives
  `HANDBACK blocked`, quoting it. Re-entry has no envelope, so the reason
  says a re-run gives the same hand-back until a new head lands.
- Otherwise, the [merge check](#merge-check) decides. With no checks at
  all, its `HANDBACK merge` says `no checks reported at <sha>`.

## Merge check

Before any `HANDBACK merge`, also with `skip`, the route reads the PR's
`mergeable` and head once (`gh pr view --json headRefOid,mergeable,...`).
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

The route never merges the base in itself: reconciling two lines of history
is a merge decision, and it belongs to the owner, as `sync_to_pr_head`
refuses to rebase
([apply-loop](../skills/apply-loop/SKILL.md)).

## Re-route

Before it dispatches `plan` after a `ROUTE_HEAVY`, the driver records the
re-route in its own run as a confirmation it answers itself (`Kind: confirm`,
`Tier: coordinator`;
[Decided by coordinator](coordination.md#decided-by-coordinator)):

```bash
C=$(bash ../../scripts/run-record.sh checkpoint_open "$RUN" "Re-route #<N> to plan and ship
<the ROUTE_HEAVY reason>" <N>)
bash ../../scripts/run-record.sh checkpoint_answer "$C" "plan and ship" "Coordinator: <why a full re-plan fits>"
bash ../../scripts/run-record.sh checkpoint_applied "$C"
```

## Friction report

Only the `HANDBACK merge` and `HANDBACK capped` summaries end with this
report; after any other hand-back the entries wait in the log, under the
trace.

```bash
if E=$(bash ../../scripts/log-issue.sh --trace "$RUN"); then OK=true; else OK=false; fi
printf '%s\n' "$E" | jq -Rrn --argjson ok "$OK" '[inputs | fromjson? | objects] |
  (if $ok then empty else "INCOMPLETE: a day log could not be read; this report is partial." end),
  (if length == 0 then (if $ok then "No friction logged." else empty end) else
    (group_by(.category)[] | "\(.[0].category): \(length)"),
    (group_by([.category, .skill, .issue, .summary])[]
      | .[0] as $e | ([.[].evidence // "" | select(. != "")][0] // "") as $ev
      | "- \($e.category) — \($e.skill)\(if $e.issue then " #\($e.issue)" else "" end): \($e.summary)"
        + (if $ev != "" then " (\($ev))" else "" end)
        + (if length > 1 then " ×\(length)" else "" end))
  end)'
echo "Log: .stenswf/_feedback/ (log-issue.sh --trace $RUN)"
```
