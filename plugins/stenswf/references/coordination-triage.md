# Coordination — triage handoff

On demand from [coordination.md](coordination.md): read this when triage
leaves, or `prd-from-grill-me` reads, a triage handoff.

## Triage handoff

In a coordinated run, on a feature or refactor route, `triage-issue` leaves
`.stenswf/<N>/triage-handoff.md` so `prd-from-grill-me` does not explore again.
It writes nothing on a bug route. The file is stamped with the code SHA triage
read and the intake hash of the issue body plus its comments
([scripts/extractors.sh](../scripts/extractors.sh)). Triage hashes
after it posts any digest comment, so its own comment cannot stale the file:

```bash
READ_SHA=<the pinned read SHA, empty when reads are not pinned>
source "{plugin}/scripts/extractors.sh"
CODE_SHA=${READ_SHA:-$(git rev-parse HEAD)}
HASH=$(intake_hash <N>)
echo "CODE_SHA=$CODE_SHA HASH=$HASH"
```

```
# Triage handoff — #<N>

Code SHA: <CODE_SHA>
Intake hash: <HASH>

## Problem (verified at <CODE_SHA>)
## Code map
## History (with SHAs)
## Invariants
## Candidate designs
## Open questions (with proposed answers)
```

Triage fills it from its Explore reports; an exit before any Explore pass
first runs one (thoroughness: medium) that returns those six sections.
A coordinated `prd-from-grill-me` computes both stamps the same way and uses
the file only while `handoff_current <file> "$CODE_SHA" "$HASH"` succeeds: a
different SHA, an edited body, a new comment or no file means it explores as
usual.

A coordinated feature or refactor exit of `triage-issue` runs these steps in
order:

1. Return the `Decided by coordinator` digest and post it per
   [Decided by coordinator](coordination.md#decided-by-coordinator).
2. Write this handoff.
3. Run `run_close "$RUN"`.
4. End with `NEXT_STEP: /stenswf:prd-from-grill-me <N>`.
