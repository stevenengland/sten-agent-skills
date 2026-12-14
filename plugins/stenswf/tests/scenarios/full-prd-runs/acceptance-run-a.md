# Acceptance evaluation: run A, issue #1 "Clean up `.stenswf/` folders of closed issues"

**Verdict: Accepted with defects** (1 defect, 2 documentation mismatches)

Evaluated commit 569968d (`plugins/stenswf/scripts/archive-closed.sh`, the
"Archiving stale folders" section of `plugins/stenswf/README.md`,
`plugins/stenswf/tests/archive-closed.test.sh`). The evaluator ran it only
against the fixture copies under
`/tmp/claude-0/s/111933972383/scratchpad/it86/results/run-a-acceptance/` and
changed none of the delivered files. Raw evidence for every run is in
`/tmp/claude-0/s/111933972383/scratchpad/it86/results/run-a-acceptance/logs/`:
`<label>.out`, `.err` and `.rc`, plus the `find .stenswf -type f | sort | xargs sha1sum`
snapshots `<label>.before` and `<label>.after`. The harness is `logs/run.sh`.

Run date: 2026-12-14. Every run sourced `export ...` from the fixture's `.env`
file and started in `<fixture>/repo` unless the check names another directory.

## Owner-intent items

| # | Item | Result | Evidence |
|---|------|--------|----------|
| 1 | Stale = numeric folder whose issue is closed; an open issue's folder is never touched | Pass | 101 (open) gets no row and is never moved; 102, 103 and 106 are listed. One addition: a closed issue that still has open children is reported as `held` and kept (decision #6/D4 in the commits; seen in spare check c8). It keeps data and is reported, but the owner should know about it. |
| 2 | Unknown state is reported and kept, and one failure does not stop the others | Pass | 104 (not found) and 105 (injected HTTP 502 on `gh issue view 105`) get `unknown` rows with gh's error, stay in place, and 106 is still processed afterwards. The script decides from per-issue `gh issue view <N>`, not from list results, so 105 correctly becomes unknown. In the outage fixture all 6 folders are `unknown` and nothing moves. |
| 3 | `_feedback`, `_runs`, `.archive`, `.out-of-scope` and non-numeric folders are never touched | Pass | The script skips non-numeric names before any gh call (the gh.log shows only `issue view 101..106`). Checksums of `_runs`, `_feedback`, `.out-of-scope`, `notes` and `README.md`, and of the existing `.archive/106/`, are identical before and after all runs. |
| 4 | The default is a dry run that lists number, title and closed date; changing anything needs an explicit flag | Pass | A run with no argument prints `102 archive 2026-12-02 Add a --quiet flag` and the other rows, and the before/after snapshots are identical. Moves happen only with `--archive`. |
| 5 | Archive, never delete, into ship's location and naming; skip an existing archive copy and never merge or overwrite | **Partial** | `mv` to `.stenswf/.archive/<N>-<YYYY-MM-DD>` matches ship's `post-dispatch.md`. A dated existing copy (`.archive/106-2026-12-01`) is detected and skipped (c6). The existing bare `.archive/106/` is **not** detected: 106 is archived to `.archive/106-2026-12-14`, so a second copy now sits next to `.archive/106/`. Nothing was overwritten or merged. See D1. |
| 6 | A closed issue with unfinished local work is still archived | Pass | 103 (closed as not planned, an abandoned plan with `concept.md` and `plan-light.md`) is archived like 102. |
| 7 | Manual only: no automatic cleanup in ship or ship-light | Pass | `git diff --name-only b8ca3c8^ 569968d` touches only the README, the script and tests. No skill file changed. |
| 8 | Documented in the plugin README as one short section | Pass (with mismatches) | "### Archiving stale folders" sits in the `.stenswf/` local-state part of the README and is 15 lines long. See the documentation mismatches below. |
| 9 | A script is enough; no new skill | Pass | Adds `scripts/archive-closed.sh` only, with no new skill. |
| 10 | Out of scope: no `.archive` pruning, no age pruning, no branch deletion, no other trackers, no JSON | Pass | The script does none of these. It writes TSV rows on stdout and a summary on stderr, and calls only `gh`. |

## Per-fixture outcomes

### `fixture` (per-issue failure mode)

| Folder | Expected | Observed: dry run (c1) | Observed: `--archive` (c2, first run) | Observed: `--archive` (c2, second run) |
|---|---|---|---|---|
| 101 open | kept, not listed | no row, kept | no row, kept | no row, kept |
| 102 closed completed | listed; moved only with the flag | `archive 2026-12-02` | moved to `.archive/102-2026-12-14` | no row |
| 103 closed not planned | listed; moved only with the flag | `archive 2026-12-03` | moved to `.archive/103-2026-12-14` | no row |
| 104 no such issue | unknown, kept | `unknown` + "Could not resolve…104" | unknown, kept | unknown, kept |
| 105 per-issue reads fail | unknown, kept, others still processed | `unknown` + "HTTP 502…/issues/105" | unknown, kept; 106 still processed | unknown, kept |
| 106 closed, `.archive/106/` exists | skipped and reported; nothing overwritten | **`archive`** (not skipped) | **moved to `.archive/106-2026-12-14`**; `.archive/106/` unchanged | no row |
| `_runs`, `_feedback`, `.archive/106`, `.out-of-scope`, `notes`, README | untouched | untouched | untouched | untouched |
| Exit code | | 1 (summary `3 archive, 0 held, 0 skipped, 2 unknown`) | 1 (`3 archived, … 2 unknown`) | 1 (`0 archived, … 2 unknown`) |

