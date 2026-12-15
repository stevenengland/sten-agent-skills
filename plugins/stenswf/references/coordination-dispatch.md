# Coordination — subagent dispatch

On demand from [coordination.md](coordination.md), which defines
[`SUBAGENT_REQUEST`](coordination.md#subagent_request) and its rules: read
this at a request site.

## Steps

1. Create the site's dispatch directory with
   [scripts/dispatch.sh](../scripts/dispatch.sh) and record it in the run
   record, so a replacement worker finds it:

   ```bash
   source ../../scripts/dispatch.sh
   DIR=$(dispatch_dir <N>)   # under ${TMPDIR:-/tmp}; <N>: the issue, or the run ID before one exists
   bash ../../scripts/run-record.sh run_dispatch "$RUN" "$DIR"
   ```

2. Write each item's prompt to `<dir>/<name>.prompt.md`: the site's usual
   dispatch message, ending: "Write your full return to
   `<dir>/<name>.out.md.tmp`, rename it to `<dir>/<name>.out.md`, and reply
   with only that path, your return's summary line if it has one, and at most
   five bullets." It names each skill to load by its absolute SKILL.md path
   (`<PLUGIN>/skills/<name>/SKILL.md`, beside the worker's own), never by
   name. `role` is the item's role id and `tier` its resolved tier per
   [subagent-tiers.md](subagent-tiers.md#overrides), the brief's
   `Model policy:` and `Coordinator policy:` lines included; announce each
   item per [Announce](subagent-tiers.md#announce) before you emit the
   request.
3. Emit one request for all of the site's items and end the turn.
4. On resume, wait for all: `dispatch_pending "$DIR"` prints nothing and
   exits zero once every item has an `.out.md` or a `.failed` (a missing or
   empty `$DIR` exits 2). A replacement worker reads `$DIR` from
   `run_dispatch "$RUN"`.
5. After reading the outputs run `rm -rf "$DIR"` and
   `bash ../../scripts/run-record.sh run_dispatch "$RUN" -`.
