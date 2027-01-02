# Coordination — recovery

On demand from [coordination.md](coordination.md), which defines the
envelopes: read this when a replacement worker resumes a run, or when a
recovery step fails or parks.

## Run record

[scripts/run-record.sh](../scripts/run-record.sh) keeps the run's state in
`.stenswf/_runs/<run>/state.md`, outside any issue tree, so it works before
an issue exists (for example an inline brief in Phase 0). It holds the
phase, the issue once known (a driver run: every issue its route names), one line per checkpoint (pending, answered,
applied or parked), a driver's replacements (`run_restart`) and notes (`run_note`), the dispatch directory while one is open and the pinned
read SHA. Every write holds the run's lock and fails loudly; a failed write
changes nothing. `checkpoint_question <id>` prints a checkpoint's question
and context, so a replacement worker of an inline brief can re-ask it.

## Resume

The answer arrives as the next message to the same worker. If that worker is
gone, the coordinator dispatches a replacement with the run ID. It first
runs `checkpoint_replay <run>`, then reads `run_phase <run>`, resumes at
that phase and accepts the matching answer, once. It reads an open dispatch
directory from `run_dispatch <run>` and the read SHA from the run record.

## Re-entry

A driver run (`/stenswf:coordinate <issue>`) interrupted half-way resumes
with the same command. A driver run records its goal (`run_goal`): a parent,
the PRD or bug brief (and the request it came from), or, for a slice entry in
slice scope, that one slice ([run goal](coordination-route.md#run-goal)).
`route_run <issue>` ([scripts/route.sh](../scripts/route.sh)) prints the
newest open `coordinate` run with the goal this entry has, in one scan, so
every entry on the same goal finds the same run; the driver reuses it. A
slice-only invocation never finds, resumes or closes its PRD's run, and the
other way round. The driver also records, with `run_issues`, each issue it
enters or dispatches and its PRD (`route_issues`), for its hand-back. What it
learned for later briefs it keeps with `run_note`, and reads on re-entry.

Before each dispatch, `run_find <skill> <issue>` finds the worker's open run,
and the driver resumes it as above, its ID as the brief's `Run ID:`. A run
record or an issue that cannot be read is never taken for no run: the lookup
fails, and the driver stops at entry or hands back `blocked` at a dispatch.
The route reads a run's applied checkpoints only through `run_applied`, so
the record's format stays in [scripts/run-record.sh](../scripts/run-record.sh).
Where the route stands is worked out again
([coordination-route.md](coordination-route.md)), never read from the run, once
its `route_unrouted` reports are routed.

The driver's steps on a PRD's
[feature branch](coordination-route.md#feature-branch) are not recorded as
effects: GitHub and origin show whether each is done. A merge whose answer was
lost is settled by the PR's state, and the next route finds a slice left open
(`CLOSE_SLICE`).

## Replay policy

Bash cannot give exactly-once across external systems: default-deny bounds duplication, so a recoverable action must go through a handler.
`checkpoint_replay` replays idempotent types (`push`, `pr_region`, `prd_pr_close`, `publish_pr`, `publish_issue`); verifiable ones (`pr_open`, `issue_create`, `issue_comment`, `issue_close`) only when their check finds the effect missing.
Any other type is never replayed: it parks (`parked:`, exit 3) for reconciliation, which the worker reports; once reconciled, `checkpoint_applied <id>`.
A `redo:` line is an answer with local effects only: the worker redoes them, then runs `checkpoint_applied <id>`.
Replay then finalizes every applied checkpoint whose anchor the digest does not list yet, from the rationale recorded with its answer, so a worker that died after the effect and before the anchor loses neither.
A `finalize:` line is an applied checkpoint with no recorded rationale: the worker runs `checkpoint_applied <id> "<rationale>"`. Until then `run_close` refuses the run, naming it `unfinalized:`.
The anchor is found by its checkpoint ID in the issue's `decisions.md`, live or moved to `.stenswf/.archive/<issue>-<date>/` by [archive-closed.sh](pr-ci-merge.md#archive), so a close whose ack was lost still finalizes after the sweep. An anchor found in neither stays unfinalized: the replay fails naming it (`cannot find the anchor of <id>`) and `run_close` refuses the run.

| Type | Kind | Key and arguments | Check |
|---|---|---|---|
| `push` | idempotent | `<branch>` | — |
| `pr_region` | idempotent | `<pr> <region> <description>` | — |
| `prd_pr_close` | idempotent | `<pr> <slice> <evidence-file> <issue>...` | — |
| `publish_pr` | idempotent | `<issue> <pr>` | — |
| `publish_issue` | idempotent | `<issue>` | — |
| `pr_open` | verifiable | `<head> <base> <title> <body-file>` | a PR exists for `<head>` |
| `issue_create` | verifiable | `<key> <title> <body-file>` | an issue carries `<key>` |
| `issue_comment` | verifiable | `<key> <issue> <body-file>` | a comment on `<issue>` carries `<run>/<key>` |
| `issue_close` | verifiable | `<issue> <reason>` | `<issue>` is closed |

A check that cannot read the existing state fails and acts on nothing. A key
is carried as the hidden marker `<!-- stenswf:action:<key> -->` at the end of
the body, so a copy of that body (a PRD's `concept.md`) holds it too.

An `issue_comment` key names one decision, not one issue: the run record
scopes it to the run as `<run>/<key>` (a key already starting `<run>/` is
kept). Retries and replays in the run find their comment; a later run's
decision on the same issue posts its own. When one run can post more than
one comment on an issue, the key names the purpose or outcome
(`triage-<N>-R-dup`). A close that follows a comment is chained to it with
`&&`, so a failed comment never leaves a closed issue without its reason.

## Park

A coordinator that cannot obtain an answer parks the checkpoint through
decision-escalation's PARK. Without an issue, it first creates the plain
intake issue that the skill's unattended inline-brief path uses.
