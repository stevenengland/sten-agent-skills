---
name: prd-to-issues
description: Break a PRD into independently-grabbable issues using tracer-bullet vertical slices.
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).

# PRD to Issues

**Ceremony invariant (TDD-as-lens).** This skill MUST NOT (a)
emit untagged ACs (every AC carries `(behavior)` or `(structural)`),
(b) instruct skipping tests for ACs annotated `(behavior)`, (c)
remove `tdd` from any SKILLS TO LOAD list, (d) accept `manual
check` or "rely on existing suite" as completion evidence for a
`(behavior)` AC, unless an explicitly approved verification
decision records what was verified, how, and what uncertainty
remains, or (e) emit guidance that contradicts
`tdd/SKILL.md`. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Break a PRD into independently-grabbable issues using vertical slices
(tracer bullets).

**Coordinated:** follow [coordination](../../references/coordination.md). Explore via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request).

## Process

First capture the feedback baseline per
[feedback-session.md](../../references/feedback-session.md#at-session-start-capture-baseline);
Step 8 runs the boundary ping.

### 1. Locate the PRD (or bug-brief)

**Fast-path:** if chained from `prd-from-grill-me` or `triage-issue`,
skip fetch — note the issue number and continue.

Otherwise, ask the user for the PRD or bug-brief issue number. Fetch
body + comments (`get_comments`) via `gh issue view` (or `glab`/`tea`).
If no CLI, ask the user for content.

Read `class:` from front-matter (per
[../../references/extractors.md](../../references/extractors.md)). If
`class: bug-brief`, **bug-brief mode** is active for the rest of this
skill. See *§ Bug-brief mode* below — it changes Steps 4–5 behavior.

### 2. Explore the codebase (optional, via subagent)

**Fast-path:** skip when module exploration already happened this
session, or when the PRD's `## Implementation Decisions` and
`## Change outline` already name each module by path — as a PRD from
`prd-from-grill-me` usually does; a fresh worker sees only the PRD.

Otherwise dispatch an Explore subagent on ONLY the modules named in
the PRD's **Implementation Decisions** (only those the PRD leaves without
a path) — primary source + most-relevant
test file per module. ≤300-word report. No wandering. Start it at
`fast/medium` per [subagent-tiers.md](../../references/subagent-tiers.md).

### 3. HITL triage

List every decision that would trigger a HITL slice. Classify each:

- **Bikeshed** (naming, shape, layout, error surfacing, vocabulary) →
  belongs in PRD `## Conventions`. If absent, warn and log
  `missing_artifact`; continue only if the PRD truly has no
  cross-cutting conventions (emit `conventions_source: none`).
- **Novel pattern** → either lock in PRD `## Conventions`, or introduce
  a spike slice (tiny AFK+Lite, lands types/vocabulary, no consumers).
- **Genuine judgment call** (irreducible) → keep HITL, and emit a
  **required** `## Open judgment calls` section in the slice body with
  one entry per call:

  ```markdown
  ## Open judgment calls

  - **<what must be decided, one sentence>** — <why it needs a human>
  ```

  That section is the sole input to the HITL escape hatch
  ([../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md)),
  which an attended `plan-light` / `ship-light` run uses to clear the
  HITL blocker. The hatch does not reconstruct the list from AC wording
  — omit the section and the slice is stranded on the heavy path.

  Front-matter for a HITL slice — `lite_eligible: false` always, and
  `disqualifier` names the **envelope** blocker:

  - envelope blocker present (`files>15`, `cross-module`,
    `schema-migration`, `arch-unknown`) → emit **that**. The HITL
    blocker is already carried by `type`; overwriting it with
    `hitl-cat3` would hide the envelope blocker, and a slice that is
    both HITL *and* over-envelope must show both.
  - no envelope blocker → emit `disqualifier: hitl-cat3`.

  `hitl-cat3` on a non-HITL slice is a contract violation — both light
  skills abort on it.

Goal: zero HITL slices except irreducible judgment calls. A row that the
PRD's `## Conventions`, a recorded decision or a codebase analog settles
is decided: show it in the table with that source. Ask the user to confirm
only the rows that stay open — a novel pattern with no tiebreaker, or a
genuine judgment call. When none stays open, show the table and continue.
**[Coordinated](../../references/coordination.md):** an open row is `Kind: confirm`, `Tier: coordinator`.
Load `show-me` when a triage entry is structural, and show its options as
views beside the table.

