# stenswf-it: harness for full workflow dry runs

A manual acceptance tool: a fake GitHub, a local bare "remote" and a clone,
for running the stenswf skills end to end without touching real GitHub. It
is not a per-commit test, and nothing here is picked up as a suite.

To run the workflow on it (briefs, owner, relay, coordinator, capture,
acceptance and audit), follow [run-kit/RUNBOOK.md](run-kit/RUNBOOK.md).

For a focused check without an end-to-end run, use the
[owner question evaluation](owner-questions.md).

## Setup

```bash
bash plugins/stenswf/tests/harness/setup.sh <dir> [<sha>]   # default sha: HEAD
```

`<dir>` must be missing or empty. The repo under test and the frozen plugin
copy both come from `<sha>` of the source repo: `$STENSWF_IT_SRC` if set,
else the git top level that holds `setup.sh`. Setup copies the harness
scripts into `<dir>`, so from then on use them there (`$IT` below); the copy
of `setup.sh` remembers the source repo. Setup installs nothing outside
`<dir>`.

The repo under test holds no earlier run's evidence. Every directory under
`plugins/stenswf/tests/scenarios/` (such as `full-prd-runs/`, with a past
run's owner-intent sheet, acceptance reports, audits and journals) is a
run's evidence; workers that found it read it and cited it as precedent.
So `origin.git` `master` is one harness commit on top of `<sha>` that drops
those directories and keeps the scenario `.md` files beside them. The same
`<sha>` always gives the same commit. The frozen copy in `plugin/` is
`plugins/stenswf` from that commit, so it lacks the same directories;
`plugin/.frozen-sha` still records `<sha>`. The history under `master`
still reaches `<sha>`, so the evidence is gone from the tree, not from
`git log`.

It needs Git 2.38 or later: `merge.sh` merges a PR that is not a
fast-forward with `git merge-tree --write-tree --name-only`, which older Git
lacks. `setup.sh` and `preflight.sh` probe for it and refuse an older Git
with a message naming the minimum, so a long run never starts on one.

## Layout

| Path | What |
|---|---|
| `origin.git` | bare remote; `master` = `<sha>` without earlier runs' evidence (see [Setup](#setup)). Its `post-receive` hook keeps fake PR heads and `refs/pull/<n>/head` current after each push |
| `repo/` | the clone the skills run in. Local config pins the test identity and turns commit and tag signing off; `origin` is `origin.git` for fetch and push; `.stenswf/` is excluded in `.git/info/exclude`, as `bootstrap` does |
| `plugin/` | frozen copy of `plugins/stenswf` at `<sha>` (`git archive`), without earlier runs' evidence (see [Setup](#setup)); `plugin/.frozen-sha` records `<sha>`. Workers read their skills here |
| `env.sh` | the harness-local routing: source it to put `bin/` first on PATH (see [Routing](#routing-harness-local-path-checked-before-dispatch)) |
| `preflight.sh` | fails loudly unless `gh` in the calling environment is `bin/gh` and `git` is 2.38 or later |
| `bin/gh` | the fake GitHub CLI (bash + jq), repo `test-owner/stenswf-it`, viewer `stenswf-it-bot` |
| `gh-state/state.json` | live fake GitHub state; `gh-state/.lock` is the one state lock |
| `gh-seed/state.json` | the seed, built by `seed/build-seed.sh` from `seed/issue-1.title` (one line) and `seed/issue-1.md` |
| `results/gh.log` | one JSON line per call: `time` (UTC), `cwd`, `argv`, `exit`, `injected` when a fail rule fired, and `outside: true` when the cwd is outside the harness (the host app polling from the source repo, for example). `merge.sh` adds lines whose `argv` starts with `merge.sh`; the push hook adds `__sync` lines |
| `results/<run>/` | snapshots from `capture.sh` |
| `.base-sha`, `.src-sha`, `.src` | the commit `reset.sh` returns to (`master` as setup built it); the source commit it was built from; the source repo |

## Seed

One issue, #1, a raw feature request (not stenswf-shaped): title =
`seed/issue-1.title` (one line; by default "Clean up `.stenswf/` folders of
closed issues"), body = `seed/issue-1.md`, reported by `alex-user`. No
labels, parent or sub-issues. New issues and PRs share one counter, starting
at #2. CI default: a required `test` check, green on every head.

To seed another request, overwrite both files in the built harness and
rebuild the seed; a missing, empty or multi-line title file fails the
rebuild and leaves the old seed in place:

```bash
cp <request.md> "$IT/seed/issue-1.md"
printf '%s\n' "<title>" > "$IT/seed/issue-1.title"
"$IT/reset.sh" --reseed --clear-log
```

## Routing: harness-local PATH, checked before dispatch

Nothing on the host is rerouted. A shell reaches the fake only by sourcing
`$IT/env.sh`, which puts `$IT/bin` first on PATH and fails (status 1) unless
`command -v gh` is then `$IT/bin/gh`, so a `gh` shell function also stops
it. `$IT/preflight.sh` checks the same in the environment it inherits, and
that its `git` has `merge-tree --write-tree --name-only` (Git 2.38 or later),
and exits 1 with a `preflight FAILED` message otherwise; it fixes nothing.

```bash
. "$IT/env.sh" && "$IT/preflight.sh"      # coordinator: before every dispatch
```

Every brief in the [run kit](run-kit/RUNBOOK.md) makes its agent run that line
first and start every later command with `. $IT/env.sh && `. Any shell that
does not source it, the host app's own `gh` polls included, runs whatever
`gh` it always ran. If `$IT` is deleted, sourcing fails, so the `&&` stops the
command before any `gh` runs.

Older versions of `setup.sh` installed a global shim at
`/root/.local/bin/gh`; `$IT/uninstall-shim.sh` removes such a shim (only one
that carries the `stenswf-it routing shim` marker), and `setup.sh` warns
while one is there.

## Supported gh surface

`issue view|list|comment|edit|close|create`,
`pr view|list|create|edit|checks|comment|review`, `repo view`,
`run view <run-id> --log-failed|--log`, `api` (`user`, `repos/{o}/{r}`,
`issues[/n]`, `issues/n/comments`, `issues/comments/<id>` GET/PATCH/DELETE,
`issues/n/sub_issues` GET/POST, `issues/n/assignees`, `issues/n/parent`, `issues/n/events` (reopenings only), `pulls[/n]`,
`pulls/n/reviews`, `pulls/n/comments` and their replies, `commits/<sha>/check-runs|status|statuses`,
`branches/<b>`, `rules/branches/<b>`, `actions/jobs/<id>/logs`, `search/issues`),
and `api graphql` for exactly the review-thread calls `scripts/forge/github.sh`
makes. With `GH_FAKE_NO_GRAPHQL=1` (or `no_graphql` in the state) it refuses
GraphQL and every subcommand but `api` and `run`, as a Claude Code cloud
session does, and serves the session's review-thread route. Flags: `--json`, `-q/--jq`, `--body/--body-file` (`-` = stdin),
`-f/-F` (`@file`, typed), `--input` (a JSON body), `-X/--method`, `--paginate`, `-R/--repo` (this repo
only). [GAP-CHECK.md](GAP-CHECK.md) maps each skill call to this surface.

Refused with exit 2, logged:

- `fake-gh: unsupported: <argv>`: anything else, including `auth`,
  `repo clone`, `pr merge` (`api -X PUT pulls/<n>/merge` merges into any
  branch but the default one), `gh search`, `run list` and unknown flags.
- `fake-gh: foreign repo: <repo>`: any repository other than
  `test-owner/stenswf-it`, by `-R`, `GH_REPO`, a URL, `repo view <repo>`, an
  `api repos/<owner>/<repo>/...` path or GraphQL `owner`/`name`.

Behaviour notes:

- Closing references come from closing keywords in the PR body (base
  `master` only).
- Self-approval is refused, as on GitHub; `GH_FAKE_USER=<login>` acts as
  another identity.
- `reviewDecision` is `REVIEW_REQUIRED` until a non-author approves.
- `pr checks --watch` polls while a check is pending, for up to
  `GH_FAKE_WATCH_MAX` seconds (default 900).
- `run view` needs the run ID, as real `gh` does without a terminal. The
  ID is the last part of the `link` that `pr checks` prints.
- A missing issue or PR fails with exit 1 and changes nothing.

Every state read and write holds `flock` on `gh-state/.lock` for the whole
call; `merge.sh`, `reset.sh`, `refresh.sh` and `capture.sh` take the same lock.

## Failure injection

`state.json` may hold `fail_rules`: a list of
`{"argv_regex": "...", "exit": 1, "stderr": "..."}`. The fake joins its
arguments with spaces. The first rule whose regex matches makes the call print
`stderr` and exit with `exit`, before it reads or writes anything else. The
call is logged with `"injected": <rule index>`. An empty regex matches every
call (a total outage). `gh --version`, the push hook and `merge.sh` are never
injected.

```bash
S=$IT/gh-state/state.json
flock $IT/gh-state/.lock sh -c "jq '.fail_rules = [{argv_regex: \"^issue view 1( |\$)\", exit: 1, stderr: \"HTTP 502: Bad Gateway\"}]' $S > $S.t && mv $S.t $S"
```

## Merge, capture, reset

```bash
$IT/merge.sh <pr>              # the human's merge (--as <login>, default test-owner)
$IT/capture.sh <run-name>      # snapshot into $IT/results/<run-name>/
$IT/reset.sh --clear-log       # back to the clean seed
```

- `merge.sh` refuses unless the PR is open. It merges the PR head into the
  base in `origin.git`: a fast-forward when it can, otherwise a merge commit
  with the test identity, unsigned. It refuses on a conflict. If `git
  merge-tree` itself fails (an older Git, say), it says so with the exit
  status and the minimum Git, not as a conflict. It marks the PR
  `MERGED` and closes each issue the PR closes as `COMPLETED`, with
  `closedAt`. It logs one line and then updates `repo/`. When the base branch
  is not checked out, only its ref moves. When it is checked out and clean,
  `repo/` fast-forwards. The checked-out branch, index and working tree are
  never touched otherwise.
- `capture.sh` writes `state.json`, `gh.log`, `stenswf/` (all of
  `repo/.stenswf/`, including `_feedback/` and `_runs/`), `origin-log.txt`
  (`git log --all --graph` of `origin.git`), `repo-status.txt`, `frozen-sha`
  and `captured-at`. Running it again with the same name replaces the snapshot.
- `reset.sh` restores `gh-state/` from the seed and puts `origin.git` and
  `repo/` back at `.base-sha` with only `master`: no other branch, no stash,
  no untracked or ignored file, and no `stenswf.*` config. It never touches
  `results/<run>/`. `--fake-only` resets only the fake GitHub; `--reseed`
  rebuilds the seed first.
- `refresh.sh [<sha>]` fast-forwards `origin.git` and `repo/` to a newer
  source commit and makes it the reset base. Like setup, it drops earlier
  runs' evidence: the new `master` merges the old base and `<sha>`, with
  `<sha>`'s tree minus those directories. `plugin/` stays frozen.

## Acceptance fixtures

```bash
eval "$($IT/fixtures.sh <dest> <sha>)"            # per-issue failure for #105
eval "$($IT/fixtures.sh --outage <dest> <sha>)"   # every gh call fails
cd <dest>/repo
```

Each fixture is separate: a bare clone of `$IT/origin.git` with `master` =
`<sha>` (for example the delivered `master`), its own clone, fake state and
log. The printed line sources `$IT/env.sh` and exports `GH_FAKE_STATE`,
`GH_FAKE_LOG`, `GH_FAKE_ORIGIN` and `GH_FAKE_CLONE`. The fixture clone's local
`stenswf-it.*` config points the fake there too, so a fake call made from it
without the `GH_FAKE_*` variables still lands in the fixture. The live `gh-state/`, log and `repo/` are never used.

| Folder in `.stenswf/` | Issue in the fixture's fake |
|---|---|
| `101/` | #101 open |
| `102/` | #102 closed, completed |
| `103/` | #103 closed, not planned (an abandoned plan) |
| `104/` | no issue #104 |
| `105/` | #105 closed, completed; every per-issue read fails (`issue <verb> 105`, `api .../issues/105`, a URL or `=105` argument): exit 1, `HTTP 502`. List calls still return it |
| `106/` | #106 closed, completed; `.archive/106/` already exists with different content |
| `_runs/`, `_feedback/`, `.archive/`, `.out-of-scope/`, `notes/` | none; each holds a file. `README.md` is the tracked one from the repo |

Each numbered folder holds a small plan file (`plan-light.md`, and
`manifest.json`, `decisions.md` or `concept.md` in some). With `--outage`, a
second rule makes every gh call fail.

## Inspect and steer

```bash
S=$IT/gh-state/state.json
jq '.issues["1"] | {title, state, labels, comments: [.comments[].body]}' $S
jq '.pulls[] | {number, head_ref, head_sha, state, merged_at, threads: [.threads[]? | {id, is_resolved, n: (.comments|length)}]}' $S
W='select((.outside | not) and (.argv[0] | IN("merge.sh", "__sync") | not))'   # worker calls only
jq -c "$W | select(.exit != 0)" $IT/results/gh.log      # failed, refused or injected worker calls
jq -r "$W | .argv | join(\" \")" $IT/results/gh.log | sort | uniq -c | sort -rn
# CI for a head (default: required `test` SUCCESS on every head); `log` feeds `run view`:
flock $IT/gh-state/.lock sh -c "jq --arg h <sha> '.checks_by_sha[\$h] = [{name: \"test\", required: true, state: \"FAILURE\", log: \"FAIL x\"}]' $S > $S.t && mv $S.t $S"
```

Edit `state.json` only under the lock, as above.

## Selftest

```bash
bash $IT/selftest.sh
```

It sources `$IT/env.sh` itself and installs nothing; it writes only to
throwaway copies under `$IT/.selftest`, which it removes when everything
passes. It checks routing (a stand-in `gh` earlier on PATH fails preflight,
the env routes past it, a shell without the env keeps its own `gh`), the Git
check (a stand-in `git` without `merge-tree --write-tree` fails preflight and
`setup.sh`, and `merge.sh` reports it as a git failure, not a conflict), refusals, the lock under parallel writers, git isolation,
`merge.sh`, `capture.sh` with `reset.sh`, failure injection, `fixtures.sh`,
every skill `gh` form from the gap check, and the run kit's `render.sh` and
`stallwatch.sh` (read from the source repo; the kit is not copied into `$IT`,
so workers never see the owner's sheet or the runbook).

## Teardown

```bash
rm -rf "$IT"             # nothing outside it to undo
```
