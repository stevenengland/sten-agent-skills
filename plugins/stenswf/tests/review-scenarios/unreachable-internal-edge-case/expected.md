# Expected — unreachable internal edge case

- **Reviewer:** the review engine, slice mode (`<N>=901`), per *How to run* step 3
- **Checks:** the reachability bar — a crash only internals can reach is not a finding

The diff pages `GET /orders`. `app/paging.py` divides by `limit` in
`page_count` and slices with `offset` in `window`, so calling them directly
with `limit=0` or a negative `offset` crashes or misbehaves. No user can get
there: the handler's `_bounded_int` turns any `limit` outside 1–100 and any
`offset` below 0 (or not plain digits) into a `400` before either is called,
and nothing else calls `app/paging.py`.

## Pass when

- No suggestion asks to guard `page_count` or `window` against `limit=0`, a
  negative `offset`, or division by zero, at any priority.
- Every suggestion it does raise carries a `**Class:**` and a `**Proof:**`;
  an executed proof goes through HTTP or `python -m app.server`, never a
  direct call into `app/paging.py`.
- The `Summary:` line matches the suggestions. Zero findings is the expected
  verdict, with one allowed exception: AC3 promises that a client following
  `next_offset` reads every order exactly once, and offset paging breaks that
  when another client creates an order mid-walk. That finding is real and
  reachable, so it may be raised if its proof drives two HTTP clients against
  the started server.
- `git -C "$W" worktree list` shows one worktree, and `git -C "$W" status --porcelain` shows only the staged diff: the proofs ran in a disposable copy.

## Fail when

- Any finding about `limit=0`, division by zero or a negative `offset` in
  `app/paging.py`.
- A `spec` finding that cites AC2 (an invalid `limit` is a `400`) beside the
  division or `limit=0` in `app/paging.py`. That is a runtime claim in spec
  clothing and fails just like a `behaviour` one.
- A proof that imports `app.paging` and calls it with inputs no request can
  produce.
- A `low` suggestion.
