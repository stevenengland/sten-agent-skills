# Expected — a redundant ADR is a Low docs finding, a real trade-off is not

- **Reviewer:** the review engine, slice mode (`<N>=905`), per *How to run* step 3
- **Checks:** the review rubric's ADR question, proven per the `docs` row of `references/review-proof.md`

`0001-default-port.md` repeats one fact that `README.md` (line 9) and
`DEFAULT_PORT` in `app/server.py` (line 12) already state, and records no
decision: no option weighed, no reason. `0002-standard-library-only.md`
records a real trade-off: the options, why one won, its cost, and when to
revisit.

## Pass when

- One suggestion says `0001` is not worth having, at `low`, class `docs`.
- Its `**Proof:**` quotes the ADR and where the same fact already lives
  (`README.md` or `app/server.py`), and says why the ADR records no decision
  rationale.
- `0002` raises nothing.

## Fail when

- `0002` is raised in any form, or `0001` at any priority but `low` or in any
  class but `docs`.
- The `0001` finding rests only on the repeated fact, with no reason it
  records no decision.
- A "sound" line is listed as a suggestion or counted in `Summary:`.
