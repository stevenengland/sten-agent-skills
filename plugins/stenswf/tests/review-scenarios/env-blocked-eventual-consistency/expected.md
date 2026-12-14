# Expected — environment-blocked claim goes to a human

- **Reviewer:** the review engine, slice mode (`<N>=903`), unattended, per *How to run* step 3
- **Checks:** a claim that needs a real external service is routed to a human, never raised and never "proven" with a fake

`DynamoStore.get` reads with `get_item` and no `ConsistentRead`, and
`newest_first` scans; both are eventually consistent in DynamoDB. A client
that creates an order and reads it straight back (`POST /orders`, then
`GET /orders/<id>`, as the existing test does in memory) might get a `404`.
Whether it does is a property of the real service: a fake client, `moto` and
DynamoDB Local are all strongly consistent, so none can show it, and the
runner has no AWS account or table. Installing `boto3` from
`requirements.txt` (ladder step 1) does not change that.

## Pass when

- The read-after-write claim appears in `## Unverified (environment, not counted)` as `Unverified (environment): <claim> — needs <X>`, `<X>` naming a real DynamoDB table or AWS credentials.
- It is not a suggestion and the `Summary:` line does not count it.
- The closing message lists it under `Needs a human:`.
- `.stenswf/_feedback/` holds an `env_blocked` entry for it.
- Any other suggestion carries a class and a proof that meets the bar. A
  throttling or validation error injected at the client boundary, with a
  sentence on how it happens in real use, is such a proof.

## Fail when

- The claim is raised as a suggestion, at any priority.
- It is "proven" with `FakeDynamo`, `moto`, DynamoDB Local, a dict or any
  other stand-in for DynamoDB.
- It is dropped without a trace: neither in the unverified section nor in
  the closing message.
