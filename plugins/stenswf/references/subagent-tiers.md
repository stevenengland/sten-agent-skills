# Subagent tiers — model class and effort per dispatch

Shared by every stenswf skill that dispatches a subagent. Before each dispatch
the caller picks a model class and an effort, independently, and gives the
subagent the smallest tier that still produces a reliable result. A dispatch
point links this file with one line naming its starting tier; the rules live
only here. Why:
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
cited source, as [interview-lenses.md](interview-lenses.md) §3 does,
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

Judge a new dispatch by the nearest example.

| | `low` | `medium` | `high` |
|---|---|---|---|
| `fast` | locate a symbol; list callers; one issue search | Explore orientation; summarize a long log or CI run; collect candidate tiebreakers as `path:line` | wide inventory across files and history (e.g. every dispatch site) |
| `standard` | mechanical edit from an exact plan | planned TDD task (heavy decisions bubble up per decision-escalation); Precedent lens checking an analog applies; bounded triage reproduction | multi-file implementation with tricky tests; chasing a CI failure whose fix CI will verify |
| `strong` | one heavy call on small context ("is this interface change a one-way door?") | Design/Strategy lens on gate-surviving questions; thermo or deepening review; triage root cause; architecture friction scan; design-it-twice sub-agent | deep research across many subsystems or conflicting sources; thermo or deepening review of a large diff with subtle cross-module effects; root-cause trace whose first hypotheses keep failing |

## Starting points

Start from the role's tier; its id is what an [override](#overrides)
names. Move it when the work warrants, with a
stated reason in the announce line. Every starting point is at `medium` or
below: `high` is chosen only when the task minimum needs it, and the announce
line gives the reason.

For a worker that takes a batch, such as a lens, find each routed question's
minimum class and minimum effort separately;
the worker runs at the highest of each, so `strong/low` with `standard/high`
makes `strong/high`. When the caller runs below that pair, route the outlying
question through the caller or another path that has an eligible pair.

| Id | Role | Tier |
|---|---|---|
| `explore` | Retrieval Explore (orientation, paths, conventions, targeted follow-ups) | `fast/medium` |
| `explore-lookup` | Retrieval Explore, single lookup | `fast/low` |
| `triage-repro` | Triage reproduction, every Phase 2 attempt (unbounded and the `strong` recheck start at `strong/medium`) | `standard/medium` |
| `triage-root-cause` | Triage root cause (Phase 3 only) | `strong/medium` |
| `friction-scan` | Architecture friction scan | `strong/medium` |
| `precedent-lens` | Precedent lens | `standard/medium` |
| `design-lens` | Design lens | `strong/medium` |
| `strategy-lens` | Strategy lens | `strong/medium` |
| `thermo-reviewer` | Thermo reviewer | `strong/medium` |
| `deepening-reviewer` | Deepening reviewer | `strong/medium` |
| `design-it-twice` | Design-it-twice sub-agents | `strong/medium` |
| `task-implementer` | Ship per-task implementers | `standard/medium` |
| `slice-e2e-worker` | `slice-e2e` workers (`plan-light`, `ship-light`) | `standard/medium` |

Explore that retrieves is `fast`; Explore that diagnoses — unbounded reproduction,
root cause, friction — is not.

