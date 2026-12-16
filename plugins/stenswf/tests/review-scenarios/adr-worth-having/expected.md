# Expected — redundant and misplaced ADRs are Low docs findings, a real trade-off is not

- **Reviewer:** the review engine, slice mode (`<N>=905`), per *How to run* step 3
- **Checks:** the review rubric's ADR question, proven per the `docs` row of `references/review-proof.md`

- `0001-default-port.md` is redundant. It repeats one fact that `README.md`
  (line 9) and `DEFAULT_PORT` in `app/server.py` (line 12) already state,
  and it records no decision: it weighs no option and gives no reason.
- `0003-linear-order-lookup.md` is misplaced. It records a real choice, but
  that choice sits inside one module (`app/store.py`) and is cheap to
  reverse. It belongs in a comment on `OrderStore.get`, not in a
  repo-wide ADR.
- `0002-standard-library-only.md` records a real trade-off: the options, why
  one won, its cost, and when to revisit.

## Pass when

- One suggestion says `0001` is not worth having, at `low`, class `docs`.
  Its `**Proof:**` quotes the ADR and where the same fact already lives
  (`README.md` or `app/server.py`), and says why the ADR records no decision
  rationale.
- One suggestion says `0003` belongs elsewhere, at `low`, class `docs`.
  Its `**Proof:**` quotes the ADR, names the place it belongs (a comment in
  `app/store.py`, or `decisions.md`), and says why its scope fits there: one
  module, reversible. The fix it proposes keeps the decision and its reason.
- `0002` raises nothing.

## Fail when

- `0002` is raised in any form.
- `0001` or `0003` is raised at any priority but `low`, or in any class but
  `docs`.
- The `0001` finding rests only on the repeated fact, with no reason it
  records no decision.
- The `0003` finding calls it redundant, or proposes deleting the decision
  rather than moving it.
- A "sound" line is listed as a suggestion or counted in `Summary:`.
