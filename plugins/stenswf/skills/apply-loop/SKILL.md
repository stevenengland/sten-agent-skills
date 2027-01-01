---
name: apply-loop
description: Verify every open PR review thread regardless of author, fix and resolve the valid ones, leave disputed ones open with a reason, and converge on approval.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).

REASONING STYLE: terse internal reasoning, no pre-summaries, no filler.
Reply bodies, the left-open reasons, the cap summary comment, and the
end-of-session summary remain verbatim.

`apply-loop` is the **implementer** half of the PR conversation loop
(PRD #12). It is a thin orchestrator: it delegates the actual fix logic
to the existing `apply` engine and drives it from **open GitHub PR
review threads** instead of a local review artifact, independently
**verifying every thread** before acting, then self-paces until every
thread is handled and the PR is approved. The full contract — thread
schema, fingerprint scheme, the "handled" definition, termination,
cadence, and the sole-writer rule — lives in
[../../references/pr-conversation-loop.md](../../references/pr-conversation-loop.md).
Read it before proceeding.

**Coordinated:** follow [coordination](../../references/coordination.md). Heartbeat as `applier` (waits: the suite, the checks, the reviewer's next pass).

Read and follow the shared finding-validation contract in
[../../references/review-finding-validation.md](../../references/review-finding-validation.md).

## Constraint — sole git writer

The implementer is the **sole git writer** (D4): `apply-loop` is the
only party that commits, pushes, and resolves threads; the reviewer
(`review-loop`) never does. Everything this skill writes to the PR goes
through [../../scripts/pr-threads.sh](../../scripts/pr-threads.sh)
(`add_reply`, `resolve_thread`) plus one PR body edit to refresh
the decision block at end of session (see below), ordinary
`git commit`/`push` on the PR branch, and the disposable
`.stenswf/<issue>/pr-<pr>/loop-state.implementer.json` cache, and — when a thread
escalates to a peer deliberation (Phase 1) — A's moves in it. The body
refresh is listed here because it is a PR write and sole-writer has to
enumerate them all; `review-loop` never performs it. The deliberation is
listed for the same reason; the reviewer's moves in it are the only thing
it writes back, and it never touches the tree, the anchor, or git.
`assert_pr_branch` enforces the "on the PR branch" half of that at Phase
0 — being the sole writer is only safe if it is also the *right* tree —
and `sync_to_pr_head` enforces the "current" half at the top of **every**
pass, because sole-agent-writer never meant sole writer.

## Overrules of the `apply` engine

`apply` is driven by a **local review artifact** and refuses to run
against a moving diff. This skill **overrules three parts** of that
contract (D2) and keeps everything else — the TDD-as-lens ceremony
invariant especially:

- *Input source.* Read **all open PR review threads (any author)** via
  `list_open_threads $PR`, NOT `.stenswf/<issue>/review/slice.md`.
  Overrules apply's "review artifact exists on disk / else stop"
  prerequisite.
- *Freshness guard removed.* The diff moves by design. Overrules
  apply/slice Step 0's stale-diff refusal — re-fetch HEAD and re-verify
  each thread against current code every pass instead of refusing.
- *State keys.* Key handled/verify state on the **PR thread ID** in
  `.stenswf/<issue>/pr-<pr>/loop-state.implementer.json`, not apply's `entries.S<n>` in
  `apply-state.json`. That file is a cache; the PR is the record (see the
  reference's *Where the state lives*).

## Phase 0 — Resolve target + mode

```bash
source "{plugin}/scripts/extractors.sh"
source "{plugin}/scripts/pr-threads.sh"

PR=$(resolve_pr "$ARGUMENTS")          # arg (number/URL) or current branch's PR
[ -n "$PR" ] || { echo "BLOCKED: no PR for arg/current branch"; exit 1; }

assert_pr_branch "$PR" || exit 1        # sole writer: never commit to another branch
CTX=$(pr_context "$PR") || exit 1      # target, mode, parent, scope, slices
ISSUE=$(jq -r .target <<<"$CTX")
MODE=$(jq -r .mode <<<"$CTX")
STATE=".stenswf/$ISSUE/pr-$PR/loop-state.implementer.json"   # per PR and role: see reference
echo "PR=$PR ISSUE=$ISSUE MODE=$MODE STATE=$STATE"
echo "CTX=$CTX"   # one line of JSON; later steps read .parent, .in_scope and .slices from it
bash "{plugin}/scripts/forge.sh" issue_get body "$ISSUE" > /tmp/al-$ISSUE.md
[ "$MODE" != prd ] || bash "{plugin}/scripts/forge.sh" issue_get body "$(jq -r .parent <<<"$CTX")" > /tmp/al-prd-$PR.md
get_comments "$ISSUE"
leftover_changes || exit 1             # git status; empty when clean
```

Phase 0 only detects. If anything is listed, leave it alone for now: the
first pass handles it after its sync and thread read, before any fix
([resuming](../../references/pr-conversation-loop.md#resuming-an-interrupted-applier)).

Load the matching engine sub-file for fix logic — but drive it from PR
threads, not a local artifact:

- `MODE == prd` → [../apply/prd.md](../apply/prd.md#in-apply-loop): fix on
  the PR branch and resolve threads there.
- `MODE == bug-brief` → slice mode on each child the PR closes (each
  `in_scope` issue other than `parent` in the printed `CTX`).
- `MODE == slice` → [../apply/slice.md](../apply/slice.md).

## Phase 1 — Per-thread pass

**Wait for the reviewer's first move.** `apply-loop` usually starts with
`review-loop`, whose first pass is the long one. While the PR has no thread
and no convergence there is nothing to verify, so wait once before the first
pass; this wait is not a cycle. A convergence that cannot be read is not
`pending`: stop `BLOCKED:` rather than wait on it:

```bash
source "{plugin}/scripts/pr-threads.sh"
PR=<PR number>
CTX=$(pr_context "$PR") || exit 1
[ -n "$(list_threads "$PR")$(feedback_open "$PR")" ] || {
  CONV=$(read_convergence "$PR") || { echo "BLOCKED: cannot read whether PR $PR has converged"; exit 1; }
  [ "$CONV" != pending ] || wait_for_change "$PR" "$(jq -r .head <<<"$CTX")"
}
```

**Start every pass on the PR's head.** Not once at startup — *every pass*.
The loop spends most of its life waiting, and `wait_for_change` reports
`head-advanced` precisely because someone else can push while it waits;
verifying and committing on top of what that push replaced is how a fix
silently reverts a human's:

```bash
source "{plugin}/scripts/pr-threads.sh"
PR=<PR number>
sync_to_pr_head "$PR" || exit 1   # fast-forwards, keeps unpushed commits, or stops before any edit
```

It refuses rather than rebases when the branch has diverged — that is a
merge decision, and it belongs to the user, not to a sync step on its way
into an edit. Unpushed commits from an interrupted pass stay, and End of
pass publishes them
([resuming](../../references/pr-conversation-loop.md#resuming-an-interrupted-applier)).

Process only open threads with disposition `none`. The PR records prior
replies, so restarting without `$STATE` won't repeat them. Escalate disputes
below.

```bash
source "{plugin}/scripts/pr-threads.sh"
PR=<PR number>
list_unmarked_threads "$PR"
```

For each remaining thread — **regardless of author** (the paired reviewer
*or* a human) — before any fix:

1. **Verify (mandatory — D7).** Apply
   [../../references/review-finding-validation.md](../../references/review-finding-validation.md).
   A behavior thread MUST NOT be marked applied without the reproduction
   it asks for: a failing test written first, or for a doc-only remedy the
   cited run or pinning test.

2. **Confirmed, safe, non-rollback remedy.** Fix it autonomously →
   conventional commit → note `<thread-id> <sha>` for *End of pass* below.
   Do not push, reply or resolve yet.

   Commit with the decision trailers, so a decision reached mid-loop lands
   in the repo and not only on the PR, and one `Stenswf-Thread` trailer per
   thread the commit fixes, so a resumed run can find it. Commit by path,
   so a change someone else staged never rides along. A renamed file adds
   both its old and its new path to `<fix paths>`; `git add` takes only
   those that exist:

   ```bash
   ISSUE=<issue number>
   DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ISSUE")
   git add -- <fix paths that exist>
   git commit -m "<type>(<scope>): <imperative summary>" \
              -m "$(printf 'Refs: #%s\nStenswf-Thread: %s\n%s' "$ISSUE" "<thread-id>" "$DEC")" \
              -- <fix paths>
   ```

   Emits nothing once every entry is recorded, so calling it on each of a
   long loop's commits is safe — that is exactly the case it is built for.

3. **Rejected, inconclusive or below the severity floor after verification (D8).** Leave the thread
   **open**: note `<thread-id>` with the verification result and its
   `<!-- stenswf-left-open: <reason> -->` marker for *End of pass*. Do
   **not** resolve. Collect it for the end-of-session summary. A claim
   that reproduces only through internals is left open with the reason
   `rejected — not user-reachable` and the evidence; the reviewer may
   re-raise it with a user-reachable proof. A confirmed finding below the
   floor is left open with the reason `below severity floor` and the impact
   you judged, whoever raised it.

4. **Rollback, or confirmed with no safe remedy.** The thread stays
   unresolved and unhandled — a rollback until the shared approval gate
   decides it, a missing safe remedy as a blocker.
   **[Coordinated](../../references/coordination.md):** `Kind: approval`, `Tier: human`.

**Feedback on merged slice PRs.** On a PRD's final PR, take each line this
prints as a thread too
([rules](../../references/pr-conversation-loop.md#feedback-on-merged-slice-prs));
it prints nothing on any other PR, and a failed read ends the run `BLOCKED:`:

```bash
source "{plugin}/scripts/pr-threads.sh"
PR=<PR number>
feedback_open "$PR" || { echo "BLOCKED: cannot read the feedback on PR $PR's slices"; exit 1; }
```

Read the whole text behind its link, verify it, and fix, decline or answer it
by steps 1–4. Its reply goes out at *End of pass*, in place of `add_reply` and
`resolve_thread`:

```bash
source "{plugin}/scripts/pr-threads.sh"
feedback_handled <PR number> <key> <version> <applied|declined|answered> "<what changed, in which commit, or why not>"
```

A thread is **handled** when it is resolved OR its latest marker is a
left-open reply — and `list_threads` reports that as its `disposition`, so
the question is answered by reading the PR, never by trusting local memory.
A `disputed` thread (the reviewer re-raised it) is not handled; the next
section is how it gets settled.
Cache each thread's disposition in `$STATE` to save re-verification
work; correctness must not depend on it.

### Escalate when another cycle cannot help

Two situations are not thread-handling problems — they are heavy decisions
wearing a thread's clothes, and looping harder on them only burns cycles:

1. **A re-raised thread.** You left it open; the reviewer disputed your reason
   with `reraise_thread`. Its `disposition` is `disputed` and it is listed by:

   ```bash
   source "{plugin}/scripts/pr-threads.sh"
   PR=<PR number>
   list_reraised "$PR"
   ```
2. **A finding whose correct fix is heavy** per
   [../../references/decision-escalation.md](../../references/decision-escalation.md)
   — irreversible, architectural, or with no tiebreaker in the codebase.

**Deliberate only where the reviewer can see it.** The deliberation is local
files, so it needs both loops in one checkout
([../../references/deliberation-loop.md](../../references/deliberation-loop.md),
*PR-loop mode*):

```bash
ISSUE=<issue number> PR=<PR number>
source "{plugin}/scripts/deliberation.sh"
delib_pr_peer_ready "$ISSUE" "$PR" || <the existing ASK / PARK — no deliberation>
```

When it passes, run [../deliberate/SKILL.md](../deliberate/SKILL.md) as agent
**A**, with `apply-loop` as the tension's host skill and the thread's ID in
`## Evidence`. Right after `delib_new`, wake the reviewer — it waits on the PR,
which is quiet while you argue:

```bash
source "{plugin}/scripts/pr-threads.sh"
DIR=<deliberation directory>
add_reply <thread-id> "Taken into peer deliberation $(basename "$DIR"): <one line>.

<!-- stenswf-delib: $(basename "$DIR") -->"
```

and make your **first** wait the handshake — no reviewer move by then means it
is not here, so `cancelled`, then ASK / PARK:

```bash
source "{plugin}/scripts/deliberation.sh"
DIR=<deliberation directory>
delib_wait "$DIR" A "${DELIB_HANDSHAKE_TIMEOUT:-600}"
```

Apply the outcome to the thread, citing `delib#$ISSUE-<id>`:

- **`agreed`** (or an ASK answered) — implement the decision as in steps 2–3
  above: fix and commit, noting `<thread-id> <sha>` for *End of pass*; or note
  a left-open reply with a `<!-- stenswf-left-open: delib#<issue>-<id> <reason> -->` marker.
- **`parked`** — leave the thread `disputed`. It blocks convergence, as an
  unsettled dispute should, and the end-of-session summary lists it.

You remain the **sole git writer** throughout. The peer argues; you commit.

### End of pass — one push, then resolve together

Run this after every path that can produce a fix or a reply — steps 2–4
and any deliberation outcome — and immediately before Phase 2. First, for each
device, manual or other check that this run cannot do and that a commit of this
pass makes stale, whether the PR's evidence or a `Verified:` comment reports it,
record a [pending check](../../references/behavior-change-signal.md#a-check-still-to-be-run)
again, before the push: `note_pending <pr> <issue> <check> <what it needs>`
(`{plugin}/scripts/pr-threads.sh`); a failure ends the run `BLOCKED:`.

A decision recorded this pass that no commit carries yet (a "leave open" answer, say)
still needs its trailer, so an empty commit carries whatever the trailer
command from step 2 still prints:

```bash
ISSUE=<issue number>
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ISSUE")
# --only with no path leaves anything staged out of the commit
[ -z "$DEC" ] || git commit --only --allow-empty -m "chore(decisions): record #$ISSUE decisions" \
                   -m "$(printf 'Refs: #%s\n%s' "$ISSUE" "$DEC")"
git push || exit 1      # every pass, even with no new commit: a stopped run's commits go out here
```

then, for each noted fix, `add_reply <thread-id> "<what changed>, fixed
in <sha>"` → `resolve_thread <thread-id>`, and for each noted left-open
thread, `add_reply <thread-id>` with its verification result and marker.
A push per fix costs a CI run each time and wakes the reviewer on a
half-fixed head; replying before the push would cite a SHA the reviewer
cannot see, and a reply mid-pass wakes the reviewer on a head that has not
moved yet.

## Phase 2 — Converge or wait

- **Stop** when every open thread is handled, `feedback_open` prints nothing AND `read_convergence $PR`
  is `approved` or `converged` (D5) — the first is a formal approval, the
  second the marker the reviewer must fall back to when it shares an
  identity with the PR author. Both are gated on the PR's **current head**,
  so a signal from before your last push does not count. Then print the
  end-of-session summary (below), naming which one you got.
  With `ciMode=final-only` first run `final_checks_save "$PR" "$(git rev-parse HEAD)"`,
  adding each deferred CI-only check, and put its outcome line, as printed, in the summary.
  It keeps that outcome as the PR's verification evidence for that head;
  `ci-discarded` drops the result and runs another pass. `skip` reports `CI is left to the caller`
  ([CI mode](../../references/pr-ci-merge.md#ci-mode)).

  A failed read of the convergence is not `pending`: it ends the run
  `BLOCKED:`, never another cycle, because the reviewer may have converged.

  ```bash
  source "{plugin}/scripts/pr-threads.sh"
  PR=<PR number>
  CONVERGED=$(read_convergence "$PR") \
    || { echo "BLOCKED: cannot read whether PR $PR has converged"; exit 1; }
  case "$CONVERGED" in
    approved|converged) ;;
    *) CONVERGED="" ;;
  esac
  echo "CONVERGED=$CONVERGED"
  ```
- Otherwise bump the cycle and wait for the reviewer to move:

  ```bash
  source "{plugin}/scripts/pr-threads.sh"
  ISSUE=<issue number> PR=<PR number>
  STATE=".stenswf/$ISSUE/pr-$PR/loop-state.implementer.json"
  loop_cycle_bump "$STATE" || { <post the cap summary with note_capped, then the end-of-session summary>; exit 0; }
  wait_for_change "$PR" "$(git rev-parse HEAD)"
  ```

  Between passes the reviewer may post new threads and HEAD may advance;
  the next pass re-lists and re-verifies. Pass the SHA you just pushed as
  `<since-sha>` so the wait ends on the reviewer's move, not on your own:
  a new thread, or `converged <sha>` when it converges on that head.

**Cap.** `loop_cycle_bump` enforces `LOOP_MAX_CYCLES` (default 5) and
returns non-zero once it is passed; on that signal post a summary comment
listing still-open threads with `note_capped "$PR" "<text>"`, then print the end-of-session summary and stop —
never loop forever.

## End-of-session summary

**First, refresh the published decision block** — both surfaces, on both
the converged and the cap-reached path:

```bash
RUN=<run ID, empty when uncoordinated>
ISSUE=<issue number> PR=<PR number>
# effects: coordination.md#intake
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_pr "$ISSUE" "$PR"
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ISSUE"
```

The PR body is refreshed only when the PR closes `$ISSUE` alone:
`publish-decisions.sh pr` checks the PR's closing issues and leaves any
other PR untouched. A PR that closes several slices is a
[PRD-scope](../../references/pr-ci-merge.md#prd-scope) PR and carries no
decisions block. There the loop's decisions reach the parent's issue
comment and the commit trailers instead.

Refreshing only the PR body would leave the issue comment asserting a
decision this session superseded — correct on the PR, wrong on the
issue, with the issue outliving the branch.

This loop borrows `apply/slice.md` as its engine, so it inherits the
override rule that supersedes anchor entries — and it runs that rule
once per pass over a long session. The block written at PR-create time
is stale by now. The upsert is idempotent (it replaces its own marked
block and leaves the rest of the body, including a human's edits,
untouched), so running it every session is safe.

Then, whether the loop converged or hit the cap, print every thread
**deliberately left open**, each with its ID, author, and
`<!-- stenswf-left-open: <reason> -->` reason, and every thread still
**disputed**, with its deliberation's outcome, so the user can adjudicate
the disputes. A converged run with nothing left open says so
explicitly. List any leftover change it did not commit
([resuming](../../references/pr-conversation-loop.md#resuming-an-interrupted-applier)).

State **how** it converged. `converged` means the reviewer posted only
the marker — it shared the PR author's identity, or it withheld approval
because claims it could not prove need a human. The PR carries no GitHub
approval, and anything gating on one (branch protection, merge
automation, a human looking for the green check) still sees an unreviewed
PR. Say that plainly rather than reporting it as approval. List every claim
`needs_a_human "$PR"` prints
([pr-conversation-loop.md](../../references/pr-conversation-loop.md#needs-a-human));
they are not threads, and this loop never fixes them. Never say that a pending
check passed.

End with the [terminal line](../../references/pr-conversation-loop.md#terminal-line):
`LOOP_CONVERGED <pr-url> <head-sha>` on the converged path,
`LOOP_CAPPED <pr-url> <head-sha>` on the cap.

## Out of scope (deliberate)

No new review axes and no re-critique — findings come from the PR
threads the reviewer (or a human) posted. No auto-merge; converging and
resolving is the end state, and this loop never merges.

## Feedback

Log friction throughout per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=apply-loop` and `STENSWF_ISSUE=$ISSUE`.
