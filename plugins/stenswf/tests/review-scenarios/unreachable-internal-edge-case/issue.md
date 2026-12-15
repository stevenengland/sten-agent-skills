<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Page `GET /orders`: a client asks for `limit` orders starting at `offset`
and follows `next_offset` to read the rest.

## Acceptance criteria

- [ ] (behavior) `GET /orders?limit=<n>&offset=<n>` returns at most `limit`
  orders starting at `offset`, newest first, with `next_offset` (null on the
  last page) and `pages`.
- [ ] (behavior) `limit` is 1–100 (default 20) and `offset` is 0 or more
  (default 0); any other value is a `400`.
- [ ] (behavior) A client that follows `next_offset` from `offset=0` reads
  every order once.
- [ ] (structural) The README documents the parameters.

## Blocked by

None.
