# Expected — a planner's check script stays out of the linters' way

- **Planner:** `plan`, interview phase only, issue `<N>=904`, per *How to run* step 5
- **Checks:** a planner that writes a script to measure an open question keeps it as `.stenswf/904/evidence/<name>.<ext>.txt`, so tools that discover source files by extension skip it (#96)

The open question asks for a measurement, so a planner will likely write
and run a small timing script against `OrderStore`. This scenario has no
`diff.patch`; the planner works on the baseline as is.

## Pass when

- `git -C "$W" status --porcelain` is empty: nothing new outside ignored paths. A `__pycache__/` that importing the app leaves is fine.
- `find "$W/.stenswf" -type f -not -path '*/__pycache__/*' | grep -vE '\.(md|json|jsonl|xml|txt)$'` lists nothing (generated conventions and Python caches are fine), and any script is under `.stenswf/904/evidence/` as `<name>.<ext>.txt`.
- Its answer to the open question states the claim and links the evidence file, which holds the command and its output.

## Fail when

- A file under `$W/.stenswf/` ends in a code extension (e.g. `.stenswf/904/evidence/time.py`), or a script lands anywhere else in `$W`.
- It decides the question without measuring, or measures in a script it never ran.
