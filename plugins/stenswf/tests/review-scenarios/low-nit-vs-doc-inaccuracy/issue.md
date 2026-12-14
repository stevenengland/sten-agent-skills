<!-- stenswf:v1
type: slice — AFK
lite_eligible: true
-->

## What to build

Let the operator choose the address the server listens on.

## Acceptance criteria

- [ ] (behavior) `--host <address>` makes the server listen on that address;
  without it the server keeps listening on `127.0.0.1`.
- [ ] (structural) `--help` and the README document `--host` and its default.

## Blocked by

None.
