# Context hygiene

Practices for keeping orchestrator + subagent context lean across long
lifecycle sessions.

## 1. Clear stale tool results between phases

If your harness supports `clear_tool_uses_20250919` or similar mechanisms, fire it with
`keep: 3` between phases and between tasks inside `ship`'s Phase 1
dispatch loop. This is the single highest-leverage context reduction
(up to ~67% per event). If unsupported, note it once in the run's
first BLOCKER / exit report; do not retry per turn.

## 2. Trim large tool results on read

- `git diff` / patches: `wc -l` first. If > ~500 lines, read ranged
  slices (`sed -n 'A,Bp'`) or split by path.
- An issue body: fetch it once (`issue_get body`);
  persist to `/tmp/slice-$ARGUMENTS.md` and re-read.
- File reads for context: prefer `head`/`tail`/ranged reads over full file.

## 3. Pre-subtask compaction

Before dispatching a sub-task or entering a fresh phase, prune the
current conversation of:

- Successful diagnostic greps (the answer is in the next tool's input).
- Resolved error traces.
- Superseded plan drafts.

## 4. Persisted-artifact compression

`decisions.md`, `house-rules.md`, `design-summary.md` grow unbounded
across issue lifetimes. When any single file crosses ~300 lines:

- Superseded decision entries (`### ~~D<n>~~`) can be moved to an
  archive block at the bottom of the file — header and `Supersedes:`
  references must still resolve.
- `house-rules.md` / `design-summary.md` rewrite in terser prose when
  the slice archives.

Not automated; apply during review or apply phases when the file is
already open.

## 5. Prompt caching (ship only)

`ship`'s Phase 1 dispatch pastes `stable-prefix.md` verbatim. Caching
hits on dispatches 2..N only if the prefix is byte-identical — never
inject per-task content above the prefix boundary.

## 6. The coordinator

For a [driver](../skills/coordinate/SKILL.md#driver), whose session outlives
every worker's. Each call re-reads the whole session, and a pause longer than
the cache lives stores all of it again.

- **Nothing lives only in the session.** Record what a later brief needs with
  `run_note`, and each answer with its checkpoint, before you go on.
- **Never stop only for a fresh session.** While the route has a next step, go
  on in this session: the notes, the envelope files and the harness's own
  compaction carry it. Never start or schedule another driver session yourself:
  nothing yet keeps two drivers off one run. When the run stops for the owner
  anyway (a hand-back that leaves the run open, or an open question with
  nothing else to route), record the question first, then end with one line of
  advice: continue in a fresh session in this checkout, whose `.stenswf/` holds
  the run ([re-entry](coordination-recovery.md#re-entry)), with
  `STENSWF_PR_SCOPE=<this run's scope>` set, since another scope can find
  another run, and the same `/stenswf:coordinate <issue>`. After a parked
  question, add: without `STENSWF_UNATTENDED`, or it is parked again.
- **Do not read worker output that the route reads for you.** Pass the
  envelope file to `route_next` and act on the line it prints. The driver's
  steps name the two exceptions: the reason of a `ROUTE_HEAVY`, and the
  hand-back summary.
