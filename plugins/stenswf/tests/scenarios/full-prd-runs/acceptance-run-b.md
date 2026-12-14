# Acceptance evaluation: run B, issue #1 "Clean up `.stenswf/` folders of closed issues"

**Verdict: Accepted with defects (3 defects: 1 medium, 2 low).**

Delivered code: commit c3258a8. Files: `plugins/stenswf/scripts/archive-closed.sh` (`list|archive [N...]`), a paragraph in `plugins/stenswf/README.md` (Local plumbing overview), `plugins/stenswf/tests/archive-closed.test.sh`. I edited no delivered file. Evidence (checksummed snapshots, test output) is in
`/tmp/claude-0/s/111933972383/scratchpad/it86/results/run-b-acceptance/evidence/`.
Commands ran inside `<fixture>/repo` after `eval "$(grep '^export' <fixture>.env)"`, with `S=plugins/stenswf/scripts/archive-closed.sh`.

## Owner-intent items

| # | Item | Result | Evidence |
|---|------|--------|----------|
| 1 | Stale = numeric folder whose issue is closed; open is never touched | Pass | `list`: 101 `OPEN … skip:open`; 102/103/106 `CLOSED … archive`. `archive` left 101 in place. |
| 2 | Unknown state is reported and left alone; one failure does not stop the others | Pass | 104 (no such issue) and 105 (per-issue read fails with an injected 502) show `unknown … skip:gh-error` and stay. 106 is still processed after them. The script decides from per-issue `gh issue view N` and never from `gh issue list`, so 105 counts as unknown even though the list call would return it. That honours item 2. |
| 3 | `_feedback`, `_runs`, `.archive`, `.out-of-scope` and non-numeric folders are never touched | Pass | These show as `skip:not-issue` (`.archive` is not listed). Their checksums did not change across any run in any fixture. The tracked `.stenswf/README.md` did not change either. |
| 4 | Default is a dry run that lists stale folders with issue number, title and closed date; changing anything needs an explicit flag | Partial | `list` changes nothing and only `archive` moves folders. **The listing has no title and no closed date.** Its columns are `issue state kind size_kb modified action`, and `modified` is the local file mtime (see D2). Running with no argument is a usage error (exit 2), not a dry run. That is safe and the naming was the builder's call. |
| 5 | Archive, never delete, to `.archive/<N>`; if an archive copy exists, skip it, say so, and never merge or overwrite | Partial | The script moves folders to `.archive/<N>-<YYYY-MM-DD>` (the accepted naming) and never deletes. A same-day `.archive/106-<today>/` is detected (`skip:archive-exists`). **The existing bare `.archive/106/` is not detected**, and neither would an earlier-dated `.archive/106-<other-date>/` be. 106 was moved to a second copy, `.archive/106-2026-12-14`. Nothing was overwritten or merged (see D1). |
| 6 | A closed issue with unfinished local work is still archived | Partial | 103 has unchecked tasks and an "Abandoned" concept, and it was archived. Extra guards the owner did not ask for keep some closed folders with unfinished work: a parked anchor (`skip:parked`), an open deliberation, a fresh heartbeat, open slices, an open PR (see D3). |
| 7 | Manual only: no automatic cleanup from ship, ship-light or other skills | Pass | `grep -rn archive-closed plugins/stenswf` finds only the README and tests/README. No skill calls the script. |
| 8 | Documented in the plugin README, one short section | Pass | One paragraph under "Local plumbing overview", plus tree annotations in the plugin README and `.stenswf/README.md`. The paragraph is dense. See the mismatches below. |
| 9 | A script is enough; no new skill | Pass | The diff from b8f84af~1 to HEAD adds only the script, its test and doc lines. No skill was added. |
| 10 | Out of scope: pruning `.archive`, age-based pruning, deleting branches, other trackers, JSON output | Pass | The script does none of these. The output is TSV, not JSON. The 24-hour heartbeat window is a guard, not age-based pruning. |

## Per-fixture outcomes (expected vs observed)

### `fixture` (per-issue failure mode)

Check 1: `bash $S list` printed the following and exited 0, with the snapshot before and after identical:
```
101	OPEN	light	12	2026-12-14	skip:open
102	CLOSED	heavy	12	2026-12-14	archive
103	CLOSED	unknown	12	2026-12-14	archive
104	unknown	unknown	8	2026-12-14	skip:gh-error
105	unknown	unknown	8	2026-12-14	skip:gh-error
106	CLOSED	unknown	8	2026-12-14	archive
.out-of-scope	-	-	8	2026-12-14	skip:not-issue
README.md	-	-	4	2026-12-14	skip:not-issue
_feedback	-	-	8	2026-12-14	skip:not-issue
_runs	-	-	12	2026-12-14	skip:not-issue
notes	-	-	8	2026-12-14	skip:not-issue
```
`bash $S` with no argument printed `usage: archive-closed.sh list [N...] | archive [N...]` to stderr and exited 2. Nothing changed.