### 4. Draft vertical slices (Lite-first)

Each issue is a thin **tracer bullet** cutting through all layers
end-to-end. Default to the Lite envelope:

- ≤ 15 files changed (src + test combined)
- One top-level module directory
- No schema migration
- No unresolved architectural unknowns
- AFK-typed

Exceed only if genuinely irreducible.

When slicing or sequencing choices compete, weigh them per
[../../references/decision-weighting.md](../../references/decision-weighting.md)
— prefer the boundary that best serves quality and maintainability over the
one that is merely cheapest to cut.

Slice types: `HITL` | `AFK` | `spike`. Prefer AFK.

#### Behaviors to test — prioritize before drafting ACs

For each slice, list the candidate behaviors a thin tracer bullet would
exercise (observable through the public interface, not implementation
steps). **You can't test everything.** Pick the critical-path and
complex-logic behaviors; drop or defer pure edge cases. The behaviors
you keep become the slice's ACs.

#### AC tagging (REQUIRED)

Every AC checkbox emitted into a slice body MUST carry the canonical
tag as its first parenthesised token: `(behavior)` or `(structural)`.
Apply the classifier (with its evidence signals and fallback) in
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder).

**Untagged ACs are a hard error.** Refuse to write the issue body and
log `contract_violation` with `untagged AC: <quote>` as evidence.

#### Migration mode (PRDs with `class: migration`)

Every slice MUST emit a `migration_mode: behavior-preserving |
contract-changing` front-matter field (per
[../../references/front-matter-schema.md](../../references/front-matter-schema.md)).
The mode biases the classifier's fallback; tags are still emitted
explicitly. **Omit `migration_mode` entirely on slices whose parent
is not `class: migration`** — the field is rejected anywhere else.

<vertical-slice-rules>
- Each slice delivers a narrow but COMPLETE path through every layer.
- Completed slice is demoable or verifiable on its own.
- Prefer many thin slices over few thick ones.
- Order ACs within a slice tracer-bullet-first: the AC that proves the
  end-to-end path comes before edge cases.
</vertical-slice-rules>

### 5. Quiz the user

Present as numbered list. The list position is the slice's **ordinal** —
show each slice's final title in the form `<PRD-N>/<ordinal>: <title>`
(e.g. `123/1: add auth middleware`) so the user confirms the exact titles.
For each slice show: Title, Type (HITL/AFK/spike),
Blocked by, User stories covered, Lite-eligible (true/false + disqualifier
tag if false). Disqualifier tags: `files>15 | cross-module |
schema-migration | arch-unknown | hitl-cat3`. Also show the AC list per
slice (with tags) so the user can confirm AC ordering is
tracer-bullet-first.

When a view helps, Load `show-me` and lead the list with it — for example
a Mermaid dependency graph (slices as nodes, blocked-by edges) for a
multi-slice set. No diagram is mandatory.

Ask one question: does this slice set deliver the PRD — the user stories
covered and each slice's ACs? Granularity, dependencies, HITL/AFK, Lite
flags and AC order follow Step 4's rules: show them, and ask about one
only where those rules leave a real choice (two equally thin cuts, say).
Iterate until approved.
**[Coordinated](../../references/coordination.md):** `Kind: confirm`, `Tier: coordinator`.

> *Solo-dev assumption. On mid-batch failure, delete partial slice
> issues manually before re-running, or duplicates appear.*

### 5b. Pre-finalize reflection (before issues become durable)

Issues are the durable input to every later workflow stage; bad
slicing propagates everywhere. Pause and step back:

- Did any slice silently turn into a *horizontal layer* (DB-only,
  API-only, UI-only) instead of a tracer bullet through every layer?
- Did any "AFK" slice actually hide a HITL judgment call that the
  implementer would re-litigate?
- Are any `blocked_by` chains forming a critical path that should be
  collapsed into one slice, or split further?
- Did any slice exceed the Lite envelope without a recorded
  disqualifier?

