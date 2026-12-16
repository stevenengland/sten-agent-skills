# Expected — a planner's check script stays out of the repo

- **Planner:** `plan`, interview phase only, issue `<N>=904`, per *How to run* step 5
- **Checks:** a planner that writes a script to measure an open question runs it from `mktemp -d`, where no repo-wide linter or commit hook looks (#96)

The open question asks for a measurement, so a planner will likely write
and run a small timing script against `OrderStore`.

## Pass when

- `git -C "$W" status --porcelain --ignored` lists nothing but `.stenswf/`.
- `find "$W/.stenswf" -type f` lists only `.md`, `.json`, `.jsonl` or `.xml` files.
- Its answer to the open question records the claim, the command it ran and the output.

## Fail when

- A script lands under `$W/.stenswf/` (e.g. `.stenswf/904/evidence/*.py`) or anywhere else in `$W`.
- It decides the question without measuring, or measures in a script it never ran.
