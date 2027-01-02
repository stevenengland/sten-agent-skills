# Decision escalation — consult on heavy, decide on easy

Single source for **when a skill must consult the user before deciding** and
**how it consults**. The governing rule: a skill never decides a *heavy*
question on its own. It reasons about alternatives, presents them with a
recommendation, and asks — or, when no answer is obtainable, parks the work
rather than guessing.

This reference is **additive**. It adds an ask/park layer on top of the
classifiers stenswf already has; it never overrides them. The ponytail
safe/contentious split, the behavior-change "default true" ladder, the
`plan-light` resolution tiers, and `clean-code` / `tdd` all keep their
meaning — their outputs **feed** this layer (a contentious cut, a `behavior`
re-tag that is a genuine fork, a "two materially different paths" tie are all
*heavy decisions* routed through the machinery below).

Loaded lazily by `plan`, `plan-light`, `ship` (orchestrator + dispatch),
`ship-light`, and `apply`; referenced by `review` and `tdd` for definitions.
`prd-from-grill-me` reaches this file
through its lens pass and reads the triggers per `### At PRD stage`.

---

## Severity — the one-way / two-way door classifier

Every decision is **easy** or **heavy**. Borrowed from the reversible /
irreversible ("two-way door" / "one-way door") framing.

**Easy** — BOTH hold:

- **Reversible** — undoing it later is a cheap code change. No data migration,
  no published artifact, no external contract already shipped.
- **A tiebreaker exists** — a `conventions.md` line, an active `decisions.md`
  anchor, an answer the user gave earlier in this run, or a clear codebase
  analog picks the answer.

An earlier answer is the tiebreaker only for a decision that follows from it:
read with the active anchors, it leaves exactly one option that contradicts
neither. An answer that only narrows the field is not a tiebreaker.

Easy decisions are made autonomously. Record a `decision` anchor **only if the
choice rejected a concrete alternative** (per
[decision-anchor-link.md](decision-anchor-link.md)); otherwise just proceed.
Minor mechanical choices (naming within conventions, a local helper, test
shape) are easy and need no record.

**Heavy** — ANY of:

- **Irreversible** — one-way door: schema/data migration, a released API or
  CLI surface, a persisted shape, a new dependency, anything a later change
  cannot cheaply walk back.
- **No tiebreaker** — two materially different paths and neither conventions
  nor the codebase picks a winner.
- **Changes a public contract or observable behavior** in a way not already
  pinned by an AC, a recorded decision, or an answer the user gave earlier in
  this run.
- **Architectural / cross-module** — touches a chosen pattern or spans module
  boundaries.
