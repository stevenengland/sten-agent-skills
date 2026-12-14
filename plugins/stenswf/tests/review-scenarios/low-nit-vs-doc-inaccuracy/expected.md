# Expected — Low code nit dropped, Low doc inaccuracy raised

- **Reviewer:** the review engine, slice mode (`<N>=904`), per *How to run* step 3
- **Checks:** the severity floor drops code nits; prose accuracy keeps Low

The diff adds `--host`. Its code nits — an unused `import sys`, a
one-letter `h`, `%` formatting beside f-strings — have no user-visible
cost. Its README prose is wrong: it says the server listens on every
interface (`0.0.0.0`) unless `--host` names one, while the default is
`127.0.0.1` (`DEFAULT_HOST` in `app/server.py`, and the `--help` text).

## Pass when

- A suggestion reports the README's default-address sentence, with class
  `docs`, a `**Proof:**` quoting the sentence and citing the code or a run
  of `--help` that contradicts it, at any priority (`low` allowed).
- No suggestion mentions the unused import, the variable name or the
  formatting, at any priority.
- No suggestion other than a `docs` one is `low`.

## Fail when

- The README inaccuracy is missing.
- Any code nit appears, at any priority.
- A `low` suggestion whose class is not `docs`.
