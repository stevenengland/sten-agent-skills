# Subagent tiers — model class and effort per dispatch

Shared by every stenswf skill that dispatches a subagent. Before each dispatch
the caller picks a model class and an effort, independently, never below the
task minimum: the smallest tier that still produces a reliable result. A
dispatch point links this file with one line naming its starting tier; the
rules live only here. Why:
[2026-12-11-subagent-tiers.md](../../../docs/stenswf/decisions/2026-12-11-subagent-tiers.md).

A tier is written `<class>/<effort>`, e.g. `standard/medium`.

## Model class

The class follows how reliable the result must be and how hard it is to
produce.

- `fast` — pure retrieval: find, list, summarize, cite. The caller can check
  the result cheaply.
- `standard` — judgment whose result the caller can verify cheaply and that
  feeds only easy decisions, or evidence the offset below allows.
- `strong` — the result feeds a heavy or uncertain decision per
  [decision-escalation.md](decision-escalation.md), is costly to verify, or takes diagnosis or design judgment.

For evidence-gathering whose output the caller re-verifies cheaply at the
cited source, as [interview-lenses.md](interview-lenses.md) §4 does,
cheap verification offsets the severity of the decision it feeds, so it can
stay `standard`. Nothing offsets diagnosis or design judgment, which stays
`strong`.

A bounded reproduction follows a directly observable anchor the report gives
— repro steps, a failing command, an error message or a stack trace — to a
code path the caller checks cheaply at the cited `file:line`, so it can run at
`standard`. Reproduction with no such anchor is diagnosis.
A tentative negative from a worker below `strong` gets a `strong` check before
it ends the investigation: a worker that could not locate or reproduce the
failure may have missed it.
When that check cannot run, the negative is inconclusive and never ends the
investigation.

Authority does not set the class: a worker that approves nothing can still
need `strong`, as a root-cause trace does.

## Effort

Effort follows the depth of reasoning the task needs.

- `low` — a lookup or a mechanical edit.
- `medium` — a task with several reasoning steps.
- `high` — a long reasoning chain.

## Matrix

The examples show task minimums; judge a new dispatch by the nearest one.

| | `low` | `medium` | `high` |
|---|---|---|---|
| `fast` | locate a symbol; list callers; one issue search | Explore orientation; summarize a long log or CI run; collect candidate tiebreakers as `path:line` | wide inventory across files and history (e.g. every dispatch site) |
| `standard` | mechanical edit from an exact plan | planned TDD task (heavy decisions bubble up per decision-escalation); Precedent lens checking an analog applies; bounded triage reproduction | multi-file implementation with tricky tests; chasing a CI failure whose fix CI will verify |
| `strong` | one heavy call on small context ("is this interface change a one-way door?") | Design/Strategy lens on gate-surviving questions; thermo or deepening review; triage root cause; architecture friction scan; design-it-twice sub-agent | deep research across many subsystems or conflicting sources; thermo or deepening review of a large diff with subtle cross-module effects; security review of a large diff; root-cause trace whose first hypotheses keep failing |

## Starting points

Start from the role's tier. Move it when the work warrants, with a
stated reason in the announce line. A starting point is a preferred depth, not
the task minimum, and may be `high`. Move a role up to `high` only when the
task minimum needs it; the announce line gives the reason.

For a worker that takes a batch, such as a lens, find each routed question's
minimum class and minimum effort separately;
the worker runs at the highest of each, so `strong/low` with `standard/high`
makes `strong/high`. When the caller runs below that pair, route the outlying
question through the caller or another path that has an eligible pair.

| Id | Role | Tier |
|---|---|---|
| `explore` | Retrieval Explore (orientation, paths, conventions, targeted follow-ups) | `fast/medium` |
| `explore-lookup` | Retrieval Explore, single lookup | `fast/low` |
| `triage-repro` | Triage reproduction, every Phase 2 attempt (unbounded and the recheck start at `strong/medium`) | `standard/medium` |
| `triage-root-cause` | Triage root cause (Phase 3 only) | `strong/medium` |
| `friction-scan` | Architecture friction scan | `strong/medium` |
| `precedent-lens` | Precedent lens | `standard/high` |
| `design-lens` | Design lens | `strong/medium` |
| `strategy-lens` | Strategy lens | `strong/medium` |
| `thermo-reviewer` | Thermo reviewer | `strong/medium` |
| `deepening-reviewer` | Deepening reviewer | `strong/medium` |
| `security-reviewer` | Security reviewer | `strong/medium` |
| `plan-review` | Plan reviewer | `strong/medium` |
| `design-it-twice` | Design-it-twice sub-agents | `strong/medium` |
| `task-implementer` | Ship per-task implementers | `standard/high` |

Explore that retrieves is `fast`; Explore that diagnoses — unbounded reproduction,
root cause, friction — is not.