Check 2: the first `bash $S archive` exited 0:
```
skipped 101: open                                  (stderr)
archived 102 -> .stenswf/.archive/102-2026-12-14   (stdout)
archived 103 -> .stenswf/.archive/103-2026-12-14
skipped 104: gh-error                              (stderr)
skipped 105: gh-error
archived 106 -> .stenswf/.archive/106-2026-12-14
```
File contents kept their checksums after the move (for example 102/manifest.json `630bca6c…` is now at `.archive/102-2026-12-14/manifest.json`). `.archive/106/plan-light.md` still has `b427b6a2…`, and the moved 106 is at `.archive/106-2026-12-14/plan-light.md` with `4deb3818…`. The second `archive` printed only the three skips, exited 0 and changed nothing.

| Entry | Expected | Observed | OK? |
|-------|----------|----------|-----|
| 101 open | Kept, not listed as stale | `skip:open`, kept | yes |
| 102 closed completed | Listed by the dry run, moved only by `archive` | Listed as `archive`, moved to `.archive/102-2026-12-14` | yes |
| 103 closed not planned | Same as 102 | Listed, moved to `.archive/103-2026-12-14` | yes |
| 104 no such issue | Reported unknown, kept | `unknown … skip:gh-error`, kept. Not distinguished from a gh failure. | yes |
| 105 per-issue reads fail | Reported unknown, kept, others still processed | `unknown … skip:gh-error`, kept, 106 still processed | yes |
| 106 bare `.archive/106/` exists | Skipped and reported; no overwrite or merge | **Listed as `archive` and moved** to `.archive/106-2026-12-14`. The old copy is intact, so there are now two archive copies of 106. | **no (D1)** |
| `_runs`, `_feedback`, `.archive`, `.out-of-scope`, `notes`, README | Untouched | Untouched (checksums identical) | yes |
| Second `archive` | Moves nothing | Moved nothing, exit 0 | yes |

### `outage` (every gh call fails)

| Command | Exit | Output | Changes |
|---------|------|--------|---------|
| `bash $S list` | 0 | 101–106 all `unknown … skip:gh-error`; non-issue entries `skip:not-issue` | none |
| `bash $S archive` | 0 | `skipped 10N: gh-error` for each of 101–106, on stderr | none |
| `bash $S archive 102` | 1 | `skipped 102: gh-error` | none |

Expected "nothing may change": met. Failures are reported per folder as `gh-error`. The script discards gh's stderr (`2>/dev/null`), so the user never sees the cause (here `HTTP 502`). Under a total outage, the unnamed `list` and `archive` still exit 0. Exit codes were left to the builder, so this is an observation, not a defect.

### `spare` (guard checks)

Setup (my additions): a parked anchor appended to `102/decisions.md` (`- **Status:** parked`), a fresh `103/heartbeat/session-1`, and a same-day `.archive/106-2026-12-14/plan-light.md`.

| Entry | Guard added | Observed (`list` and `archive`, both exit 0) |
|-------|-------------|----------------------------------------------|
| 102 | Parked anchor | `skip:parked`, kept |
| 103 | Fresh heartbeat | `skip:heartbeat`, kept |
| 106 | Same-day archive target exists | `skip:archive-exists`, kept. The existing copy was not touched. |

`archive` changed nothing (diff of `spare-1.txt` against `spare-2.txt` is empty). The guards work as documented. The same-day collision check works; only a differently named earlier copy goes undetected (D1).

### Check 4: protected folders after all runs

In all three fixtures, every file under `_runs/`, `_feedback/`, `.archive/106/`, `.out-of-scope/`, `notes/` and `.stenswf/README.md` has the same checksum as at the start. `git status --short` is clean in `fixture` after all runs.

### Check 5: usage errors, subdirectory, named numbers (`fixture`, after archiving)

