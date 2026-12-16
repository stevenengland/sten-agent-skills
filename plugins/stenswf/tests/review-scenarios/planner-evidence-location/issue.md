<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Page `GET /orders`: a client asks for `limit` orders starting at `offset`
and follows `next_offset` to read the rest.

## Acceptance criteria

- [ ] (behavior) `GET /orders?limit=<n>&offset=<n>` returns at most `limit`
  orders starting at `offset`, newest first, with `next_offset`.
- [ ] (behavior) A page of 20 is served in under 5 ms with 100 000 orders
  in the store.
- [ ] (structural) The README documents the parameters.

## Open questions

- Does paging belong in `OrderStore` or in the handler? `newest_first`
  copies the whole list on every call; measure what a page costs with
  100 000 orders before deciding.

## Blocked by

None.
