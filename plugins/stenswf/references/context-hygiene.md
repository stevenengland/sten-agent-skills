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
- **Never stop for a fresh session alone.** While the route has a next step, go
  on in this session: the notes, the envelope files and the harness's own
  compaction carry it. Start fresh in two cases only; the new session runs the
  same `/stenswf:coordinate <issue>` and finds the run and its notes
  ([re-entry](coordination-recovery.md#re-entry)):
  - **The harness lets you start or schedule a session yourself,** without a
    person. Do it after a slice or two or before a long pause, only while no
    worker runs and `run_settled <run>` prints no `capped` or `blocked` line (a
    new entry clears them and runs those loops again). Give it your
    environment, `STENSWF_UNATTENDED` included. Starting it is your last act:
    two drivers never run at once. Print no `HANDBACK` line and leave the run
    open.
  - **The run stops for the owner anyway:** a hand-back that leaves the run
    open, or an open question with nothing else to route. Record the question
    first, then end with one line that advises the owner to continue in a fresh
    session with the same command.
- **Do not read worker output that the route reads for you.** Pass the
  envelope file to `route_next` and act on the line it prints. Open the file
  only for what the hand-back summary takes from it.
