---
name: plan-light
description: Lightweight planning for a well-scoped slice issue — `plan-light.md` plus a 5-field JSON identity card consumable by `ship-light`.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).
Apply context-hygiene per
[../../references/context-hygiene.md](../../references/context-hygiene.md).

Plan the implementation of slice issue number $ARGUMENTS.

## Audience

A smaller model class may ship a `plan-light` plan, so it settles every
judgment call and leaves none to the shipper. Do **not** over-document.
Unlike heavy `plan`: one markdown file, one JSON stub, no subtree.

On a **heavy** decision (per
[../../references/decision-escalation.md](../../references/decision-escalation.md))
this skill ASKs the user when available and PARKs when run unattended
(`STENSWF_UNATTENDED`); **easy** decisions it resolves silently. It aborts to
heavy `plan` + `ship` with `ROUTE_HEAVY` only for a genuine full re-plan
(coupled/architectural decisions, scope past the lite envelope) — not a single
fork the user can answer in one question.

Final line of output must be exactly one of:

```
READY
PARKED: <one-sentence decision>
ROUTE_HEAVY: <one-sentence reason>
BLOCKED: blocked by #<n> — re-run once it is met
BLOCKED: <one-sentence reason>
ABORT_NOT_SLICE: route to prd-to-issues
```

