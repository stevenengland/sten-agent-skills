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

```bash
export STENSWF_SKILL=<skill-name>
export STENSWF_ISSUE=$ARGUMENTS
export STENSWF_TRACE=<the brief's Trace: value>   # only when the brief has one
bash ../../scripts/log-issue.sh <category> "<summary>" [evidence]
```

A coordinated brief's `Trace:` names the driver's run, so the driver's
merge hand-back reports your entries with its own
([friction report](coordination-route.md#friction-report)).

Categories: `contract_violation`, `ambiguous_instruction`,
`missing_artifact`, `tool_failure`, `user_override`.

## At session exit (boundary ping)

```bash
STENSWF_SKILL=<skill-name> STENSWF_ISSUE=$ARGUMENTS \
  bash ../../scripts/log-issue.sh --ping "<FB_SINCE>"
```

It prints one line when this skill logged entries for this issue since
`FB_SINCE`, and nothing otherwise. The day log is shared with every
session in the checkout, a peer loop's included, so never count its lines.
Print the line as is: no details, just the count and the pointer.
