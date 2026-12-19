# Feedback session plumbing

Shared boilerplate for lifecycle skills that log workflow friction and
emit a boundary ping on exit. See
[feedback-log.md](feedback-log.md) for the log schema.

## At session start (capture baseline)

As the skill's first step, note the start time; the exit ping needs it:

```bash
date -u +%FT%TZ   # keep the printed value as FB_SINCE
```

## During the session (logging)

`log-issue.sh` reads the skill and issue from `STENSWF_SKILL` and
`STENSWF_ISSUE`; unset, the entry is filed under skill `unknown`, which the
boundary ping does not count. Each bash block runs in a fresh shell, and an
export does not survive into the next one. So set the identity at the top
of **every block that can log**, not once per session: a block that calls
`log-issue.sh`, `hitl_status` or `extract_acs` (they log a
`contract_violation` on a bad body), or `delivery.sh` `delivery_members` /
`delivery_state` (they run `hitl_status` on each slice). A skill without an
issue sets `STENSWF_ISSUE=` empty. `tests/feedback-identity.test.sh` holds
every such block in the skills and references to this.

```bash
export STENSWF_SKILL=<skill-name> STENSWF_ISSUE=$ARGUMENTS
export STENSWF_TRACE=<the brief's Trace: value>   # only when the brief has one
bash "{plugin}/scripts/log-issue.sh" <category> "<summary>" [evidence]
```

Categories: `contract_violation`, `ambiguous_instruction`,
`missing_artifact`, `tool_failure`, `user_override`.

## At session exit (boundary ping)

```bash
STENSWF_SKILL=<skill-name> STENSWF_ISSUE=$ARGUMENTS \
  bash "{plugin}/scripts/log-issue.sh" --ping "<FB_SINCE>"
```

It prints one line when this skill logged entries for this issue since
`FB_SINCE`, and nothing otherwise. The day log is shared with every
session in the checkout, a peer loop's included, so never count its lines.
Print the line as is: no details, just the count and the pointer.