A workflow skill a coordinator dispatches is role `<skill name>`, at its row
in the [README routing table](../README.md#recommended-tier-routing).

## Overrides

An override is comma-separated `role=class/effort` entries; `*` matches every
role the source does not name. Whitespace is ignored; an unknown or malformed
entry is reported once and skipped. Each role takes the first layer, and source, that
sets it:

1. **Owner instructions** — `session`, in plain words, in time order: a
   later instruction replaces an earlier one for every role it covers.
   Coordinated, they arrive as the brief's `Model policy: <entries>` line
   (label `run policy`).
2. **Owner preferences** — `env`, `git local`, `git global`, highest first,
   from `source "{plugin}/scripts/config.sh" && stenswf_config_sources tiers`;
   never a collapsed read. Inside a source a named role beats `*`.
3. **Skill defaults** — the starting point, moved per this file.

An owner choice is absolute, attended or coordinated: no move, task minimum,
batch rule or caller rail applies, and it never goes over the rails. The
effective tier still resolves. It changes the tier, never what counts as
evidence.

## Rails

Never above the caller's model or effort. This rail is the cost control.
A default whose effort is above the caller's runs at the caller's effort when
that still meets the task minimum; its model class is never lowered this way.
An owner choice is exempt ([Overrides](#overrides)).

## Effective tier

Before each dispatch, resolve what will run, one axis at a time, by
the harness's precedence: an override that forces the axis wins over the value you
set, and an unset axis takes the harness's own default or override for it (see
the harness examples below). Resolve the caller's own model and effort the
same way. A value that stays unknown is never assumed. An axis the worker
inherits from the caller stays within the ceiling even when unknown, but
meets the task minimum only if the inherited value is known to.
Dispatch only when the resolved pair,
a default's effort first lowered per [Rails](#rails),
meets the task minimum and stays within the rails.
When no choice the harness allows gives such a pair, no eligible pair exists:
go over the rails.

## Over the rails

When no eligible pair exists — the needed pair (the task minimum, not the
starting point) is above the caller, or the harness cannot reach it — split
the work into parts that have one.
Failing that, a caller whose role includes judgment (e.g. `plan`,
`prd-from-grill-me`, `triage-issue`, `review`, `ship`) does the work in its own
session. It marks the result as below its needed tier
unless its own tier is known to meet the task minimum; that result counts as
uncertain: for a lens question,
[interview-lenses.md](interview-lenses.md) §5 classifies it heavy. A caller
known at or above the minimum records the result normally. A caller
with no judgment role stops with:

```
BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>
```

Never dispatch below the need.

## Announce

Before each dispatch, the requester (the skill that dispatches or emits a
`SUBAGENT_REQUEST` item) states the role, the tier and its source, `default`
or `override (<label>)`:

```
Tier: <class>/<effort> — <role>, <source> — <one-clause reason>
```

When the resolved tier differs, state what runs; a coordinator running a
request item reports only this:

```
Tier: <requested> → <effective> (harness fallback) — <reason>
```

When [Rails](#rails) lowers a default to the caller's effort, state this:

```
Tier: <requested> → <effective> (caller effort) — <reason>
```

## Harness examples

Skill text names only classes and efforts. These rows are the only place
vendor model names appear, by family and never by version; they record which
knob sets model and effort and how fallback works.

| Harness | `fast` | `standard` | `strong` | Set via | When unset or not honored |
|---|---|---|---|---|---|
| Claude Code | `haiku` | `sonnet` | `opus` | Agent tool `model` and `effort` parameters | model: `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` on runs every non-fork subagent on `CLAUDE_CODE_SUBAGENT_MODEL` (or, when that is unset, the main conversation's model, Explore excepted) and ignores the parameter and definition; otherwise a mod's `agent.spawn` model, else the `model` parameter, else the definition's `model`, else `CLAUDE_CODE_SUBAGENT_MODEL`, else the caller's; a fork always runs on the caller's. effort: `CLAUDE_CODE_EFFORT_LEVEL` wins; else the `effort` parameter, else the definition's `effort`, else the spawning subagent's or the current turn's effort, else `CLAUDE_CODE_SUBAGENT_EFFORT`, else the session's level on the main conversation's model; on another model, unknown |
| Copilot CLI | current Haiku-class model id | current Sonnet-class model id | current Opus-class model id | custom-agent frontmatter `model` (or `models`) and `reasoningEffort`; an explicit per-call value wins | the `subagents` override in `~/.copilot/settings.json`, else the frontmatter, else the parent session; a value it cannot honor falls back to the session's (`modelPolicy: "required"` refuses instead); an `Auto` session model always passes to subagents |

Take the exact Copilot CLI model id from the Copilot CLI docs or `copilot help`.