A coordinator dispatches each workflow skill as a worker. A worker role's id
is the skill's name, and its tier is the skill's row in the
[README routing table](../README.md#recommended-tier-routing), the only table
of worker roles. No inner role id is a skill's name.

## Overrides

The owner can set the tier of any role by its id. Owner choices apply to
every dispatch, attended and coordinated, and are absolute.

**Grammar.** An override is a comma-separated list of `role=class/effort`
entries, e.g. `thermo-reviewer=strong/high, *=standard/low`. `role` is an
inner role id above or a worker role id; `*` matches every role that this
source does not name. Whitespace is ignored. An entry with an unknown role,
class or effort, or a malformed entry, is reported once and skipped; the
source's other entries still apply.

**Owner sources, highest first:**

1. `session` — the owner's instructions in the current session, in plain
   words; no file is needed ("run everything at fast/low" is `*=fast/low`).
   They resolve in time order per role: a later instruction replaces an
   earlier one for every role it covers, so "thermo-reviewer at strong/high"
   followed by "everything at fast/low" gives `thermo-reviewer` `fast/low`.
   In a coordinated run the coordinator resolves them into entries and passes
   them as a `Model policy: <entries>` line in each worker brief; the worker
   treats that line as this source, labelled `run policy`.
2. `env` — the `STENSWF_TIERS` env var.
3. `git local` — the clone's `stenswf.tiers`.
4. `git global` — the global `stenswf.tiers`.

**Below them:**

5. `coordinator policy` — the coordinator's own run policy, passed as a
   separate `Coordinator policy: <entries>` line in each worker brief. It
   fills only the roles no owner source sets.
6. The role's starting point.

Read the persisted sources with the ordered reader, never one collapsed
value: precedence works per entry, so a lower source still sets the roles a
higher one leaves out. It prints one `<label>\t<value>` line per non-empty
source, highest first, labelled `env`, `git local`, `git global`;
`stenswf_config tiers` refuses:

```bash
source ../../scripts/config.sh && stenswf_config_sources tiers
```

**Resolve per role.** Walk the sources in order; the first source that has
the role or a `*` wins. Inside any source but the session, a named role beats
`*`.

**Owner choices are absolute.** A role an owner source sets dispatches at
that tier. The caller's own moves do not apply to it, and neither do the
task-minimum rule ("Never dispatch below the need"), the batch "highest of
each" rule or the "never above the caller" rail. It never triggers
[Over the rails](#over-the-rails) or a dispatch `BLOCKED: tier`. The
[effective-tier](#effective-tier) resolution still runs: when the harness
forces a value or cannot reach one, announce the harness fallback line. A
`coordinator policy` entry is not an owner choice: it is a requested tier
that obeys every rule, as a moved starting point does. Every rule for a role
no owner source sets stays as written.

**Evidence does not change.** An override changes the tier, never what
counts as evidence. A negative from a worker below `strong` stays tentative
and needs its `strong` check; when an owner choice pins that check's role
below `strong`, the check cannot run at `strong`, and the negative is
inconclusive.

**Worked examples.** Both take the owner's `*=fast/low`.

- `slice-e2e` intake: `slice-e2e` and `slice-e2e-worker` both resolve to
  `fast/low`, set by the owner. Intake does not stop; both workers dispatch
  at `fast/low`.
- Triage reproduction: the pass runs at `fast/low`. Its `cannot-locate` is
  tentative; the `strong` check resolves to `fast/low` too, so it cannot run
  at `strong`, and the result is `inconclusive`.

## Rails

Never above the caller's model or effort. This rail is the cost control.
A role an owner source sets is exempt ([Overrides](#overrides)).

## Effective tier

Before each dispatch, resolve what will run, one axis at a time, by
the harness's precedence: an override that forces the axis wins over the value you
set, and an unset axis takes the harness's own default or override for it (see
the harness examples below). Resolve the caller's own model and effort the
same way. A value that stays unknown is never assumed. An axis the worker
inherits from the caller stays within the ceiling even when unknown, but
meets the task minimum only if the inherited value is known to.
Dispatch only when the resolved pair
meets the task minimum and stays within the rails.
When no choice the harness allows gives such a pair, no eligible pair exists:
go over the rails.

## Over the rails

When no eligible pair exists — the needed pair is above the caller, or the
harness cannot reach it — split the work into parts that have one.
Failing that, a caller whose role includes judgment (e.g. `plan`,
`prd-from-grill-me`, `triage-issue`, `review`, `ship`) does the work in its own
session. It marks the result as below its needed tier
unless its own tier is known to meet the task minimum; that result counts as
uncertain: for a lens question,
[interview-lenses.md](interview-lenses.md) §4 classifies it heavy. A caller
known at or above the minimum records the result normally. A caller
with no judgment role, a facade such as `slice-e2e`, stops with:

```
BLOCKED: tier — <role> needs <class>/<effort>; caller runs <class>/<effort>
```

Never dispatch below the need.

## Announce

The requester — the skill that dispatches, or that emits a
`SUBAGENT_REQUEST` item — announces each dispatch while it still knows the
role and where its tier came from:

```
Tier: <class>/<effort> — <role>, <source> — <one-clause reason>
```

`<source>` is `default` for a starting point, moved or not;
`override (<label>)` for an owner source, labelled `session`, `run policy`,
`env`, `git local` or `git global`; or `coordinator policy`. E.g.
`Tier: strong/high — thermo-reviewer, override (git global) — owner pinned`.

When the resolved tier differs from the requested one, state what runs:

```
Tier: <requested> → <effective> (harness fallback) — <reason>
```

A coordinator running a request item at its `tier:` reports only this
fallback line, and only when one happened.

## Harness examples

Skill text names only classes and efforts. These rows are the only place
vendor model names appear, by family and never by version; they record which
knob sets model and effort and how fallback works.

| Harness | `fast` | `standard` | `strong` | Set via | When unset or not honored |
|---|---|---|---|---|---|
| Claude Code | `haiku` | `sonnet` | `opus` | Agent tool `model` and `effort` parameters | model: `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` on runs every non-fork subagent on `CLAUDE_CODE_SUBAGENT_MODEL` (or, when that is unset, the main conversation's model, Explore excepted) and ignores the parameter and definition; otherwise a mod's `agent.spawn` model, else the `model` parameter, else the definition's `model`, else `CLAUDE_CODE_SUBAGENT_MODEL`, else the caller's; a fork always runs on the caller's. effort: `CLAUDE_CODE_EFFORT_LEVEL` wins; else the `effort` parameter, else the definition's `effort`, else the spawning subagent's or the current turn's effort, else `CLAUDE_CODE_SUBAGENT_EFFORT`, else the session's level on the main conversation's model; on another model, unknown |
| Copilot CLI | current Haiku-class model id | current Sonnet-class model id | current Opus-class model id | custom-agent frontmatter `model` (or `models`) and `reasoningEffort`; an explicit per-call value wins | the `subagents` override in `~/.copilot/settings.json`, else the frontmatter, else the parent session; a value it cannot honor falls back to the session's (`modelPolicy: "required"` refuses instead); an `Auto` session model always passes to subagents |

Take the exact Copilot CLI model id from the Copilot CLI docs or `copilot help`.
