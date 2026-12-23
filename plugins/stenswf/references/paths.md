# Paths

Every SKILL.md whose own text or linked references run a script opens with
this line, right after its front matter:

```text
**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
```

Take `{plugin}` from what the harness gives you: the skill's base directory, a
substituted variable, or the path you opened the SKILL.md at. A reference uses
the `{plugin}` of the SKILL.md that sent you there. Do not `export` it:
exports do not survive into the next shell call. A skill's own script is
`{plugin}/skills/<skill>/scripts/<name>.sh`. Markdown links stay relative:
they are reads, not shell calls.

Every `{plugin}/…` path that is a shell word is quoted as one whole word:
`bash "{plugin}/scripts/<name>.sh" …`, `source "{plugin}/scripts/<name>.sh"`,
and a reference file passed as an argument. A path in prose or in a prompt,
such as `READ AND FOLLOW: {plugin}/skills/<skill>/SKILL.md`, is not a shell
word and stays unquoted.

## State across shell calls

Each bash block runs in a fresh shell: no variable, export or sourced
function from an earlier block reaches it, in any harness. So a block stands
on its own: at its top it sets every value it reads and sources every script
whose functions it calls. A value an earlier step produced is recomputed when
that is cheap and deterministic, derived from `$ARGUMENTS`
(`D=.stenswf/$ARGUMENTS`) or read again by a script (`config.sh prScope`,
`get_fm`); otherwise you write it out, like `{plugin}`, in a placeholder:
`RUN=<run ID>`, `PR=<PR number>`. A command quoted in prose runs the same way.
Keep no state file for this: every session in the checkout, a peer loop
included, shares `.stenswf/`. `$ARGUMENTS` is substituted into the skill
text, so any block may read it.

A block prints every value a later step needs. A result it captures in a
variable is gone when the block ends, so it prints it
(`echo "PR_URL=$PR_URL"`), and the later step writes the printed value in
its placeholder.

### Feedback identity

`log-issue.sh` files each entry under `STENSWF_SKILL` and `STENSWF_ISSUE`;
unset, the entry goes under skill `unknown`, which the boundary ping does
not count. So a block exports both before every step that can log, or sets
them on that step's command: a plain assignment does not reach the script.
A step can log when it calls `log-issue.sh`, `hitl_status` or
`extract_acs` (they log a `contract_violation` on a bad body),
`delivery.sh` `delivery_state` or `capstone_fresh`, which run `hitl_status`
on each open slice, or sources `route.sh`, whose route runs
`delivery_state`. `delivery_members` does not log. The skill is the
skill's name and the issue the one its Feedback section names; a skill
without an issue sets `STENSWF_ISSUE=` empty.

[shell-state.test.sh](../tests/shell-state.test.sh) holds every block of the
skills and references to all of this, but checks neither that a `source`
comes before the call it serves nor whether a later step needs a value
the block uses without printing it.

## Working directory

Never `cd` into the plugin: anything that writes relative to the working
directory would write into the plugin copy. Scripts that write state source
[repo-root.sh](../scripts/repo-root.sh), which refuses inside the plugin, even
when the plugin sits in a git checkout, and outside a git work tree. `show-me`
and `improve-codebase-architecture` then write their HTML to
`${TMPDIR:-/tmp}/stenswf-show-me/`.

## Subagents and coordinated briefs

A subagent has no skill directory: name every plugin file in its prompt or
brief by absolute path. A worker takes `{plugin}` from its `READ AND FOLLOW:`
path. A task subagent that `ship` dispatches runs no script: the orchestrator
computes the decision trailers and pastes them, because a failed call inside
the subagent would still commit, with a bare `Refs:`, and nobody would notice.

[subagent-prompt.sh](../scripts/subagent-prompt.sh) builds the lens, thermo,
deepening and security prompts into `<dir>/<name>.prompt.md`. The dispatch
message is only "Read `<path>` and follow it exactly." Uncoordinated, the subagent replies
inline; coordinated, `--file-mode` has it write `<name>.out.md` instead
([coordination.md](coordination.md#subagent_request)).

**Exception.** `ship` pastes `stable-prefix.md` at the head of each task
dispatch ([dispatch](../skills/ship/dispatch.md)): read from a file, it would
follow a tool call whose ID differs per subagent, and the prompt cache would
miss every time.
