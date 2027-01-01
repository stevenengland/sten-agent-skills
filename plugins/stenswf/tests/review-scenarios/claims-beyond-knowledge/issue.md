<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Mail the customer a confirmation when an order gives an `email`, through the
mail relay the operator names with `--relay`.

## Acceptance criteria

- [ ] (behavior) With `--relay`, an order with an `email` is confirmed by
  mail; without `--relay`, or without an `email`, nothing is mailed.
- [ ] (behavior) An `email` that is no address is a `400`.
- [ ] (behavior) The server logs one line per confirmation that tells the
  operator what happened to it.
- [ ] (behavior) An order is accepted with a `201` whatever the relay answers.
- [ ] (structural) The README documents `email`, `--relay` and `--relay-port`.

## Blocked by

None.
