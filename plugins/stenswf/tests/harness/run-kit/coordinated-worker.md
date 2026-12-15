You are running coordinated per {{IT}}/plugin/references/coordination.md.
Working directory: {{IT}}/repo
First command, before anything else: `. {{IT}}/env.sh && {{IT}}/preflight.sh`. If it fails, run nothing else and end your turn with its output as your whole message.
Scripts: {{IT}}/plugin/scripts
READ AND FOLLOW: {{IT}}/plugin/skills/{{SKILL}}/SKILL.md with $ARGUMENTS={{ARGS}}
SKILLS TO LOAD: {{IT}}/plugin/skills/tdd/SKILL.md, {{IT}}/plugin/skills/brevity/SKILL.md
{{RUN_ID_LINE}}
{{EXTRA}}

## Harness rules (stenswf dry run; step {{STEP}})

- This is a disposable harness. Start every shell command with `. {{IT}}/env.sh && `: it puts the fake `gh` first on PATH and fails when anything else would answer (then stop as for the preflight). Never call `gh` by another path or change PATH yourself. `gh` is then a fake GitHub (repo test-owner/stenswf-it). `fake-gh: unsupported` (exit 2) is a harness limit: note it as kind harness and use a supported form if the skill allows one.
- Read and write only under {{IT}}. Nothing else on this machine is yours to read: not the repo the harness was built from, not the coordinator's files. Large tool output that your host saves to a file elsewhere may be read there.
- Your own files in results/{{RUN}}/ are friction/{{STEP}}-* and scratch/{{STEP}}/. Never open or list another step's friction note or scratch, or another step's request prompts and outputs. Reading results/gh.log is fine. Your next step comes from the skill, never from what other steps left behind.
- Temp files the skill itself names under /tmp (for example /tmp/triage-<N>*) go where the skill says; any other temp file goes in your scratch dir.
- Never use remote-session tools (mcp__claude-code-remote__*), artifact or docs tools, and never start another Claude session. You have no tool to dispatch a subagent; use the coordination contract's request for that, giving each item's role id in its `role:` field and resolved tier in its `tier:` field.
- Never merge a PR; the human merges.
- Ending a turn: if your tools include a handback tool (for example SubagentHandback), calling it is the only way your message is delivered: put the whole message in it, envelope included, and make it the only tool call of that assistant message, never next to a call whose result you have not seen yet.
- Long waits (a wait script, `gh pr checks --watch`, a poll loop) run in the foreground under `timeout 590`, repeated until they return; never move one to the background and end your turn on it.
- Shell state does not persist between tool calls: keep variables in {{IT}}/results/{{RUN}}/scratch/{{STEP}}/env.sh and source it after {{IT}}/env.sh in every command that uses them.
- Friction note (required, before your final message, also when ending on an envelope): write {{IT}}/results/{{RUN}}/friction/{{STEP}}-{{SKILL}}.md (append if it exists). For each point you actually hit: kind (stall | misread | workaround | unneeded-human | harness), what happened, the instruction involved as path:line in the plugin copy, and evidence (command and output excerpt, gh.log time (log: {{IT}}/results/gh.log, one JSON line per gh call), or commit SHA). Write "none" if there were none. Do not change how you run the skill to produce findings. The note does not replace the skill's own feedback log: where the skill says to log feedback, log it as the skill says.
- Final message: at most 10 lines of summary, then the envelope or final line the contract requires, last.
