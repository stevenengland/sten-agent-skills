
## SKILL File Rules
- Skill descriptions MUST NOT exceed one line/sentence.

### Script Path References in Skills

- [ ] In bash code blocks, reference co-located scripts using relative paths (e.g., `bash scripts/my-script ARG`) — not `${CLAUDE_PLUGIN_ROOT}` or other platform-specific variables
- [ ] All platforms resolve script paths relative to the skill's directory; no env var prefix is needed
- [ ] Reference the script with a backtick path (e.g., `` `scripts/my-script` ``) so agents can locate it; a markdown link is not needed since the bash code block already provides the invocation

## Simulated stenswf runs
- When the user asks for a simulated, dry or full run of a feature through the stenswf workflow, follow `plugins/stenswf/tests/harness/MANUAL.md`.
- Complete its intake checklist first: ask for every missing input in one message, each with your default, before building the harness.
- Never invent the owner's business answers, and never read the owner-intent sheet; copy it unread to the simulated owner.

## Pull requests
- After opening a PR, comment `@coderabbitai full review` on it: CodeRabbit does not review this repo automatically (fewer than 10 stars).
