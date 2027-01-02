# stenswf

**Sten Software Workflow** — an opinionated SDLC bundle for **Claude Code** and **GitHub Copilot CLI**.

Installs as a plugin on both platforms using the same `plugin.json` manifest. Once installed, skills are invoked with the `/stenswf:` namespace prefix.

Contains three coordinated workflows plus always-on craft skills.

---

## Four tracks at a glance

```
        (optional) fog-wrapped mega-idea — too big for one grill/PRD session
                             │
                    /stenswf:wayfinder  → shared map of investigation tickets,
                             │             resolved one-at-a-time; the cleared
                             │             decisions feed prd-from-grill-me
                             ▼
             Raw GitHub issue (bug | feature | refactor request)
                             │
             ┌───────────────┴────────────────┐
             │ broken behavior?               │ desired change?
             │                                │
   /stenswf:triage-issue          /stenswf:prd-from-grill-me <N>
   ├─ REJECT (dup/oos/info)        ├─ Phase 0 issue intake
   └─ CONVERT                       └─ class auto-detect
      bug-brief + slice(s)            (capability/integration/
         │                              migration/refactor)
         ▼                                  │
                     ┌─────────────────────────────────────────┐
                     │    front-matter: stenswf:v1 marker      │
                     │    (type, lite_eligible, prd_ref, …)    │
                     └──────────────────┬──────────────────────┘
                                        │
                 ┌──────────────────────┼──────────────────────┐
                 │                      │                      │
          lite_eligible:true     lite_eligible:false    type: PRD | bug-brief
                 │                      │                      │
         ┌───────┴────────┐             │                      │
         │                │             │                      │
   ship-light       plan-light       plan                   review
   (single-         + ship-light     + ship                 (PRD-mode
    session)                          (heavy tree)           capstone /
                                                              bug-brief
                                                              slice-mode
                                                              on children)
                                                                 │
                                                                 ↓
                                                              apply
                                                              (themed
                                                               cleanup PR)
```