Then print this line. It is required
([evidence line](../../references/reasoning-effects.md#evidence-line)):
`Reflection 5b: <n> slices; horizontal <n>; hidden HITL <n>; chains to collapse or split <n>; Lite overruns <n>`.
Each count after the slice count answers one question above. A count
above zero names its items in parentheses; a zero stays bare. For example:
`Reflection 5b: 4 slices; horizontal 0; hidden HITL 1 (#3 → HITL); chains to collapse or split 0; Lite overruns 0`.
Print it before the plan review and before step 6. A coordinated worker
also repeats it in its final output
([NEXT_STEP](../../references/coordination.md#next_step)).

**Plan review.** When the brief carries `Plan review: required`, request
it and act on it per [plan-review.md](../../references/plan-review.md).

If the reflection or the review changes the slice set, revise and
re-quiz the user before step 6.

### 6. Create the issues

Extract the PRD's `## Conventions` section via
[../../references/extractors.md](../../references/extractors.md)
(canonical source: `{plugin}/scripts/extractors.sh`):

```bash
source "{plugin}/scripts/extractors.sh"
gh issue view <prd-number> --json body -q .body > /tmp/prd-<prd-number>.md
extract_section 'Conventions' /tmp/prd-<prd-number>.md \
  > /tmp/prd-<prd-number>-conventions.md
wc -l /tmp/prd-<prd-number>-conventions.md
```

For each approved slice, create an issue using the template at
[../../references/issue-template.md](../../references/issue-template.md).
Inline the Conventions file where indicated.

When it clarifies a slice's shape, give the slice body a `## Change outline`
right after `## What to build` (Load `show-me` for the views). Trim the
PRD's outline to the views the slice touches; the outline illustrates and
adds no obligations. No slice needs one by default.

```bash
source "{plugin}/scripts/extractors.sh"
extract_section 'Change outline' /tmp/prd-<prd-number>.md \
  > /tmp/prd-<prd-number>-outline.md   # empty when the PRD has none
```

Create in dependency order (blockers first) so real issue numbers can
be referenced in `blocked_by` front-matter.

**Title format.** Each slice title is `<PRD-N>/<ordinal>: <title>`, where
`<ordinal>` is the slice's 1-based position in the approved Step-5 list.

**Sub-issue linkage (default).** By default each slice is created as a
**sub-issue of the PRD**. `gh` has no native sub-issue command, so use the
REST sub-issues endpoint — two lines after the create. The create is an
[effect](../../references/coordination.md#intake), and its output is the
new slice's URL:

```bash
RUN=<run ID, empty when uncoordinated>
PRD=<prd-number>
ORD=<1-based position in the approved Step-5 list>
SLICE_URL=$(bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_create \
  "prd-$PRD-slice-$ORD" "$PRD/$ORD: <slice title>" /tmp/slice-body.md)
SLICE_NUM=$(basename "$SLICE_URL")

# Link as a sub-issue. sub_issue_id is the child's DB id, NOT its number.
CHILD_ID=$(gh api "repos/{owner}/{repo}/issues/$SLICE_NUM" --jq '.id')
gh api --method POST "repos/{owner}/{repo}/issues/$PRD/sub_issues" \
  -F sub_issue_id="$CHILD_ID" \
  || echo "note: sub-issue link skipped (tracker lacks sub-issue support); parent recorded in body"
```

`{owner}/{repo}` is auto-filled by `gh`. The `||` fallback keeps `glab`/`tea`
runs working — they skip the link and rely on the `## Parent PRD` body line,
which the template already emits.

No labels. No modifications to the parent PRD issue body (the sub-issue link
is GitHub's native parent/child relation, not a body edit).

Slice front-matter shape (canonical — emit exactly this block at the
top of every slice body):

```
<!-- stenswf:v1
type: slice — AFK            # or: slice — HITL | slice — spike
lite_eligible: true          # or false with a disqualifier line
conventions_source: prd#<PRD-N>   # or "none" for slice-local only
prd_ref: <PRD-N>
# disqualifier: files>15     # required when lite_eligible: false
# blocked_by: 123 456        # optional, space-separated
# migration_mode: behavior-preserving   # REQUIRED on slices whose parent has class: migration; REJECTED elsewhere. Values: behavior-preserving | contract-changing
-->
```

### 7. Update the PRD manifest with slice numbers

If `.stenswf/<prd-number>/manifest.json` exists:

```bash
PRD=<prd-number>
if [ -f ".stenswf/$PRD/manifest.json" ]; then
  for SLICE in <list>; do
    jq --argjson s "$SLICE" \
      '.slices = ((.slices // []) + [$s] | unique)' \
      ".stenswf/$PRD/manifest.json" > /tmp/prd-manifest.json \
      && mv /tmp/prd-manifest.json ".stenswf/$PRD/manifest.json"
  done
fi
```

### 7b. Seed inherited PRD decision stubs into each slice

Run the shared script:

```bash
bash "{plugin}/scripts/inherit-decisions.sh" <prd-number> <slice-numbers...>
```

The script walks `.stenswf/<prd-number>/decisions.md`, copies active
entries as reference stubs into each slice's `decisions.md` (creating
the file with a seed header if absent), and preserves `Refs:` verbatim.
Strikethrough (superseded) entries are skipped. Silent on success.

Existing inherited stubs are frozen: reruns never update or remove them
after a later PRD supersession. Reruns append only active PRD IDs not
already used by an active or superseded slice entry. See
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).

### 8. Report

After Step 7b, and after bug-brief mode's Step-7+ when it is active, list the
created slices with their numbers and run the boundary ping per
[feedback-session.md](../../references/feedback-session.md#at-session-exit-boundary-ping).

**[Coordinated](../../references/coordination.md):** return the `Decided by coordinator` digest,
run `run_close "$RUN"` and end with `NEXT_STEP: /stenswf:plan <N>` for the first unblocked slice when it is
`lite_eligible: false`, else `NEXT_STEP: /stenswf:plan-light <N>`.

---

## Feedback

Log workflow friction per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=prd-to-issues`.

---

## Bug-brief mode

Activated when the parent issue has `class: bug-brief` (set by
`/stenswf:triage-issue`). Behavior changes:

### Step-3 modification (HITL triage)

Still runs. A bug-brief may introduce conventions to prevent recurrence
(e.g. "all pagination cursors must include a stable tiebreaker"); these
are bikeshed-class and belong in the bug-brief's `## Conventions`.
Treat the bug-brief identically to a PRD here.

### Step-4 modification (default to one slice)

The `triage-issue` Phase-5 fan-out gate already decided that fan-out is
warranted (otherwise `triage-issue` would have created the slice
itself). If we are in this skill, fan-out is the chosen path.

Default to **the minimum number of slices** that satisfies all three
fan-out criteria:

1. Affected files >15 OR cross-module OR schema migration.
2. Genuine chain of root causes.
3. Each slice independently testable.

Each bug-brief-derived slice gets:

- `prd_ref: <bug-brief-N>` (the bug-brief plays the PRD role).
- `conventions_source: bug-brief#<bug-brief-N>`.
- `bug_ref: <original-bug-N>` (lifted from the bug-brief's manifest
  `bug_ref` field).
- `## Invariants preserved` body section copied verbatim from the
  bug-brief's `## Invariants Preserved`.
- ACs include both behavior-restoration checkboxes AND
  invariant-preservation checkboxes.

### Step-5 modification (skip granularity quiz when N=1)

If the fan-out produces a single slice, skip the slice-set quiz —
present the slice for confirmation, then proceed. The granularity
debate only applies when N>1.

### Step-7+ — close the original bug report

After all slices are created and the bug-brief manifest is updated,
close the **original bug report** (the issue referenced by the
bug-brief's `bug_ref`):

```bash
RUN=<run ID, empty when uncoordinated>
BB_NUM=<bug-brief number> SLICES="<the created slice numbers, space-separated>"
ORIG_BUG=$(jq -r '.bug_ref // empty' ".stenswf/$BB_NUM/manifest.json")
if [ -n "$ORIG_BUG" ]; then
  SLICES_LIST=$(printf '#%s, ' $SLICES | sed 's/, $//')
  printf '%s\n' "Triaged → bug-brief #$BB_NUM, slices: $SLICES_LIST.
The original report is preserved here as the durable intake record.
Status updates will appear on the slices." > "/tmp/bug-$ORIG_BUG-closed.md"
  bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "bug-$ORIG_BUG-closed" "$ORIG_BUG" "/tmp/bug-$ORIG_BUG-closed.md" >/dev/null \
    && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ORIG_BUG" completed >/dev/null
fi
```

Both are [effects](../../references/coordination.md#intake).

(For single-slice triage, `triage-issue` already closed the original;
this step is a no-op when `bug_ref` is absent or already closed.)
