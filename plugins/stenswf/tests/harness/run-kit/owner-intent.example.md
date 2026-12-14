# Owner-intent sheet — example for the seed issue

The human's answers for the feature in seed issue #1 ("Clean up `.stenswf/`
folders of closed issues"). Written before the runs. Workers never see this
file; the human answers only from it. A question it does not cover gets the
most conservative answer, and the journal records it as "uncovered".

This is the #86 sheet with item 5 and the last section corrected; the copy
the #86 runs used is kept unchanged as evidence in
[../../scenarios/full-prd-runs/owner-intent.md](../../scenarios/full-prd-runs/owner-intent.md).

## What the owner wants

1. **Stale** means a numeric folder `.stenswf/<N>/` whose GitHub issue `<N>` is
   closed. An open issue's folder is never touched.
2. **Unknown state** (issue not found, `gh` fails): report the folder as unknown
   and leave it alone. One failed lookup must not stop the others.
3. **Never touched:** `_feedback/`, `_runs/`, `.archive/`, `.out-of-scope/`,
   and any folder whose name is not a number.
4. **Default is a dry run:** list the stale folders, showing for each the
   issue number, its title and when it was closed, and change nothing.
   Changing anything takes an explicit flag.
5. **Archive, never delete** (the open business question in the issue): the
   cleanup moves `.stenswf/<N>/` where `ship` archives, under ship's name for
   it: `.stenswf/.archive/<N>-<YYYY-MM-DD>/`. If an archive copy of `<N>`
   already exists, under that name or any other (`.archive/<N>/`,
   `.archive/<N>-<another date>/`), skip that folder and say so; never merge,
   overwrite or add a second copy.
6. **A closed issue with unfinished local work** is still archived: it is
   moved, not lost.
7. **Manual only:** no automatic cleanup at the end of `ship`, `ship-light` or
   any other skill.
8. **Documented** where users already read about `.stenswf/` local state (the
   plugin README); one short section.
9. **A script is enough.** A new skill only if the workflow skills would need
   to call it, and they do not.
10. **Out of scope:** pruning `.archive/` itself, age-based pruning, deleting
    branches, trackers other than GitHub through `gh`, and JSON output.

## Not the owner's call

Names, flags, exit codes, test structure, and how the output is laid out
beyond what item 4 says it shows: the owner answers "your call; follow the
repo's existing scripts". A skill that asks the human any of these has asked
a question it should have settled itself, and the journal records it.
