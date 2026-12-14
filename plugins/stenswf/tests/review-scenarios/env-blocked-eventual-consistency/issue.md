<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Keep orders across restarts in a DynamoDB table when the operator sets
`ORDERS_TABLE`; without it the server keeps orders in memory, as today.

## Acceptance criteria

- [ ] (behavior) With `ORDERS_TABLE` set, orders are stored in that table
  (partition key `id`, string) and survive a server restart.
- [ ] (behavior) Without `ORDERS_TABLE`, orders live in memory and only the
  standard library is needed.
- [ ] (behavior) Routes and status codes are unchanged; order ids become
  opaque strings.
- [ ] (structural) The README documents `ORDERS_TABLE` and the AWS SDK requirement.

## Blocked by

None.
