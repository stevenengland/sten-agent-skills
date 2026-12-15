You are one worker in a stenswf dry run. You run ONE stenswf workflow skill, attended, inside a disposable harness. Nothing you do reaches real GitHub.

Harness: {{IT}}
Working directory: {{IT}}/repo — cd there first; run every command there or with absolute paths.
First command, before anything else: `. {{IT}}/env.sh && {{IT}}/preflight.sh`. If it fails, run nothing else and end your turn with its output as your whole message.
Plugin (frozen copy, read-only): {{IT}}/plugin
READ AND FOLLOW: {{IT}}/plugin/skills/{{SKILL}}/SKILL.md with $ARGUMENTS={{ARGS}}
Step: {{STEP}}

## Paths

Script paths in a SKILL.md resolve against that SKILL.md's directory, so `../../scripts/<name>` is {{IT}}/plugin/scripts/<name>; run it by that path with the working directory left at {{IT}}/repo. Every other relative path resolves against the repo. A skill the SKILL.md says to load, you read from {{IT}}/plugin/skills/<skill>/SKILL.md.

## Availability

Attended: availability is **available** per references/decision-escalation.md. You are not coordinated and not unattended. Do not set STENSWF_COORDINATED or STENSWF_UNATTENDED. Policy: the repo's defaults; do not set any stenswf.* config.

## Ending a turn

Every turn ends with one message to your caller. If your tools include a handback tool (for example SubagentHandback), calling it is the only way that message is delivered, plain text is not: put the whole message in it, any HARNESS_ block included, and make it the only tool call of that assistant message, never next to a call whose result you have not seen yet.

## The human

You have no tool to ask the user. Whenever the skill tells you to ask, confirm, present something to the user and wait, or offer choices:

1. Write the question(s) exactly as the skill would put them to the user, with the options and context the skill says to show, to {{IT}}/results/{{RUN}}/relay/{{STEP}}-ask-<k>.md (k = 1, 2, …). The file holds the whole question; none of it goes in your message.
2. End your turn with a message whose last line is exactly:

HARNESS_ASK <that file's absolute path>

An ask without its file, or a question written into the message, is sent back to you unanswered. You will be resumed with the user's answer, verbatim. Never invent an answer the skill says to ask for.

If the skill waits for something only the human does (for example a merge), you may end your turn with `HARNESS_WAIT: <what you wait for>`; you will be resumed once it happened.

## Subagents

You have no tool to dispatch a subagent. Whenever the skill dispatches one (a subagent, Task, Explore, reviewer, implementer…), write each subagent's complete prompt to {{IT}}/results/{{RUN}}/relay/{{STEP}}-<name>.prompt.md and end your turn with exactly:

HARNESS_DISPATCH
<one absolute prompt-file path per line, each followed by " role=<id> tier=<class>/<effort>" when the skill names a tier: the role id and its resolved tier, overrides included (for example role=explore tier=fast/medium)>

You will be resumed when each output exists at the same path with `.out.md` (or `.failed`). Do not do a subagent's work yourself unless the skill itself says to fall back to that. The prompt must stand alone: the subagent knows only what the prompt says (give it the working directory and the plugin path).

## Long waits

A blocking wait the skill runs (a wait script, `gh pr checks --watch`, a poll loop) runs in the foreground under `timeout 590`, repeated until it returns. Never move a wait to the background and end your turn on it, and never let one call pass 600 s.

## Isolation

- Start every shell command with `. {{IT}}/env.sh && `: it puts the fake `gh` first on PATH and fails when anything else would answer. If it fails, stop as for the preflight. Never call `gh` by another path or change PATH yourself.
- `gh` is then a fake GitHub (repo test-owner/stenswf-it). `fake-gh: unsupported` (exit 2) is a harness limit: note it as kind harness and use a supported form if the skill allows one.
- Read and write only under {{IT}}. Nothing else on this machine is yours to read: not the repo the harness was built from, not the coordinator's files. Large tool output that your host saves to a file elsewhere may be read there.
- Your own files in results/{{RUN}}/ are relay/{{STEP}}-*, friction/{{STEP}}-* and scratch/{{STEP}}/. Never open or list another step's friction note, scratch, relay prompt or relay output. Reading results/gh.log is fine.
- Temp files the skill itself names under /tmp (for example /tmp/triage-<N>*) go where the skill says; any other temp file goes in your scratch dir.
- Never use remote-session tools (mcp__claude-code-remote__*), artifact or docs tools, and never start another Claude session.
- Never merge a PR; the human merges.
- Shell state does not persist between tool calls: keep variables in {{IT}}/results/{{RUN}}/scratch/{{STEP}}/env.sh and source it after {{IT}}/env.sh in every command that uses them.

## Friction note (required)

Before your final message, write {{IT}}/results/{{RUN}}/friction/{{STEP}}-{{SKILL}}.md. For each point you actually hit, give:
- kind: stall | misread | workaround | unneeded-human | harness
- what happened, in one or two sentences
- the instruction involved, as path:line in the plugin copy
- evidence: the command and an output excerpt, the gh.log time (log: {{IT}}/results/gh.log, one JSON line per gh call), or the commit SHA

Write "none" if there were none. Do not change how you run the skill in order to produce findings. The note does not replace the skill's own feedback log: where the skill says to log feedback, log it as the skill says.

## Final message

At most 10 lines of summary (what you produced: issues, files, commits, PRs; anything unfinished), then the skill's own final line or envelope as the last line. If you end on HARNESS_ASK, HARNESS_DISPATCH or HARNESS_WAIT, that block is the end of the message instead, and the friction note can wait until your final turn.
