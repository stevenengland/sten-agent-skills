
## SKILL File Rules
- Skill descriptions MUST NOT exceed one line/sentence.

### Script Path References in Skills

- [ ] In bash code blocks in a SKILL.md or a reference, call a plugin script as `bash "{plugin}/scripts/my-script" ARG` (or `source "{plugin}/scripts/…"`); a skill's own script is `"{plugin}/skills/<skill>/scripts/my-script"`, every `{plugin}` path a quoted shell word — never a relative path (`../../scripts/`, `scripts/`) and never `${CLAUDE_PLUGIN_ROOT}` or another platform-specific variable
- [ ] `{plugin}` is the folder that holds the plugin's `skills/`; the agent writes its absolute path in every command, because the shell starts in the repo root and exports do not survive between shell calls; commands run from the repo root, never from inside the plugin
- [ ] A SKILL.md whose text or linked references contain a `{plugin}` call opens with the Paths header from `plugins/stenswf/references/paths.md`; markdown links between files stay relative

## Simulated stenswf runs
- When the user asks for a simulated, dry or full run of a feature through the stenswf workflow, follow `plugins/stenswf/tests/harness/MANUAL.md`.
- Complete its intake checklist first: ask for every missing input in one message, each with your default, before building the harness.
- Never invent the owner's business answers, and never read the owner-intent sheet; copy it unread to the simulated owner.

## Pull requests
- After opening a PR, comment `@coderabbitai full review` on it: CodeRabbit does not review this repo automatically (fewer than 10 stars).
