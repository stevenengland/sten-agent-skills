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

Every block that can log carries the skill and issue
([feedback identity](paths.md#feedback-identity)):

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