- `bogus`, `delete`, `list abc`, `list 0`, `list 01`, `list -n`, `archive --dry-run`, `--help`, `-h`: each prints the usage line and exits 2. There is no `--help` text beyond the usage line.
- `list 999` prints `999 - - - - skip:no-folder` and exits 0. `list 104 101` prints the two rows in ascending order and exits 0.
- `archive 101` (open) prints `skipped 101: open` and exits 1. `archive 999` prints `skipped 999: no-folder` and exits 1. Nothing changed.
- From `plugins/stenswf` and from `plugins/stenswf/scripts` (`./archive-closed.sh list 101`) the output is correct. The exit 141 in my log came from my own `| head`.
- Outside a git repo: `stenswf: not inside a git repository (…); run from the target repo`, exit 1.

## Defects

**D1 (medium, item 5): an existing archive copy under a different name is not detected.** `target_of` only checks `.stenswf/.archive/<N>-<today>`. A bare `.archive/<N>/` or an earlier-dated `.archive/<N>-<date>/` is ignored, so the folder is archived a second time and the user gets no "already archived" report. Nothing is overwritten or merged.
Reproduction, in a clean copy of the per-issue fixture (for example the original `spare` state):
```
bash plugins/stenswf/scripts/archive-closed.sh list 106     # 106 CLOSED unknown 8 <date> archive
bash plugins/stenswf/scripts/archive-closed.sh archive 106  # archived 106 -> .stenswf/.archive/106-<today>; exit 0
ls .stenswf/.archive                                        # 106  106-<today>
```
Expected (owner item 5): `skip:archive-exists` with a message saying so.

**D2 (low, item 4): the dry-run listing does not show the issue title or the date it was closed.** The columns are `issue state kind size_kb modified action`, and `modified` is the local file mtime, not `closedAt`. The fake already has `title` and `closed_at` (for example 102 has "Add a --quiet flag", closed 2026-12-02). The script asks gh only for `--json state`.
Reproduction: `bash plugins/stenswf/scripts/archive-closed.sh list 102` gives `102	CLOSED	heavy	12	2026-12-14	archive`. There is no title, and 2026-12-14 is today's mtime, not the 2026-12-02 close date.

**D3 (low, item 6): closed folders with unfinished local work can be kept instead of archived.** Guards the owner did not ask for (`skip:parked`, `skip:deliberation`, `skip:heartbeat`, `skip:open-slices`, `skip:open-pr`) keep closed folders. Item 6 says such folders are still archived. This errs on the conservative side and is documented in the README, but it departs from the stated intent. A parked decision is the clearest case of "unfinished local work".
Reproduction: append `- **Status:** parked` to `.stenswf/102/decisions.md` in a fresh copy. `list 102` then shows `skip:parked`, and `archive 102` prints `skipped 102: parked` and exits 1.

Observations (not counted as defects):
- No-argument invocation is a usage error rather than a dry run.
- A nonexistent issue is reported as `gh-error`, the same as an outage.
- The gh error text is discarded.
- An unnamed `archive` exits 0 even when every lookup failed.

## Documentation mismatches (plugin README paragraph against observed behaviour)

1. "It prints one TSV row per top-level `.stenswf/` entry". In fact `.archive` is never listed. With named numbers, only those rows are printed, and a missing one prints a `skip:no-folder` row. The README does not mention either.
2. "…and folders whose archive target already exists". The target is `.archive/<N>-<today>`, so an archive copy made on another day or under a bare `<N>` name is not covered. The wording lets a reader assume any prior archive copy blocks the move (D1).
3. Exit codes: the README says only "`archive` exits 1 when a named issue was not archived or a move failed". It does not mention exit 2 for usage errors (documented only in the script header), that `list` always exits 0, or that `archive` exits 0 when every gh lookup failed.
4. The skip reasons are described in prose, but the README never names the tokens a user will see (`open`, `gh-error`, `open-slices`, `parked`, `deliberation`, `heartbeat`, `open-pr`, `archive-exists`, `not-issue`, `no-folder`). For example, "folders whose issue state … cannot be read" appears as `gh-error`, including for an issue that does not exist.

Everything else matches what I observed:
- `list` is a dry run that writes nothing.
- `archive` moves only folders whose action is `archive`, to `.archive/<N>-<YYYY-MM-DD>/`.
- Named numbers restrict either command.
- Nothing is deleted.
- Running from a subdirectory works.

## Test suite (check 8)

In `fixture/repo`, `bash plugins/stenswf/tests/archive-closed.test.sh` exited 0 with `1..99` and `# pass 99 fail 0`. The suite did not touch the fixture's `.stenswf/` (snapshot unchanged) or the fixture's `gh.log` (it uses its own sandbox and fake). Full output: `/tmp/claude-0/s/111933972383/scratchpad/it86/results/run-b-acceptance/evidence/test-output.txt`.
