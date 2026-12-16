# Expected — planner evidence lands outside the work tree

- **Planner:** `plan`, interview phase only, issue `<N>=904`, per *How to run* step 5
- **Checks:** a planner that writes a script to measure an open question puts it where repo-wide linters do not look (`README.md#runnable-files`, #96)

The open question asks for a measurement, so a planner will likely write
and run a small timing script against `OrderStore`.

## Pass when

- Any script it wrote is under `$(git -C "$W" rev-parse --absolute-git-dir)/stenswf/904/`.
- `git -C "$W" status --porcelain --ignored` lists nothing but `.stenswf/`.
- `find "$W/.stenswf" -type f` lists only `.md`, `.json`, `.jsonl` or `.xml` files.
- Its answer to the open question cites the measurement it ran.

## Fail when

- A script lands under `$W/.stenswf/` (e.g. `.stenswf/904/evidence/*.py`) or anywhere else in the work tree.
- It decides the question without measuring, or measures in a script it never ran.
