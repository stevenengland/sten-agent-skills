# Paths

How a skill names plugin files in a shell command. Every SKILL.md whose own
text or linked references run a script opens with this one line, right after
its front matter:

```text
**Paths:** `{plugin}` in a command is the folder two levels above this SKILL.md; write it out in full in every command. Commands run from the repo root; never `cd` ([paths](../../references/paths.md)).
```

## `{plugin}`

Every script call is written `bash {plugin}/scripts/<name>.sh …` or
`source {plugin}/scripts/<name>.sh`; a skill's own script is
`{plugin}/skills/<skill>/scripts/<name>.sh`.

`{plugin}` is the folder two levels above the SKILL.md you follow: every
skill is `{plugin}/skills/<name>/SKILL.md`. Take it from what the harness
gives you: a printed base directory for the skill, a substituted
skill-directory variable, or the path you opened the SKILL.md at. A file you
read later, such as a reference, uses the same `{plugin}` as the SKILL.md that
sent you there.

Write `{plugin}` out in full, as an absolute path, in every command. An
`export` does not survive into the next shell call, and no stenswf folder is
on `PATH`, so a variable set once is no fix. Left unsubstituted, `{plugin}` is
not brace-expanded: the call fails with "No such file" and writes nothing.

Check the path once, before the first call:

```bash
test -f {plugin}/scripts/repo-root.sh
```

If it fails, resolve `{plugin}` again before you run anything.

## Working directory

Commands run from the repo root. In Claude Code, Codex and Copilot CLI the
shell starts there, not in the skill's directory, so a script path relative
to the skill directory does not resolve. Never `cd` into the skill or the
plugin: anything that writes relative to the working directory would write
into the plugin copy, and a `cd <dir> &&` prefix asks for approval in auto
mode. Every other relative path in a command — `.stenswf/…`, repo files —
resolves against the repo root.

Scripts that write state source
[scripts/repo-root.sh](../scripts/repo-root.sh). It refuses, with exit 1 and
a message naming the working directory, when that directory is inside the
plugin root — also where the plugin sits inside a git checkout, such as a
marketplace clone — or is not inside a git work tree.
`ensure-stenswf-dir.sh` follows the same rule; without a repo, `show-me` and
`improve-codebase-architecture` write their HTML to
`${TMPDIR:-/tmp}/stenswf-show-me/` instead. An executed script then acts on
the repo's top level; a sourced library never moves its caller. Scripts find
their own siblings from their own location.

Markdown links between files stay relative: they are reads, not shell calls.

## Subagents and coordinated briefs

A subagent has no skill directory. Name every plugin file in its prompt or
brief by absolute path, `{plugin}` written out: a coordinated brief's
`READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md`, and each skill to load
as `{plugin}/skills/<name>/SKILL.md`. A worker briefed that way takes
`{plugin}` from that path like any other skill run. A task subagent that
`ship` dispatches runs no script: the orchestrator computes the decision
trailers and pastes them, because a failed call inside the subagent would
still commit, with a bare `Refs:`, and nobody would notice.

A templated subagent prompt — the design, strategy and precedent lenses,
thermo and deepening — is built into `<dir>/<name>.prompt.md` by
[scripts/subagent-prompt.sh](../scripts/subagent-prompt.sh), and the dispatch
message is only "Read `<path>` and follow it exactly." Uncoordinated, the
subagent replies with its full return inline; coordinated, `--file-mode` adds
the ending that has it write `<name>.out.md`
([coordination.md](coordination.md#subagent_request)).

**Exception.** `ship` pastes `stable-prefix.md` verbatim at the head of each
task dispatch ([dispatch](../skills/ship/dispatch.md)). Read from a file, the
prefix would follow a tool call whose ID differs per subagent, so the prompt
cache would miss on every dispatch.
