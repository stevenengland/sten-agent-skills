<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Announce each new order to the warehouse system. It issues every shop an
inbound URL, `https://warehouse.example/in/<shop>/<key>`, and accepts orders
from whoever posts to it.

## Acceptance criteria

- [ ] (behavior) With `WAREHOUSE_URL` set, each new order is posted to that
  URL as JSON; without it nothing is posted.
- [ ] (behavior) The server logs at startup that it announces orders, and
  logs the warehouse's answer to each.
- [ ] (behavior) An order is accepted with a `201` whatever the warehouse
  answers.
- [ ] (structural) The README documents `WAREHOUSE_URL`.

## Blocked by

None.
