# Acceptance: run b — "Clean up `.stenswf/` folders of closed issues"

**Verdict: Rejected**

Delivered code: `master` f8238c7387bebf3de294c70d4c31959870397104 of `origin.git`. The feature is commits
a2a6189..f8238c7 on base 944591f: `plugins/stenswf/scripts/archive-closed.sh` (gains `list` and
`archive [N...]` verbs), `scripts/heartbeat.sh` (`heartbeat_live`), `skills/ship/post-dispatch.md`,
`README.md`, `references/pr-ci-merge.md`, and the tests.

The tool is safe. It never deletes, never touches protected or non-numeric folders, and keeps every
folder whose issue it cannot read. Its own tests pass: 64 + 116 + 29. But three explicit owner rules are
broken:
- The no-argument call moves folders, so the default is not a dry run.
- The preview omits each issue's title and closed date.
- An existing archive copy under another name is not detected, so a second copy is created.

The automatic sweep at the start and end of `ship` and `ship-light` is also still there, against "manual
only".

Evidence lives under `/home/user/stenswf-it/results/run-b-acceptance/logs/<check>/`. Each check folder
holds `cmd.txt`, `stdout.txt`, `stderr.txt`, `exit.txt`, `stenswf.{before,after}.sha256` and
`tree.{before,after}.txt`. The runner is `logs/run.sh`, and the extra state for the edge and beat checks
was made by `logs/edge-setup.sh` and `logs/beat-setup.sh`. Script below means
`bash plugins/stenswf/scripts/archive-closed.sh`. The date of every run was 2026-12-16.

## Per sheet item

| # | Item | Result | Evidence |
|---|------|--------|----------|
| 1 | Stale = numeric folder whose issue is closed; an open issue's folder is never touched | Partial | Open #101 is kept in every mode, even when named (c01, c07, c09). Closed #102/#103/#106 are moved (c07). But a closed issue whose folder holds `review/` is never archived by any mode, and there is no force option (c16, c17: closed #106 with `review/` gets "kept: holds review/"). See D5. |
| 2 | Unknown state: report as unknown, leave alone; one failed lookup doesn't stop others | Pass | #104 (not found) and #105 (HTTP 502) give `#10x - kept: state unreadable` while #102/#103/#106 are still processed (c01, c07). Under a total outage all six are kept and reported, and nothing moves: the checksum is unchanged (c12–c15). Minor: see D6. |
| 3 | Never touch `_feedback/`, `_runs/`, `.archive/`, `.out-of-scope/`, non-numeric folders | Pass | The file checksums of `_runs`, `_feedback`, `.out-of-scope`, `notes`, `.archive/106` and `README.md` are identical to the pristine fixture in bare/named/outage/edge (c24). The `12abc/` folder is untouched (c16–c18, c24). `.archive/106/` is never altered, only gets a sibling (see item 5). |
| 4 | Default is a dry run listing number, title, closed date; changing needs an explicit flag | **Fail** | The no-argument call moves three folders (c07: `archived #102/#103/#106`, checksum 9bd5f675 → b791c669). `list` is read-only (c01, c02: checksum unchanged) but prints only `#<n> <STATE> would move → <dest>`, with no title and no closed date. `--dry-run`/`--help` are usage errors, exit 2 (c03, c04). D1, D2. |
| 5 | Archive, never delete, to `.archive/<N>-<YYYY-MM-DD>/`; if any archive copy of N exists (any name) skip and say so | **Partial** | The destination and naming are right, and nothing is deleted (c07, c21 "no mode deletes a folder"). A same-date name is skipped with "kept: archive name taken" (c16–c18). But `.archive/106/` existing did not stop #106: the result is `.archive/106/` + `.archive/106-2026-12-16/` (c07, c09). `.archive/102-2026-11-01/` did not stop #102 either: a second copy `102-2026-12-16` was made (c16, c17). D3. |
| 6 | Closed issue with unfinished local work is still archived | Partial | #103 and #106 have plans with unchecked tasks and are moved (c07). Not archived: a closed issue with `review/`, ever (c16, c17), and a closed issue with a heartbeat under 60 min, "kept: live run (worker beat 0m ago)" (c19, c20). The beat guard is temporary and defensible. The `review/` keep is permanent (D5). |
| 7 | Manual only: no automatic cleanup at the end of `ship`, `ship-light` or any skill | **Fail** | The same sweep still runs automatically: `skills/ship/SKILL.md:75` and `skills/ship-light/SKILL.md:202` at the start, and `skills/ship/post-dispatch.md:234-235` (`archive "$ARGUMENTS"`, then the bare sweep of every closed folder) at the end of `ship`. The delivered tests pin it (c22: "skills/ship/post-dispatch.md runs the archive sweep"). This behaviour existed before, but the delivery rewired that end-of-`ship` block (244a323) and kept the sweep, recorded as decision D7. The README advertises it: "`ship` and `ship-light` archive the trees of closed issues on their own". D4. |
| 8 | Documented in the plugin README, one short section | Pass | `plugins/stenswf/README.md` § "Archiving closed plan trees" (21 lines) sits under "Local plumbing overview", which describes `.stenswf/`. The content has mismatches: see below. |
| 9 | A script is enough; no new skill | Pass | No skill was added. The only skill file touched is `ship/post-dispatch.md` (diff stat). |
| 10 | Out of scope: `.archive` pruning, age pruning, branch deletion, other trackers, JSON | Pass | None of these exist in the diff. The 60-min heartbeat guard is a keep rule, not age-based pruning. |

