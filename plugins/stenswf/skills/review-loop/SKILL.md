---
name: review-loop
description: Run the review engine over a live PR's new commits, post findings as fingerprinted resolvable threads, and approve on convergence.
disable-model-invocation: true
---

REASONING STYLE: terse internal reasoning, no pre-summaries, no filler.
Thread bodies, the approval comment, and the end-of-session summary
remain verbatim.

`review-loop` is the **reviewer** half of the PR conversation loop
(PRD #12). It is a thin orchestrator: it delegates the actual critique
to the existing `review` engine and turns that engine's findings into
**resolvable GitHub PR review threads**, then self-paces the next pass
and **approves** the PR once a fresh pass has nothing more to say. The
full contract — thread schema, fingerprint scheme, termination, cadence,
sole-writer rule, and the "handled" definition — lives in
[../../references/pr-conversation-loop.md](../../references/pr-conversation-loop.md).
Read it before proceeding.

**Coordinated:** follow [coordination](../../references/coordination.md). Heartbeat as `reviewer` (waits: the review engine pass).

## Constraint — read-only against git, PR-writer only

`review` runs **plan-only** (no writes outside `.stenswf/<issue>/review/`).
This skill **overrules that contract in exactly one direction**: it MAY
post PR review threads, re-raise a left-open one, and submit a PR approval.
It gains **no** other write power — it MUST NOT edit source/test files,
`git add/commit/push`, or resolve threads. The implementer (`apply-loop`) is
the **sole git writer** (D4). Restate before loading the engine sub-file:
**reviewer is read-only against git; the only new writes are `add_thread`,
`reraise_thread`, `note_unverified` and `signal_convergence` via
[../../scripts/pr-threads.sh](../../scripts/pr-threads.sh), B's moves in a
deliberation `apply-loop` opened, the disposable
`.stenswf/<issue>/pr-<pr>/loop-state.reviewer.json` cache, the proof files
under `.stenswf/<issue>/pr-<pr>/proofs/`, and one temporary detached
worktree per pass in which the proofs run.**

**No proof, no finding.** Every finding the engine raises carries a proof
that a real user can hit it, and only Critical, High and Medium are raised
(Low for documentation only), per
[../../references/review-proof.md](../../references/review-proof.md).

## Phase 0 — Resolve target + mode

```bash
source ../../scripts/extractors.sh
source ../../scripts/pr-threads.sh

PR=$(resolve_pr "$ARGUMENTS")          # arg (number/URL) or current branch's PR
[ -n "$PR" ] || { echo "ROUTE_HEAVY: no PR for arg/current branch"; exit 1; }

CTX=$(pr_context "$PR") || exit 1      # target, mode, parent, scope, slices
ISSUE=$(jq -r .target <<<"$CTX")
MODE=$(jq -r .mode <<<"$CTX")
STATE=".stenswf/$ISSUE/pr-$PR/loop-state.reviewer.json"   # per PR and role: see reference
source ../../scripts/deliberation.sh

# GitHub refuses an approval from the PR's own author. Say so once, up
# front, rather than discovering it at the stop condition.
assert_can_approve "$PR" \
  || echo "note: this identity authored the PR — convergence will be signalled by comment"

gh issue view "$ISSUE" --json body -q .body > /tmp/slice-$ISSUE.md   # the engine's issue-body path
[ "$MODE" != prd ] || gh issue view "$(jq -r .parent <<<"$CTX")" --json body -q .body > /tmp/rl-prd-$PR.md
get_comments "$ISSUE"
```

Load the matching engine sub-file and drive its critique — but redirect
its output from local artifacts to PR threads (below). The engine's
`$ARGUMENTS` is the issue under review, never the PR:

- `MODE == prd` → [../review/prd.md](../review/prd.md#pr-scope-review-loop), scoped to this PR.
- `MODE == bug-brief` → slice mode on each child the PR closes
  (`jq -r '.parent as $p | .in_scope[] | select(. != $p)' <<<"$CTX"`),
  with that child as `$ARGUMENTS` and its body written to
  `/tmp/slice-<child>.md` as above.
- `MODE == slice` → [../review/slice.md](../review/slice.md), with `$ISSUE`
  as `$ARGUMENTS`.

## Phase 1 — Open deliberations first, then the delta pass

The implementer may have taken a disputed thread into a peer deliberation
([../../references/deliberation-loop.md](../../references/deliberation-loop.md),
*PR-loop mode*). It stops pushing while it argues, so a pass that went straight
to the delta would review a head it has already seen. Take every one it opened,
in turn, before anything else:

```bash
delib_open_for_issue "$ISSUE" apply-loop    # one directory per line
```

For each, **switch roles**: load
[../deliberate-peer/SKILL.md](../deliberate-peer/SKILL.md) with that directory as
`$ARGUMENTS` and run its loop as agent **B** until the deliberation has ended.
The argument is the work — there is nothing new to review while the implementer
waits on you. Answering as B does not relax the read-only constraint: a move is
not a git write.

Then start the pass by fetching the PR's head — the loop wakes on the
*remote* head moving, so reviewing the local working tree would review the
commit the last pass already saw:

```bash
HEAD_SHA=$(fetch_pr_head "$PR") || exit 1   # fetches the branch, prints its SHA
```

Then review only `<last-reviewed-sha>..$HEAD_SHA` (delta scope; the first
pass starts at the merge-base, so changes merged into the base stay out:
`pr_merge_base "$(jq -r .base <<<"$CTX")" "$HEAD_SHA"`). Reading fetched objects
needs no checkout, so this stays read-only against the working tree.
Run the pass's proofs in one temporary detached worktree at the reviewed
head, never in the checkout `apply-loop` writes in, and only the targeted
proof, never the full suite:

```bash
T=$(mktemp -d) && git worktree add --quiet --detach "$T" "$HEAD_SHA"
( cd "$T" && <the proof's command> )   # one per finding, same copy
git worktree remove --force "$T"
```
Cache `last_reviewed_sha` in `$STATE` — a cache, not the record: the PR is
the authority, and this pass must be correct with `$STATE` deleted.

**Thermo and deepening run on the first pass only.** The first pass — the one whose delta starts at the merge-base, so it covers the whole PR — runs the engine sub-file's thermo and deepening subagent passes as written. Every later pass skips both and writes `Thermo and deepening: skipped (run on the first pass only).` in their place: later deltas are fix-ups, and the first pass already judged the PR's structure.

Run the engine sub-file's critique over that delta, with
`DIFF_RANGE=<last-reviewed-sha>..$HEAD_SHA` set so the engine's diff inputs — its patch and its deepening trigger — read that range
instead of the index. For each finding it produces:

1. Compute `fp=$(fingerprint <path> <anchor> <message>)` — `<anchor>` is
   a stable symbol/snippet, **never a line number** (D6). A finding that
   spans several places takes its path, line and anchor from
   `cross_anchor` ([fingerprint scheme](../../references/pr-conversation-loop.md#fingerprint-scheme)).
2. Skip the finding if `fp` already appears in `list_fingerprints $PR`.
   That set spans **resolved** threads too, so a finding the implementer
   has already fixed and closed stays deduped rather than being posted
   afresh the next time the delta touches that code.
3. Otherwise post it, with its class and proof. Save the proof as
   `.stenswf/$ISSUE/pr-$PR/proofs/$fp.<ext>` and embed it in the body:
   the implementer may run in another harness, and the PR is the only
   record both sides share. `proof_details` wraps the file in a collapsed
   `<details>` block and truncates it, with a note, to stay under GitHub's
   comment limit:

   ```bash
   add_thread "$PR" <path> <line> "$fp" "<message>

   Class: <class>
   Proof: <command> → <observed output>

   $(proof_details ".stenswf/$ISSUE/pr-$PR/proofs/$fp.<ext>")"
   ```

   A finding without an executed proof (`spec`, `maintainability`,
   `docs`) puts its citations in `Proof:` and has no `<details>` block. The
   fingerprint covers the message only, never the proof: output varies from
   run to run, and the same finding must keep its fingerprint.

A claim the environment still blocks after the
[ladder](../../references/review-proof.md#when-the-environment-blocks-a-proof)
is not a finding: no thread. Log it as `env_blocked` and record it on the PR,
deduped by its fingerprint, so a later pass and a human both see it:

```bash
note_unverified "$PR" "$fp" "Unverified (environment): <claim> — needs <X>"
```

**Carry forward.** Unresolved prior threads stay open — do not repost,
do not resolve (resolving is the implementer's job).

## Phase 2 — Converge or self-schedule

**Re-raise what you still dispute.** For each thread of yours the implementer
left open — `disposition` `left-open`, with a fingerprint:

```bash
list_threads "$PR" | awk -F'\t' '$4=="left-open" && $5!=""'
```

Verify its `<!-- stenswf-left-open: <reason> -->` against your finding per
[../../references/review-finding-validation.md](../../references/review-finding-validation.md).
If the finding still holds, say why the reason fails, with evidence:

```bash
reraise_thread <node-id> <fingerprint> "<the evidence the reason misses>"
```

Do not re-raise a reason that cites a deliberation (`delib#…`) or a human
decision — that dispute was already settled by the mechanism built for it.
Otherwise a left-open thread you accept stays handled, and you say nothing.

Then read the handled state straight off the PR — column 4 of `list_threads`
is the `disposition` (`resolved` | `left-open` | `disputed` | `none`), and a
`disputed` thread is **not** handled:

```bash
UNHANDLED=$(list_threads "$PR" | awk -F'\t' '$4=="none" || $4=="disputed"' | wc -l)
```

**Never converge or exit while a deliberation is open.** Approving would bless
code whose disputed question has no answer yet, and stopping would strand the
implementer on a peer that has gone home:

```bash
[ -z "$(delib_open_for_issue "$ISSUE" apply-loop)" ] || <start the next pass now>
```

Phase 1 takes it up; the pass does not count toward the cycle cap. Every
deliberation ends — its round cap and timeouts see to that — so this cannot
loop forever.

- If this fresh delta pass produced **zero new findings** AND
  `$UNHANDLED` is 0:

  ```bash
  NEEDS=$(list_unverified "$PR" | cut -f2-)
  if [ -z "$NEEDS" ]; then
    signal_convergence "$PR" "reviewer loop: nothing more to say" "$HEAD_SHA"
  else
    signal_convergence --no-approve "$PR" "reviewer loop: nothing more to say, but not approved.

  ## Needs a human
  $(printf '%s\n' "$NEEDS" | sed 's/^/- /')" "$HEAD_SHA"
  fi
  ```

  Then stop and print the [terminal line](../../references/pr-conversation-loop.md#terminal-line)
  `LOOP_CONVERGED <pr-url> $HEAD_SHA`. That approves the PR where this identity may, and posts the
  convergence marker where GitHub forbids self-approval — the implementer
  reads either. Pass `$HEAD_SHA`, the commit this pass actually read: the
  signal is pinned to it, so if the implementer pushed while you were
  reviewing, the marker names the revision you saw rather than silently
  blessing one you did not.

  **Unverified claims withhold approval.** While the PR carries a claim
  from `note_unverified`, the loop still converges, but `--no-approve`
  posts the marker alone: `apply-loop` reads `converged` and stops, and
  the PR stays unapproved, so a person must look before merging. The
  end-of-session summary lists the claims under `Needs a human`.
  **[Coordinated](../../references/coordination.md):** `Kind: confirm`, `Tier: human`, one checkpoint
  listing the claims and saying the PR stays unapproved, opened after the
  marker and answered before `run_close`. The answer changes nothing on the
  PR: a person who confirms a gap posts it as a thread, which `apply-loop`
  verifies like any other.
- Otherwise bump the cycle and wait for the implementer to move:

  ```bash
  loop_cycle_bump "$STATE" || { <post cap summary comment, then LOOP_CAPPED>; exit 0; }
  wait_for_implementer "$PR" "$HEAD_SHA"   # head-advanced <sha> | threads-changed | timeout
  ```

  Then start the next pass. Between passes HEAD advances as the
  implementer pushes fixes — the next delta picks those up. This wait never
  ends on a convergence marker: a marker already on the PR may come from an
  earlier review of the same head, and this pass found something. You
  converge only through the zero-findings, zero-unhandled check above.

**Cap.** `loop_cycle_bump` enforces `LOOP_MAX_CYCLES` (default 5) and
returns non-zero once it is passed; on that signal post a summary comment
listing still-open threads and, under `Needs a human`, every claim
`list_unverified` prints, and stop with `LOOP_CAPPED <pr-url> <head-sha>` —
never loop forever.

## Out of scope (deliberate)

No code edits, no commits, no pushes, no thread resolution (all belong
to `apply-loop`, the sole git writer) — including while acting as the
deliberation peer, where the temptation to just fix the thing you are
arguing about is strongest. No new review axes — the critique
is exactly what `review/slice.md` / `review/prd.md` produce; this skill
only changes where the findings land and adds the loop.

## Feedback

Log friction throughout per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=review-loop` and `STENSWF_ISSUE=$ISSUE`.
