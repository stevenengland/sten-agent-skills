# Decision: route.sh checks the evidence lines (2026-12-22)

Status: **adopted**, on the coordinator's calls; the owner may overrule them.
Source: issue #139.
Extends: [2026-12-20 reflection lines](2026-12-20-reflection-lines.md), "The driver check";
[2026-12-16 coordinate driver](2026-12-16-coordinate-driver.md), "Why `NEXT_STEP` stays authoritative".
Refs: `plugins/stenswf/scripts/route.sh` (`route_next`, `route_evidence`),
`plugins/stenswf/references/coordination-route.md#actions`,
`plugins/stenswf/skills/coordinate/SKILL.md#evidence-lines`,
`plugins/stenswf/tests/route.test.sh`,
`plugins/stenswf/tests/reflection-lines.test.sh`.

## Decision

The driver checked each ended skill run for its evidence lines by hand,
against a table in `coordinate`'s SKILL.md. A skipped check left no trace,
the weakness #132 removed from the reflections themselves. `route_next`
now does it, on the envelope the driver already passes it.

The coordinator made the four design choices below on the owner's behalf,
each the recommended option. The owner did not answer them; each can be
overruled.

1. **The skill is a required argument.** `route_next <issue>
   [<envelope-file> <skill>]`: with an envelope, `<skill>` is the skill the
   `DISPATCH` line named for that worker (for `a & b`, the part that started
   it; for a `WAIT` re-route, the same as before). The envelope cannot tell
   it: a `NEXT_STEP` to `plan` ends `triage-issue` or `prd-to-issues`, and
   `PR_OPENED` ends `ship`, `ship-light` or `apply`. A missing skill, or one
   that is no skill of the route (`ROUTE_EDGES`, or
   `review-loop+apply-loop`), exits 2 and prints no action.
2. **A missing line is printed and logged; the action is the same.** One
   stderr line per missing prefix every time, and one `contract_violation`
   entry per prefix through `log-issue.sh`, as `coordinate`, on
   `route_next`'s issue, under `STENSWF_TRACE`. The same envelope can be
   routed again (a `WAIT`), so an entry already in the trace with the same
   issue and summary is not logged twice. A log that cannot be written is
   reported on stderr and never stops the route.
3. **The table lives in `route.sh`.** `ROUTE_EVIDENCE`, beside
   `ROUTE_EDGES`, one row per skill and `NEXT_STEP` target, `|`-separated
   because prefixes hold spaces; `route_evidence` prints it. `ship`'s
   `next:review-loop` counts only after `PR_OPENED`, so its batches
   (`NEXT_STEP` to `ship`) owe nothing. An ending not in the table is not
   checked. A line counts when it starts with the prefix, after leading
   whitespace, anywhere above the terminal line.
4. **This record**, with a pointer from the 2026-12-20 record's driver
   check.

This extends 2026-12-16's "the module knows only what no single skill can
see": `route.sh` now also knows what each skill run owes, and it writes to
the feedback log, its one write besides the action it prints.

## Consequences

- `coordinate`'s *Evidence lines* section keeps the rule and links
  `route_evidence`; it no longer asks the driver to check or log.
- Every envelope call names its skill; a driver that omits it gets exit 2
  and no action, never a silent skip.
- `tests/reflection-lines.test.sh` checks the table: each owed prefix sits in
  the owing skill or a reference it links, the table owes exactly the
  prefixes `reasoning-effects.md` indexes, and every row is an edge of the
  route.
- The check proves a line is present, not that it is honest; 2026-12-20's
  limits stand.

## Rejected alternatives

- **An optional skill argument, with friction when it is absent.** A driver
  that skipped it would skip the check too, leaving the same gap one entry
  wide.
- **A `Skill:` line in each envelope.** Every skill would print one more
  line, and a worker that forgot it would make the check guess.
- **A separate data file for the table.** One more file to keep beside
  `ROUTE_EDGES`, which already lives in the script the tests source.