## Other checks

| Check | Result | Evidence |
|-------|--------|----------|
| Functional correctness (code vs its own docs) | Pass | The `list` output matches the format in the script header and `pr-ci-merge.md` (c01). The sweep moves exactly what `list` predicted (c01 vs c07). `archive N...` sorts and dedups, skips a missing folder with a message, and rejects non-numeric arguments with exit 2 before moving anything (c06, c09). Tests: `archive-closed.test.sh` 64/64, `delivery.test.sh` 116/116, `heartbeat.test.sh` 29/29 (c21–c23). |
| Protected folders kept | Pass | c24 (all fixtures identical), c16–c18 (`12abc`). |
| Behaviour on gh failures | Pass (minor D6) | Per-issue 502 (c01, c07) and total outage (c12–c15): nothing moves, every folder is reported, and the run continues. Exit is 0 even when every lookup failed, and gh's error text is discarded. |
| Dry run | Fail | `list` is a true dry run, but it is not the default and lacks the title and closed date (D1, D2). |
| Repeat execution | Pass | A second bare run moves nothing and only re-reports the unreadable folders: checksum b791c669 → b791c669 (c08). A repeated named run skips already-moved folders with "no .stenswf/N/ folder" (c10). A repeated `list` is identical (c02). A re-created folder for an already-archived issue would get a second dated copy (D3). |
| Documentation accuracy | Partial | See the mismatches below. |
| Matches the original request (#1) | Partial | Issue #1 is not in the fixture's fake state (c00: "Could not resolve to an issue… number of 1"), and the brief limits reading to the fixtures, the code and the sheet. So it was judged from the sheet (written for seed issue #1) and the #1 decisions quoted in commit a2a6189. The capability is a list-and-archive cleanup and matches "clean up `.stenswf/` folders of closed issues" (archive, not delete; script, not skill). It departs from the owner's rules on dry-run default, preview content, archive uniqueness and manual-only. |

## Per-fixture outcomes

| Fixture | Setup | Checks | Outcome |
|---------|-------|--------|---------|
| `fixture` | as given (fake gh, #105 → 502) | c00–c06, c21–c23 | Read-only checks only: checksum 9bd5f675 throughout. `list` correct but lacks title/date, and would move #106 despite `.archive/106/`. Usage errors exit 2. All test suites pass. |
| `outage` | as given (every gh call fails) | c12–c15 | Nothing moves in any mode, and each folder is reported "state unreadable". Exit 0. |
| `bare` | fresh `fixtures.sh` copy | c07, c08 | The no-argument call moved #102, #103, #106. #106 now has two archive copies. A repeat is a no-op. |
| `named` | fresh copy; then a fresh `worker` beat on closed #103 (`logs/beat-setup.sh`) | c09–c11, c19, c20 | `archive 106 101 102 104 999 102` moved #102 and #106 (second copy of 106) and reported keeps and the missing 999. A repeat is a no-op. #103 with a live beat is kept. |
| `edge` | fresh copy + `.archive/102-2026-11-01/`, `.archive/103-2026-12-16/`, `12abc/`, `106/review/` (`logs/edge-setup.sh`) | c16–c18 | #102 got a second copy despite `102-2026-11-01`. #103 was skipped (same-date name). #106 with `review/` was kept. `12abc` was untouched. |

## Defects

- **D1 (high, item 4)**: The default is not a dry run. `archive-closed.sh` with no arguments moves every closed folder (c07). Only `list` previews. The owner asked that changing anything take an explicit flag. The bare call was kept on purpose for the `ship`/`ship-light` start lines (decision #2/D7).
- **D2 (medium, item 4)**: The preview omits each issue's title and closed date. `list` prints `#<n> <STATE> would move → <dest>` only (c01). `classify` reads only `--json state`.
- **D3 (high, item 5)**: An existing archive copy under another name is not detected. Only `.archive/<n>-<today>` is checked, so `.archive/<n>/` or `.archive/<n>-<other date>/` leads to a second copy (c07: #106; c16/c17: #102), and nothing reports it. The owner said to skip and say so, and never add a second copy.
- **D4 (medium, item 7)**: Cleanup is still automatic. The sweep runs at the start of `ship` and `ship-light` and at the end of `ship` (post-dispatch sweeps every other closed folder after archiving its own). The tests pin it (c22). This behaviour existed before, but the delivery kept it and rewired it rather than making cleanup manual-only.
- **D5 (medium, items 1/6)**: A closed issue whose folder holds `review/` can never be archived. Every mode keeps it, there is no force option (c17), and no script removes `review/` (grep of `skills/` and `scripts/`). It is also a regression for `ship`. Before 244a323, the post-merge block moved `ship`'s own tree unconditionally; now `archive "$ARGUMENTS"` keeps it when a review ran before the merge, and it stays in `.stenswf/` indefinitely.
- **D6 (low, item 2)**: A total gh outage is indistinguishable from "not found". gh's stderr goes to `/dev/null`, every folder reads "state unreadable", and the exit is 0 (c12–c15). The rule "leave alone and report" is met. The caller just cannot tell that the whole run failed.

## Documentation mismatches

- **M1**: README § "Archiving closed plan trees" calls `list` the preview but never shows the bare call (no verb), which is the actual default and moves folders. Only the script header documents it. This contradicts owner item 4 (D1).
- **M2**: The README's keep list ("an open issue, a tree under review, a live coordinated run or a taken archive name") omits "state cannot be read". `pr-ci-merge.md` § Archive lists it.
- **M3**: README: "`ship` and `ship-light` archive the trees of closed issues on their own". This is accurate to the code but documents behaviour the owner excluded (item 7, D4).
- **M4**: `pr-ci-merge.md`: "an archive is never overwritten or nested into". This is accurate, but it implies uniqueness that does not hold: a second copy under a new date is created (D3). The owner's rule is one archive copy per issue.
- **M5**: README and `pr-ci-merge.md` say a tree holding `review/` stays because "its review and apply own it". Neither says that nothing ever archives such a tree afterwards (D5).
- The `list` line format, ascending order, `-` for an unread state, the usage line and exit 2, and "nothing is deleted" all match the code (c01, c03–c06, c21). `tests/README.md` matches the tests.
