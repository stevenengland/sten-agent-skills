---
name: plan
description: Plan a slice issue end-to-end, producing a per-task fragment tree and dispatch manifest under `.stenswf/<issue>/`.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).
Task fragments are full prose — `brevity` does NOT apply to artifact bodies.
Apply context-hygiene per
[../../references/context-hygiene.md](../../references/context-hygiene.md).

Plan the implementation of issue number $ARGUMENTS.

**Decisions.** The Phase 1 interview already consults the user — that IS the
ASK path for heavy decisions. When run unattended (`STENSWF_UNATTENDED`) a
heavy decision PARKs instead (post the tension as a comment on the issue, or
on the PR if one exists, plus a pending
`parked` anchor in `decisions.md`), per
[../../references/decision-escalation.md](../../references/decision-escalation.md).
The final plan approval parks the same way, at the same target, per
[../../references/interview-lenses.md#unattended-runs](../../references/interview-lenses.md#unattended-runs).

**Coordinated:** follow [coordination](../../references/coordination.md). [Read-only](../../references/coordination.md#single-git-writer); reads code at the [base ref](../../references/coordination.md#base-ref) (also uncoordinated, when one is set or the slice's PRD has a [feature branch](../../references/pr-ci-merge.md#feature-branch)).
Explore and lenses via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request). Heartbeat as `planner` (waits: Explore and lens subagents, a requested plan review).

## Audience

Planner has full codebase context. Implementer (`ship`) is a fresh
subagent per task with:

- Zero context for this codebase.
- Weak test-design instincts.
- One task at a time, no memory of prior tasks.

Write fully self-contained fragments: files to touch, code to read first,
tests to write, commands to run, what to commit. Bite-sized. DRY. YAGNI.
TDD. Frequent commits.

## Where artifacts live

Under `.stenswf/$ARGUMENTS/` (excluded per-clone via `.git/info/exclude`, repo-root). Issue body holds
only the conceptual plan (front-matter + `What to build`, `Acceptance
criteria`, `Conventions (from PRD)`, `Files (hint)`). No labels.

If `.stenswf/` missing, create it (or run `bootstrap` once). On
`--resume`, preserve completed task entries and regenerate the rest.

## Scope Check

If the issue spans multiple independent subsystems, stop and suggest
splitting via `prd-to-issues`.

---

## Phase 0 — Issue Pre-flight

First capture the feedback baseline per
[feedback-session.md](../../references/feedback-session.md#at-session-start-capture-baseline);
the self-review ends with the boundary ping.

On a slice that was closed and reopened, put its spent plan away, also with
`--resume` ([Archive](../../references/pr-ci-merge.md#archive)); stop if that fails:

```bash
[ ! -e ".stenswf/$ARGUMENTS/spent" ] || bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
```

Fetch the issue and read front-matter via
[../../references/extractors.md](../../references/extractors.md)
(canonical source: `{plugin}/scripts/extractors.sh`):

```bash
source "{plugin}/scripts/extractors.sh"
bash "{plugin}/scripts/forge.sh" issue_get body $ARGUMENTS > /tmp/slice-$ARGUMENTS.md
wc -l /tmp/slice-$ARGUMENTS.md   # confirm; do not cat
get_comments $ARGUMENTS

TYPE=$(get_fm type /tmp/slice-$ARGUMENTS.md)
PRD_REF=$(get_fm prd_ref /tmp/slice-$ARGUMENTS.md)
BLOCKED=$(get_fm blocked_by /tmp/slice-$ARGUMENTS.md)
echo "TYPE=$TYPE PRD_REF=$PRD_REF BLOCKED=$BLOCKED"
```

Record:

- [ ] **Kind.** `TYPE` must be `slice — HITL`, `slice — AFK`, or
  `slice — spike`. If missing or `PRD`, stop: this is not a slice.
  Log `contract_violation`.
- [ ] **Parent PRD.** `PRD_REF`.
- [ ] **Parent PRD body sections this slice needs** — fetch and extract.
      The section set depends on the parent's `class:` front-matter
      (`prd` vs `bug-brief`):

      ```bash
      source "{plugin}/scripts/extractors.sh"
      PRD_REF=$(get_fm prd_ref /tmp/slice-$ARGUMENTS.md)
      bash "{plugin}/scripts/forge.sh" issue_get body $PRD_REF > /tmp/prd-$PRD_REF.md
      get_comments $PRD_REF
      PARENT_CLASS=$(get_fm class /tmp/prd-$PRD_REF.md)
      case "$PARENT_CLASS" in
        bug-brief)
          extract_section 'Problem Statement'        /tmp/prd-$PRD_REF.md
          extract_section 'Root Cause'               /tmp/prd-$PRD_REF.md
          extract_section 'Implementation Decisions' /tmp/prd-$PRD_REF.md
          extract_section 'Invariants Preserved'     /tmp/prd-$PRD_REF.md
          ;;
        *)
          extract_section 'User Stories'             /tmp/prd-$PRD_REF.md
          extract_section 'Implementation Decisions' /tmp/prd-$PRD_REF.md
          extract_section 'Out of Scope'             /tmp/prd-$PRD_REF.md
          ;;
      esac
      ```
- [ ] **Slice type.** `HITL | AFK | spike` — derived from `TYPE`.
- [ ] **Already-resolved judgment calls.** If the body carries a
  `## Resolved judgment calls` section, a prior attended light run
  resolved those forks through the HITL escape hatch
  ([../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md)).
  Extract it and treat every entry as **pinned**, on equal footing with
  `## Conventions (from PRD)` — do not re-interview them below. The
  corresponding anchors already exist in `decisions.md`; do not
  duplicate them. `type` stays `slice — HITL` in that case; the section,
  not the type marker, tells you what is still open.
- [ ] **Conventions (from PRD).**

      ```bash
      source "{plugin}/scripts/extractors.sh"
      CONV_SRC=$(get_fm conventions_source /tmp/slice-$ARGUMENTS.md)
      if [ "$CONV_SRC" = "none" ]; then
        : > /tmp/slice-$ARGUMENTS-conventions.md
      else
        extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md \
          > /tmp/slice-$ARGUMENTS-conventions.md
      fi
      ```
      The extracted content may be `None — slice-local decisions only.`
      verbatim — that is a valid value, not an error. When
      `conventions_source: none` is set in the slice front-matter
      (emitted by `prd-to-issues` when the PRD has no cross-cutting
      conventions), the section is skipped and the conventions file
      is left empty.
- [ ] **Acceptance criteria** — list verbatim. Each must map to at
  least one task. Use `extract_acs` from
  [../../references/extractors.md](../../references/extractors.md)
  on the whole issue body file `/tmp/slice-$ARGUMENTS.md` (not an
  extracted section; the function finds the heading itself) to get
  `AC<n>\t<tag>\t<text>` records (IDs are positional). The extractor itself hard-errors and logs
  `contract_violation` on any untagged AC — stop and surface to
  the user. Re-validate each parsed tag against the classifier in
  [../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder);
  on disagreement with the issue body, **rewrite the issue body via
  `bash "{plugin}/scripts/forge.sh" issue_edit_body <issue> <file>` so it remains the canonical source** (a comment
  alone is NOT sufficient — the body must reflect the corrected
  tags), then log `behavior_change_override` with `<ac> <old>→<new>
  <reason>` as evidence and proceed.

  **Migration-mode bias.** If the slice front-matter carries
  `migration_mode` (only present when the parent PRD is
  `class: migration`; see
  [../../references/front-matter-schema.md](../../references/front-matter-schema.md)),
  apply the bias from
  [../../references/behavior-change-signal.md](../../references/behavior-change-signal.md):

  ```bash
  source "{plugin}/scripts/extractors.sh"
  MM=$(get_fm migration_mode /tmp/slice-$ARGUMENTS.md)
  case "$MM" in
    behavior-preserving) FALLBACK_TAG=structural ;; # invariant-preservation signal weighs more
    contract-changing)   FALLBACK_TAG=behavior   ;; # public-symbol signal weighs more
    "")                  FALLBACK_TAG=behavior   ;; # the classifier's plain fallback
  esac
  echo "FALLBACK_TAG=$FALLBACK_TAG"
  ```

  When the classifier cannot tell after clarifying, use
  `$FALLBACK_TAG` instead of the bare `behavior` fallback.
  Producer tags still win where they are unambiguous — the bias only
  shifts the fallback.

  Mirror every AC into `manifest.json` `tasks[].acs[]` with
  `behavior_change` set per the (re-validated) tag, per
  [../../references/plan-artifact-schemas.md](../../references/plan-artifact-schemas.md).
- [ ] **Blocked by** — for each blocker in `$BLOCKED`, read its local
  plan (`.stenswf/<blocker>/file-structure.md`,
  `acceptance-criteria.md`). If shipped via `ship-light` only, read
  `.stenswf/<blocker>/plan-light.md` if present; else the issue body's
  `Files (hint)`.
- [ ] **Interview depth:**
  - **AFK**: abbreviated. 3–5 Design Decision entries, then Phase 2.
  - **HITL**: full. Resolve all branches.
  - **spike**: abbreviated; exists to land types/vocabulary.

---

## Phase 1 — Design Interview

### Orientation

Dispatch `Explore` subagent (don't read files directly), starting at
`fast/medium` per [subagent-tiers.md](../../references/subagent-tiers.md):

> For issue #$ARGUMENTS, return a concise orientation (≤300 words):
>
> 1. Test runner config path + exact test command + any markers, and the
>    exact lint and type-check commands.
> 2. Test file most analogous to the affected module: path, structure,
>    fixture patterns, naming.
> 3. 1–3 existing implementations structurally similar to what the
>    issue proposes, as symbol paths.
> 4. `CLAUDE.md` / `AGENTS.md` hard lines.
> 5. `README.md` + `docs/*` files likely needing updates.
> 6. Naming conventions (class names, module layout, error handling).
> 7. For each likely open decision, the convention, decision anchor or
>    analog that would settle it, as `path:line`.
>
> No file contents. Symbol paths + 1-sentence descriptions only.

### Lens pass

Before asking the user anything, run the lens pass per
[../../references/interview-lenses.md](../../references/interview-lenses.md),
in its order: draft every substantive open decision as a question — including
interface changes and the behaviors to test; write and check the gate and
show its `Gate:` line; dispatch only the lenses that line lists; verify their
verdicts; and hand them to decision-escalation's classifier. The interview
depth sizes the interview, not the lens pass: the reference's gate decides
which lenses run.

### Interview

Interview about every question the lens pass left heavy, and every vetoed
digest line, until shared understanding. Easy questions are already decided —
do not re-ask them unless an answer changes their premise; then reopen them
per the lens pass's changed-premises rule:

- Recommended answer + reasoning per question.
- Codebase questions → targeted Explore subagents, starting at `fast/medium`
  (`fast/low` for a single lookup) per [subagent-tiers.md](../../references/subagent-tiers.md).
- Propose 2–3 approaches with trade-offs. Weigh them per [../../references/decision-weighting.md](../../references/decision-weighting.md)
  — quality, simplicity, robustness, scalability, and maintainability over
  build cost.
- Clarify when something doesn't make sense.
- Cite winning practices from well-known companies (e.g. Stripe, Spotify,
  GitHub, AWS, Shopify) whenever one informs an option in play — not only when
  it breaks a tie.

No code in this phase beyond the [seam prototype](#seam-prototype)'s stubs and
small probes, never an implementation. When a task rests on how a real server,
library or tool behaves, or on another checkable claim, probe it with a script.
Keep script, command and output in
`.stenswf/$ARGUMENTS/evidence/<name>.<ext>.txt`
([why `.txt`](../../references/review-proof.md#where-proofs-live-and-run)):
run it as is (`python x.py.txt`), or from a `mktemp -d` copy under its real
name when the language needs one. The plan states the claim and links the file.
At most 200 lines per file: keep only the output that proves the claim.

### Interface and behavior interview

For questions and plan approval, apply
[owner-questions.md](../../references/owner-questions.md). Connect the
investigation or prototype finding to the behavior at stake and the tasks
proposed to cover it. Explain what work approval starts.

Before recording Design Decisions, settle the following. Each open item is a
question in the lens pass; ask the user only what the classifier leaves
heavy. When only the live system holds the deciding fact, ask the owner to
look per [live-check.md](../../references/live-check.md).

Design zero-trust: treat every input, caller and dependency as untrusted until verified, and grant the least privilege that works.

- [ ] Decide what interface changes are needed.
- [ ] Decide which behaviors to test, and their priority.
- [ ] Identify opportunities for [deep modules](../codebase-design/SKILL.md)
      (small interface, deep implementation).
      Apply the deletion test and the adapter-count question from `codebase-design` to every module the plan adds or reshapes.
- [ ] Design interfaces for [testability](../tdd/interface-design.md).
- [ ] List the behaviors to test (not implementation steps).
- [ ] When an interface or flow changes, show the smallest `show-me` view
      that clarifies it (Load `show-me`) — no diagram for its own sake.
- [ ] Show the `Decided without asking` digest from the lens pass; a vetoed
      line becomes an interview question.
- [ ] Predict the lint and type conflicts the design will meet, also inside
      one module. Run the [seam prototype](#seam-prototype) when the design
      crosses a module boundary or a conflict is predicted, and record its
      `Prototype:` line.
- [ ] Get user approval on the plan — a separate checkpoint, even when no
      question needed the user. Ask one question: does the plan deliver the
      slice (the behaviors to test, each AC's task)? Show the digest and the
      task split beneath it for veto; do not ask about settled items one by
      one. Shape the task split per the template's
      [AC mapping](../../references/plan-task-template.md) before you show
      it; if Phase 2 or the self-review changes the approved tasks or their
      ACs, ask for approval again. Unattended, it parks with the digest
      ([../../references/interview-lenses.md#unattended-runs](../../references/interview-lenses.md#unattended-runs))
      and Phase 2 does not run.
      **[Coordinated](../../references/coordination.md):** `Kind: approval`, `Tier: coordinator`.

**You can't test everything.** Focus testing effort on critical paths and
complex logic, not every possible edge case.

### Seam prototype

Prove the seam against the repo's real checkers before plan approval, so a
lint or type conflict surfaces here and not in a `ship` task. Run it when the
design adds or changes a signature, a type or an exported symbol used across
a module boundary, or when you predict a conflict. Never run the slice's tests
on it, and save no copy or patch of it. Record the outcome as the
last line of `design-summary.md`, in one of these forms:

- `Prototype: run (<seam>[, <seam>]; [<n> files] pass|fail <checker>[; ...])`:
  a seam is a symbol or `a -> b`, a checker one word.
- `Prototype: not needed (<reason>)`
- `Prototype: not run (<reason>)`

1. Export the code to a throwaway copy. Not under `.stenswf/`: files stored
   there end in `.txt` so linters skip them (#96). It holds the read SHA, or
   `HEAD` when reads are not pinned; uncommitted edits are left out. No
   worktree, no git writes:

   ```bash
   READ_SHA=<the pinned read SHA, empty when reads are not pinned>
   T=$(bash "{plugin}/scripts/base-ref.sh" base_tree "${READ_SHA:-HEAD}") && [ -d "$T" ] || exit 1
   P=$(mktemp -d) && cp -R "$T/." "$P" && echo "PROTOTYPE=$P"
   ```

2. Write the seam there under real names: the signatures, the types and one
   call site across the boundary (or the predicted conflict), with stub
   bodies.
3. Provision dependencies per
   [review-proof.md](../../references/review-proof.md#when-the-environment-blocks-a-proof),
   then run the repo's lint and type-check commands in the copy. When
   provisioning fails or the checkers cannot run, record
   `Prototype: not run (<reason>)`.
4. Run [lint-escape](../lint-escape/SKILL.md#plan-time) Tier 1 on the design
   for each conflict the seam itself causes, not the stub bodies or existing
   code: change the stubs and rerun the checkers after each change. Only a
   conflict with three failed checked attempts, or a structural one, becomes
   a heavy decision (ASK, or PARK when unattended) whose `Refs:` names its
   record.
5. Delete the copy (`rm -rf` the printed `PROTOTYPE` path), also when a step
   failed.

### Design Decisions Log

Running log at the top of your response:

    ## Design Decisions
    - [topic]: [chosen approach] — [one-sentence rationale]

> 10 entries before interview completes → likely multi-subsystem. Stop
and suggest splitting.

For each Design Decision passing the
[grep-blame + surfaces test](../../README.md#what-qualifies-as-an-entry),
append one entry to `.stenswf/$ARGUMENTS/decisions.md` (category
`decision`|`arch`, source `plan`) per
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).

---

## Phase 2 — Write the local plan tree

**Ceremony invariant (TDD-as-lens).** This phase MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Full schema + file bodies: see
[../../references/plan-artifact-schemas.md](../../references/plan-artifact-schemas.md).

Task fragment template: see
[../../references/plan-task-template.md](../../references/plan-task-template.md).

Compute SHAs with `sha256sum <file> | cut -d' ' -f1`. Leave `branch` and
`base_sha` empty — `ship` **establishes** the feature branch (adopt-or-create)
and records both at dispatch time.

Brevity Rules apply to `house-rules.md`, `design-summary.md`. They do
NOT apply to `conventions.md` (verbatim copy), `decisions.md` (cross-skill
anchor), task bodies, commands, file paths, or `review-step.md`.

**Publish the interview decisions.** Last step of this phase:

```bash
RUN=<run ID, empty when uncoordinated>
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
```

The plan tree is gitignored, so without this the Phase-1 interview
decisions — the 2–6 hardest to reconstruct, and the ones a `git blame`
reader most wants — exist only in this working copy. Whoever runs `ship`
next may not be on this machine. The subcommand upserts one comment per
issue, so `ship` refreshing it later updates rather than duplicates.

An issue **comment**, never an edit of its body: the body is hashed whole
into `concept_sha256`, so writing there would make this skill's own
`--resume` raise a drift prompt against the plan it just wrote.

---

## Phase 3 — Resume (`plan --resume`)

When invoked with `--resume`:

1. Read existing `manifest.json`.
2. Preserve `status == "done"` entries — their `sha` and `commit_subject`
   stay as-is.
3. Re-run Phase 0 + Phase 1 (orientation + relevant interview) against
   current issue body. The lens pass pins only resolved anchors; parked
   ones — a parked plan approval included — come first.
4. Re-write `concept.md`, `stable-prefix.md`, `conventions.md`,
   `house-rules.md`, `acceptance-criteria.md`, `file-structure.md`,
   `review-step.md`, `design-summary.md`. **Do not touch
   `decisions.md`** — append-only; supersede via
   [../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).
5. Re-write `tasks/T<id>.md` for every pending/blocked task.
6. Update manifest hashes and bump `plan_created_at`.
7. Leave done-task fragments in place for forensics.

---

## Self-review

After writing all files, run the externalized validator:

```bash
bash "{plugin}/skills/plan/scripts/plan-self-review.sh" "$ARGUMENTS"
```

Fix any failures and re-run until `OK`. Log `tool_failure` if the
validator cannot run (missing `jq`, etc.).

Then run a **semantic** pre-finalize reflection — the validator checks
artifact shape, not reasoning quality. Pause and step back:

- Could a zero-context implementer execute every task fragment from
  the local plan alone, without re-reading this issue?
- Does each `Done when` line prove its acceptance criterion, not just
  name it?
- Did any task grow past the size where a fresh subagent could finish
  it in one sitting? Should it split?
- Did the plan miss a `first-read` file that the implementer will
  certainly need?
- Are any inter-task dependencies implicit (shared types, config
  keys, schema fields) but not declared in `blocked_by`?
- **Ponytail (subtractive lens).** Run the plan — not code — through
  [../../references/ponytail-pass.md](../../references/ponytail-pass.md).
  This checkpoint is interactive (available by default): safe leanings simplify the
  plan in place, contentious ones become ASK interview points (PARK when
  unattended). The reference owns the ladder, the safe/contentious test,
  and the never-override precedence rule. A PARK here first prints the
  reflection line below, with its `parked` count; `PARKED:` stays last.

If the answer changes the plan, revise and re-run the validator.

Print this required
[evidence line](../../references/reasoning-effects.md#evidence-line)
before plan review and the boundary ping; it ends with
[ponytail's text](../../references/ponytail-pass.md#visibility):
`Reflection plan: <n> tasks; not zero-context <n>; Done-when gaps <n>; oversized <n>; missing first-read <n>; implicit deps <n>; ponytail: …`.
For example:
`Reflection plan: 5 tasks; not zero-context 0; Done-when gaps 1 (T30 names AC2 but does not prove it); oversized 0; missing first-read 0; implicit deps 0; ponytail: -30 lines — stdlib retry helper`.

**Plan review.** When the brief carries `Plan review: required`, request
it and act on it per [plan-review.md](../../references/plan-review.md).

Then run the boundary ping per
[feedback-session.md](../../references/feedback-session.md#at-session-exit-boundary-ping) and report the plan.

**[Coordinated](../../references/coordination.md):** return the `Decided by coordinator` digest,
run `run_close "$RUN"` and end with `NEXT_STEP: /stenswf:ship $ARGUMENTS`.

---

## Feedback

Log friction per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=plan` and `STENSWF_ISSUE=$ARGUMENTS`.