A failing tool or environment ends `BLOCKED: <reason>`, never `ROUTE_HEAVY` ([NEXT_STEP](../../references/coordination.md#next_step)).

**Coordinated:** follow [coordination](../../references/coordination.md). [Read-only](../../references/coordination.md#single-git-writer); reads code at the [base ref](../../references/coordination.md#base-ref) (also uncoordinated, when one is set or the slice's PRD has a [feature branch](../../references/pr-ci-merge.md#feature-branch)).
Explore via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request). Heartbeat as `planner` (waits: Explore subagents, a requested plan review).

---

## Phase 0 — Preflight

On a slice that was closed and reopened, put its spent plan away
([Archive](../../references/pr-ci-merge.md#archive)); stop if that fails:

```bash
[ ! -e ".stenswf/$ARGUMENTS/spent" ] || bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
```

Fetch the issue body and read front-matter via
[../../references/extractors.md](../../references/extractors.md)
(canonical source: `{plugin}/scripts/extractors.sh`):

```bash
source "{plugin}/scripts/extractors.sh"
bash "{plugin}/scripts/forge.sh" issue_get body $ARGUMENTS > /tmp/slice-$ARGUMENTS.md
get_comments $ARGUMENTS
# Version guard + key reads per extractors.md
TYPE=$(get_fm type /tmp/slice-$ARGUMENTS.md)
LITE=$(get_fm lite_eligible /tmp/slice-$ARGUMENTS.md)
DISQ=$(get_fm disqualifier /tmp/slice-$ARGUMENTS.md)
OVERRIDE=$(get_fm lite_override /tmp/slice-$ARGUMENTS.md)
HITL_OK=$(get_fm hitl_resolved /tmp/slice-$ARGUMENTS.md)
BLOCKED=$(get_fm blocked_by /tmp/slice-$ARGUMENTS.md)
printf 'TYPE=%s LITE=%s DISQ=%s OVERRIDE=%s HITL_OK=%s BLOCKED=%s\n' \
  "$TYPE" "$LITE" "$DISQ" "$OVERRIDE" "$HITL_OK" "$BLOCKED"
```

Gate:

- `TYPE == "PRD"` or missing → abort to the user:
  *"Not a slice issue — use `/stenswf:prd-to-issues` to break the PRD
  down first."* Log `contract_violation`. Emit
  `ABORT_NOT_SLICE: route to prd-to-issues` as FINAL line, then exit.
  (`ABORT_NOT_SLICE` is intentionally distinct from `ROUTE_HEAVY`
  because the user does NOT need heavy `plan` + `ship` here — they
  need a different stage entirely. The driver hands it back as
  stopped, per
  [terminal lines](../../references/coordination-route.md#terminal-lines).)
- `TYPE` starts with `slice` → continue. A `HITL` slice is **not**
  rejected here; HITL is evaluated last, after every other envelope
  blocker (see *HITL gate* below).

```bash
export STENSWF_SKILL=plan-light STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
TYPE=$(get_fm type /tmp/slice-$ARGUMENTS.md)
parse_type   # normalises $TYPE, exports MODE + SLICE_TYPE
# Classify the HITL blocker once: not-hitl | open | cleared. Hard-errors on
# contradictory front-matter or a malformed attestation, having logged it.
HITL_STATE=$(hitl_status /tmp/slice-$ARGUMENTS.md) || {
  echo "BLOCKED: invalid HITL front-matter — see log"; exit 1; }
echo "MODE=$MODE SLICE_TYPE=${SLICE_TYPE:-} HITL_STATE=$HITL_STATE"
```

Extract envelope-check inputs (body sections):

```bash
source "{plugin}/scripts/extractors.sh"
CONV_SRC=$(get_fm conventions_source /tmp/slice-$ARGUMENTS.md)
extract_section 'What to build'            /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-what.md
if [ "$CONV_SRC" = "none" ]; then
  : > /tmp/slice-$ARGUMENTS-conv.md
else
  extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-conv.md
fi
extract_section 'Acceptance criteria'      /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-acs.md
extract_section 'Files \(hint\)'           /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-files.md
# Exactly one of these is populated on a HITL slice; both empty otherwise.
extract_section 'Open judgment calls'      /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-open.md
extract_section 'Resolved judgment calls'  /tmp/slice-$ARGUMENTS.md > /tmp/slice-$ARGUMENTS-hitl.md
```

Re-run this extraction after the escape hatch writes back, so
`/tmp/slice-$ARGUMENTS-hitl.md` reflects the resolutions before the
`source_signature` is computed in Phase 3.

**Manual override (`lite_override`).** A non-empty `lite_override`
field bypasses the `LITE == "false"` gate ONLY when the disqualifier
is blast-radius (`files>15` or `cross-module`). For
`schema-migration` or `arch-unknown`, the override is ignored and
`ROUTE_HEAVY` still fires — these disqualifiers signal work the lite
path is structurally unfit to handle (irreversible change, unresolved
architecture). `hitl-cat3` means HITL is the *only* blocker; it is
cleared by the HITL gate below, not by `lite_override`. When the
override is honored, log `user_override` with the reason as evidence
and continue normally:

```bash
export STENSWF_SKILL=plan-light STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
LITE=$(get_fm lite_eligible /tmp/slice-$ARGUMENTS.md)
DISQ=$(get_fm disqualifier /tmp/slice-$ARGUMENTS.md)
OVERRIDE=$(get_fm lite_override /tmp/slice-$ARGUMENTS.md)
if [ "$LITE" = "false" ] && [ -n "$OVERRIDE" ]; then
  case "$DISQ" in
    files\>15|cross-module)
      bash "{plugin}/scripts/log-issue.sh" user_override \
        "lite_override honored on #$ARGUMENTS ($DISQ)" "$OVERRIDE"
      LITE=true   # treat as lite for the remaining gate checks
      ;;
  esac
fi
# hitl-cat3 = "HITL is the sole blocker", so nothing else to clear here.
# hitl_status has already rejected it on a non-HITL slice.
[ "$DISQ" = "hitl-cat3" ] && LITE=true
echo "LITE=$LITE"
```

Blockers: each must be [met](../../scripts/pr-threads.sh) (closed as
completed or, with `prScope=prd`, closed by the PRD's open PR). Otherwise end
with `BLOCKED: blocked by #<n> — re-run /stenswf:plan-light $ARGUMENTS once it is met`,
never `ROUTE_HEAVY`: heavy waits on the same blocker.

```bash
source "{plugin}/scripts/pr-threads.sh"
BLOCKED=$(get_fm blocked_by /tmp/slice-$ARGUMENTS.md)
UNMET=$(blockers_unmet "$ARGUMENTS" $BLOCKED) || exit 1
echo "UNMET=$UNMET"
```

Lite envelope check — emit `ROUTE_HEAVY` as FINAL line and exit if any:

- `LITE == "false"` → `ROUTE_HEAVY: lite-ineligible — $DISQ`.
- Scope plausibly exceeds the Lite envelope:
  - `files>15` or `cross-module` likely applies, as
    [defined in the schema](../../references/front-matter-schema.md#blast-radius-disqualifiers).
  - Schema migration implied.
  - Architectural decision not resolved in `## Conventions (from PRD)`.

Exception: `TYPE == "slice — spike"` ignores `arch-unknown` —
spikes exist to resolve unknowns.

Exception: when `lite_override` was honored above, the blast-radius
sub-bullet (`files>15`, `cross-module`) is also waived for this run —
the override IS the attestation that those signals are acceptable.
The schema-migration and architectural-decision sub-bullets remain
in force regardless of override.

Exception: when the HITL escape hatch resolved this slice, treat every
decision recorded in `## Resolved judgment calls` as pinned — it counts
as resolved for the "architectural decision not resolved" sub-bullet,
exactly as a `## Conventions (from PRD)` line would. Anything the hatch
did NOT resolve is still unresolved.

**HITL gate (LAST — every check above must have passed).** Reaching here
means HITL is the sole remaining blocker, the hatch's precondition. Running
it earlier would write resolutions onto an issue another blocker then routes
heavy anyway. `hitl_status` classifies `$HITL_STATE` again here, as in
Phase 0 (contract in
[../../references/extractors.md](../../references/extractors.md); protocol in
[../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md)).

```bash
export STENSWF_SKILL=plan-light STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
HITL_OK=$(get_fm hitl_resolved /tmp/slice-$ARGUMENTS.md)
HITL_STATE=$(hitl_status /tmp/slice-$ARGUMENTS.md) || exit 1   # already logged
case "$HITL_STATE" in
  not-hitl) : ;;                    # nothing to clear
  cleared)  bash "{plugin}/scripts/log-issue.sh" user_override \
              "hitl_resolved honored on #$ARGUMENTS" "$HITL_OK" ;;
  open)     : ;;                    # hatch (available) / ROUTE_HEAVY (unattended), below
esac
# HITL_STATE never assigns LITE — that is the envelope result, decided above.
```

- `cleared` → continue; the recorded decisions are pinned. Reuse silently.
- `open`, run **available** (per
  [../../references/decision-escalation.md](../../references/decision-escalation.md)
  § Availability) → run the hatch. On success re-fetch the body, re-run the
  section extraction above, continue. On its bail-out emit that
  `ROUTE_HEAVY: <reason>` verbatim as FINAL line.
- `open`, run **unattended** → emit
  `ROUTE_HEAVY: HITL slice unresolved and run is unattended — re-run /stenswf:plan-light attended to resolve, or route heavy`
  as FINAL line.

**[Coordinated](../../references/coordination.md):** `open` runs the hatch, whose calls go to the human.

---

## Phase 1 — Quick orientation (conditional)

If `## Files (hint)` exists and lists ≤4 concrete paths, skip orientation —
the hint IS the orientation. Proceed to Phase 2.

Otherwise dispatch ONE `Explore` subagent (thoroughness: quick, ≤300 words),
starting at `fast/medium` per [subagent-tiers.md](../../references/subagent-tiers.md):

> For issue #$ARGUMENTS, return a ≤300-word orientation:
>
> 1. Exact test command and test runner config path.
> 2. 1–2 structurally analogous files (symbol paths only, no file contents).
> 3. `CLAUDE.md` / `AGENTS.md` hard lines.
> 4. Naming / module-layout conventions in the affected area.
>
> Symbol paths only. Do not paste file contents.

---

## Phase 2 — Resolve decisions (easy silently, heavy via ASK/PARK)

**AC-tag validation.** Use `extract_acs` from
[../../references/extractors.md](../../references/extractors.md) on
the whole issue body file `/tmp/slice-$ARGUMENTS.md` (not the
extracted `-acs.md` section; the function finds the heading itself)
to get `AC<n>\t<tag>\t<text>` records (IDs are positional). The extractor itself hard-errors and logs
`contract_violation` on any untagged AC — abort with
`BLOCKED: untagged AC — re-run prd-to-issues / triage-issue`.
Re-evaluate each parsed tag against the classifier in
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder);
disagreement with the issue body → re-tag silently for the
manifest mirror only (do NOT rewrite the issue body — heavy `plan`
does that). Mirror tagged-`behavior` AC ids into `plan-light.json`
`behavior_change_acs` per [artifacts.md](artifacts.md).

**Migration-mode bias.** If the slice front-matter carries
`migration_mode`, re-evaluate with the fallback the
[classifier](../../references/behavior-change-signal.md#classifier)
sets for it.

**Disposition (applies to every tier below and the checklist).** Weigh
competing options per
[../../references/decision-weighting.md](../../references/decision-weighting.md)
(quality over build cost). An *easy*
resolution — a convention or codebase analog picks the answer — is applied
silently. A *heavy* fork escalates per
[../../references/decision-escalation.md](../../references/decision-escalation.md):
**ASK** with alternatives + a recommendation when available, **PARK**
(`PARKED: <one-sentence decision>`) when unattended (`STENSWF_UNATTENDED`).
`ROUTE_HEAVY` is reserved for a genuine full re-plan, not a single fork.
When only the live system holds the deciding fact, ask the owner to look per
[live-check.md](../../references/live-check.md).

When asking or parking a fork, explain how the evidence you found affects
the business choice and the resulting plan per
[owner-questions.md](../../references/owner-questions.md).

Walk each AC. For every ambiguity:

1. Covered by `## Conventions (from PRD)`, or by a call already pinned
   in `## Resolved judgment calls` → use silently. Never re-ask a
   question the escape hatch already answered.
2. Codebase analog exists → mirror silently, record in `## Assumptions`.
   When two analogs are equally supported, prefer the one that better
   matches [../tdd/interface-design.md](../tdd/interface-design.md)
   (deps as params, return-don't-mutate, small surface). An analog never
   settles [business intent](../../references/decision-escalation.md#business-intent):
   that ambiguity is rule 4.
3. Two materially different paths, no tiebreaker → **heavy fork** — ASK when
   available; `PARKED: arch decision needed — <one sentence>` when unattended.
   Log `ambiguous_instruction`.
4. AC wording ambiguous enough for two behaviors → **heavy fork** — ASK when
   available; `PARKED: AC ambiguity — <one sentence>` when unattended. Log
   `ambiguous_instruction`.
5. Convention conflicts with codebase → abort:
   `ROUTE_HEAVY: convention conflicts with <path> — <one sentence>`. Log `contract_violation`.
6. Implied interface violates the testability lens (no params,
   hidden mutation, sprawling surface; see
   [../tdd/interface-design.md](../tdd/interface-design.md)) and no
   analog supports a sane shape → **heavy fork** — ASK when available;
   `PARKED: testability conflict — <one sentence>` when unattended. Log
   `ambiguous_instruction`.

**Interface and behavior checklist (agent-side, mirrors heavy `plan`'s
interview).** Walk the same checks against the codebase + conventions;
resolve easy ones in-line, escalate heavy forks per the disposition above.

Design zero-trust: treat every input, caller and dependency as untrusted until verified, and grant the least privilege that works.

Per slice:

- [ ] Name the public interface each `(behavior)` AC implies (signature,
      inputs, return). If the conventions + analog do not pin a shape, it is a
      heavy fork (escalate per the disposition above).
- [ ] Prioritize behaviors to test. **You can't test everything.** The
      AC list is fixed, but per task you decide which behaviors get
      RED-first dedicated tests vs. coverage-by-composition. Lead with
      critical paths and complex logic; record deferred edge cases in
      `## Assumptions`.
- [ ] Identify deep-module opportunities for any *new* module the slice
      introduces (small interface, deep implementation; see
      [../codebase-design/SKILL.md](../codebase-design/SKILL.md) and apply its deletion test and adapter-count question). Record the
      chosen shape in `## Assumptions`. Do NOT propose restructuring
      existing modules — that is heavy `plan` territory.
- [ ] Confirm the implied interface satisfies
      [../tdd/interface-design.md](../tdd/interface-design.md) (deps
      as params, return-don't-mutate, small surface). Lens violations
      are caught by ambiguity rule 6 above.
- [ ] Predict lint and type conflicts the interface will meet, also inside
      one module, and shape the design to avoid them. Before you propose a
      suppression, a config exception or a `LINT_BLOCKER`, measure it per
      [lint-escape](../lint-escape/SKILL.md#plan-time) in a
      [seam prototype](../plan/SKILL.md#seam-prototype). A conflict you could
      not check stays for `ship`. Record the prototype's outcome line in
      `## Assumptions`; `plan-light` has no `design-summary.md`.

Resolutions go in `## Assumptions` (non-decisions) per the link rule below; a
fork that genuinely needs a user escalates per the disposition above.

Tier-1/tier-2 resolutions are non-decisions — they go in `## Assumptions`,
never the anchor. See [../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).

---

## Phase 3 — Write the artifact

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

```bash
mkdir -p ".stenswf/$ARGUMENTS"
```

Write the three artifacts per
[artifacts.md](artifacts.md):

1. `plan-light.md` — the readable plan (soft cap 200 lines, hard cap 6 tasks).
2. `plan-light.json` — 5-field identity stub with `source_signature`
   and `behavior_change_acs`.
3. `lite-notes.md` — soft-constraint handoff to slice review.

A task that covers `(structural)` ACs names, in its `plan-light.md`
entry, the applicable validator commands that prove
[Structural completion](../../references/behavior-change-signal.md#structural-completion).
Write them as prose in the entry; `plan-light.json` gains no field.

**Each artifact MUST be created with a real file-write tool call** — the
`Write` tool for `plan-light.md`, the `cat <<EOF` heredocs shown in
[artifacts.md](artifacts.md) for `plan-light.json` and `lite-notes.md`.
Composing the content in prose is NOT writing the file; if you did not issue
the tool call, the file does not exist. Phase 4 verifies this on disk.

If >6 tasks required, abort with
`ROUTE_HEAVY: scope >6 tasks — needs heavy plan`.

---

## Phase 4 — Self-check and final line

**Artifact-existence gate (FIRST — before any other check).** A `READY`
contract is a lie unless all three artifacts are on disk. Verify, and
self-heal up to twice:

```bash
D=".stenswf/$ARGUMENTS"
for attempt in 1 2 3; do
  MISSING=""
  for f in plan-light.md plan-light.json lite-notes.md; do
    [ -s "$D/$f" ] || MISSING="$MISSING $f"
  done
  [ -z "$MISSING" ] && break
  echo "attempt $attempt: missing/empty:$MISSING"
  # If $attempt <= 2: write the missing file(s) NOW (Write tool for
  # plan-light.md; heredocs per artifacts.md for the others), then loop.
done
```

- All three present and non-empty → continue to the checks below.
- Still missing after the loop (3rd pass) → do NOT print `READY`. Print
  `BLOCKED: plan-light artifact write failed — <which files>` as the
  FINAL line and log `tool_failure`:

  ```bash
  STENSWF_SKILL=plan-light STENSWF_ISSUE=$ARGUMENTS \
    bash "{plugin}/scripts/log-issue.sh" tool_failure "plan-light artifact write failed" "<which files>"
  ```

The loop body is an instruction to *you*: on each iteration where a file is
reported missing, issue the actual write tool call for that file before the
next pass. Never satisfy the gate by editing the check — only by writing the
files.

- [ ] **AC ↔ task coverage.** Every AC maps to exactly one task's `Done when`.
- [ ] **No placeholders.** No `TODO`, `FIXME`, unreplaced `<...>`.
  A usage argument inside a code span or fence is literal (the reader
  fills it when running the command, e.g. `stenswf_config <key>`), and so
  is a path pattern (`.stenswf/<N>/`) or a field of an illustrative
  output row there; but every `<...>` from the [artifacts.md](artifacts.md)
  template stays a placeholder, `<type>(<scope>)` included.
- [ ] **Task count ≤ 6.** >6 → `ROUTE_HEAVY`.

If a Phase 2 heavy fork was answered and rejected a concrete alternative,
append one `decision` entry (source `plan-light`) to
`.stenswf/$ARGUMENTS/decisions.md` per
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).
An easy call — a convention or analog picked the answer (tiers 1–2) — is a
non-decision even when it rejected an alternative: it stays in
`## Assumptions`. Otherwise skip.

Then publish, whether or not an entry was added:

```bash
RUN=<run ID, empty when uncoordinated>
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
```

Empty anchor → nothing posted. The plan artifact is gitignored, so a
slice planned here and shipped from another clone would otherwise lose
the entry. `ship-light` Phase 6 upserts the same single comment, so this
never duplicates — it just closes the window between the two.

**Pre-finalize reflection — before printing `READY`.** The checklist
above verifies *shape*; this verifies *reasoning*. Pause and step
back:

- Is this slice genuinely lite, or did I bury complexity under task
  titles to fit the 6-task cap?
- Did I treat any non-trivial decision as "obvious" without recording
  it as an assumption or `decision` entry?
- Did any AC remain partially covered (e.g., happy-path only, error
  path implicit)?
- Would this fork actually need the user (ASK/PARK), or a genuine full
  re-plan (`ROUTE_HEAVY`)?
- **Ponytail (subtractive lens).** Run the plan — not code — through
  [../../references/ponytail-pass.md](../../references/ponytail-pass.md).
  Apply safe leanings without asking; a contentious build-vs-skip fork is a heavy
  decision — ASK when available, PARK when unattended. The reference
  owns classification and the never-override rule. A PARK here first
  prints the reflection line below, with its `parked` count; `PARKED:`
  stays last.

If the answer changes the plan, revise.

Print this required
[evidence line](../../references/reasoning-effects.md#evidence-line)
before plan review and the final line, never itself the final line; it
ends with [ponytail's text](../../references/ponytail-pass.md#visibility):
`Reflection plan-light: buried complexity <n>; unrecorded decisions <n>; partial ACs <n>; needs owner or re-plan <n>; ponytail: …`.
For example:
`Reflection plan-light: buried complexity 0; unrecorded decisions 1 (cache TTL → assumption); partial ACs 0; needs owner or re-plan 0; ponytail: -12 lines — stdlib date parsing`.

**Plan review.** When the brief carries `Plan review: required`, request
it and act on it per [plan-review.md](../../references/plan-review.md).

Only then print the final line.

Then tell the user:

> Plan written to `.stenswf/$ARGUMENTS/plan-light.md`. Run
> `/stenswf:ship-light $ARGUMENTS`.

**[Coordinated](../../references/coordination.md):** run `run_close "$RUN"`, then end with `NEXT_STEP: /stenswf:ship-light $ARGUMENTS` in place of `READY`.

Print exactly one final line: `READY` (or `PARKED: <decision>` /
`ROUTE_HEAVY: <reason>` / `BLOCKED: <reason>`).

---

## Feedback

Log workflow issues per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=plan-light` and `STENSWF_ISSUE=$ARGUMENTS`.

## Out of scope (deliberate)

No `manifest.json` beyond the 5-field stub. No `stable-prefix.md`. No
separate conventions/house-rules/design-summary files. No `--resume`.
Re-running overwrites in place.
