# PR conversation loop (shared contract)

The coordination contract for the paired `review-loop` (reviewer) and
`apply-loop` (implementer) skills. Both loops talk **only** through a
live GitHub PR — its review threads are the shared medium; there is no
shared orchestrator and no shared working tree (PRD #12). The one opt-in
exception is a peer deliberation, which needs both loops in one checkout —
see [When a thread cannot be settled](#when-a-thread-cannot-be-settled--deliberation).

> **Canonical plumbing.** The functions below live in
> [`../scripts/pr-threads.sh`](../scripts/pr-threads.sh), over the forge's
> operations ([`../scripts/forge.sh`](../scripts/forge.sh)). Skills source
> that file — do not duplicate the function bodies here or in any skill.

## Prerequisite — reviewer identity

**GitHub refuses an approval from the PR's own author.** Two harnesses run
by one person share one GitHub credential, so in the ordinary single-user
setup the reviewer *is* the author and an approval fails with
a 422 every time.

A separate reviewer account or bot identity is therefore the **preferred**
setup: it makes the stop signal a real approval, which is also what a
human looking at the PR expects to see. Where that is not available, the
reviewer must not simply fail — `signal_convergence` falls back to a
`<!-- stenswf-converged: <sha> -->` marker comment. Without that fallback
the reviewer's stop condition is unsatisfiable and both loops run to their
cap on every single run.

`read_convergence` prints **`approved`** (converged, with a formal
GitHub approval), **`converged`** (marker only — the PR carries no
approval, because the reviewer could not approve or
[withheld approval](#needs-a-human)) or **`pending`**. The two positive states stay
distinct on purpose: a marker satisfies *this protocol*, not branch
protection, not merge automation, and not a human scanning the PR for a
green check. A loop may stop on either; its summary must say which.
When the PR's head or comments cannot be read, `read_convergence` prints
nothing and fails, naming the read on stderr: an unread marker is not
`pending`, and a loop that took it for one would wait out a convergence it
never saw. The implementer then ends `BLOCKED:`.

**Convergence is about a revision, not about a PR.** The marker carries
the head SHA it was posted for and `read_convergence` requires it to
match the PR's current `headRefOid`. A bare marker would stay true
forever, and a GitHub approval survives new commits unless the repository
dismisses stale reviews — so without the SHA gate an implementer could
push a fix and read a signal predating it as approval of code no reviewer
has seen. The marker is posted on **both** routes, formal approval
included, so freshness has exactly one rule.

Neither loop calls `submit_approval` / `read_review_decision` directly;
they call `signal_convergence` / `read_convergence`, which pick the right
signal for the identity they have.

## Roles — sole writer

The **implementer (`apply-loop`) is the sole git writer**: it is the
only party that commits, pushes, and resolves threads. The **reviewer
(`review-loop`) is read-only against git**: it fetches, reads, posts
review threads, re-raises a left-open thread it still disputes, and submits
approvals — it never edits code, commits, pushes, or resolves a thread
(PRD #12, D4). Its proofs run in a temporary detached worktree it removes
after the pass, never in the implementer's checkout. This is what makes the two
loops safe to run in separate harnesses against the same PR.

## Where the state lives

**GitHub is authoritative.** Everything the two loops need to agree on —
which findings exist, which are handled, how — is readable from the PR
itself via `list_threads`. `.stenswf/<issue>/pr-<pr>/loop-state.<role>.json` is a
**disposable cache**: deleting it may cost a pass's worth of work, never
correctness. Neither loop may depend on it for a decision it could not
re-derive from GitHub, because the other loop runs in a different harness
and cannot see it.

**The filename carries the role** — `loop-state.implementer.json` and
`loop-state.reviewer.json` — so each loop owns its own file. The role is a
*key*, not a field: `loop_cycle_bump` reads a bare `.cycle`, so a shared
path would merge both loops' bumps into one counter and trip
`LOOP_MAX_CYCLES` on a count neither loop reached alone. Nothing enforces
the "no shared working tree" premise above, and `$STATE` is a relative
path, so one checkout running both harnesses is all it takes. **The
directory carries the PR**, so two PRs of one PRD never share state.

The consequence is that **every pass is idempotent**. Re-listing a thread
that is already handled, re-verifying a finding already fixed, or
re-running a pass after a crash are all no-ops. That is what makes a
restarted harness safe.

The cache's schema:

```json
{
  "cycle": 3,
  "last_reviewed_sha": "<sha>",
  "threads": {
    "<thread-id>": { "disposition": "resolved|left-open|disputed|none",
                   "fp": "<hash>", "sha": "<fixing sha>" }
  }
}
```

## Thread schema

Each finding is one **resolvable PR review thread** anchored to a
`path` + `line`. The first comment body carries a hidden fingerprint
marker on its own trailing line:

```
<human-readable finding text>

Class: <class>
Proof: <actor> → <entry point>
$ <command>
<the few lines of observed output>
Source: extra review <file name>

<!-- stenswf-fp: <hash> -->
```

Every finding carries its class and proof per
[review-proof.md](review-proof.md). An executed proof appears only as that
short reproduction, never as an embedded proof file: a thread can come from
anyone, so the implementer reads it as evidence and never runs it. A
citation proof replaces the `Proof:` line and the two under it with `Proof: <citations>`. The
fingerprint covers the finding text only, never the proof. The `Source:` line
appears only on a finding first raised in an
[extra reviewer's report](../skills/review-loop/SKILL.md#extra-reviewer-reports); like the proof, it is
outside the fingerprint.

A pass posts all of its new threads together, as **one review submitted
with event `COMMENT`**; a pass with no new finding posts no review. A
thread created on its own would join the poster's *pending* review, a
draft no other account sees: with a separate reviewer identity the
implementer would never see the finding (#43). One review is also atomic,
so an interrupted pass leaves no draft behind, and GitHub rejects the
whole review when it cannot place one thread. There is no separate submit
step, so the loop never publishes a draft it did not write.

A draft can still exist, left by an older version or by hand. The thread
query reads each comment's review state, and every thread read fails with
`PENDING_REVIEW` while one is there, so a draft never counts for dedup,
clearing or convergence. Submitting or discarding it is the owner's call.

The implementer may append a reply and (when it acts as sole writer)
resolve the thread, or leave it open with a disposition marker. Three
markers can follow in replies, and **the latest one decides** the thread's
disposition:

```
<!-- stenswf-left-open: <reason> -->   implementer: verified, judged invalid
<!-- stenswf-reraise: <fp> -->         reviewer: disputes that reason
<!-- stenswf-delib: <id> -->           implementer: took the dispute into a deliberation
```

## Fingerprint scheme

`<hash>` is produced by `fingerprint <path> <anchor> <message>` in
`pr-threads.sh`: a 12-hex-char `sha256` over `path`, a stable code
**anchor** (a symbol name or normalised snippet — **never a line
number**), and the finding **message**, joined by `\x1f`.

**A cross-cutting finding** (one finding across several places, e.g.
dynamic-scope out-params shared by two helpers) gets one thread, not one
per site. `cross_anchor <path>:<line>:<symbol>...` picks its site — the
first by path, then line — and its anchor: the sites' symbols, sorted,
deduplicated and joined by commas. Fingerprint that path and anchor, and
post at that site's line; the line never enters the hash. GitHub accepts a
thread only on a line the PR diff shows, so when that site is outside the
diff, post at the first site (by path, then line) that is inside it and
keep the fingerprint unchanged.

Excluding the line number is deliberate: the same finding keeps the
same fingerprint across a line-shifting diff, so a delta re-review that
re-encounters an already-posted finding **skips** it rather than
reposting (PRD #12, D6). A finding whose fingerprint is already present
on the PR is never posted twice.

The dedup set is `list_fingerprints <pr>`, which spans **every** thread
including **resolved** ones. Drawing it from the open threads alone would
forget each finding as the implementer fixed and resolved it, and a later
delta that re-encountered the same code would then post it again — a
duplicate thread for a finding already closed.

## Re-review scope — delta

Each reviewer pass reviews only `<last-reviewed-sha>..<pr-head>`, not the
whole PR. Unresolved prior findings are **carried forward** (their
threads stay open); new findings are posted only when their fingerprint
is absent from the set of fingerprints already on the PR.

**`<last-reviewed-sha>` is the newest reviewed point the PR or the cache names.**
`review_base <pr> <base-sha> <head-sha> [cached-sha]` prints `delta <sha>` or
`full <sha>`. The candidates are the SHA of each convergence marker on the PR,
the cached `last_reviewed_sha` and the PR's merge-base. A marker counts only
as the line `signal_convergence` writes: the comment's last line, exactly
`<!-- stenswf-converged: <40-hex SHA> -->`, so a quoted or abbreviated marker
never counts. A converged, specialists or unverified marker counts only in a
PR comment by the loop's own account or by an owner, member or collaborator.
Candidates that are not ancestors of the head are dropped, and
`git merge-base --independent` reduces the rest to their tips:

- **one reviewed tip** — `delta <tip>`: the pass reviews only what came after
  it. This holds in a fresh clone with no cache, because the marker is on the
  PR.
- **the merge-base is still a tip, or several tips remain** —
  `full <merge-base>`: nothing was reviewed yet, a force-push or rebase
  rewrote history, the base was merged in after the reviewed point (GitHub's
  Update branch), or no reviewed point is later than every other. The pass
  covers the whole PR; the merge-base keeps changes merged into the base out.

Every candidate is a reviewed point, so the pass never skips an unreviewed
commit. No pass reruns a specialist a
[specialists marker](#review-specialists) lists. If comments are unreadable, use the cache and merge-base alone. A push
after convergence is reviewed only once someone restarts the loop.

**`<pr-head>` is the remote head, fetched.** Both loops wake on the PR's
remote `headRefOid` moving, so a pass that then reads the local working
tree would review the commit it already reviewed — the wake-up and the
review would be looking at different repositories. `fetch_pr_head <pr>`
fetches `refs/pull/<n>/head` — the PR itself, so a fork PR works and a
same-named branch on `origin` cannot impersonate one — verifies the
fetched object against `headRefOid`, and prints that SHA. The reviewer
diffs against it without checking anything out. With `--with-base` it also
prints the PR's base from the same query, and the reviewer passes that to
`review_base`: a base that moved and was merged in while the loop waited
then gives a full pass, as a restart does, instead of passing the base's
changes off as the PR's delta.

The implementer, which does write, calls **`sync_to_pr_head <pr>` at the
start of every pass**: it fast-forwards onto the PR head, keeps local
commits that sit on top of it (see [Resuming an interrupted
applier](#resuming-an-interrupted-applier)), and refuses (rather than
rebasing) when the branch has diverged. It refuses too when the checkout is
not on the PR's head branch (`assert_pr_branch`), so it never moves another
branch onto the PR's head. Once at startup is
not enough — the loop's whole purpose is to wait, and `head-advanced` is
one of the things it waits for. Being the sole *agent* writer never meant
being the only writer.

## Resuming an interrupted applier

A usage limit, a crash or a failed push can stop `apply-loop` mid-pass.
Its next run picks up from git and the PR, never from memory. Phase 0 only
detects leftover changes (`leftover_changes`). Recovery happens in the
first pass, after `sync_to_pr_head` and a successful thread read, before
any fix. A thread read that stops with `PENDING_REVIEW` stops it too.

**Commits from the stopped run.** `sync_to_pr_head` keeps commits ahead of
the PR head, and the end-of-pass push publishes them before any reply. Their
threads still have disposition `none`, so the pass re-verifies them. Each
fix commit carries a `Stenswf-Thread: <thread-id>` trailer:

```bash
SHA=$(git log -1 --format=%H --grep="^Stenswf-Thread: <thread-id>\$" HEAD)
echo "SHA=$SHA"
```

A match is only a candidate: check the fix and its evidence at `$SHA^`
and at HEAD as the verification step would, then note `<thread-id> $SHA` as usual. With no
match, attribute the fix to a commit by its diff and evidence, or leave
the thread unresolved and report it.

**Leftover changes in the work tree.** A dirty tree alone proves no
ownership: a human may have edited, staged or added files. Before touching
a path, check what else changed in it; stop and name any file with mixed
or unclear ownership. A change that clearly belongs to an eligible thread
is that thread's fix in progress: verify and finish it through the pass's
normal steps. Leave every other change as it is, staged or not, and report
it. Never discard anything.

A [coordinated](coordination.md) run never prompts: stops and untouched
changes go in its final report.

## When a thread cannot be settled — deliberation

A left-open thread the reviewer still disputes is not a handling problem; it is
two harnesses holding opposed positions, and another cycle of reply-and-reread
moves neither. The reviewer says so **explicitly** — `reraise_thread` posts a
reply carrying `<!-- stenswf-reraise: <fp> -->` — and never by merely
commenting: a "thanks" or a human's aside is not a dispute. `list_reraised <pr>`
lists re-raised threads not yet taken up, derived from the PR rather than from
either loop's cache. It is one of the two triggers that let `apply-loop` open a
peer deliberation (the other being a fix that is *heavy* per
[decision-escalation.md](decision-escalation.md)).

The deliberation runs on local files, not on the PR — contract in
[deliberation-loop.md](deliberation-loop.md), *PR-loop mode*. That is why it is
the exception to "no shared working tree": it requires **one checkout for both
loops**, opted into with `STENSWF_DELIB_SHARED_CHECKOUT=1` and validated by
`delib_pr_peer_ready`. Without both, a dispute goes straight to ASK / PARK.

The implementer stops pushing while it argues, so it marks the thread with
`<!-- stenswf-delib: <id> -->` — which wakes the reviewer's `wait_for_implementer` —
and the reviewer then argues as the peer before it reviews anything. It **must
not `signal_convergence` while a deliberation is open**: approving would bless
code whose disputed question has no answer. Every deliberation ends — agreed,
escalated, parked or cancelled — so this never strands either loop.

## "Handled" definition

A thread is **handled** when it is either:

- **resolved** (the implementer verified the finding and fixed it, or
  it was a duplicate), or
- left **open** with a `<!-- stenswf-left-open: <reason> -->` reply as its
  latest marker (the implementer verified it and judged it invalid or out
  of scope).

A thread whose latest marker is `reraise` or `delib` is **disputed** — not
handled, so the reviewer cannot converge over it — until a deliberation, a
human, or a new left-open settles it. Every left-open and disputed thread
is listed in the end-of-session summary so the user can adjudicate. A
thread with no marker is **not** handled.

**Handled is read, not remembered.** `list_threads` computes this as a
`disposition` column (`resolved` | `left-open` | `disputed` | `none`) — no
caller re-derives it, and neither loop needs local memory to know where a thread
stands. This is why the thread query fetches replies and not just the
root comment: the left-open marker arrives as a *later* reply, so a
root-only read cannot distinguish a disputed-but-handled thread from an
ignored one, and the protocol never converges.

## Termination + `LOOP_MAX_CYCLES` + cadence

- **Reviewer stops** through `converge_or_hold` when a fresh delta
  pass yields **zero new findings** and every thread it raised is
  handled — the cross-harness "nothing more to say" signal (D5). With
  unverified claims on the PR it converges without approval; see
  [Needs a human](#needs-a-human).
- **Implementer stops** when every open thread is handled and
  `read_convergence` is `approved` **or** `converged` — both mean "for
  this head, the reviewer has nothing more to say"; the summary reports
  which one ended the run. A `read_convergence` that fails ends it
  `BLOCKED:`, never another wait.
- Both loops are bounded by **`LOOP_MAX_CYCLES` (default 5)**, enforced
  by `loop_cycle_bump <state-file>`: it increments the counter and
  **returns non-zero** once the cap is passed. The bound is an exit
  status to handle, not a rule to remember. On reaching it, post a
  summary comment listing still-open threads (`note_capped <pr> <text>`) and
  stop.
- Each loop **self-paces** within its own session — the user launches it
  once per harness (D10). It does not wrap `/loop`.

### Needs a human

A claim the reviewer could not prove because the environment lacks
something is not a finding ([review-proof.md](review-proof.md#when-the-environment-blocks-a-proof)):
it gets no thread and nothing fixes it. `note_unverified <pr> <fp> <claim>`
records it as a plain PR comment ending in
`<!-- stenswf-unverified: <fp> -->`, once while it is live.
A shipper's [pending check](behavior-change-signal.md#a-check-still-to-be-run)
is such a claim too. Its text starts
`Unverified (environment): pending check:`, and it stands in the PR's body, in the
same two lines. `list_unverified <pr>` reads both, each claim once, and prints
`<fp>\t<claim>` for each **live** one: noted, not cleared since, and its text still
present. A claim stops being live in one of three ways:

- **Proven.** A later pass that proves it posts the finding as a thread
  under the same fingerprint, and `clear_unverified <pr> <fp>` posts
  `<!-- stenswf-unverified-cleared: <fp> -->`. It clears only when a thread
  with that fingerprint exists on the PR, so a thread GitHub rejected never
  clears a claim, and a pass that finds the thread already posted retries a
  clearing an earlier pass missed. Noted again later, it is live again. It never
  clears a pending check.
- **Verified.** The check was run and passed: `check_verified <pr> <fp> <result>`
  posts the result and the same marker. For a pending check this is the only way
  besides the next.
- **Dismissed.** A human deletes the claim's comment, or its two lines in the PR's
  body.

On a PRD's final PR `needs_a_human` also lists the live claims of every slice PR
merged into its branch, naming the PR: delivering them unverified is the
owner's decision. Each is cleared where it was noted, on the slice PR.

`converge_or_hold <pr> <head-sha>` makes the reviewer's stop decision. It
reads the threads and the live claims, each retried once, and writes
nothing when a read still fails: a failed read must never pass for "no
claims", which would approve. With no unhandled thread and no live claim it
calls `signal_convergence`; with live claims it calls
`signal_convergence --no-approve`, whose marker comment lists them under a
`Needs a human` heading, and no approval is submitted, even by an identity
that could give one. `apply-loop` reads `converged`, stops, and repeats the
claims in its summary. The PR stays unapproved, so a person must look
before merging. The terminal line is still `LOOP_CONVERGED`.

### Feedback on merged slice PRs

Nobody else reads a slice PR before the driver merges it. So a PRD's
[final PR](coordination-route.md#the-final-pr) lists, in its summary, what
people wrote there: conversation comments and review texts from the slice PR's
whole life, and inline comments written or changed after it merged (the pair
handled the earlier ones as threads). Only an owner's, member's or
collaborator's text, or this account's own, is carried; a comment by anyone
else, an outside reviewer bot included, needs to be read on the slice PR.
Left out are a comment that only commands a bot (`@coderabbitai full review`)
and stenswf's own texts, known by the `<!-- stenswf… -->` marker on their last
line: whatever a worker posts on a PR must end in one. A person's text that quotes
a marker stays. Each item is work for the pair like a thread,
until it is answered on the final PR:

- `feedback_open <pr>` prints what is not answered yet, one
  `<key>\t<version>\t<line>` per line, its link in the line (when there is very
  much of it only the slice PR's number; `<key>` is the source and its ID);
  nothing on any other PR. An edited text has a new version, so it is open again.
- `feedback_handled <pr> <key> <version> <applied|declined|answered> <text>`
  posts the answer, a comment ending in
  `<!-- stenswf-feedback: <key> <version> <outcome> -->`. `<text>` says what was
  changed, in which commit, or why nothing was. The implementer's, as
  `add_reply` is.

`unhandled_count` counts an open item like an unhandled thread, so the reviewer
does not converge over it, and an answer ends its wait like a changed thread. Nobody edits the summary itself: the driver writes
it, with the answers, on its next route.

### Review specialists

Thermo, deepening, security and the review rubric run once per PR: recorded
work is skipped, uncertain work (an unread record, a pass stopped before its
marker) is retried
([decision](../../../docs/stenswf/decisions/2026-12-20-review-specialists-once.md),
[security](../../../docs/stenswf/decisions/2026-12-22-security-specialist.md)).
The pass that ran any posts, right after its findings,
`note_specialists <pr> <reviewed-sha> <line> <name>...`: a plain PR comment
whose last line is `<!-- stenswf-specialists: <40-hex SHA> <names> -->`,
`<names>` a sorted subset of `deepening rubric security thermo`, each one
that actually ran. As with the convergence marker, a quoted, abbreviated or
non-last-line marker never counts. `specialists_ran <pr>` prints the union of
the names every marker lists, and fails when the comments cannot be read.
`specialists_due <ctx> <scope>` prints what a pass runs: none once a marker
lists it; only `security` on a delta pass or the cleanup PR (new code
`apply` wrote for capstone findings), gated by `SECURE_HIT` over the whole
PR; and no thermo when `delivery.sh thermo_waits` leaves it to the capstone. A
PRD's final PR is that capstone: security, and thermo unless every slice PR
ran it (`capstone_specialists`), on the whole feature.

### Terminal line

Each loop's session ends with exactly one final line, after its summary, so
a coordinator reads the outcome without parsing prose:

```
LOOP_CONVERGED <pr-url> <head-sha>
LOOP_CAPPED <pr-url> <head-sha>
```

`LOOP_CONVERGED` follows a stop on convergence: the reviewer's
`signal_convergence`, or the implementer's `approved` / `converged`.
`<head-sha>` is the head the convergence names. `LOOP_CAPPED` follows the
cap summary comment once `loop_cycle_bump` fails; `<head-sha>` is the PR
head at that moment. `<pr-url>` is `bash "{plugin}/scripts/forge.sh" pr_get url "$PR"`.
No `NEXT_STEP` follows either line: merging is a human's call. A
[coordinated](coordination.md) loop runs `run_close "$RUN"` before either. An
exit on `BLOCKED:` ends without a terminal line.

### The wake-up

A non-converged pass ends by calling the role's wait:

```bash
source "{plugin}/scripts/pr-threads.sh"
PR=<PR number> LAST_SHA=<the head SHA the pass ended on>
wait_for_change "$PR" "$LAST_SHA" "${WAIT_TIMEOUT:-600}" "${WAIT_INTERVAL:-20}"       # implementer
# => head-advanced <sha> | converged <sha> | threads-changed | timeout
wait_for_implementer "$PR" "$LAST_SHA" "${WAIT_TIMEOUT:-600}" "${WAIT_INTERVAL:-20}"  # reviewer
# => head-advanced <sha> | threads-changed | timeout
```

It blocks on a **condition**, not a duration, and prints exactly one
short line naming what woke it. Three properties matter:

- **The reviewer does not wait for what has come already.** When nothing is
  unhandled as `wait_for_implementer` starts, the answer came after
  `converge_or_hold` counted, and it prints `threads-changed` at once.
- **It does not wake for nothing.** A fixed sleep usually returns to find
  the other side has not moved; this returns the moment HEAD advances, the
  convergence marker for `$LAST_SHA` appears, a thread appears or changes, or,
  on a PRD's final PR, its open
  [feedback](#feedback-on-merged-slice-prs) does, and only falls back to `timeout` when the PR has genuinely been
  quiet. The marker is a plain PR comment, not a thread, so it needs its
  own check; `converged` is what ends the implementer's last wait. It is
  accepted only when a successful head read in the same poll shows
  `$LAST_SHA` is still the head. The reviewer's wait never reports it: a
  marker from an earlier review of the same head must not end a pass that
  found something, so the reviewer converges only through its own check.
- **It costs one line of context per cycle.** Everything it polls stays
  inside the subprocess. A loop that re-listed the PR itself each tick
  would spend its context on unchanged data and run out of room long
  before it ran out of cycles.

Where the harness supports backgrounding a command and re-invoking on
exit (Claude Code does), run it that way; otherwise it simply blocks.
Either way the next pass starts by re-reading GitHub, so a `timeout`
return is a valid cycle, not an error.

## Functions

What the functions of `pr-threads.sh` do and print.

**List threads** — `list_threads <pr>` (all), `list_open_threads <pr>`
(unresolved only), `list_unmarked_threads <pr>` (disposition `none`),
`list_left_open_threads <pr>` (disposition `left-open`, with a
fingerprint), `list_fingerprints <pr>` (the dedup set) and
`open_thread_summary <pr>` (unresolved, with the left-open reason and no
bodies) all read the
same list. Callers use these filters instead of indexing the TSV columns.

Two things that list gets right, both of which a simpler one gets wrong:

- **It is complete.** Every thread, on every page: a truncated list would
  have the loops report convergence over threads they never saw.
- **It reads the whole of a thread.** The root comment carries the
  fingerprint; the disposition markers land in the replies, and the latest
  one counts however many replies follow it. See
  ["Handled" definition](#handled-definition).

A thread's ID is its root comment's, the same on every host.

Emitted as TSV:

```
<thread-id>\t<resolved>\t<author>\t<disposition>\t<fingerprint>\t<first-comment-body>
```

**Resolve the linked issue** — `resolve_issue <pr>` prints the one issue the
PR closes: every closing keyword counts, before `#123`, the qualified
`owner/repo#123` or the issue's URL, but only in the PR's body, never in code
or a comment, and whatever the PR's base: a PR into another
branch is about its slice too. That GitHub will close the issue is another
question: it does so only for a merge into the default branch. An issue
linked only in GitHub's sidebar does not count: add `Closes #<n>`. Zero or several matches
are **errors** — the function fails loudly rather than picking one and writing
to the wrong issue.

### PR context

`pr_context <pr>` resolves identity, scope and delivery status once, into
one JSON object both loops read:

```json
{"pr":77,"base":"<sha>","head":"<sha>","target":53,"mode":"prd","parent":53,
 "in_scope":[54,55],"slices":[{"number":54,"status":"proposed"}]}
```

- `in_scope` is the issues the PR closes. A slice's parent is its
  `prd_ref`; a PRD or bug-brief is its own parent. Several closed issues
  must share one parent, which is the target; different parents fail with
  `BLOCKED:` naming each `#issue→parent`. One closed issue is the
  target, as with `resolve_issue`.
- `STENSWF_LOOP_TARGET` (not the logging `STENSWF_ISSUE`) overrides the
  target when it names a closed issue or their parent; any other value fails
  and names the allowed set.
- `mode` is the PR's: the parent's (`prd` or `bug-brief`) when it closes
  several issues, else the closed issue's. A PR that closes a bug brief
  alone is its cleanup PR and takes `prd`. The target never changes it.
- The request a PRD came from (`request_ref`) is closed by the same PR and
  left out here. `final: true` marks the PRD's
  [final PR](coordination-route.md#the-final-pr), told by its branch.
- `slices` lists the parent's sub-issues: closed as not planned is
  `abandoned`, other closed is `delivered`, open and in scope is
  `proposed`, other open is `not-in-pr`. It is `null` when the parent has
  no sub-issues: the slices are unknown.

Both loops dispatch on `mode`: `prd` runs PRD mode scoped to the PR
([review](../skills/review/prd.md#pr-scope-review-loop),
[apply](../skills/apply/prd.md#in-apply-loop)), `bug-brief` runs slice
mode on each child the PR closes, `slice` runs slice mode.

**Guard the branch** — `assert_pr_branch <pr>` compares
`git rev-parse --abbrev-ref HEAD` against the PR's `headRefName` and
fails when they differ. The implementer calls it before any write, so a
mis-targeted session stops there instead of committing to another branch.

**List leftover changes** — `leftover_changes` is
`git status --porcelain=v1 --untracked-files=all`: empty on a clean tree,
non-zero when git cannot read it. The implementer runs it at Phase 0; see
[Resuming an interrupted applier](#resuming-an-interrupted-applier).

**Post a pass's findings** — `queue_finding <queue> <path> <line> <fp> <body>`
appends one finding to a JSON-lines file, with the
`<!-- stenswf-fp: <hash> -->` marker appended to `$body`.
`post_findings <pr> <queue>` then posts the whole queue, each fingerprint
once, as one review ([thread schema](#thread-schema)) and prints the posted
fingerprints. An empty queue posts nothing; a missing one is an error. It
fails unless the review comes back `COMMENTED` with every thread and each
fingerprint reads back from the PR.

**Signal / read convergence** — `signal_convergence [--no-approve] <pr> [body] [reviewed-sha]` and
`read_convergence <pr>` (`approved` | `converged` | `pending`, gated on
the current head SHA; non-zero with no output when a read fails). `--no-approve` posts the marker alone
([Needs a human](#needs-a-human)). These wrap the primitives below and pick
between them on identity; see
[Prerequisite — reviewer identity](#prerequisite--reviewer-identity):

- `submit_approval <pr> [body]` — preferred, needs an identity that is not
  the author;
- `read_review_decision <pr>` — a review summary, not GitHub's merge decision:
  `APPROVED`, `CHANGES_REQUESTED` or nothing, by the latest review of each
  owner, member or collaborator;
- `assert_can_approve <pr>` — 0 when this account is not the PR's author.

**Re-raise a thread** — `reraise_thread <thread-id> <fp> <body>`, the
reviewer's only reply: the body ends in `<!-- stenswf-reraise: <fp> -->`.

**Unverified claims** — `note_unverified <pr> <fp> <claim>`,
`clear_unverified <pr> <fp>`, `list_unverified <pr>`, `needs_a_human <pr>`,
`pending_check <issue> <check> <needs>`, `note_pending <pr> <issue> <check> <needs>`,
`check_verified <pr> <fp> <result>`
and `converge_or_hold <pr> <head-sha>`; see [Needs a human](#needs-a-human).

The next two are **implementer-side** (`apply-loop`) — the sole writer.
The reviewer never calls them directly.

**Reply to a thread** — `add_reply <thread-id> <body>` (keyed on the
thread ID, so it survives a moving diff). The body references the
fixing commit SHA, carries a `<!-- stenswf-left-open: <reason> -->`
marker when the finding is left open, or a `<!-- stenswf-delib: <id> -->`
marker when a dispute is taken into a deliberation. It posts nothing and
fails while this account has an unsubmitted review on the PR: the reply could
join that draft, unseen.

**Resolve a thread** — `resolve_thread <thread-id>` (after the pass's
fixes are committed and pushed **once**; the fixed threads are then
resolved together). Prints `true`.