| Track | Entry command | Planner | Shipper | Typical slice |
|---|---|---|---|---|
| Fog-wrapped inception | `/stenswf:wayfinder` | `wayfinder` (shared map of tickets) | → `prd-from-grill-me` | idea too big for one grill/PRD session |
| Heavy slice | `/stenswf:plan N` | `plan` (interview + local tree) | `/stenswf:ship N` | `files>15`, `cross-module`, HITL, schema migration |
| Lite slice, plan-ahead | `/stenswf:plan-light N` | `plan-light` (single advisory md) | `/stenswf:ship-light N` | borderline-lite, plan helps |
| Slice corrective loop | `/stenswf:review N` | — | `/stenswf:apply N` | per-slice suggestions on staged diff |
| PRD capstone | `/stenswf:review P` (PRD) | — | `/stenswf:apply P` (PRD) | post-delivery cleanup PR |
| Coordinated run | `/stenswf:coordinate` | another session dispatches the skills above by SKILL.md path | — | a coordinator drives the workers |
| Driven issue | `/stenswf:coordinate N` | triage, slicing and each slice's planner, routed | each slice's shipper on its own PR, each PR through the review loops (one PR per PRD with `prScope=prd`); then, in slice scope, the PRD capstone | any issue on the route, attended; merge what it hands back, then re-run |
| Unattended slice | `/stenswf:coordinate <slice>`, started with `STENSWF_UNATTENDED=1` (slice scope, the default; add `STENSWF_PR_SCOPE=slice` if git config sets `prd`) ([why](#coordinated-runs)) | the slice's planner, routed | its shipper, then the review loops | walk away; the owner's questions are parked on the issue |

---

## Workflows

### Bug triage (raw issue → bug-brief + slice)

```
/stenswf:triage-issue <N>      → REJECT (duplicate / out-of-scope /
                                 needs-info), or CONVERT: emit a
                                 bug-brief issue + child slice(s) and
                                 close the original. No quick-fix lane;
                                 every accepted bug becomes a slice.
```

Dedup uses GitHub search PLUS persistent `.stenswf/.out-of-scope/`
rejection memory (per-clone, not committed). The original issue
stays untouched as the durable intake record. The bug-brief is a
narrow PRD-shaped artifact (`type: bug-brief`, `class: bug-brief`),
with its own decision anchor and base SHA. See
[references/bug-brief-class.md](references/bug-brief-class.md) and
[references/out-of-scope-memory.md](references/out-of-scope-memory.md).
A feature or refactor request exits to `prd-from-grill-me`; in a coordinated
run it leaves a [triage handoff](references/coordination-triage.md#triage-handoff)
that the PRD session reads instead of exploring again.

### Feature inception (idea → PRD → issues)

```
/stenswf:wayfinder                 → (optional, upstream) chart a fog-wrapped
                                     mega-idea — too big for one grill/PRD
                                     session — as a shared MAP of investigation
                                     tickets (type: wayfinder). Resolve them
                                     one-at-a-time until the way is clear, then
                                     hand the cleared decisions to
                                     prd-from-grill-me (via map_ref provenance +
                                     the map's decisions.md anchor)
/stenswf:grill-me                  → stress-test the idea, resolve decision tree
/stenswf:prd-from-grill-me         → produce a PRD and file it as an issue
/stenswf:prd-from-grill-me <N>     → from an existing feature/refactor
                                     request issue (Phase 0 intake;
                                     class auto-detect: capability /
                                     integration / migration / refactor;
                                     closes the original on PRD create)
/stenswf:prd-to-issues             → split the PRD into vertical-slice issues
```

Reach for `wayfinder` **before** `grill-me` / `prd-from-grill-me` when the idea
is wrapped in fog — more than one agent session can hold, and the way to a
writable PRD isn't visible yet. It charts the fog as tracker issues (a map plus
child `wayfinder-ticket` issues), resolving them one per session — plan, don't
do. When the frontier empties, `prd-from-grill-me` takes over. Skip it when the
idea already fits one PRD interview.

### Issue lifecycle (plan → ship → review → apply)

```
/stenswf:plan <issue-num>      → design interview + local plan tree under
                                 `.stenswf/<issue>/` (manifest, per-task
                                 fragments, stable-prefix for caching)
/stenswf:ship <issue-num>      → TDD + clean code + PR + CI + merge,
                                 driven off the local plan tree; archives
                                 to `.stenswf/.archive/` on merge, a PRD's
                                 slice once its PRD is closed
/stenswf:plan-light <issue>    → lightweight plan; single `plan-light.md`
                                 plus a 5-field identity stub under
                                 `.stenswf/<issue>/`; no interview, no
                                 subtree. Escalates via ROUTE_HEAVY.
/stenswf:ship-light <issue>    → single-session lite path: branch + TDD +
                                 PR + CI (issue-body-only by default;
                                 auto-consumes `plan-light.md` +
                                 `plan-light.json` if both are present
                                 and the issue body hasn't drifted)
/stenswf:review <target>       → plan-only review; slice-mode writes
                                 `.stenswf/<issue>/review/slice.md`;
                                 PRD-mode writes `prd-review.xml` (and
                                 `apply` later summarises it on the PR)
/stenswf:apply <target>        → slice-mode: interactive apply + close;
                                 PRD-mode: themed cleanup PR; both verify a
                                 finding before fixing it, and a rollback
                                 needs explicit approval
```

`review` and `apply` auto-detect **mode** from the target issue's
`<!-- stenswf:v1 ... -->` front-matter `type:` field (set by
`prd-from-grill-me` / `prd-to-issues` / `triage-issue`). No labels are
used anywhere.

- `type: PRD` → PRD-mode (capstone review / themed cleanup).
- `type: bug-brief` → PRD-mode capstone when `capstone_due` says so, else
  slice-mode-on-children. See
  [references/mode-detection.md](references/mode-detection.md).
- `type: slice — HITL|AFK|spike` → Slice-mode.

PRD-mode and bug-brief-mode `review` are **gated**: refuse to run
while any child slice is still open (queried by body reference
`"Parent PRD" "#N"`, not by labels). Close abandoned slices before
re-running. `review-loop` and `apply-loop` instead take the mode from the
[PR context](references/pr-conversation-loop.md#pr-context): PRD mode
reviews only the PR's diff, ungated, and fixes on the PR branch.

### Choosing the right path

Three ways to take a slice issue from creation to merged PR:

- **Lite shortest — `/stenswf:ship-light <issue>`.** Issue body IS the
  spec. Single session. Use when ALL:

  - Slice is neither `files>15` nor `cross-module`
    ([definitions](references/front-matter-schema.md#blast-radius-disqualifiers)),
    no schema migration.
  - ACs are crisp checkbox items (no "figure out X" wording).
  - `lite_eligible: true` in the issue body front-matter (set by `prd-to-issues`).
  - No open `Blocked by`.

  **Manual override.** A slice marked `lite_eligible: false` whose
  disqualifier is `files>15` or `cross-module` may carry a
  `lite_override: <reason>` front-matter field to force the lite path
  (e.g. mechanical renames, codemod-driven sweeps). `schema-migration`
  and `arch-unknown` cannot be overridden — they signal work the lite
  path is structurally unfit to handle. Honored overrides are logged
  via `user_override`. See
  [references/front-matter-schema.md](references/front-matter-schema.md).

  **HITL escape hatch.** A HITL slice is lite-shaped work with
  irreducible judgment calls still outstanding, listed in a required
  `## Open judgment calls` section. When HITL is the **sole** remaining
  blocker — every other envelope check having passed first — an
  **attended** `plan-light` / `ship-light` run interviews the user
  through those calls (2–3 researched alternatives, cited
  industry-leader precedent, weighed by structural soundness rather
  than build effort), then atomically swaps in `## Resolved judgment
  calls` plus a `hitl_resolved` attestation and continues lite. More
  than 3 calls, or coupled ones, route heavy instead. `type`,
  `lite_eligible`, and `disqualifier` stay as written — the HITL
  provenance is not erased. Unattended runs route heavy, and the driver
  hands the slice back. Protocol:
  [references/hitl-escape-hatch.md](references/hitl-escape-hatch.md);
  gate states and attestation form:
  [references/extractors.md](references/extractors.md).

- **Lite guided — `/stenswf:plan-light <issue>`, then
  `/stenswf:ship-light <issue>`.** Writes an advisory `plan-light.md` to
  `.stenswf/<issue>/`. Use when the issue would qualify for the lite
  shortest path but a written plan will help — e.g. task ordering is
  non-obvious, or you want an assumptions record. To walk away while it
  runs, start the driver unattended instead ([Coordinated
  runs](#coordinated-runs)).

- **Full pipeline — `/stenswf:plan` + `/stenswf:ship`.** Full local
  plan tree with per-task subagent dispatch, prompt caching, drift
  detection, archived state. Use when ANY:

  - `files>15` or `cross-module`, schema/migration involved, architecturally
    uncertain.
  - HITL slice with coupled judgment calls, or more than 3 of them
    (fewer and independent → the escape hatch above).
  - `lite_eligible` absent, or `false` for an unresolved **non-HITL**
    envelope blocker with no applicable override. A HITL-only slice
    also carries `lite_eligible: false` (plus `hitl-cat3`) by design —
    that one the hatch clears.
  - Either light skill returned `ROUTE_HEAVY` for this issue.

Both light skills' preflight gates abort cleanly to `plan` + `ship` if
a slice doesn't qualify — nothing is posted to the issue on abort.

### Recommended tier routing

Each row is the skill's role and default tier when a coordinator dispatches
it; attended, start the session at it. Run the coordinator at `strong/high`: a
lower caller effort lowers every default above it that still meets its task
minimum there ([Rails](references/subagent-tiers.md#rails)).

| Skill | Tier | Rationale |
|---|---|---|
| `/stenswf:wayfinder` | `strong/high` | Breadth-first fog-mapping + destination naming across a large, unclear space |
| `/stenswf:triage-issue` | `strong/high` | Backward tracing + root-cause analysis on unfamiliar code |
| `/stenswf:grill-me` | `standard/medium` | Fast interactive Q&A; relentlessness over depth |
| `/stenswf:prd-from-grill-me` | `strong/high` | Long-context design synthesis; industry-pattern research |
| `/stenswf:prd-to-issues` | `standard/medium` | Structured slicing; tight templates |
| `/stenswf:plan` | `strong/high` | Architecture, invariants, deep file-structure reasoning |
| `/stenswf:ship` | `standard/high` | Orchestrates per-task subagents when attended; works each task itself when coordinated |
| `/stenswf:plan-light` | `strong/high` | Bounded single artifact that settles judgment calls for a `standard` shipper |
| `/stenswf:ship-light` | `standard/high` | Single-session lite path; preflight-gated |
| `/stenswf:visual-pr` | `standard/medium` | Standalone PR description; ship, ship-light and apply PRD-mode load it in body-only mode |
| `/stenswf:review` | `strong/high` | Capstone synthesis; 5-axis architectural critique |
| `/stenswf:review-loop` | `strong/high` | Runs the review engine's passes on each PR head until it converges |
| `/stenswf:apply` | `standard/high` | Execution against a structured findings list |
| `/stenswf:apply-loop` | `standard/high` | Applies each pass's findings and answers PR threads until the loop converges |
| `/stenswf:improve-codebase-architecture` | `strong/high` | Hot-spot exploration, deletion-test judgment and before/after design synthesis |

Subagents a skill dispatches pick their own model class and effort per
[references/subagent-tiers.md](references/subagent-tiers.md).
Every question a skill asks the owner is worded per
[references/owner-questions.md](references/owner-questions.md).

Craft skills (`tdd`, `clean-code`, `lint-escape`, etc.) run in whatever
parent session invokes them — no separate routing.

### Craft skills (invoked by the above, or standalone)

| Skill | Purpose |
|---|---|
| `/stenswf:clean-code` | Readability, simplicity, SOLID/DRY/KISS |
| `/stenswf:tdd` | Red-green-refactor; integration-style tests |
| `/stenswf:lint-escape` | Tiered protocol for unresolvable lint/type errors |
| `/stenswf:architecture` | Architectural decision guidance |
| `/stenswf:codebase-design` | Deep-module vocabulary (module, interface, depth, seam, adapter, leverage, locality), deletion test, design-it-twice |
| [`/stenswf:review-10x`](skills/review-10x/SKILL.md) | Find how to make a named code path 10× better (speed unless you name reliability, memory use or cost) and plan the change most worth adopting; user-invoked only |
| `/stenswf:show-me` | Views (trees, pseudocode, Mermaid, focused HTML asides) where they clarify a decision |
| `/stenswf:visual-pr` | PR description: why, special things to note, change outline |
| `/stenswf:deliberate` | Work a blocking tension out with a peer agent (agent A) |
| `/stenswf:deliberate-peer` | Take up the deliberation at a given path as the challenger (agent B) |
| `/stenswf:brevity` | Plain-English brevity for internal reasoning (full prose for artifacts) |

> Refactor-focused skills (`plan-reviewer`, `test-file-compaction`, etc.) moved to the sibling [`stenswr`](../stenswr/) plugin. Invoke them explicitly as `/stenswr:<skill>` when needed — `stenswf` no longer invokes them implicitly.

Conventional Commits formatting follows the canonical spec at
[references/conventional-commits.md](references/conventional-commits.md).
`plan`, `ship`, `ship-light`, and `apply` reference the spec inline
at their commit steps — no separate skill load needed.

---

## TDD-as-lens

`tdd` runs as a *lens*, not a quota. Loading it = "agent now knows
behavior-only-test discipline + RED-first." Not loading it = "no
behavior change here, don't bother." Detection of *behavior change*
is the gate, not test writing.

**AC tagging.** Every AC checkbox on every issue body MUST carry one
of two tags as its first parenthesised token:

```markdown
- [ ] (behavior) Returns 401 on missing token
- [ ] (structural) Rename `FooFactory` to `FooBuilder`; all call sites updated
```

`prd-to-issues` and `triage-issue` emit tags from intent. `plan` /
`plan-light` re-validate against the classifier. `ship` /
`ship-light` re-validate at three checkpoints (pre-dispatch,
pre-test, pre-push rubberduck) — **ship wins on conflict.** Untagged
ACs are a hard `contract_violation`; no safe-default.

**Refactor-time bad-test audit.** A test that breaks during refactor
of code with no observable behavior change is implementation-coupled
and MUST be rewritten to the public interface or deleted with
justification. Behavioral coverage MUST NOT decrease. `ship` Phase 2 +
`ship-light` Phase 3 run this audit inline; `review/slice.md`
carries it as a capstone Test-quality perspective.

Full contract — classifier, manifest schema, ceremony
invariant — at
[references/behavior-change-signal.md](references/behavior-change-signal.md).

---

## Deepening lens

`codebase-design` runs as a *lens* the way `tdd` does: detection is the
trigger, loading the skill is the lens, and whether a finding is raised
follows from its demonstrated consequence.

- **Trigger.** Slice review runs a read-only deepening subagent whenever the
  diff (staged, or review-loop's commit range) changes production code (`DEEPEN_HIT`: any file outside docs,
  data files and test paths). A PRD-scope PR runs it in Axis 3, the
  capstone never. It runs once per PR, like the review rubric, thermo once
  per delivery; an unread or unposted record retries it
  ([decision](../../docs/stenswf/decisions/2026-12-20-review-specialists-once.md)).
- **Ownership.** Deepening owns module structure — abstractions earning their
  keep, interface leaks, coupling, where logic lives. Thermo keeps code-level
  quality and hands module structure over.
- **Findings.** Thermo's four-line shape, merged into the existing review
  schemas. Severity follows consequence, never critical and never low; only problems the
  diff introduced or worsened are findings. Older friction becomes an
  uncounted follow-up pointing to `/stenswf:improve-codebase-architecture`.
- **Design time.** `plan`, `plan-light`, `tdd` and `prd-from-grill-me` link
  the same skill, so modules are judged in one vocabulary before and after
  code exists. Review never grills; the standalone skill does.
- **Judgment checks.** [tests/review-scenarios/](tests/review-scenarios/README.md)
  holds sample diffs with expected verdicts, run whenever the reviewer
  instructions change.

Contract: [references/deepening-subagent.md](references/deepening-subagent.md).
Rationale: [docs/stenswf/decisions/2026-10-14-deepening-lens.md](../../docs/stenswf/decisions/2026-10-14-deepening-lens.md).

---

## Security review

A read-only, zero-trust security subagent reviews each PR that changes code
or config, once, the cleanup PR included and the capstone not; other passes
do a light inline check. It reports only critical, high or medium weaknesses
the PR introduced or worsened, each proven, and never quotes a secret.
Weaknesses the code already had go to the local summary, never to the PR.

Contract: [references/security-subagent.md](references/security-subagent.md).
Rationale: [docs/stenswf/decisions/2026-12-22-security-specialist.md](../../docs/stenswf/decisions/2026-12-22-security-specialist.md).

---

## Review proofs

A reviewer asked to find problems finds them whether they exist or not.
`review` and `review-loop` therefore raise nothing they cannot prove.

- **No proof, no finding.** A claim about runtime needs an executed proof
  through an entry point a real user, caller, operator or attacker reaches,
  whatever its class. Calling internals with inputs no entry point produces
  proves nothing.
- **Severity floor.** Only Critical, High and Medium; Low only for prose
  accuracy in docs, comments, help text and agent instructions, and for a
  redundant or misplaced ADR.
- **Blocked by the environment.** Still blocked after provisioning and faking
  the external dependency, the claim is not a finding and goes to a human;
  `review-loop` then converges without approving the PR.
- **Implementer side.** `apply` and `apply-loop` never run a reviewer's
  proof: they reproduce the claim with their own test and reject one that
  only reproduces through internals.
- **Extra reviewers.** Reports from other harnesses or models, saved in the
  PR's `extra-reviews/` slot, are read by `review-loop` after its own pass and
  held to the same proof; nothing in them is run. The block for their prompt:
  [references/reviewer-environment.md](references/reviewer-environment.md).
- **Review rubric.** One set of questions for every slice PR, once per PR;
  the capstone leaves it to them. In driver runs
  a [plan review](references/plan-review.md) asks the first three of each
  plan before shipping.

Contract: [references/review-proof.md](references/review-proof.md).

---

## Interview lenses

`plan` Phase 1 and `prd-from-grill-me` route every substantive decision
through one research and classification procedure: read-only lens subagents
research the drafted questions first, decision-escalation decides who may
answer each, and the user sees only what stays heavy, plus final approval.

- **Responsibilities.** Research (the lens pass) → weighing
  (`decision-weighting`) → authority (`decision-escalation`, the only
  easy/heavy definition) → the caller (approval, recording, resume).
- **Lenses.** Design (`codebase-design`, `clean-code`), Strategy
  (`architecture`, decision-weighting), Precedent (conventions, decision
  anchors, docs, git history, open and closed issues, callers and contracts).
  The topology is a recorded hypothesis; the result format is the contract.
- **Gate.** Before any dispatch, the gate writes one line per drafted
  question to `gate.md`: settled from verified orientation evidence, or
  heavy, naming its trigger and the angles that route it to lenses.
  `scripts/subagent-prompt.sh` builds no lens prompt until every question has a
  valid line, and its `Gate:` summary line is shown before the first
  dispatch. Callers set no lens depth; a lens runs only when a question is
  routed to it, at most once per run, in parallel.
- **Verification.** Verdicts are hypotheses (`confirmed` / `rejected` /
  `inconclusive`) checked against code, requirements, decisions and tests,
  starting from the citations; disagreements are investigated; the caller runs
  a pre-mortem and prints one `Pre-mortem:` line per lens pass. Existing
  behavior never settles a `[business]` question.
- **Asks.** Heavy questions carry each option's evidence and downsides.
  `Keep` / `Exempt this work` / `Supersede` is asked only when proceeding needs
  an exception; an unchosen conflicting alternative is rejected without asking.
- **Lifecycle.** Easy decisions are listed under `Decided without asking`
  before approval; a vetoed line becomes a question. A changed premise reopens
  the conclusions that depended on it, with approval asked again if the
  approved design changed. On `plan --resume` only resolved decisions are
  pinned and parked ones come first. Unattended runs PARK their heavy
  questions and the final approval, then halt; a PRD
  session parks on an `Intake: <topic>` issue and resumes from it, never
  publishing a PRD around a parked question.
- **PRD stage.** Answers given earlier in the run pin their consequences, and
  the cross-module trigger fires only for a new boundary or an ownership
  change (decision-escalation `### At PRD stage`).

Contract: [references/interview-lenses.md](references/interview-lenses.md).
Rationale: [docs/stenswf/decisions/2026-10-16-interview-lenses.md](../../docs/stenswf/decisions/2026-10-16-interview-lenses.md),
[docs/stenswf/decisions/2026-12-11-prd-stage-escalation.md](../../docs/stenswf/decisions/2026-12-11-prd-stage-escalation.md),
[docs/stenswf/decisions/2026-12-19-lens-gate-artifact.md](../../docs/stenswf/decisions/2026-12-19-lens-gate-artifact.md).

---

## Subtractive pass (ponytail-lens)

A subtractive (YAGNI / laziest-that-works) lens runs as a self-review
pass at checkpoints stenswf already has — it **adds to** `clean-code` and
`tdd`, never overrides them. `plan` / `plan-light` apply it to the plan
(cut speculative tasks before code exists); `ship` Phase 2 and
`ship-light` Phase 3 apply it to the diff after green; `apply` carries
an anti-balloon guard. It deliberately does **not** run inside `review`,
keeping it out of the same pass as the opposite-pole `thermo-nuclear`
maintainability lens — `review` and the thermo subagent only honor the
`// ponytail:` marker, they never run the ladder.

The precedence rule (never override a recorded decision), the
safe/contentious classifier, the slice-`TYPE` reachability gate, and the
marker contract all live in the full contract:
[references/ponytail-pass.md](references/ponytail-pass.md).

Each reflection step prints one required
[evidence line](references/reasoning-effects.md#evidence-line): a count per question, naming each finding.

---

## Repository Structure

```
STEN-AGENT-SKILLS/                       ← Repo root
│
├── plugins/
│   └── stenswf/                         ← This plugin
│       ├── plugin.json                  ← Manifest (both platforms)
│       ├── references/                  ← Lazy-loaded reference bodies
│       │   ├── front-matter-schema.md
│       │   ├── extractors.md
│       │   ├── mode-detection.md
│       │   ├── drift-check.md
│       │   ├── brevity-load.md
│       │   ├── owner-questions.md       ← How every question to the owner is worded
│       │   ├── live-check.md            ← Asking the owner to look at the live system
│       │   ├── context-hygiene.md
│       │   ├── decision-anchor-link.md
│       │   ├── coordination.md          ← Core contract; on demand:
│       │   ├── coordination-recovery.md ←   resume, replay policy
│       │   ├── coordination-dispatch.md ←   SUBAGENT_REQUEST steps
│       │   ├── coordination-triage.md   ←   triage handoff
│       │   ├── coordination-monitor.md  ←   coordinator only
│       │   ├── deliberation-loop.md
│       │   ├── reviewer-environment.md  ← Block for an extra reviewer's prompt
│       │   ├── pr-ci-merge.md
│       │   ├── feedback-log.md
│       │   ├── feedback-session.md
│       │   ├── prd-template.md
│       │   ├── issue-template.md
│       │   ├── bug-brief-class.md
│       │   ├── out-of-scope-memory.md
│       │   ├── plan-task-template.md
│       │   ├── plan-artifact-schemas.md
│       │   ├── conventional-commits.md
│       │   ├── behavior-change-signal.md
│       │   ├── ponytail-pass.md
│       │   ├── reasoning-effects.md
│       │   └── wayfinder-map.md
│       ├── scripts/                     ← Shared executables
│       │   ├── config.sh
│       │   ├── run-record.sh
│       │   ├── heartbeat.sh
│       │   ├── base-ref.sh
│       │   ├── repo-root.sh
│       │   ├── log-issue.sh
│       │   ├── branch-slug.sh
│       │   ├── archive-closed.sh
│       │   ├── clean-tree-gate.sh
│       │   ├── inherit-decisions.sh
│       │   ├── extractors.sh
│       │   ├── pr-threads.sh
│       │   ├── capstone-summary.sh
│       │   ├── route.sh
│       │   ├── deliberation.sh
│       │   ├── ensure-stenswf-dir.sh
│       │   ├── open-html.sh
│       │   └── wayfinder.sh
│       ├── tests/                       ← Behavior suites + fixtures
│       │   ├── run.sh                  ← Runs them all, in parallel
│       │   ├── pr-threads.test.sh
│       │   ├── route.test.sh
│       │   ├── deliberation.test.sh
│       │   ├── wayfinder.test.sh
│       │   ├── show-me.test.sh
│       │   ├── visual-pr.test.sh
│       │   └── fixtures/
│       ├── skills/                      ← All plugin skills
│       │   ├── plan/
│       │   ├── ship/
│       │   ├── plan-light/
│       │   ├── ship-light/
│       │   ├── review/
│       │   ├── review-10x/
│       │   ├── apply/
│       │   ├── deliberate/
│       │   ├── deliberate-peer/
│       │   ├── wayfinder/
│       │   ├── grill-me/
│       │   ├── prd-from-grill-me/
│       │   ├── prd-to-issues/
│       │   ├── triage-issue/
│       │   ├── improve-codebase-architecture/
│       │   ├── bootstrap/
│       │   ├── clean-code/
│       │   ├── tdd/
│       │   ├── lint-escape/
│       │   ├── architecture/
│       │   ├── codebase-design/
│       │   ├── show-me/
│       │   ├── visual-pr/
│       │   ├── coordinate/
│       │   └── brevity/
│       └── README.md                    ← This file
│
├── skills/                              ← Standalone skills (not bundled)
└── ...
```

---

## How the namespace works

The `name` field in `plugin.json` (`"stenswf"`) is automatically used by both Claude Code and Copilot CLI as a command prefix for all skills in the plugin:

```
Plugin name:  stenswf
Skill folder: plan     →  /stenswf:plan
Skill folder: ship     →  /stenswf:ship
Skill folder: tdd      →  /stenswf:tdd
...
```

> ⚠️ The `name` field inside each `SKILL.md` is plain kebab-case with **no prefix**. The platform adds the prefix automatically. Writing `stenswf:plan` in the `name` field causes the skill to silently fail to load.

Skill-to-skill references inside a SKILL.md body use bare names too (e.g. `` `brevity` ``, `` `tdd` ``, `` `clean-code` ``). The loader resolves them within the plugin — do not treat them as filesystem paths.

When a skill runs a script, write the call as `bash "{plugin}/scripts/<name>.sh"` or `source "{plugin}/scripts/<name>.sh"` (a skill's own script: `"{plugin}/skills/<skill>/scripts/<name>.sh"`), and open the SKILL.md with the Paths header; [references/paths.md](references/paths.md) says how the agent resolves `{plugin}`. Commands run from the repo root, never from the skill directory. Links to a companion reference file stay relative (for example `../../references/extractors.md`). Do not hardcode `plugins/stenswf/...` or depend on a platform's plugin-root variable, which only one harness substitutes; installed plugins are relocated out of the repository layout.

A skill or script reaches GitHub only through [scripts/forge.sh](scripts/forge.sh), by the operation's name: `bash "{plugin}/scripts/forge.sh" issue_get body 12`. Its header lists the operations and what each prints. Only its backend, [scripts/forge/github.sh](scripts/forge/github.sh), calls `gh`, through GitHub's REST API, so a host that refuses GraphQL (a Claude Code cloud session) works too. `forge.sh check` says what a host lacks. Only GitHub is supported; another host would be another backend file.

---

## Install — GitHub Copilot CLI

GitHub Copilot CLI only supports plugins via a registered marketplace —
direct install from a local path or `OWNER/REPO:PATH` is no longer
supported.

```bash
# Register the marketplace (once per machine)
copilot plugin marketplace add stevenengland/sten-agent-skills

# Browse available plugins
copilot plugin marketplace browse sten-agent-skills-marketplace

# Install
copilot plugin install stenswf@sten-agent-skills-marketplace
```

### Verify

```bash
copilot plugin list
# → stenswf  <version>

/stenswf:plan 123
```

---

## Install — Claude Code

Claude Code discovers plugins via a repo-level `.claude-plugin/marketplace.json`.

```
# Register the marketplace (once)
/plugin marketplace add stevenengland/sten-agent-skills

# Install
/plugin install stenswf@sten-agent-skills
```

### Project-scoped (auto-discovered)

Copy the plugin into the project you want to use it in:

```bash
cp -r plugins/stenswf /path/to/your-project/.claude/plugins/stenswf
```

Claude Code discovers and loads it automatically. Reload if already running:

```
/reload-plugins
```

---

## Typical end-to-end flow

0. **(Optional) Chart the fog.** `/stenswf:wayfinder` → when the idea is too big
   for one `grill-me` / `prd-from-grill-me` session, chart it as a shared map of
   investigation tickets and resolve them one at a time until the way is clear.
   Skip when the idea already fits a single PRD interview.
1. **Capture the idea.** `/stenswf:grill-me` → shared understanding.
2. **Write the PRD.** `/stenswf:prd-from-grill-me` → issue filed with
   `type: PRD` front-matter; PRD base SHA (origin/<default-branch>) recorded
   in front-matter (`prd_base_sha`).
3. **Break it down.** `/stenswf:prd-to-issues` → vertical-slice issues,
   each with `type: slice — HITL|AFK|spike` front-matter.
4. **For each slice:**
   - **Lite shortest** (`lite_eligible: true` in the issue body front-matter):
     1. `/stenswf:ship-light <slice-N>` → branch, TDD, PR, CI green in
        one session. No local plan. Auto-consumes `plan-light.md` if
        present (and current).
   - **Lite guided** (borderline-lite, plan helps):
     1. `/stenswf:plan-light <slice-N>` → writes
        `.stenswf/<slice-N>/plan-light.md` + `plan-light.json`.
     2. `/stenswf:ship-light <slice-N>` → consumes both if both are
        current.
   - **HITL slice** whose only blocker is HITL (`disqualifier:
     hitl-cat3`): run `/stenswf:plan-light <slice-N>` or
     `/stenswf:ship-light <slice-N>` **attended** — see the HITL escape
     hatch under "Choosing the right path" above.
   - **Full path** (`files>15`, `cross-module`, unresolvable HITL, or
     `lite_eligible: false`):
     1. `/stenswf:plan <slice-N>` → writes `.stenswf/<slice-N>/` locally:
        manifest, per-task fragments, pre-assembled `stable-prefix.md`.
     2. `/stenswf:ship <slice-N>` → dispatches one subagent per task
        (`cat tasks/T<id>.md`), updates manifest as it goes, watches
        CI. `.stenswf/<slice-N>/` goes to `.archive/` once the PRD is closed.
   - *(optional, all paths)* `/stenswf:review <slice-N>` → slice-mode
     suggestions at `.stenswf/<slice-N>/review/slice.md`.
   - *(optional, all paths)* `/stenswf:apply <slice-N>` → interactive
     apply + close.
5. **When all slices are shipped (or closed as abandoned), in slice scope:**
   In PRD scope (`prScope=prd`) the one PR closes the PRD and no capstone
   runs. On a PRD with a feature branch, `/stenswf:coordinate <PRD-N>` opens the
   final PR instead of both steps.
   1. `/stenswf:review <PRD-N>` → PRD-mode 5-axis capstone review,
      written to `.stenswf/<PRD-N>/review/prd-review.xml`.
   2. `/stenswf:apply <PRD-N>` → PRD-mode themed cleanup PR; posts a
      short `<prd-review>` summary on the PR as a comment for team visibility;
      archives local tree on merge, or at once when zero findings close the
      PRD.

### Local plumbing overview

> **Per-clone setup:** `.stenswf/` is excluded via `.git/info/exclude`
> (not `.gitignore`), so nothing under it is ever committed. Each
> developer must run `/stenswf:bootstrap` once after cloning to install
> the exclusion rule.

```
.stenswf/                      (excluded per-clone via .git/info/exclude; per-developer)
├── <issue>/                   (active plan + execution state)
│   ├── manifest.json          (heavy-plan: materialised state: tasks[], pr, hashes)
│   ├── concept.md             (heavy-plan: issue body snapshot for drift detection)
│   ├── stable-prefix.md       (heavy-plan: verbatim dispatch prefix for prompt caching)
│   ├── conventions.md         (heavy-plan: verbatim from slice body)
│   ├── decisions.md           (cross-skill decision anchor; see section below)
│   ├── house-rules.md, design-summary.md, acceptance-criteria.md,
│   │   file-structure.md, review-step.md
│   ├── tasks/T10.md, T20.md …  (heavy-plan: self-contained task fragments)
│   ├── evidence/              (plan / plan-light: probe scripts and their output, lint-<conflict>.txt records; no patches)
│   ├── plan-light.md          (plan-light: single advisory plan, if used)
│   ├── plan-light.json        (plan-light: 5-field identity stub + source_signature + behavior_change_acs)
│   ├── lite-notes.md          (plan-light / ship-light: soft constraints for review)
│   ├── pr-evidence.md         (ship / ship-light / apply PRD: evidence sections, appended byte for byte)
│   ├── pr-region.md           (visual-pr: its own sections — Why, Special things, Change outline)
│   ├── pr-description.md      (visual-pr: complete PR body; PR_BODY_FILE points here)
│   ├── show-me-<slug>.html    (show-me / visual-pr: local HTML asides, never committed)
│   ├── review/slice.md OR review/prd-review.xml
│   └── apply-state.json
├── .show-me/                  (show-me HTML asides when no issue is in play)
├── pr-<number>/               (standalone visual-pr on a non-stenswf PR: description.md, region.md)
└── .archive/<issue>-<date>/   (cold storage; a slice's tree once its PRD is closed)
```

Outside a stenswf workflow (no `bootstrap`), `scripts/ensure-stenswf-dir.sh` creates these folders and adds `.stenswf/` to the clone's `git rev-parse --git-path info/exclude` before the first write. Outside a git repo, or inside the plugin itself, it refuses and writes nothing; `show-me` and `improve-codebase-architecture` then write their HTML to `${TMPDIR:-/tmp}/stenswf-show-me/`.

Heavy-plan and plan-light artifacts coexist peacefully — neither skill
touches the other's files. A slice is heavy-planned iff `manifest.json`
exists; light-planned iff `plan-light.json` exists. If both happen to
exist (e.g. you re-planned), they remain independent: `ship` reads the
heavy tree, `ship-light` reads only the plan-light artifacts.

**`decisions.md` lives alongside both** — the cross-skill decision
anchor. Every lifecycle skill either reads or appends to it; see the
[Decision Anchor Contract](#decision-anchor-contract) section below.
Unlike the heavy/light split, the anchor is path-agnostic: any skill
that touches an issue may contribute.

Subagents dispatched by `ship` read `stable-prefix.md` + exactly one
`tasks/T<id>.md` — no `awk` extraction on the hot path, no plan-comment
fetches. Prompt caching hits on dispatches 2..N because the prefix is
byte-identical across dispatches.

### Drift detection

`ship`, `plan --resume`, `review`, and `apply` re-hash the current
issue body on start and compare against
`manifest.json:concept_sha256` + per-section hashes. On mismatch they
present `(r)e-plan / (c)ontinue / (a)bort`. `plan --resume` preserves
completed task SHAs and regenerates the rest.

Code drift needs no check: plans are intent plus anchors, so `ship`'s
executor reads each file at HEAD, adapts to moved code, reports each
change as `adapted:`, and stops only when the code contradicts a Goal,
an AC, a Convention or a decision (the DRIFT RULE in
[`references/drift-check.md`](references/drift-check.md#code-drift)).

`ship-light` uses a lighter mechanism for plan-light artifacts: it
recomputes a sha256 over the issue body's `What to build` ∥
`Conventions (from PRD)` ∥ `Acceptance criteria` ∥
`Resolved judgment calls` sections and compares to
`plan-light.json:source_signature`. On mismatch the plan is silently
ignored and `ship-light` proceeds from the issue body — no prompt, no
deletion. The 4th section is absent (and so contributes nothing) on
every slice the HITL escape hatch did not touch.

## Coordinated runs

A skill dispatched by a coordinator session runs **coordinated**: it never
prompts, hands each checkpoint back as a tiered `DECISION_NEEDED`, ends a
handover with a `NEXT_STEP` line, and a coordinated `ship` works every task
inline as the run's one git writer. The coordinator loads
[`/stenswf:coordinate`](skills/coordinate/SKILL.md). Contract:
[references/coordination.md](references/coordination.md), whose core every
worker reads, with recovery (resume and the default-deny
[replay policy](references/coordination-recovery.md#replay-policy)),
dispatch, triage-handoff and coordinator-only monitoring files read on
demand; tiers:
[decision-escalation](references/decision-escalation.md#checkpoint-tiers-coordinated-runs);
rationale: [decision record](../../docs/stenswf/decisions/2026-12-13-coordinated-runs.md).

With an issue argument, `/stenswf:coordinate N` drives N, attended, to
reviewed PRs that are conflict-free at the reviewed SHA. It never merges into
the default branch: that merge is always yours.
Branch protection (required reviews, an up-to-date rule) is still the
owner's to check, and a PR GitHub reports as conflicting comes back blocked. N may be a raw request, a PRD, a bug brief
or a slice at any step. The driver reads `prScope` like every other skill
(env, git config, then the default) and names it in every brief
([Brief](skills/coordinate/SKILL.md#brief)). Text after N
(`/stenswf:coordinate N Also look into …`) goes to every worker as your context.

In slice scope, the default, each slice of a PRD ships on its own PR, and
each PR goes through the review loops, the checks and the merge check. A new
PRD of two or more slices then needs **one merge from you**: the driver starts a feature branch,
`prd/<N>-integration`, merges each slice PR there once it is ready, closes that
slice, takes in the default branch when all are done, and opens the one final
PR. That PR's review loop covers the whole feature and is the capstone; it also
lists what the slice PRs left open and works in what you wrote on them, before
or after they merged. A slice PR that is red, in conflict, capped or waits for an
answer is held, and the rest goes on; `ciMode=skip` does not let a red one
through. To take the slice merges back at any time, set
`git config stenswf.ownerReview slice`: the PRD keeps its feature branch, and the
driver hands its ready slice PRs to you. If your CI runs only for PRs into the
default branch, let it run for `prd/**` too, or the driver holds the slices
([rules](references/coordination-route.md#feature-branch)). Give a feature branch
up by telling the driver so. A manual `ship` or `ship-light` joins a feature
branch that exists, and its merge is yours; it never starts one.

Everything else, `ownerReview=slice`, a PRD already on its way (a slice has a branch or PR, or is done), a single slice
and a bug brief, ships into the default branch, and you merge each PR. One
run ships every slice that can start, then hands back once for the PRD,
listing each PR's verdict and what waits; a slice whose blocker is not
merged waits. Merge what is ready and re-run the same command: the next run
goes on from there. Once every slice is closed, it routes the PRD's
capstone `review` and `apply`, against the merged code, or closes a bug
brief once each slice's PR has merged. Before each writer it checks out the
branch that writer starts on, and each new planner reads freshly fetched
code. Started on one slice, it drives that slice alone, never its sibling
slices, in a run of its own. With `prScope=prd`
(`STENSWF_PR_SCOPE=prd` or `git config stenswf.prScope prd`), the manual
override, a PRD's slices ship into one PR instead.

After an interruption, the same command resumes it: on the issue you
started it on, or on another that leads to the same goal (the request, or
the PRD or bug brief it became). Started on a slice in slice scope, a run
drives that slice alone, so re-entering on a slice never resumes its
PRD's run.
Started with `STENSWF_UNATTENDED`, it parks the owner's questions on their
issues and goes on ([unattended](references/coordination-route.md#unattended)).
For one slice unattended, start `/stenswf:coordinate <slice>` with
`STENSWF_UNATTENDED=1`, and `STENSWF_PR_SCOPE=slice` if your git config sets
`prd`. Rules:
[references/coordination-route.md](references/coordination-route.md);
rationale: [decision record](../../docs/stenswf/decisions/2026-12-16-coordinate-driver.md),
[one PR per slice](../../docs/stenswf/decisions/2026-12-17-slice-scope-driver.md).

## Policy configuration

Personal settings live in git config section `stenswf` (the clone's, then
your global one), never in a committed file. A non-empty `STENSWF_<KEY>`
env var overrides both; with nothing set, stenswf behaves as before, apart
from the [corrections](../../docs/stenswf/decisions/2026-12-13-coordinated-runs.md#corrections)
and `ownerReview`: set `git config stenswf.ownerReview slice` to merge each
slice of a coordinated PRD yourself.
Read them with `stenswf_config <key>` from [scripts/config.sh](scripts/config.sh).

| Key | Values | Default | Env override |
|---|---|---|---|
| `publishPrBody` | `true`, `false` | `true` | `STENSWF_PUBLISH_PR_BODY` |
| `publishIssueComment` | `true`, `false` | `true` | `STENSWF_PUBLISH_ISSUE_COMMENT` |
| `publishTrailers` | `true`, `false` | `true` | `STENSWF_PUBLISH_TRAILERS` |
| `idLabels` | `true`, `false` | `true` | `STENSWF_ID_LABELS` |
| `ciMode` | `watch`, `final-only`, `skip` | `watch` | `STENSWF_CI_MODE` |
| `baseRef` | any ref ([Base ref](references/coordination.md#base-ref)) | unset (read the working tree) | `STENSWF_BASE_REF` |
| `prScope` | `slice`, `prd` | `slice` | `STENSWF_PR_SCOPE` |
| `ownerReview` | `capstone`: one PR to merge per PRD; `slice`: one per slice. Read when the driver starts a PRD, and again before it merges a slice PR ([feature branch](references/coordination-route.md#feature-branch)) | `capstone` | `STENSWF_OWNER_REVIEW` |
| `tiers` | `role=class/effort` entries ([Overrides](references/subagent-tiers.md#overrides)) | unset (starting points) | `STENSWF_TIERS` |
| `batchSize` | a positive whole number: the most tasks one coordinated `ship` worker works ([batches](skills/ship/dispatch.md#batches)) | `10` | `STENSWF_BATCH_SIZE` |

The driver reads `prScope` the same way, once per run, and names it in
every worker's brief ([Brief](skills/coordinate/SKILL.md#brief)).
The publishing and `idLabels` keys apply in
[scripts/publish-decisions.sh](scripts/publish-decisions.sh).
`ciMode=final-only` leaves CI to `apply-loop`'s final watch of the converged
head ([CI mode](references/pr-ci-merge.md#ci-mode)); stenswf never cancels a
run, so give the workflow a `concurrency` group with `cancel-in-progress: true`.
`prScope=prd` ships a PRD's slices on one branch and PR, whose body carries no decisions block
([PRD scope](references/pr-ci-merge.md#prd-scope)).
`tiers` resolves per entry: read it with `stenswf_config_sources tiers`
(`stenswf_config tiers` refuses). With the owner's `*=fast/low`, triage's
`cannot-locate` turns `inconclusive`: its
`strong` recheck is pinned lower. "thermo-reviewer at strong/high", then
"everything at fast/low", leaves `thermo-reviewer` at `fast/low`.

## Decision Anchor Contract

Every lifecycle skill contributes to a single persistent, reviewer-facing
memory of **decisions that would otherwise be lost**:
`.stenswf/<N>/decisions.md`. Any reviewer — the `review` skill, a future
reviewing skill, or an external tool looking at diffs — can consult one
artifact to answer *"why this, not the obvious alternative?"* beyond what
the issue body, diff, and PR body disclose.

### What qualifies as an entry

Record only if **both** tests pass:

1. **Grep-blame test.** Someone doing `git blame` on the resulting code
   would ask *"why this and not an obvious alternative?"*.
2. **Surfaces test.** The answer is **not** already findable in
   `conventions.md`, `CLAUDE.md`/`AGENTS.md`, the commit message, or the
   PR body.

### What is NOT an entry

- Following `conventions.md` or `CLAUDE.md` verbatim (convention IS the
  answer).
- Local helper extraction inside established naming rules.
- Codebase-analog mirroring when no alternative was considered.
- Silent Phase-2 resolutions in `ship-light` / `plan-light` whose answer
  is "mirror the analog" — those stay in PR body `## Notable assumptions`
  (transient review surface) or in `plan-light.md`'s `## Assumptions`
  section (phase artifact). They are non-decisions and do not belong in
  the durable anchor.
- Anything you could redirect a reader to by one-line comment in the
  commit message.

### Categories (only two)

- **`arch`** — architectural calls: deep module extractions, dependency
  shape, boundary choices, protocol selection, state-machine vocabulary.
  Contradictions by later diffs are auto-**High** severity.
- **`decision`** — non-arch calls that pass both tests: AC
  interpretations, non-obvious dependency picks, rubberduck-rejected
  alternatives, drift-accept meta-entries. Contradictions are
  **Medium**, upgraded to **High** if the entry's `Refs:` contains
  `AC#`.

`assumption`, `bikeshed`, and `override` are **not** categories.
`override` is a relationship expressed via the `Supersedes:` field; an
override of an `arch` entry is itself category `arch`.

### Schema

```markdown
### D<n> — <title ≤60 chars, imperative, no period>

- **Category:** decision | arch
- **Source:** <skill-name>
- **Rationale:** <≤180 chars, "why this, not the obvious alternative">
- **Refs:** <AC#N, T<id>, path/to/file, sha7 — comma-sep, ≤8 tokens>
- **Supersedes:** D<n> — <≤100-char reason>   <!-- omit if none -->
- **Status:** parked                          <!-- omit unless parked -->
```

`Status:` is the only optional-by-state field: present exactly while a
heavy decision is unanswered (see *Parked decisions* in
[decision-anchor-link.md](references/decision-anchor-link.md)), removed
when the anchor is resolved. `parked` is its only value. It must be a
field line like every other — a bare `status: parked` paragraph in the
entry body is the legacy form, still parsed, but no longer written.

- IDs are **local** to the file (`D1`, `D2`, …). Cross-file refs use
  path + anchor: `.stenswf/42/decisions.md#D3`.
- Supersession = append a new entry **and** strikethrough the ID in the
  old entry's header: `### ~~D<n>~~ — <title>`. Never rewrite an old
  entry's body.
- `Refs:` **must** list every file path the decision implicates. This
  is what makes external file-driven grep discovery work.

Superseded header stays readable top-to-bottom; `grep -E '^### D[0-9]+ '`
returns **active** entries only (strikethrough won't match the pattern).

### Inherited PRD stubs

When `prd-to-issues` creates a slice, it copies every active PRD entry
into the slice's anchor as a **reference stub** — no rationale inline:

```markdown
### D<n> — <title> (inherited from #<PRD>)

- **Category:** <inherited>
- **Source:** #<PRD>/D<n>
- **Refs:** <inherited refs>
```

Reader who needs the "why" does one hop:
`awk '/^### D<n> /,/^### /' .stenswf/<PRD>/decisions.md`.

Existing slice stubs are **frozen once inherited** — a rerun never updates
or removes them if the PRD later supersedes an entry. Reruns are idempotent
and append only active PRD IDs not already used by an active or superseded
slice entry. This matches the file-local, never-reused ID contract.

### Conciseness caps (hard)

| Field | Cap | On overflow |
|---|---|---|
| Title | 60 chars | Truncate with ellipsis + one-line warning |
| Rationale | 180 chars | Truncate + warning; if frequent, the entry is two entries |
| Refs | 8 tokens | Truncate + warning |
| Supersedes reason | 100 chars | Truncate + warning |

If a slice accumulates **>10 entries**, the writer emits a soft
warning: *"decisions.md has N entries — consider whether this slice
needs splitting."* No hard cap.

### Write contract (per skill)

| Skill | Writes? | When | Category | Typical count |
|---|---|---|---|---|
| `prd-from-grill-me` | yes | Step 5 seeding | arch, decision | 5–15 |
| `prd-to-issues` | yes | Step 6 (stubs) | inherited | N PRD actives |
| `plan` | yes | Phase 1 interview + Phase 2 write | decision, arch | 2–6 |
| `plan-light` | rare | Phase 3 batch (genuine decisions only) | decision | 0–1 |
| `ship` | yes | drift `(c)ontinue`, rare BLOCKED override | decision | 0–2 |
| `ship-light` | rare | Phase 3 rubberduck-rejected alternatives | decision | 0–2 |
| `review` | **no** | — (findings go to `review/slice.md`) | — | 0 |
| `review-loop` | **no** | — | — | 0 |
| `apply` | yes | Phase 2 override implementation | matches superseded | 0–N |
| `apply-loop` | yes | via the borrowed `apply` engine | matches superseded | 0–N |
| `deliberate` | yes | always, on an accepted proposal | decision, arch | 1–3 |
| `deliberate-peer` | **no** | — (peers argue; A records) | — | 0 |

Writers never ask the user for confirmation of routine anchor
operations. Truncation warnings are informational. Supersession is
silent.

Writing an entry and publishing it are separate contracts — for who
publishes where, see [Publication](#publication) below. It is the one
place that mapping is stated.

### Read contract (reviewers)

`review` (and any future reviewer) reads `decisions.md` as a **third
input** alongside the issue body and the diff. Slice-mode Perspective 2
and PRD-mode Axis 1 (Alignment) check the diff against the anchor's
active entries; contradictions surface as findings per the severity
table above.

Absence of `decisions.md` is a context note, not a finding. A seed
comment like `<!-- Seeded by ship-light (upstream phases skipped) -->`
tells the reviewer that some upstream phases didn't run.

### Bootstrap snippet (canonical)

Every writer runs this before its first append in a session:

```bash
D=".stenswf/$ARGUMENTS"
mkdir -p "$D"
if [ ! -f "$D/decisions.md" ]; then
  cat > "$D/decisions.md" <<EOF
# Decisions — #$ARGUMENTS

<!-- Seeded by <skill-name>. Schema/recipes: plugins/stenswf/README.md#decision-anchor-contract -->

EOF
fi
```

### Append snippet (canonical)

```bash
D=".stenswf/$ARGUMENTS"
# max id across active + superseded (strikethrough) headers, + 1
NEXT=$(awk 'match($0, /^### (~~)?D[0-9]+/) {
  match($0, /D[0-9]+/); n=substr($0, RSTART+1, RLENGTH-1)+0
  if (n>max) max=n
} END { print max+1 }' "$D/decisions.md")
cat >> "$D/decisions.md" <<EOF

### D${NEXT} — <title>

- **Category:** <decision|arch>
- **Source:** <skill-name>
- **Rationale:** <≤180 chars>
- **Refs:** <AC#, T-id, paths, sha7>
EOF
```

### Supersede snippet (canonical)

Strikethrough the superseded entry's ID in its header, then append a
new entry whose body includes `- **Supersedes:** D<old> — <reason>`:

```bash
D=".stenswf/$ARGUMENTS"
OLD=3          # id being superseded
# Portable across GNU and BSD sed; the .bak file is removed.
sed -i.bak "s/^### D${OLD} /### ~~D${OLD}~~ /" "$D/decisions.md" \
  && rm -f "$D/decisions.md.bak"
# …then append a new entry as usual, including the Supersedes line.
```

### Drift interaction

On `concept_sha256` drift (existing mechanism):

- `(r)e-plan` → append one `decision` meta-entry (fork marker).
  Existing entries stay.
- `(c)ontinue` → append one `decision` meta-entry (stale-plan accepted).
- `(a)bort` → no anchor writes.

The anchor has no checksum of its own; append-only + strikethrough
semantics make it inherently stable under concurrent writes.

### Four-tier model (local, recorded, published, committed)

- **Local:** `.stenswf/<N>/decisions.md` (full, per-developer; excluded via `.git/info/exclude`, see `bootstrap`).
- **Recorded in git:** `Decision:` / `Rationale:` / `Touches:` trailers on
  the commits themselves, emitted by `publish-decisions.sh trailer` at every
  commit site. This is the tier that puts decisions **in the repo** — it
  survives the merge, the branch deletion, and the machine, under any merge
  method. Append-only journal; see *Recording in git* below.
- **Published:** a marker-delimited `## Decisions` block on the issue's
  decisions comment, with every active entry in full, and a one-line-per-entry
  list of the same block in the PR body, both rendered by
  [scripts/publish-decisions.sh](scripts/publish-decisions.sh). This tier is
  the **current state** — superseded entries vanish. See *Publication* below.
- **Committed excerpt:** `docs/stenswf/decisions/prd-<N>.md`, written
  by `apply` PRD-mode at PRD close after a `(y)/(e)/(n)` confirmation.
  Curation filter: `Category ∈ {arch, decision}` ∧ not-superseded ∧
  `Refs:` contains a concrete file path. Staged with message
  `docs(stenswf): curated decisions for PRD #<N>`.

Solo-slice flows (no PRD) skip the committed excerpt; the git and published
tiers cover them. Manual recipe in
[docs/stenswf/decisions/README.md](../../docs/stenswf/decisions/README.md).

### Recording in git

The PR body does **not** reach `git log`. A squash commit's default body is
the concatenated commit messages, a merge commit's is the PR title, and a
rebase merge has neither; only a repo configured with
`squash_merge_commit_message = PR_BODY` would carry it, and only for squash.
stenswf never runs the merge into the default branch — `references/pr-ci-merge.md` waits for a human
— so it can neither pass `--body` nor pin the method. The commits are the
only surface stenswf controls that ends up in the repository.

So every commit site appends the decisions this branch has not recorded yet:

```bash
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
git commit -m "<type>(<scope>): <subject>" \
           -m "$(printf 'Refs: #%s\n%s' "$ARGUMENTS" "$DEC")"
```

- **The branch history is the record.** `trailer` subtracts the keys already
  present in `git log <merge-base>..HEAD`, so the first commit carries the
  whole plan-time backlog and later ones only what was added since. There is
  no state file to drift, and a rebase re-derives correctly because the
  rewritten log is what the next call scans.
- **Never recompute on `git commit --amend`.** The scan runs *before* the
  rewrite, so HEAD still contains the commit being amended: the call returns
  empty and re-passing it drops the trailers the original message carried.
  Amend with `--amend --no-edit`, or edit the subject while leaving the
  trailer block in place.
- **Keys are issue-qualified** (`#<issue>/D<n>`). Anchor ids are local to an
  issue, so a bare `D1` would be ambiguous the moment two issues' commits
  share a history — and the failure mode is silent under-emission.
- **An inherited stub keeps its PRD's key** (`#<PRD>/D<n>`). It is recorded
  once: not when the branch or any commit it reaches (a sibling slice merged
  first) already holds that key.
- **Same paragraph as `Refs:`.** Git parses only the last paragraph, so a
  blank line between them demotes `Refs:` to body text.
- **Query with grep, not `git interpret-trailers`.** Individual commits parse
  cleanly, but a squash concatenates several messages and the trailer parser
  only ever looks at the last paragraph of the result:

  ```bash
  git log --grep='^Decision: #12/'            # one issue's decisions
  git log --grep='^Decision:' --format='%h %s'
  ```
- **It is a journal, not a current-state view.** An entry superseded later
  keeps its trailer on the commit that was made on its basis; the superseding
  entry names what it retired. For current state, read the issue's
  decisions comment.
- **Parked entries are not recorded** — an open question is not a decision.
  It joins the journal when it resolves and the flag comes off.
- **Weight:** ~200–300 bytes per decision, spread across a slice's commits.

### Publication

`.stenswf/` is gitignored, and `ship` archives it at Phase 5. Without
publication a decision survives only as an untracked file on one
machine — invisible to CI, to a second clone, and to everyone else.

| Skill | Surface | When |
|---|---|---|
| `plan` | decisions comment | Phase 2, after the tree is written |
| `plan-light` | decisions comment | Phase 4, before the final line |
| `ship` | PR body (none in PRD scope) + decisions comment | Phase 4 (before the PR is created), Phase 5 |
| `ship-light` | PR body (none in PRD scope) + decisions comment | Phase 4 (before the PR is created), Phase 6 |
| `apply` slice-mode | both, refreshed | Phase 3, after supersessions land |
| `apply-loop` | both, refreshed | End-of-session, both converged and cap paths |
| `apply` PRD-mode | committed excerpt (`--excerpt`) | Phase 3 |
| `deliberate` | host skill's surfaces, refreshed | after the contradiction gate clears |
| `review`, `review-loop`, `deliberate-peer` | none | peers and reviewers never write or publish anchors |

Every skill that commits also records the trailers (`ship`, `ship-light`,
`apply`, `apply-loop`) — see *Recording in git* above. The planners commit
nothing, so their decisions reach git with the first implementation commit.

Rules:

- **The issue comment holds the full entries; the PR body holds a short
  list.** The PR form is one line per decision the slice made itself
  (title and rationale), and one count line for the PRD decisions it
  follows. Category, Source and Refs stay on the comment. A PR body is a
  third copy, after the comment and the commit trailers, so it is kept
  short ([PR body budget](references/pr-ci-merge.md#pr-body-budget)).
- **A PRD-scope PR carries no decisions block.** It ships several slices,
  and one slice's block would claim to speak for all of them. Each slice's
  decisions stay on its issue's decisions comment, and the PR's `Closes`
  lines link each issue. `publish-decisions.sh pr` updates only a
  slice-scope PR that closes exactly its issue.
- **There is exactly one decisions comment per issue**, owned by
  `publish-decisions.sh issue` and upserted by every publisher above.
  Appending a fresh comment per run would leave stale blocks visible
  forever, contradicted by a newer one further down the thread with no
  cue which is current. It is a **separate** comment from `ship`'s
  wrap-up prose, so `apply` can refresh it without rewriting that.
- **Planners publish too.** The plan tree is gitignored, so a slice
  planned on one machine and shipped from another clone would otherwise
  lose exactly the decisions that are hardest to reconstruct — the
  Phase-1 interview calls. No PR exists yet at plan time, hence the
  comment.
- **Append `pr-body` to `$PR_BODY_FILE` before the PR is created**, so the PR
  carries the block from its first render rather than needing a second
  API call.
- **The upsert is idempotent.** It replaces its own
  `<!-- stenswf:decisions:start -->` … `<!-- stenswf:decisions:end -->`
  block and preserves everything outside the markers, including a
  human's later edits. Never hand-write the block or edit inside it.
- **Refresh after `apply`.** `apply` supersedes entries, so a block
  written at PR-create time can contradict the code that shipped.
- **Inherited stubs are resolved at publish time.** A stub's
  `Source: #<PRD>/D<n>` points at a local file and carries no rationale;
  the renderer inlines the PRD entry's rationale, or degrades to
  `see #<PRD>` when that anchor is unavailable. A published block never
  contains a `.stenswf/` pointer.
- **Superseded entries never publish.** A published contradiction of
  the shipped code is worse than no record.
- **Parked entries publish with a `⚠`** (and a `Status: parked` line on
  the comment) — they are High/blocking, and the PR is where a human should
  trip over them. In a PRD-scope PR the body's `## Parked` line is that
  signal: one line per park, linking the
  [PARK write-up](references/decision-escalation.md#park--heavy-decision-no-answer-obtainable),
  which `scripts/park.sh` posts as a comment of its own so it never grows
  the body.

**The slice issue body is deliberately not a publication surface.**
`references/drift-check.md` hashes the *entire* issue body into
`manifest.json:concept_sha256`. Appending a section there makes every
later `ship` / `plan --resume` / `review` / `apply` raise a false
`(r)/(c)/(a)` drift prompt — and `(c)ontinue` appends a
"drift accepted" entry, so the mechanism would pollute the anchor it
publishes. Issue *comments* cost nothing; use those.

### Consuming decisions from outside stenswf

Any reviewer or tool can discover decision entries relevant to a file
path without an index:

```bash
# All anchors (live + archived) that reference the path
grep -l 'path/to/file' \
  .stenswf/*/decisions.md \
  .stenswf/.archive/*/decisions.md 2>/dev/null

# Extract one entry by id
awk '/^### D3 /,/^### /' .stenswf/<N>/decisions.md

# All active entries across live anchors
grep -hE '^### D[0-9]+ ' .stenswf/*/decisions.md
```

This works because every file-implicating decision lists the file paths
in its `Refs:` field — a hard schema rule.

Those commands need the local anchor. From a fresh clone, or after the
branch is gone, read the git tier instead — same information, no
`.stenswf/` required:

```bash
git log --grep='^Decision:' --format='%h %ad%n%b' --date=short
git log --grep='^Touches:.*path/to/file'   # who decided what about a file
```

---

## Peer Deliberation Contract

A heavy decision otherwise has two outcomes — **ASK** a human, **PARK** when no
human is reachable ([decision-escalation.md](references/decision-escalation.md)).
**Deliberation** is the third: `deliberate` (agent **A**, who hit the wall) and
`deliberate-peer` (agent **B**, in a separate harness) argue over numbered move
files in `.stenswf/<issue>/deliberations/<id>/` until B accepts a complete
proposal. It ends `agreed` — recorded as an ordinary anchor, `Source:` the host
skill, `delib#<issue>-<id>` in `Refs:` — or `escalated` / `parked` / `cancelled`,
which fall back to the existing ASK / PARK. Contradicting a decision already on
record still needs a human.

Entry is explicit, with one exception: `apply-loop` may open one on a thread the
reviewer re-raised, or a heavy fix, with `review-loop` as the peer — only when
both run in one checkout (`STENSWF_DELIB_SHARED_CHECKOUT=1`).

Contract: [references/deliberation-loop.md](references/deliberation-loop.md).
Plumbing: [scripts/deliberation.sh](scripts/deliberation.sh).

## Known limitations

- **`prd-from-grill-me` → `prd-to-issues` chained handover relies on
  conversational memory.** The `y/N` prompt at the end of
  `prd-from-grill-me` only shortcuts slicing when answered in the
  *same* session. If the user replies "No, I'll review first" and
  later runs `/stenswf:prd-to-issues` in a fresh chat, the interview
  context is gone — `prd-to-issues` re-reads the PRD issue from GitHub
  and restarts at Step 1. No automated signal persists to disk.

- **`ship` "fresh-session-per-task" is aspirational.** Phase 1's
  dispatch loop *assumes* each subagent starts with a clean slate and
  the stable prefix is the only context. The skill cannot enforce
  this from inside the host harness; if a harness folds subagent
  output back into the orchestrator context, prompt caching still
  works but `brevity` and token accounting degrade. Watch for
  ballooning orchestrator turns as the canary.

- **Memory-file compression is manual.** `decisions.md`,
  `house-rules.md`, and `design-summary.md` grow unbounded across an
  issue's lifetime. `references/context-hygiene.md` §4 documents the
  pruning rules (archive superseded `~~D<n>~~` entries, rewrite rules
  in terser prose at slice archive time), but nothing automates the
  rewrite. Apply manually during `review` or `apply` when the file is
  already open.

---

## License

MIT
