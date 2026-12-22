# Coordination — subagent dispatch

On demand from [coordination.md](coordination.md), which defines
[`SUBAGENT_REQUEST`](coordination.md#subagent_request) and its rules: read
this at a request site.

## Steps

1. Create the site's dispatch directory with
   [scripts/dispatch.sh](../scripts/dispatch.sh) and record it in the run
   record, so a replacement worker finds it:

   ```bash
   RUN=<run ID>
   source "{plugin}/scripts/dispatch.sh"
   DIR=$(dispatch_dir <N>) || exit 1   # under ${TMPDIR:-/tmp}; <N>: the issue, or the run ID before one exists
   bash "{plugin}/scripts/run-record.sh" run_dispatch "$RUN" "$DIR" && printf '%s\n' "$DIR"
   ```

   It prints the directory's path: write that path for `<dir>` in every later
   command, because no variable survives into the next shell call.

2. Write each item's prompt to `<dir>/<name>.prompt.md`. A lens, thermo,
   deepening or security prompt is built by
   [scripts/subagent-prompt.sh](../scripts/subagent-prompt.sh) with
   `--file-mode`, which adds the ending below and names each skill to load by
   its absolute SKILL.md path. Any other item's prompt is the site's usual
   dispatch message, ending: "Write your full return, exactly as the prompt
   above asks for it, to `<dir>/<name>.out.md.tmp`, then rename it to
   `<dir>/<name>.out.md`. Those two files are the one exception to the rule
   against editing files; write nothing else. Then reply with only that path,
   your return's summary line if it has one, and at most five bullets." It
   names each skill to load by its absolute SKILL.md path
   (`{plugin}/skills/<name>/SKILL.md`, beside the worker's own), never by
   name. Announce each item's `role` and `tier` per
   [subagent-tiers.md](subagent-tiers.md#announce).
3. Emit one request for all of the site's items and end the turn.
4. On resume, wait for all:
   `bash "{plugin}/scripts/dispatch.sh" dispatch_pending "<dir>"` prints
   nothing and exits zero once every item has an `.out.md` or a `.failed` (a
   missing or empty `<dir>` exits 2). A replacement worker reads `<dir>` from
   `bash "{plugin}/scripts/run-record.sh" run_dispatch "$RUN"`.
5. After reading the outputs run `rm -rf "<dir>"` and
   `bash "{plugin}/scripts/run-record.sh" run_dispatch "$RUN" -`.
