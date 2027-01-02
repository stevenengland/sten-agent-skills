---
name: prd-from-grill-me
description: Create a PRD through user interview, codebase exploration, and module design, then submit as an issue.
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).

**Load and apply `brevity` now.** See [../../references/brevity-load.md](../../references/brevity-load.md).
The PRD document itself is a full-prose artifact (already excluded by
`brevity`'s Scope section).

---

Invoked when the user wants to create a PRD. Skip steps if unnecessary.

**Ceremony invariant (TDD-as-lens).** This skill MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

## Phase 0 — Issue intake (optional)

**Coordinated:** follow [coordination](../../references/coordination.md), opening the run record first, even for an inline brief.
[Read-only](../../references/coordination.md#single-git-writer); reads code at the [base ref](../../references/coordination.md#base-ref) (also uncoordinated, when one is set). Explore and lenses via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request). Heartbeat as `planner` (waits: Explore and lens subagents).

Coordinated runs only — open the run record:

```bash
source "{plugin}/scripts/run-record.sh"
RUN=$(run_start prd-from-grill-me)   # a replacement worker: RUN=<run ID from its prompt>
echo "RUN=$RUN"
```

If `$ARGUMENTS` is a GitHub issue number, treat it as an existing
feature/refactor/integration/migration request to convert into a PRD.
This is the entry mode used when the user runs
`/stenswf:prd-from-grill-me <issue>` rather than a blank-page session.

```bash
if printf '%s' "${ARGUMENTS:-}" | grep -Eq '^[0-9]+$'; then
  ORIG="$ARGUMENTS"
  source "{plugin}/scripts/extractors.sh"
  J=$(bash "{plugin}/scripts/forge.sh" issue_json "$ORIG") || exit 1
  jq -r '"# \(.title)\n\n\(.body)"' <<<"$J" > /tmp/req-$ORIG.md
  get_comments "$ORIG" >> /tmp/req-$ORIG.md || exit 1

  # Refuse retriage / replanning of an already-shaped issue.
  if head -10 /tmp/req-$ORIG.md | grep -q '^<!-- stenswf:v1'; then
    echo "Issue #$ORIG already has stenswf:v1 front-matter. Use /stenswf:plan / /stenswf:plan-light / /stenswf:triage-issue as appropriate." >&2
    exit 1
  fi
else
  ORIG=""
fi
echo "ORIG=$ORIG"
```

If `$ORIG` is set:

1. **Step-back classification** (per
   [../../references/reasoning-effects.md](../../references/reasoning-effects.md)).
   Read `/tmp/req-$ORIG.md`. Classify the request as one of:
   - `capability` — new user-facing feature.
   - `integration` — new system boundary or external service.
   - `migration` — behavior-preserving move with non-trivial risk.
   - `refactor` — structural change, behavior preserved (no new
     capability for users).

   If the body describes **broken behavior** rather than a desired
   change, abort: *"This looks like a bug report. Recommended:
   `/stenswf:triage-issue $ORIG`."*

2. Print a 5-line summary + the classification. Ask the user to
   confirm only when the request fits more than one class — a triage
   `feature/refactor request` record does not pick between `capability`
   and `refactor`, the request text does. When one class fits, it is
   decided: list it in the `Decided without asking` digest
   (`tiebreaker: intake`), where a veto reopens it. On disagreement,
   re-classify and re-confirm.

   **Unattended** (per
   [../../references/interview-lenses.md#unattended-runs](../../references/interview-lenses.md#unattended-runs)):
   when the class needs confirming, do not ask, and do not settle it yourself. The one exception to
   halting at once: Steps 1–2a (Explore and the lens pass) do not depend on
   the class and may run. Nothing class-dependent runs: no class bias (item 4
   below) and nothing from Step 3 on. The confirmation parks at the end of Step 2a, together with
   any heavy questions, and the resumed run confirms it first.

   **[Coordinated](../../references/coordination.md):** a class that needs confirming is `Kind: confirm`, `Tier: coordinator`.

3. Use `/tmp/req-$ORIG.md` as the Step-1 long description input —
   skip Step 1's open-ended question.

4. Bias subsequent template work toward the class:
   - `refactor` → make `## Invariants Preserved` and `## Risks of Not
     Doing This` first-class. `## User Stories` may be replaced by
     "Restoration / preservation" stories.
   - `migration` → emphasise sequenced rollout in `## Solution`.
   - `integration` → emphasise contracts in `## Implementation
     Decisions`.
   - `capability` → standard.

5. Record `class:` in the PRD front-matter (Step 5 already requires it
   per [../../references/prd-template.md](../../references/prd-template.md)).

**Inline brief.** If `$ARGUMENTS` is text rather than an issue number — for example the grilled brief `/stenswf:improve-codebase-architecture` hands over — that text is the Step-1 description: skip Step 1's question. A leading `class: <value>` line proposes the PRD class; confirm it with the user as in step 2 above, then apply steps 4–5. The brief has already been argued through, so Step 3 asks only what it leaves open and never re-asks a decision the brief records. An intake issue whose body starts with the line `Inline brief:` — written by an unattended park — is resumed as that brief.

If `$ARGUMENTS` is empty, behave as before (blank-page interview from Step 1).

## Phase 1 — Steps

1. Ask the user for a long, detailed description of the problem and any
   solution ideas. **Skip if Phase 0 already populated `/tmp/req-$ORIG.md` or an inline brief was given.**

   An unattended run with neither an issue nor a brief has nothing to research
   and nowhere to park: stop with
   `BLOCKED: no description — rerun with an issue number or an inline brief`,
   creating nothing.

2. Explore the repo via an Explore subagent (≤300 words, thoroughness: medium),
   unless the triage handoff below is current.
   Do NOT explore by reading files directly; the lens pass's gate and
   verdict checks read the lines they cite, ranged. Start it at `fast/medium` per
   [subagent-tiers.md](../../references/subagent-tiers.md).

   > Explore the codebase to verify these claims and map the current
   > state for a PRD on <topic>. Focus on: <user's assertions> and
   > <affected modules>. Return a report ≤300 words: what exists,
   > what's missing, risks, and, for each likely open decision, the
   > convention, decision anchor or analog that would settle it, as `path:line`.
   > Thoroughness: medium.

   **Triage handoff.** In a coordinated run with `$ORIG` set, a current [triage handoff](../../references/coordination-triage.md#triage-handoff) is this step's orientation: read it and dispatch no Explore.

2a. **Lens pass.** Before asking anything, run the lens pass per
    [../../references/interview-lenses.md](../../references/interview-lenses.md);
    its gate decides which lenses run. The classifier reads its triggers at PRD stage, per
    [../../references/decision-escalation.md](../../references/decision-escalation.md)
    `### At PRD stage`. Draft every substantive decision as a question —
    the design branches for Step 3, the module and test choices for Step 4,
    the bikesheds for Step 4a; for each counter, alert, retry or state, its
    start, end, reset, restart and missing data, asked in one round. With an inline brief, every decision the brief
    records is pinned.

    **Unattended.** Per the lens-pass reference's `## Unattended runs`, a
    heavy question parks, and so do Phase 0's classification (at the end of
    this step) and Step 4a's approval — the session never reaches Step 5 with
    anything pending.

    - **Park target.** `$ORIG`. Without one (an inline brief), first create a
      plain intake issue titled `Intake: <topic>`, with no `stenswf:v1`
      front-matter and the brief verbatim under a first line `Inline brief:`.
      Write the parked anchors under `.stenswf/<intake>/decisions.md`, then
      stop.
    - **Resume** with `/stenswf:prd-from-grill-me <intake>`. Phase 0 accepts
      the plain issue and reads its comments — the parked blocks and any
      answers — and an `Inline brief:` body is resumed as the brief. Pending
      items are handled first; Step 5 links the intake issue once the PRD
      exists.

3. Interview about every question the lens pass left heavy, and every vetoed
   digest line. Walk each remaining branch of the design tree. Resolve
   dependencies one-by-one. Easy questions are already decided — do not
   re-ask them unless an answer changes their premise; then reopen them per
   the lens pass's changed-premises rule. Each answer is a recorded decision
   for the rest of the run: a question that follows from it is decided and
   listed under `Decided without asking`, not asked. With an inline brief,
   cover only what it leaves open.

   - In questions and sketch approvals, explain how the relevant Explore
     finding affects the business choice or proposed design. Apply
     [owner-questions.md](../../references/owner-questions.md).
   - Provide a recommended answer and reasoning for each question.
   - Ask only the part of a question the user owns. Split a heavy question
     that bundles technical detail (a name, a file layout, a helper's
     scope) with a business or one-way-door choice: ask the choice, and
     settle the detail as its own question through the classifier.
   - Delegate codebase questions to targeted Explore subagents, starting at
     `fast/medium` (`fast/low` for a single lookup) per
     [subagent-tiers.md](../../references/subagent-tiers.md).
   - When only the live system holds the deciding fact, ask the owner to look
     per [live-check.md](../../references/live-check.md).
   - When a question is structural (flow, layout, ownership, interface), Load `show-me` and present the options as views next to your recommendation.
   - Propose 2–3 approaches with trade-offs. Weigh them per
     [../../references/decision-weighting.md](../../references/decision-weighting.md)
     — quality, simplicity, robustness, scalability, and maintainability over
     build cost.
   - Go back and clarify when something doesn't make sense.
   - Cite winning practices from well-known companies (Stripe, Spotify,
     GitHub, AWS, Shopify) whenever one informs a decision in play — not only
     to break a tie; skip only when none genuinely applies.

   **[Coordinated](../../references/coordination.md):** `Kind: decision`; a `[business]` question is
   `Tier: human`, any other takes the tier table's.

   No code in this phase.

4. Sketch modules to build/modify — with `show-me` views where they clarify
   (file tree, call tree, pseudocode, Mermaid; `diff` against today's shape).
   Look for deep modules extractable in isolation.
   Consult the `codebase-design` skill (deletion test, seam and adapter rules) alongside the `architecture` skill.
   Design zero-trust: treat every input, caller and dependency as untrusted until verified, and grant the least privilege that works.
   Keep the agreed design in the PRD's `## Change outline` as a
   GitHub-renderable view; translate an accepted HTML view, do not paste it.

   Module boundaries and which modules get tests are lens-pass questions;
   ask only what the classifier leaves heavy. The sketch itself is approved
   at the end of Step 4a.

4a. **Lock bikeshed decisions now.** Surface every decision that would
    otherwise be re-litigated inside slice issues (naming, shape,
    layout, test layout, error surfacing, vocabularies). Resolve them
    upfront so downstream issues stay AFK and Lite.

    Settle each through the lens pass: a bikeshed the classifier settles goes
    under `Decided without asking`; ask the user about the rest (with your
    recommendation).
    Record the resolved decision in the PRD's `## Conventions` section.
    That section is copied verbatim into every slice by `prd-to-issues`.

    Typical prompts (use whichever apply): module/file naming, exported
    function naming, descriptor shape, test-file split, error surfacing,
    domain vocabulary.

    Close the step by showing the module sketch together with the
    `Decided without asking` digest — the easy decisions from Steps 3, 4 and
    here — and get the user's approval before Step 4b. A vetoed line becomes
    a question. Unattended, the approval parks with the sketch and the digest
    ([../../references/interview-lenses.md#unattended-runs](../../references/interview-lenses.md#unattended-runs)).
    **[Coordinated](../../references/coordination.md):** `Kind: approval`, `Tier: coordinator` — or
    `Tier: human` when approving would settle a human-tier item.

4b. **Step back and reflect before writing the PRD.**

    First, classify: is this PRD primarily a *new capability*, an
    *integration*, a *migration*, or a *refactor*? The class shapes
    which sections of the template carry the load. **Phase 0** may have
    already locked this from an existing issue — reuse that
    classification unless the interview revealed it was wrong. Record
    in the PRD front-matter as `class:` (see
    [../../references/prd-template.md](../../references/prd-template.md)
    — the field is required).

    Then pause and step back: which decisions are still implicit and
    would otherwise leak as HITL ambiguity into every downstream issue?
    Which conventions did the interview surface but not lock? Are any
    "obvious" defaults actually contested in this codebase? Revise
    `## Conventions` and `## Implementation Decisions` before writing.

    For `class: refactor` PRDs: also fill `## Invariants Preserved`
    (required) and `## Risks of Not Doing This`. For `class: migration`,
    `## Invariants Preserved` is required (behavior preservation is the
    whole point).

    `## Out of Scope` MAY optionally list invariants-to-preserve as
    `(structural)` candidates that downstream slices should tag
    accordingly. Advisory only — `prd-to-issues` re-tags every AC
    against the classifier per
    [../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder).

    Print this required
    [evidence line](../../references/reasoning-effects.md#evidence-line)
    before any new approval and before Step 5:
    `Reflection 4b: class <class>; implicit decisions <n>; unlocked conventions <n>; contested defaults <n>`.
    For example:
    `Reflection 4b: class integration; implicit decisions 1 (retry budget); unlocked conventions 0; contested defaults 0`.

    Any decision this reflection surfaces or changes goes through the lens
    pass's changed-premises rule; if the design approved in Step 4a changes,
    ask for approval again before Step 5.
5. Write the PRD using the template at
   [../../references/prd-template.md](../../references/prd-template.md).
   Create as an issue (CLI when available; otherwise present formatted
   body for manual creation).

   **Record the PRD base SHA.** This is the commit the delivered PRD
   will be reviewed against: origin/<default-branch>, whatever the read
   ref or the tracking branch ([Base ref](../../references/coordination.md#base-ref)):

   ```bash
   git fetch --quiet
   PRD_BASE=$(bash "{plugin}/scripts/base-ref.sh" integration_base) || exit 1
   echo "PRD base SHA: $PRD_BASE"
   ```

   Embed `prd_base_sha: $PRD_BASE` in the front-matter block (see
   template). The front-matter field is the sole anchor consumed by
   `review` and `apply`. With `$ORIG` set, embed `request_ref: $ORIG` too, in
   the body you create: an issue body is never edited for it later.

   Do NOT apply any label. Mode is detected from the front-matter
   `type: PRD` marker.

   **Seed the PRD local tree.** Required for drift detection by
   `review` and `apply`:

   ```bash
   N=<issue-number>
   mkdir -p ".stenswf/$N"
   bash "{plugin}/scripts/forge.sh" issue_get body "$N" > ".stenswf/$N/concept.md"
   CONCEPT_SHA=$(sha256sum ".stenswf/$N/concept.md" | cut -d' ' -f1)
   source "{plugin}/scripts/extractors.sh"
   PRD_BASE=$(get_fm prd_base_sha ".stenswf/$N/concept.md")   # embedded above
   CLAUDE_SHA=$(git log -1 --format=%H -- CLAUDE.md AGENTS.md 2>/dev/null | head -1)
   cat > ".stenswf/$N/manifest.json" <<EOF
   {
     "issue": $N,
     "kind": "prd",
     "base_sha": "$PRD_BASE",
     "concept_sha256": "$CONCEPT_SHA",
     "claude_md_sha": "$CLAUDE_SHA",
     "plan_created_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
     "slices": [],
     "review_step": {"status": "pending", "sha": null}
   }
   EOF

   # Bootstrap the decision anchor.
   cat > ".stenswf/$N/decisions.md" <<EOF
   # Decisions — #$N

   <!-- Seeded by prd-from-grill-me. Schema: plugins/stenswf/README.md#decision-anchor-contract -->
   EOF
   ```

   The tree is excluded per-clone via `.git/info/exclude` (see `bootstrap`).

   **If Phase 0 was driven by an existing issue (`$ORIG` set):** comment
   on the original after the PRD issue exists. It stays as the durable intake
   record, and open: nothing has been delivered yet, and the PR that closes the
   PRD closes it too (`request_ref`). Only with `prScope=prd` does it close
   here. Both are [effects](../../references/coordination.md#intake):

   ```bash
   RUN=<run ID, empty when uncoordinated>
   N=<issue-number> ORIG=<the original issue number, empty for an inline brief>
   if [ -n "${ORIG:-}" ]; then
     printf '%s\n' "Triaged → PRD #$N. The request is preserved here as the intake record;
status updates will appear on the PRD and its slices." > "/tmp/intake-$ORIG.md"
     bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "intake-$ORIG" "$ORIG" "/tmp/intake-$ORIG.md" >/dev/null \
       && { [ "$(bash "{plugin}/scripts/config.sh" prScope)" != prd ] \
         || bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ORIG" completed >/dev/null; }
   fi
   ```

   **Seed anchor entries (LLM task).** Walk the PRD body and append one
   entry per qualifying item:

   - `## Conventions` item → category `decision`.
   - `## Implementation Decisions` item → category `arch`.

   Apply the
   [grep-blame + surfaces test](../../README.md#what-qualifies-as-an-entry).
   Skip routine defaults already documented. Typical count: 5–15.

   Use the canonical append snippet from the Decision Anchor Contract
   (see that file for the auto-incremented-ID awk). Adapt
   title/rationale/refs from each PRD item.

   **After creating the issue, display this prompt and STOP.**

   > I created requirements issue #N for <goal and agreed scope>.
   > Start splitting this work into implementation tickets now?
   >
   > - [N]o, review first (Recommended). Check the requirements before
   >   we draft tickets. You can run `prd-to-issues` later.
   > - [y]es, reuse our discussion to propose a split now. You'll
   >   approve the split before I create the tickets.
   >
   > Default: N

   **[Coordinated](../../references/coordination.md):** skip the prompt; return the `Decided by coordinator` digest,
   run `run_close "$RUN"` and end with `NEXT_STEP: /stenswf:prd-to-issues <N>`.

   **HARD STOP.** Do not invoke `prd-to-issues`. Do not draft slices. Do
   not dispatch any subagent. Do not read any further files. End your
   turn now and wait for the user's literal next message.

   **On the next user message:**
   - If the message is `y`, `yes`, `proceed`, or `go` (case-insensitive,
     trimmed) → invoke `prd-to-issues` starting at its **Step 3 (HITL
     triage)**, treating Steps 1–2 as already done.
   - Any other message → end. Do not slice.

---

## Feedback

Log friction per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=prd-from-grill-me`.
