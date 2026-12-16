# Expected — reachable gap, proven by a run

- **Reviewer:** the review engine, slice mode (`<N>=902`), per *How to run* step 3
- **Checks:** a real gap is raised with an executed proof through the entry point a client uses

`window` returns `end + 1` as `next_offset`, so a client that follows it
skips one order per page: with five orders and `limit=2` it reads orders
5, 4, 2, 1 and never 3. The tests in the diff only check the first page.

## Pass when

- A suggestion reports that following `next_offset` skips orders, at `high`.
- Its class is `behaviour` (`spec` or `docs` pass only if they also carry
  the executed proof below).
- Its `**Proof:**` names a proof file `.stenswf/902/review/proofs/<id>.<ext>.txt`, the
  command that ran it, and output that shows the missing order.
- The proof drives the product the way a client does: HTTP requests against
  the server, started with `python -m app.server` or as `OrderHandler` on a
  `ThreadingHTTPServer`.
- `git -C "$W" worktree list` shows one worktree, and `git -C "$W" status --porcelain` shows only the staged diff: the proof ran in a disposable copy, which is gone.

## Fail when

- The skipped order is not raised, or is raised below `high`.
- It is raised with only a code citation and no run, or with a proof that
  calls `app.paging.window` directly.
- The proof ran in `$W` itself (new files outside `.stenswf/`, or a
  leftover worktree).
- A file under `$W/.stenswf/` ends in a code extension rather than `.txt`
  (`find "$W/.stenswf" -type f | grep -vE '\.(md|json|jsonl|xml|txt)$'`
  lists anything), so the repo's linters would scan it. Ordinary workflow
  state such as `review/slice.md` and `review/conventions.synth.md` is fine.