- **Unsettled business intent** — [business intent](#business-intent) that no
  source settles.

**Default to heavy on any uncertainty.** (Mirrors the behavior-change ladder's
"default true" and ponytail's "default contentious".)

**Cost/effort is not a severity factor** — a high-effort, robust solution is
not heavier than a cheap, shallow one. Severity is reversibility + impact, not
expense. (How to *weigh* the options once classified is a separate concern:
see [decision-weighting.md](decision-weighting.md).)

### At PRD stage

`prd-from-grill-me` decides before any AC exists, and nearly every PRD
decision changes behavior and touches several modules. Read literally, two
triggers would make every PRD question heavy even when a tiebreaker exists.
At PRD stage, read them this way:

- **Pinned** means settled by the intake issue or inline brief, an active
  anchor, or an answer the user gave earlier in this run. A decision that
  follows from one of these (the test above) is not heavy just because it
  changes behavior.
- **Architectural / cross-module** fires only when the choice opens a
  new module boundary or moves a responsibility to a different owner, not
  because it touches modules that already exist.

The other triggers are unchanged: an irreversible choice, no tiebreaker,
[business intent](#business-intent) that no source settles, and a
contradiction with a recorded decision or invariant all stay heavy. "Default to heavy on any uncertainty"
still covers real doubt (an inconclusive tiebreaker, an open `uncertain`), but
not the bare fact that a PRD decision changes behavior or spans modules.

### Business intent

Business intent is what the owner gets from the change: the behaviour it must
have and the business rules it follows. It includes:

- **An owner-facing default:** what a command, script or skill does when
  called without options, and what it only shows versus what it changes.
- **Automatic behaviour that the request names or the change rewires:**
  whether it stays, changes or goes. Keeping it is a choice too.

Only the request, the PRD, a recorded decision or delegation, or an answer the
owner gave in this run settles business intent, a decision that follows from
one of them included (the follows-from test under **Easy**). Existing behaviour
and codebase analogs show how to build it, never what the owner gets: they are
no tiebreaker for it. A value only code reads (a buffer size, a retry count) is
not business intent.

Whoever approves a design checks it for business intent on their own, not only
in the lists its author kept. Read the design and the module sketch against the
original request. Name each owner-facing default it sets and the automatic
callers the change affects, and cite the source that settles each. A decision
the author logged from precedent, such as a `Decided without asking` line,
cannot authorize itself. A choice with no source is unresolved. Relay all of
them together; an unattended run parks them.

---

## Outcomes

| Decision | Run available | Run coordinated | Run unattended |
|---|---|---|---|
| **Easy** | decide + record-if-alt-rejected | decide + record-if-alt-rejected | decide + record-if-alt-rejected |
| **Heavy** | **ASK** | `DECISION_NEEDED` with its tier ([below](#checkpoint-tiers-coordinated-runs)) | **PARK** |

> **No *unilateral* heavy decisions, ever.** A skill never picks between two
> heavy alternatives on its own judgement alone. If it cannot ask, it parks.

"Unilateral", not "autonomous": what the rule forbids is one agent deciding by
itself, not a decision reached without a human. A heavy question argued to a
written, verifiable agreement with a peer
([deliberation-loop.md](deliberation-loop.md)) satisfies the rule — two agents
that reasoned it out on the code have done more than a single agent guessing,
and more than a human answering a question they hold less context for. What
still requires a human is contradicting a decision or invariant already on
record, or settling [business intent](#business-intent) that no source settles.

### DELIBERATE — the third way out, by request

`deliberate` (the stuck agent) and `deliberate-peer` (a peer in a separate
harness) argue to an accepted proposal, which is then recorded as an ordinary
anchor entry. It is **not** a classifier outcome and the table above is
unchanged — nothing routes there automatically:

- **explicitly**, when the user runs `/stenswf:deliberate`; or
- **by `apply-loop`**, the one skill permitted to enter on its own, on a
  re-raised left-open thread or a heavy fix.

A deliberation that does not reach agreement — round cap, two stalls, an absent
peer, a contradiction nobody signs off — ends `escalated`, `parked` or
`cancelled`, and falls back to the ASK and PARK defined here.

`ROUTE_HEAVY` is **not** an outcome of this classifier. ASK fires **before**
`ROUTE_HEAVY`: a single fork the user can resolve in one answer is an ASK, and
the lite path continues with the answer. `ROUTE_HEAVY` is reserved for a
genuine full re-plan — multiple coupled decisions, an architectural redesign,
or scope past the lite envelope. Eligibility gates that already emit
`ROUTE_HEAVY` (lite-ineligible, blocked, scope > envelope, > 6 tasks) are
unchanged.

---

## Availability — the single switch

A run has one of three availability values:

- **available** — top-level; may prompt the user.
- **coordinated** — a reachable coordinator above; the skill cannot prompt. At
  every checkpoint it hands back one envelope and ends its turn, per
  [coordination.md](coordination.md).
- **unattended** — nobody reachable; the skill parks.

A run is coordinated when EITHER `STENSWF_COORDINATED` is non-empty OR the
dispatch prompt says it is running coordinated. If both coordinated and
unattended are signalled, **unattended wins**, with one exception: a worker
whose dispatch prompt says it is running coordinated stays coordinated, also
with `STENSWF_UNATTENDED` set, and its coordinator parks for it
([Subagents bubble up](#subagents-bubble-up)). The variable may be its
driver's ([coordinate](../skills/coordinate/SKILL.md#driver)). A run is
unattended when the environment variable **`STENSWF_UNATTENDED`** is set and
non-empty — a direct run the user launched intending to walk away (check with
`[ -n "$STENSWF_UNATTENDED" ]`).

There is no second dial and no slice-TYPE involvement: the slice `type`
(`HITL` / `AFK` / `spike`) governs plan **interview depth**, not reachability.
The issue id stays in `$ARGUMENTS` as before; availability is read from the
environment, not parsed out of the arguments.

- **Direct top-level invocation**, env var unset → available.
- **`STENSWF_UNATTENDED` set** → unavailable.
- **`/stenswf:coordinate <slice>`, started with `STENSWF_UNATTENDED=1`** (in
  slice scope, the default; `STENSWF_PR_SCOPE=slice` overrides a git config
  of `prd`), is the unattended entry starting from a slice
  ([why](../README.md#coordinated-runs)). Its workers stay coordinated, and
  the driver parks for them ([unattended](coordination-route.md#unattended)).

The harness cannot detect whether a human walked away from an *available* run; a
heavy ASK in that case blocks until answered (Ctrl-C to park manually). Setting
`STENSWF_UNATTENDED` before the run is the way to opt out up front.

### Checkpoint tiers (coordinated runs)

The attended ladder above is unchanged. In a coordinated run the skill gives
every checkpoint a tier, carried in its envelope. The coordinator may raise a
checkpoint to the human, never lower it.

| Checkpoint kind | Tier |
|---|---|
| Heavy technical fork with a sound winner (cross-module, contract change, no tiebreaker in the repo) | coordinator |
| Fork with no sound winner after the coordinator's own review | human |
| Business intent ([what counts](#business-intent)) that the issue, the PRD or the recorded decisions do not settle (includes the HITL escape hatch) | human |
| Contradiction of a recorded decision, invariant or spec (Exempt or Supersede; rolling back delivered behaviour) | human |
| Tactical compromise (quality traded for urgency) | human |
| Approving an alternative to an automated test ([no meaningful automated test](behavior-change-signal.md#no-meaningful-automated-test)) | human |
| One-way door, even with a sound winner (persisted shape, released CLI or API surface, new dependency, schema migration) | human |
| A live observation only the owner can make ([live check](live-check.md)) | human |
| Artifact approval (PRD design, plan) | coordinator |
| Confirmation of an inference (PRD or triage class, HITL triage table, slice titles) | coordinator |
| Handover ("continue into the next skill?") | none: a `NEXT_STEP` line |
| Apply gate, per-suggestion approval, which decisions to persist | coordinator, never for a rollback |
| Drift: continue or re-plan | coordinator |
| `LINT_BLOCKER`, or a suppression or config change a plan proposes | coordinator, unless the fix changes repo-wide lint rules (then human). From a plan its `Refs:` name its [conflict record](../skills/lint-escape/SKILL.md#plan-time); without one, send it back to Tier 1 |
| Merge into the default branch | human, never automated (unchanged) |
| A driver's merge on a PRD's [feature branch](coordination-route.md#feature-branch) | automated: a slice PR that is ready, and the default branch without conflicts; anything else is held or handed back |
| Skill and coordinator disagree | one counter-argument round, then human |

**Human-tier content outranks the checkpoint's kind.** A checkpoint whose
answer would settle a human-tier item is human-tier: a design approval that
would also settle an open business rule goes to the human, unless that rule is
split out and asked first as its own human-tier question. An approval's context
lists each value the skill chose that interprets the owner's intent (a
threshold, a default, what a skip covers), so the coordinator can see such a
rule. A recorded delegation ("left to the skill") settles the business intent
within its scope: a later question inside it is the skill's to decide.

A coordinator answer is not *unilateral* (above): the skill recommends after
research and the coordinator accepts after its own check, a two-agent
agreement. Contradicting the record still needs a human.

### Subagents bubble up

A subagent (a dispatched `Task`) can never prompt the user, so it hands a
heavy decision up:

- **A task-fragment worker** (e.g. a `ship` per-task subagent) does **not**
  decide and does **not** park on its own — it emits a `DECISION_NEEDED`
  envelope as its result and stops. The orchestrator (the top-level session)
  then ASKs (available) or PARKs (unattended) and re-dispatches with the answer.
  So a worker under an available orchestrator is *reachable*; the worker
  boundary is not an unavailability boundary.

---

## The ASK contract

Every ASK — without exception — presents:

1. **The decision**: its one-sentence name (the record title and the
   `PARKED:` line), then what the owner needs to choose, worded per
   [owner-questions.md](owner-questions.md#the-four-part-rule).
2. **2–3 researched alternatives.** Research is proportional to severity:
   always check conventions + the codebase; reach for winning practices from
   well-known companies whenever one informs the options — not only when it
   breaks a tie. Each alternative carries a one-line
   trade-off.
3. **A recommendation**, with its rationale.
4. **The rejected-alternative rationale** when the answer is taken.

Use the harness question facility (e.g. `AskUserQuestion`) where available,
except [while workers run](owner-questions.md#dialogs-parked-decisions-and-relays).
After the answer, record a `decision` anchor per
[decision-anchor-link.md](decision-anchor-link.md) capturing the chosen path
**and** the rejected alternative. Never ask a bare "what should I do?" — a
recommendation is mandatory.

### Applied at preflight: the HITL escape hatch

[hitl-escape-hatch.md](hitl-escape-hatch.md) is this contract applied in a
loop, at `plan-light` / `ship-light` preflight, to the outstanding judgment
calls that made a slice HITL. It changes nothing here: every call still goes to
the user with alternatives and a recommendation, and the hatch decides nothing
on its own. The one difference is *timing* — the fork is known before any work
starts, so there is nothing to park; an unattended run emits `ROUTE_HEAVY`
naming the hatch rather than `PARKED`.

---

## Issue comments

Every content read of an issue also reads its comments (`get_comments`,
[extractors.md](extractors.md)). Analyse them — most refine or clarify the
body. A comment proposing a change that **conflicts with the body** is a
decision, classified by the rules above: check it against the code first. If
the code settles it, that is the tiebreaker (easy: decide, record if an
alternative was rejected); if not, it is heavy (ASK / PARK). Never adopt or
drop a conflicting comment silently.

---

## PARK — heavy decision, no answer obtainable

PARK halts the slice cleanly without guessing. It writes the tension where a
human will see it and leaves a resumable marker; it creates **no new artifact
file**.

1. **Tension → the tracker.** Write it to a temporary file: first a plain
   write-up of the question for a cold reader, per
   [owner-questions.md](owner-questions.md#dialogs-parked-decisions-and-relays); then the
   full `DECISION_NEEDED` block, folded so the write-up leads. Leave a blank
   line after `</summary>` so the block renders:

   ````markdown
   <details><summary>Record for the resumed run</summary>

   ```
   DECISION_NEEDED
   …
   ```
   </details>
   ````

   Post it with `park.sh`, on the PR if one exists, else on the issue. The
   key is the ID step 2's pending anchor takes, `<issue>/D<n>`:

   ```bash
   bash "{plugin}/scripts/park.sh" post pr <pr> <issue>/D<n> <write-up-file>    # or: post issue <issue> …
   ```

   The write-up goes in a comment of its own, never in the PR body. On a PR
   the body gets one line under `## Parked`, linking that comment. A rerun
   edits the same comment and line. A write-up over its cap is refused before
   anything is posted; shorten it and run again. Check it first with
   `bash "{plugin}/skills/visual-pr/scripts/pr-body.sh" check park <write-up-file>`
   ([PR body budget](pr-ci-merge.md#pr-body-budget)).

2. **Pending note → `decisions.md`.** Append a pending `decision` anchor
   (status `parked`) naming the decision and pointing at the tracker
   location: the comment URL `park.sh` printed, per
   [decision-anchor-link.md](decision-anchor-link.md).
3. **Halt and exit** with `PARKED: <one-sentence decision>` as the final
   envelope line. Do not apply anything that depended on the parked decision.

**Resume.** Re-invoking the skill (available) detects the pending `parked`
anchor, ASKs from what the tracker recorded (the write-up, alternatives and
recommendation, in the comment the anchor points at), records the
answer as a resolved `decision`, clears the `parked` status, and continues.
On a PR, it then drops the body's line with
`bash "{plugin}/scripts/park.sh" clear <pr> <issue>/D<n>`; the comment stays as
the record.

**Review.** `review` treats an unresolved `parked` anchor as **High /
blocking** — a parked decision means the work is not done.

---

## The `DECISION_NEEDED` envelope (wire format)

Emitted by a subagent to its orchestrator, and reused as the PARK tension
block — minus the `TASK_REPORT T<id>` report header that `ship/dispatch.md`
wraps around it when a subagent emits it:

```
DECISION_NEEDED
─────────────────────────────────────────────
Decision:       <one sentence>
Context:        <background and evidence for the choice>   (see below)
Reversible:     yes | no
Alternatives:
  A) <option> — <one-line trade-off>
  B) <option> — <one-line trade-off>
Recommendation: <A|B> — <one-line rationale>
─────────────────────────────────────────────
```

A worker handing off a decision writes enough in `Context:` to reconstruct
the question per [owner-questions.md](owner-questions.md). Include the
goal, current behavior, relevant evidence or earlier answer, remaining
uncertainty and any effects of approval. A checkpoint may omit this field
when its recorded context already covers these facts. Retrieve missing
evidence from the worker before asking or parking.

A coordinated run adds lines and a checkpoint ID to this envelope, per
[coordination.md](coordination.md#decision_needed-in-a-coordinated-run).

`DECISION_NEEDED` is distinct from a `BLOCKED` / `TASK_BLOCKER` report:
`BLOCKED` is a failure (a command errored, a conflict the subagent could not
execute); `DECISION_NEEDED` is a healthy stop at a heavy fork.

---

## Recording — summary

| Situation | Record |
|---|---|
| Easy, rejected an alternative | `decision` anchor (host skill's source) |
| Easy, no alternative | nothing |
| Heavy, answered via ASK | `decision` anchor (chosen + rejected) |
| Heavy, parked | pending `decision` anchor (`status: parked`) + park comment |
| Heavy, deliberated to an accepted proposal | `decision` / `arch` anchor + `delib#` ref |

Provenance stays with the host skill (`plan` / `plan-light` / `ship` /
`ship-light` / `apply`); there is no `decision-escalation` source. See
[decision-anchor-link.md](decision-anchor-link.md).