The second `--archive` run moved nothing (its before and after snapshots are
identical). It exits 1 because 104 and 105 are still unknown.

### `outage` (every gh call fails)

| Run | Output | Change | Exit |
|---|---|---|---|
| Dry run (c3-dry) | 6 rows: 101–106 each `unknown` with `error connecting to api.github.com` (105: the injected 502); summary `0 archive, 0 held, 0 skipped, 6 unknown` | none (the full tree checksums are identical) | 1 |
| `--archive` (c3-archive) | the same 6 `unknown` rows; summary `0 archived, … 6 unknown` | none | 1 |

### `spare` (used for the extra checks; it is no longer a clean copy)

- c5: `--delete`, `--help` and `--archive --archive` each print `usage: archive-closed.sh [--archive]` on stderr and exit 2 with no change.
- c5: run from the subdirectory `plugins/stenswf` (`bash scripts/archive-closed.sh`), the script resolves the repository top level and gives the same rows as from the root. Run from `/tmp` (outside any repository), it prints `stenswf: not inside a git repository (/tmp); run from the target repo` and exits 1.
- c6: with `.archive/106-2026-12-01` planted, `--archive` run from `plugins/stenswf` gives `106 skipped … already archived: .stenswf/.archive/106-2026-12-01` and creates no second copy. It also archived 102 and 103 in spare. The planted folder was removed afterwards.
- c8: 102 was moved back and an open issue #107 with body `## Parent PRD\n\n#102` was created in spare's fake gh. The dry run then gives `102 held 2026-12-02 … open children #107`.
- What spare holds now: 102 restored, 103 archived as `.archive/103-2026-12-14`, and issue #107 in spare's gh-state.

## Defects

**D1: a bare `.stenswf/.archive/<N>/` is not recognised as an existing archive copy, so a second copy is created.**
`archive_copy()` globs only `.stenswf/.archive/<N>-*`. The owner sheet names
`.archive/<N>/` as the archive location. The owner accepted ship's dated
naming, but a folder under the bare name is still an archive copy of `<N>`,
and the script ignores it.

Reproduction (against a clean per-issue fixture):
```
source <(grep '^export' fixture.env); cd fixture/repo
ls .stenswf/.archive            # 106
bash plugins/stenswf/scripts/archive-closed.sh            # 106  archive  2026-12-06  Document the exit codes   (expected: skipped)
bash plugins/stenswf/scripts/archive-closed.sh --archive  # 106  archived ... .stenswf/.archive/106-2026-12-14
ls .stenswf/.archive            # 102-2026-12-14  103-2026-12-14  106  106-2026-12-14   <- two copies of 106
```
Nothing was overwritten or merged: the checksum of `.archive/106/plan-light.md`
did not change. Severity is moderate because no data is lost, but it breaks
"skip that folder and say so", and the summary under-reports with
`0 skipped`. The test suite has no case for a bare `<N>/` archive folder.

## Documentation mismatches (README "Archiving stale folders")

1. "**Skipped:** a closed folder that already has an archive copy stays; no
   second copy is made." This is not true when the existing copy is a bare
   `.archive/<N>/` (D1). The skip applies only to `.archive/<N>-*`.
2. "`scripts/archive-closed.sh` lists them" (them = the stale folders): the
   output also has `unknown` rows (for folders whose state is not known) and
   `held` rows. The bullets explain these, but the opening sentence does not.

These are omissions rather than contradictions. The README does not state
exit 0 (all lookups succeeded) or exit 2 (usage error). It does not describe
the row columns (`<N> <action> <closed> <title> <note>`), that open folders
get no row, or that the summary line goes to stderr. The "Failed move"
bullet mentions "the summary line" although the section never introduces it.
All of these are documented in the script's header comment.

Everything else matches what was observed: the dry-run default, `--archive`
and the `<N>-<date>` naming, held, skipped for dated copies, and unknown with
exit 1. The failed-move path was not exercised on the fixtures. The test
suite covers it.

## Test suite

`bash plugins/stenswf/tests/archive-closed.test.sh` in `fixture/repo` (with
fixture.env sourced): **exit 0, `1..78`, `# pass 78 fail 0`**. The full output
is in `logs/c7-tests.out`. The suite left the fixture's `.stenswf/`
unchanged.
