---
name: triage-issue
description: Triage a raw GitHub bug-report issue into REJECT or a stenswf-shaped bug-brief plus slice without a quick-fix lane.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

**Load and apply `brevity` now.** See
[../../references/brevity-load.md](../../references/brevity-load.md).

Apply context-hygiene per
[../../references/context-hygiene.md](../../references/context-hygiene.md).

**Coordinated:** follow [coordination](../../references/coordination.md); a coordinator may dispatch it.
[Read-only](../../references/coordination.md#single-git-writer); reads code at the [base ref](../../references/coordination.md#base-ref) (also uncoordinated, when one is set). Explore via [`SUBAGENT_REQUEST`](../../references/coordination.md#subagent_request). Heartbeat as `planner` (waits: Explore subagents).

Triage a raw GitHub bug-report issue (issue number `$ARGUMENTS`) into
one of two outcomes:

**Ceremony invariant (TDD-as-lens).** This skill MUST NOT (a) emit
untagged ACs on bug-brief or slice ACs (every AC carries
`(behavior)` or `(structural)`), (b) instruct skipping tests for
ACs annotated `(behavior)`, (c) remove `tdd` from any SKILLS TO
LOAD list, (d) accept `manual check` or "rely on existing suite"
as completion evidence for a `(behavior)` AC, unless an explicitly
approved verification decision records what was verified, how, and
what uncertainty remains, or (e) emit guidance
that contradicts `tdd/SKILL.md`. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

- **REJECT** — duplicate, out-of-scope (matches persistent rejection
  memory), or needs-info.
- **CONVERT** — emit a bug-brief issue + one or more slice issues that
  the existing `plan-light` / `plan` / `ship-light` / `ship` pipeline
  accepts. Close and cross-link the original.

There is **no quick-fix lane.** Every accepted bug becomes a slice.

If during triage the issue turns out to be a feature/refactor request
rather than a bug, exit with a routing recommendation
(`/stenswf:prd-from-grill-me <N>`) — do not invoke that skill.

Recommended tier: **`strong/high`**. Phase 3 root-cause investigation is
the expensive part; backward tracing through unfamiliar code is the same
workload `plan` and `review` are routed to `strong` for.

## Audience

`triage-issue` is the front door for bug intake. It is **never**
invoked by another skill — only by a human running
`/stenswf:triage-issue <issue-number>`.

It does **not**:

- mutate the original issue body (it stays as the durable intake
  record);
- run TDD or open a fix PR (no quick-fix lane);
- invoke `grill-me` or `prd-from-grill-me` (escalation is a routing
  recommendation, not a chained call).

It does:

- run dedup against open issues and persistent rejection memory;
- dispatch Explore subagents for reproduction and root-cause;
- on CONVERT, create a bug-brief artifact + slice(s) and seed
  `.stenswf/<bug-brief-N>/` identically to a PRD;
- close the original issue last, after both derived artifacts exist
  and reference each other;
- emit a soft handover prompt to `plan-light` / `plan`.

---

## Phase 0 — Preflight

Capture the feedback baseline per
[feedback-session.md](../../references/feedback-session.md#at-session-start-capture-baseline);
the boundary ping at exit uses it.

### 0.1 Tooling check

```bash
export STENSWF_SKILL=triage-issue STENSWF_ISSUE=$ARGUMENTS STENSWF_PHASE=preflight
bash "{plugin}/scripts/forge.sh" default_branch >/dev/null || {
  bash "{plugin}/scripts/log-issue.sh" tool_failure "GitHub unreachable"
  echo "stenswf: GitHub not reachable — present formatted bodies for manual creation; write nothing." >&2
  exit 1
}
```

### 0.2 Fetch the issue

```bash
source "{plugin}/scripts/extractors.sh"
bash "{plugin}/scripts/forge.sh" issue_json "$ARGUMENTS" > /tmp/triage-$ARGUMENTS.json || exit 1
get_comments "$ARGUMENTS" > /tmp/triage-$ARGUMENTS-comments.md || exit 1
jq -r .body /tmp/triage-$ARGUMENTS.json > /tmp/triage-$ARGUMENTS-body.md
jq -r .title /tmp/triage-$ARGUMENTS.json > /tmp/triage-$ARGUMENTS-title.txt
wc -l /tmp/triage-$ARGUMENTS-body.md   # confirm fetch; do not cat
```

### 0.3 Already-triaged guard

If the body already contains stenswf:v1 front-matter, exit. Re-triage
is a contract violation.

```bash
export STENSWF_SKILL=triage-issue STENSWF_ISSUE=$ARGUMENTS STENSWF_PHASE=preflight
if head -5 /tmp/triage-$ARGUMENTS-body.md | grep -q '^<!-- stenswf:v1'; then
  bash "{plugin}/scripts/log-issue.sh" contract_violation \
    "issue already has stenswf:v1 front-matter"
  echo "Issue #$ARGUMENTS is already triaged. Use /stenswf:plan-light or /stenswf:plan." >&2
  exit 1
fi
```

### 0.4 Pre-triage classification (step-back)

Per
[../../references/reasoning-effects.md](../../references/reasoning-effects.md)
(*step-back* template):

> Before running dedup or reproduction, step back and identify what
> *type* of issue this is. Read the title, body and comments. Classify as one of:
> **bug** (broken behavior described), **feature/refactor request**
> (new capability or structural change requested), **support/question**
> (user needs help, not a code change), or **noise**.
>
> Name the class first; only then decide whether to continue triage.

Before a class confirmation, explain in plain language what the reporter
did, expected and experienced, what evidence supports the proposed class
and where confirmation routes the report. Apply
[owner-questions.md](../../references/owner-questions.md) using only
evidence available at this stage.

Action by class:

| Class | Action |
|---|---|
| `bug` | Continue to Phase 1. |
| `feature/refactor request` | Recommend `/stenswf:prd-from-grill-me $ARGUMENTS` and ask the user to confirm class. If confirmed, exit; coordinated, run the [triage exit](../../references/coordination-triage.md#triage-handoff), which ends `NEXT_STEP: /stenswf:prd-from-grill-me $ARGUMENTS`. Its handoff needs one Explore pass (a `SUBAGENT_REQUEST`) when none ran yet; say so in the confirm's `Side effects:` line. If user disputes, continue as bug. |
| `support/question` | Suggest the user answer the reporter directly. Ask user to confirm. If confirmed, exit (no derived artifacts, no close — leaves the question to humans). |
| `noise` | Treat as a candidate REJECT (out-of-scope or duplicate); proceed to Phase 1 to verify. |

The handoff directory is `$(bash "{plugin}/scripts/ensure-stenswf-dir.sh" "$ARGUMENTS")`; a bug route
writes no handoff.

**[Coordinated](../../references/coordination.md):** each class confirmation is `Kind: confirm`, `Tier: coordinator`.

---

## Phase 1 — Dedup

Per [../../references/out-of-scope-memory.md](../../references/out-of-scope-memory.md).

### 1.1 Extract title nouns

```bash
TITLE=$(cat /tmp/triage-$ARGUMENTS-title.txt)
NOUNS=$(printf '%s' "$TITLE" \
  | tr '[:upper:]' '[:lower:]' \
  | tr -c 'a-z0-9' ' ' \
  | tr ' ' '\n' \
  | grep -Ev '^(a|an|the|in|on|at|to|of|for|with|when|while|is|are|was|fails|fail|error|errors|bug|bugs|broken|cannot|cant|doesnt|does|not)$' \
  | grep -E '.{3,}' \
  | head -3 \
  | tr '\n' ' ' \
  | sed 's/[[:space:]]*$//')
echo "triage: dedup nouns = ${NOUNS:-<none>}"
```

### 1.2 GitHub search (open + closed)

Guard the empty-nouns case — an empty search would return every issue
in the repo and is not a useful dedup signal.

```bash
NOUNS="<the dedup nouns printed above, empty for none>"
if [ -n "$NOUNS" ]; then
  FOUND=$(bash "{plugin}/scripts/forge.sh" issue_search "$NOUNS" 10) || {
    rm -f /tmp/triage-$ARGUMENTS-dups.json
    echo "triage: the duplicate search failed; stop here" >&2; exit 1; }
  jq 'map({number, title, state, state_reason})' <<<"$FOUND" > /tmp/triage-$ARGUMENTS-dups.json
else
  echo "triage: title has no searchable nouns; skipping GitHub dedup"
  echo '[]' > /tmp/triage-$ARGUMENTS-dups.json
fi
```

Filter to issues other than `$ARGUMENTS`. Read the candidates' bodies
on demand (do not bulk-load). For each, decide whether the **root
cause** matches (not just the symptom or keyword overlap).

### 1.3 Out-of-scope memory grep

```bash
NOUNS="<the dedup nouns printed above, empty for none>"
OOS_HITS=""
if [ -d .stenswf/.out-of-scope ]; then
  for n in $NOUNS; do
    grep -i -l -E "^(title|reason):.*$n" .stenswf/.out-of-scope/*.md \
      2>/dev/null
  done | sort -u > /tmp/triage-$ARGUMENTS-oos.txt
  OOS_HITS=$(wc -l < /tmp/triage-$ARGUMENTS-oos.txt | tr -d ' ')
fi
echo "triage: out-of-scope hits = ${OOS_HITS:-0}"
```

### 1.4 Dedup verdict

If GitHub search produced an open issue with a *plausibly matching
root cause*, propose REJECT (`duplicate`).

If `.out-of-scope/` produced a hit, propose REJECT (`out-of-scope`).

User confirms in Phase 4 — do not auto-close here.

---

## Phase 2 — Reproduction (Explore subagent)

Skip if Phase 1 already proposed REJECT (`duplicate`) and the user is
likely to accept — but if uncertain, still run Phase 2 so REJECT
candidates are not based on title-noun overlap alone.

Dispatch ONE `Explore` subagent (thoroughness: medium, ≤300 words), starting
at `standard/medium` per [subagent-tiers.md](../../references/subagent-tiers.md)
when the report gives a directly observable anchor (repro steps, a failing
command, an error message or a stack trace);
without one, reproduction is diagnosis and starts at `strong/medium`. Every
Phase 2 attempt, the recheck included, is role `triage-repro`:

> Read GitHub issue #$ARGUMENTS body and comments at
> `/tmp/triage-$ARGUMENTS.json` and `/tmp/triage-$ARGUMENTS-comments.md`. Attempt to identify the failing code
> path from the report.
>
> Return a ≤300-word report with these fields verbatim:
>
>   repro_status: confirmed | likely | cannot-locate
>   evidence: <file:line on the failing path; required when confirmed or likely>
>   suspected_root_cause: <≤2 sentences>
>   affected_modules: <comma-separated top-level dirs>
>
> Do not paste file contents. Symbol paths and the `evidence` citation
> only. Do not run tests.
> Thoroughness: medium.

Check a positive result's `evidence` at the cited source. A positive with no
citation, or one that does not hold there, counts as `cannot-locate`.

If `repro_status: cannot-locate` came from below `strong`, whatever the
override, the negative is tentative: re-dispatch it once at `strong/medium`.
If that retry cannot launch at `strong` — the caller runs below `strong`, no
eligible pair exists, or an owner choice pins the role lower — set
`repro_status: inconclusive` and print
`BLOCKED: tier — triage reproduction needs strong/medium; caller runs <class>/<effort>`.
A check the caller runs itself can still find a cited positive, which
continues as `likely`; its negative stays inconclusive. An inconclusive result
skips Phase 3 and never falls through to REJECT(`needs-info`): Phase 4 offers
only `R-dup` or `R-oos` when Phase 1 found one; otherwise triage stops there.
If `repro_status: cannot-locate` holds at `strong`, **skip Phase 3** and proceed to
Phase 4 with REJECT(`needs-info`) as the only available CONVERT
alternative.

---

## Phase 3 — Root cause (Explore subagent, conditional)

Run only when Phase 2 returned `confirmed` or `likely`.

Per
[../../references/reasoning-effects.md](../../references/reasoning-effects.md)
(*constraint-repetition*):

> Reminder before proceeding: **no fixes without confirmed root cause.**
> The Phase 5 CONVERT path requires a root cause stated as a
> falsifiable claim with a cited origin and symptom site.

Dispatch ONE `Explore` subagent (thoroughness: thorough, ≤500 words) as role
`triage-root-cause`, starting
at `strong/medium` per [subagent-tiers.md](../../references/subagent-tiers.md) — the
root cause gates every fix:

> Backward trace from the symptom in #$ARGUMENTS to its origin.
> Cite `file:line` for both the origin and the symptom site.
>
> For each design decision the fix must make, gather grounding
> evidence: code analogs, docs, conventions, tests, or active
> `.stenswf/**/decisions.md` anchors. Cite `file:line` per source.
> Report evidence only; do not decide.
>
> Return a ≤500-word report with these fields verbatim:
>
>   confirmed_root_cause: <≤3 sentences, falsifiable>
>   origin: <file:line>
>   symptom: <file:line>
>   affected_files: <≤15 file paths, most relevant first, one per line>
>   affected_total: <number of files the fix touches, docs and tests included>
>   affected_source: <how many of them are source files, not docs or tests>
>   fix_shape_summary: <≤3 sentences, no code>
>   candidate_judgment_calls: <one block per call, or "none">
>
> Each `candidate_judgment_calls` entry, verbatim shape:
>
>   - decision: <what the fix must decide, one sentence>
>     evidence: <grounding citations as file:line, or "none found">
>
> The two counts cover every affected file, also those the path list leaves out.
> Do not write code. Do not paste file contents beyond cited line numbers.
> Thoroughness: thorough.

Where the `candidate_judgment_calls` expose competing fix shapes, weigh
them per
[../../references/decision-weighting.md](../../references/decision-weighting.md)
— prefer the fix that best serves quality and long-term maintainability, not
the cheapest patch.

Persist to `/tmp/triage-$ARGUMENTS-rca.md` for Phase 3.1 and Phase 5.

---

## Phase 3.1 — Ground the judgment calls (parent)

The subagent gathered evidence; **you classify.** Per
`candidate_judgment_calls` entry, apply
[../../references/decision-escalation.md](../../references/decision-escalation.md):
**resolve easy calls, preserve heavy calls.**

- **easy** → **resolve now.** Fold the decided rule into the bug-brief
  `## Implementation Decisions`; cite the evidence in the
  `decisions.md` anchor (Phase 5.5). Not HITL.
- **heavy** → it **survives** as an open judgment call.

**Goal: zero HITL slices except heavy calls.** A slice is HITL **iff
≥1 call survives.** Write to `/tmp/triage-$ARGUMENTS-rca.md`:

```
open_judgment_calls: <survivors, or "none">
resolved_judgment_calls: <call → decided rule (evidence file:line), or "none">
```

Do **not** interview the user here — survivors stay deferred to the
`plan-light` / `ship-light` HITL escape hatch.

---

## Phase 4 — Triage decision (USER CONFIRMS)

Always ask. Triage decisions are durable.
When only the live system holds a fact the outcome turns on, ask the owner to
look per [live-check.md](../../references/live-check.md).

### 4.1 Present the decision panel

First run the
[pre-finalize reflection](#pre-finalize-reflection-before-phase-4-user-prompt)
and print its `Reflection triage:` line, outside the fence below.

Before the panel, give the owner a plain-language question per
[owner-questions.md](../../references/owner-questions.md). Recount the
reported steps, expected and actual results. Explain how the evidence
and remaining uncertainty support the recommended outcome and what each
available action does to the report (comment, closure or ticket changes).
For conversion, `C-1` creates a bug brief and one implementation ticket,
cross-links them and closes the original report. `C-N` creates the brief
now and defers ticket creation and closure to slicing. Include the
explanation in any standalone dialog.

Then render the panel verbatim (substitute fields from prior phases):

```
Triage panel — issue #<N>: <title>

Class:                <bug | other from Phase 0.4>
Dedup:                <duplicate of #X | out-of-scope match | clean>
Repro status:         <confirmed | likely | cannot-locate | inconclusive>
Root cause:           <one-line summary | n/a>
Root-cause view:      <shown below the panel | n/a>
Affected modules:     <comma list>
Affected files:       <affected_total> (<affected_source> source)
Judgment calls:       <N open (M resolved from evidence) | none>

Available outcomes:

  [R-dup]   REJECT — duplicate of #X. Comment + close.
  [R-oos]   REJECT — out-of-scope (matches <file>). Comment + close.
  [R-info]  REJECT — needs-info. Post structured request, leave open.
  [C-1]     CONVERT — single slice (default).
  [C-N]     CONVERT — fan-out (multiple slices via prd-to-issues).
  [E-prd]   ESCALATE — looks like feature/refactor → recommend
            /stenswf:prd-from-grill-me <N> and exit.

Pick one. Default: <C-1 if Phase 3 ran cleanly, else R-info>.
```

Hide outcomes that are not available (e.g. `R-dup` only when Phase 1
found one; `C-1`/`C-N` only when `repro_status` is `confirmed` or `likely`;
`R-info` only when it is `cannot-locate`).

**[Coordinated](../../references/coordination.md):** `Kind: confirm`, `Tier: coordinator`; `Side effects:` names
the outcome's comment or close.

When a view clarifies the root cause, Load `show-me` and show it directly under the panel
as one view — a call tree, or a control-flow `diff` marking where the bad
path diverges.

### 4.2 Apply outcome

| Outcome | Action |
|---|---|
| `R-dup` | Comment "Duplicate of #X — see there for status." Close as `not planned`. **Do not** write an out-of-scope memory file (GitHub already records duplicates). |
| `R-oos` | Comment with the rejection reason and link the prior decision. Close as `not planned`. **If** this is a novel rejection (not just hitting an existing memory file), write a new file under `.stenswf/.out-of-scope/<N>.md` per [../../references/out-of-scope-memory.md](../../references/out-of-scope-memory.md). |
| `R-info` | Post the structured needs-info comment (template below). **Do not** close. Exit. |
| `C-1` | Continue to Phase 5 single-slice. |
| `C-N` | Continue to Phase 5 fan-out. |
| `E-prd` | Coordinated, run the [triage exit](../../references/coordination-triage.md#triage-handoff), which ends `NEXT_STEP: /stenswf:prd-from-grill-me $ARGUMENTS`. Otherwise print the routing recommendation and exit. Log `user_override` if Phase 0.4 had classified as `bug` and the user disagreed. |

A comment or close above is an [effect](../../references/coordination.md#intake),
its body written to `/tmp/triage-$ARGUMENTS-outcome.md` first. The comment's
key names the outcome ([one decision per key](../../references/coordination-recovery.md#replay-policy)),
and the close runs only for `R-dup` and `R-oos`, once the comment is on the issue:

```bash
RUN=<run ID, empty when uncoordinated>
OUTCOME=R-dup   # R-dup | R-oos | R-info
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "triage-$ARGUMENTS-$OUTCOME" "$ARGUMENTS" "/tmp/triage-$ARGUMENTS-outcome.md" >/dev/null \
  && case "$OUTCOME" in
       R-dup|R-oos) bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ARGUMENTS" "not planned" >/dev/null ;;
     esac
```

### 4.3 Needs-info comment template

```
Thanks for filing this. Triage cannot reproduce the failure from the
information provided. Please provide:

- Expected behavior
- Actual behavior (what you saw)
- Minimal reproduction steps
- Environment: OS / runtime version / project version
- Relevant logs or stack traces

Re-running `/stenswf:triage-issue` after the report is updated will
re-attempt reproduction.
```

### 4.4 Forced CONVERT despite cannot-locate

If the user picks `C-1` or `C-N` while `repro_status: cannot-locate`,
proceed but log `user_override` with evidence
`"forced CONVERT despite repro_status=cannot-locate"`. The resulting
slice will be `type: slice — HITL` (human judgment is required to
verify the fix, since no automated repro exists).

---

## Phase 5 — Convert (REJECT outcomes do not reach this phase)

Convert is **ordered** — bug-brief is created before the slice; the
original is closed last. This guarantees the original always points to
durable artifacts.

### 5.1 Resolve base SHA

```bash
export STENSWF_SKILL=triage-issue STENSWF_ISSUE=$ARGUMENTS STENSWF_PHASE=convert
git fetch --quiet
PRD_BASE=$(bash "{plugin}/scripts/base-ref.sh" integration_base)
[ -n "$PRD_BASE" ] || {
  bash "{plugin}/scripts/log-issue.sh" tool_failure "cannot resolve base SHA"
  echo "stenswf: cannot resolve base SHA (origin/<default-branch>)" >&2
  exit 1
}
```

### 5.2 Decide single-slice vs fan-out

Single slice is the default. **Fan-out only when ALL THREE hold:**

1. `affected_total` >15 OR work in several modules, also through existing
   interfaces, OR schema migration implied. This measures spread; it is
   wider than the `cross-module` disqualifier.
2. Genuine **chain** of root causes (not one cause manifesting in
   many places — a chain means each cause is independently
   falsifiable).
3. Each potential slice can be tested independently of the others.

If only #1 holds (large blast radius, single root cause) → one slice.
With an envelope blocker it is HITL (`lite_eligible: false`,
`disqualifier` names the blocker, e.g. `files>15`); work in several
modules through existing interfaces is no blocker. Fan-out would force
an artificial dependency chain.

### 5.3 Write bug-brief body (using prd-template.md + bug-brief-class.md)

Build the bug-brief body in `/tmp/triage-$ARGUMENTS-brief.md`. Use
[../../references/prd-template.md](../../references/prd-template.md)
with the `class: bug-brief` overrides documented in
[../../references/bug-brief-class.md](../../references/bug-brief-class.md).

Required body sections (copy verbatim shape, fill from earlier phases):

- `## Problem Statement` — one paragraph paraphrased from the bug body.
- `## Root Cause` — from Phase 3 (`confirmed_root_cause`, `origin`, `symptom`). ≤3 sentences plus at most one GitHub-renderable view (call tree or control-flow `diff`; never HTML).
- `## Implementation Decisions` — `fix_shape_summary` + module list, plus each Phase 3.1 `resolved_judgment_calls` decided rule. No code, no file paths (the evidence `file:line` lives in the `decisions.md` anchor).
- `## Invariants Preserved` — explicit list (e.g. "public API stable", "existing green tests stay green", "no schema change").
- `## Conventions` — new rules introduced to prevent recurrence, or `None — slice-local decisions only.`
- `## Out of Scope` — adjacent defects observed but deferred.
- `## Testing Decisions` — regression test placement and what it pins.

Front-matter:

```
<!-- stenswf:v1
type: bug-brief
class: bug-brief
prd_base_sha: <PRD_BASE>
# affects_prd: <N>      # only if Phase 3 identified a feature PRD whose scope contains this defect
-->
```

### 5.4 Create the bug-brief issue

Issue creates and comments from here on are
[effects](../../references/coordination.md#intake):

```bash
RUN=<run ID, empty when uncoordinated>
BB_TITLE="bug-brief: <one-line summary derived from the original title>"
BB_URL=$(bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_create "triage-$ARGUMENTS-brief" "$BB_TITLE" \
  /tmp/triage-$ARGUMENTS-brief.md)
BB_NUM=$(basename "$BB_URL")
echo "triage: bug-brief = #$BB_NUM"
```

If the issue cannot be created (auth, network), abort *before* writing
any local state. Print the body for manual creation.

### 5.5 Seed local state for the bug-brief

Mirrors `prd-from-grill-me` step 5 verbatim, with `kind: "bug-brief"`.

```bash
BB_NUM=<bug-brief number>
mkdir -p ".stenswf/$BB_NUM"
bash "{plugin}/scripts/forge.sh" issue_get body "$BB_NUM" > ".stenswf/$BB_NUM/concept.md"
CONCEPT_SHA=$(sha256sum ".stenswf/$BB_NUM/concept.md" | cut -d' ' -f1)
source "{plugin}/scripts/extractors.sh"
PRD_BASE=$(get_fm prd_base_sha ".stenswf/$BB_NUM/concept.md")   # 5.1's, in the front-matter
CLAUDE_SHA=$(git log -1 --format=%H -- CLAUDE.md AGENTS.md 2>/dev/null | head -1)
cat > ".stenswf/$BB_NUM/manifest.json" <<EOF
{
  "issue": $BB_NUM,
  "kind": "bug-brief",
  "base_sha": "$PRD_BASE",
  "concept_sha256": "$CONCEPT_SHA",
  "claude_md_sha": "$CLAUDE_SHA",
  "plan_created_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "slices": [],
  "review_step": {"status": "pending", "sha": null},
  "bug_ref": $ARGUMENTS
}
EOF

cat > ".stenswf/$BB_NUM/decisions.md" <<EOF
# Decisions — #$BB_NUM

<!-- Seeded by triage-issue. Schema: plugins/stenswf/README.md#decision-anchor-contract -->
EOF
```

**Seed anchor entries** per
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md):

- One `arch` entry: the confirmed root cause (Phase 3) — title summary,
  rationale = origin/symptom citation.
- One `decision` entry per item in `## Conventions` of the bug-brief
  (skip if `None — slice-local decisions only.`).
- One `decision` entry per Phase 3.1 `resolved_judgment_calls` item —
  resolution as title, its evidence `file:line` as rationale.

Use the canonical append snippet from the Decision Anchor Contract.

### 5.6 Create slice(s)

#### Single-slice path (`C-1`)

Slice front-matter (use [../../references/issue-template.md](../../references/issue-template.md)):

```
<!-- stenswf:v1
type: slice — AFK
lite_eligible: <true|false>
conventions_source: bug-brief#<BB_NUM>
prd_ref: <BB_NUM>
bug_ref: <ARGUMENTS>
# disqualifier: ...      # required when lite_eligible: false
-->
```

`type` selection:

- `slice — HITL` if Phase 3.1 grounding left ≥1 `open_judgment_calls`,
  **or** if Phase 4 had a `user_override` for forced-CONVERT.
- `slice — AFK` otherwise.

`lite_eligible` follows the existing envelope from
`prd-to-issues` step 4: neither `files>15` nor `cross-module`
([definitions](../../references/front-matter-schema.md#blast-radius-disqualifiers)),
no schema migration, no unresolved arch decisions. `files>15` reads `affected_source`
from Phase 3, never the capped path list.

**HITL does not route to lite on its own.** When
`type == "slice — HITL"`, force `lite_eligible: false`. The
`disqualifier` keeps its envelope meaning — it names the *envelope*
blocker, and `hitl-cat3` means "HITL is the only one":

- envelope blocker present (`files>15`, `cross-module`,
  `schema-migration`, `arch-unknown`) → emit **that**. The HITL blocker
  is already carried by `type`; overwriting the envelope blocker with
  `hitl-cat3` would hide it, and a slice that is both HITL *and*
  over-envelope must show both.
- no envelope blocker → emit `disqualifier: hitl-cat3`.

**HITL slices only — emit `## Open judgment calls` (required).** One
entry per surviving call, from Phase 3.1's `open_judgment_calls`
(resolved calls went into the bug-brief and do not appear here). On an
AFK slice this section is omitted:

```markdown
## Open judgment calls

- **<what must be decided, one sentence>** — <why it needs a human>
```

This section is the sole input to the HITL escape hatch
([../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md)),
which an **attended** `plan-light` / `ship-light` run uses to interview
the user and clear the HITL blocker. Omitting it strands the slice on
the heavy path; a vague entry costs the user a round of questions.

Build the slice body in `/tmp/triage-$ARGUMENTS-slice.md` (mirror
Phase 5.3's bug-brief body construction). Use
[../../references/issue-template.md](../../references/issue-template.md)
as the section skeleton.

Body sections:

- `## Parent PRD` — `#<BB_NUM>` (yes, the bug-brief; the heading name
  remains "Parent PRD" for compatibility with existing extractors).
- `## What to build` — restoration of the broken behavior described in
  the bug-brief, with reference to its Implementation Decisions.
- `## Conventions (from PRD)` — verbatim copy of the bug-brief's
  `## Conventions` (contents only).
- `## Acceptance criteria` — derived from `## Invariants Preserved`
  (one `(structural)` checkbox each: "invariant X holds") plus one
  or more `(behavior)` regression-test ACs that pin the original
  bug. Every AC MUST carry a `(behavior)` or `(structural)` tag as
  its first parenthesised token, per
  [../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).
  Untagged ACs are a hard error — log `contract_violation` and
  refuse to create the slice.
- `## User stories addressed` — `Restoration: <one-line>`.
- `## Files (hint)` — Phase 3's `affected_files` (≤15).
- `## Invariants preserved` — verbatim from the bug-brief.

Create:

```bash
RUN=<run ID, empty when uncoordinated>
SLICE_URL=$(bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_create "triage-$ARGUMENTS-slice" "<slice title derived from bug>" \
  /tmp/triage-$ARGUMENTS-slice.md)
SLICE_NUM=$(basename "$SLICE_URL")
echo "triage: slice = #$SLICE_NUM"
```

Update the bug-brief manifest with the slice number:

```bash
BB_NUM=<bug-brief number> SLICE_NUM=<slice number>
jq --argjson s "$SLICE_NUM" \
  '.slices = ((.slices // []) + [$s] | unique)' \
  ".stenswf/$BB_NUM/manifest.json" > /tmp/bb-manifest.json \
  && mv /tmp/bb-manifest.json ".stenswf/$BB_NUM/manifest.json"
```

#### Fan-out path (`C-N`)

Do **not** create slices directly. Instead:

1. Update the bug-brief manifest as ready for slicing.
2. Briefly explain what the new bug brief covers and why the proposed
   parts can be tested independently. Ask in the same message:

   > Bug-brief #<BB_NUM> is ready. Start splitting it into tickets now?
   >
   > - [N]o, review the bug brief first (Recommended). The report stays
   >   open.
   > - [y]es, draft the split now with `/stenswf:prd-to-issues <BB_NUM>`.
   >   Once you approve it, I'll create the tickets and close the report.
   >
   > Default: N

3. **HARD STOP.** On `y` → invoke `prd-to-issues` starting at its
   **Step 3 (HITL triage)**, with bug-brief-mode active (the parent's
   `class: bug-brief` triggers default-1-slice behavior, see
   [../../skills/prd-to-issues/SKILL.md](../prd-to-issues/SKILL.md)).
   Any other message → exit; original issue stays untouched and open (a
   later `prd-to-issues` run closes it after creating the tickets).

   **[Coordinated](../../references/coordination.md):** skip the prompt, run `run_close "$RUN"` and end with `NEXT_STEP: /stenswf:prd-to-issues <BB_NUM>`.

### 5.7 Cross-link (`C-1` only)

The fan-out path (`C-N`) does **not** reach 5.7 or 5.8 — Phase 5.6's
HARD STOP delegates cross-linking and original-closure to
`prd-to-issues` once real slice numbers exist. The snippets below
reference `$SLICE_NUM`, which is only set on the single-slice path.

```bash
RUN=<run ID, empty when uncoordinated>
BB_NUM=<bug-brief number> SLICE_NUM=<slice number>
printf 'Slice: #%s. Original bug report: #%s.\n' "$SLICE_NUM" "$ARGUMENTS" > /tmp/triage-$ARGUMENTS-xl-bb.md
printf 'Bug-brief: #%s. Original bug report: #%s.\n' "$BB_NUM" "$ARGUMENTS" > /tmp/triage-$ARGUMENTS-xl-slice.md
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "triage-$ARGUMENTS-xl-bb" "$BB_NUM" /tmp/triage-$ARGUMENTS-xl-bb.md >/dev/null
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "triage-$ARGUMENTS-xl-slice" "$SLICE_NUM" /tmp/triage-$ARGUMENTS-xl-slice.md >/dev/null
```

### 5.8 Close the original (`C-1` only, LAST)

Only after both derived artifacts exist:

```bash
RUN=<run ID, empty when uncoordinated>
BB_NUM=<bug-brief number> SLICE_NUM=<slice number>
printf '%s\n' "Triaged → bug-brief #$BB_NUM, slice #$SLICE_NUM.
The original report is preserved here as the durable intake record.
Status updates will appear on the slice." > /tmp/triage-$ARGUMENTS-closed.md
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_comment "triage-$ARGUMENTS-closed" "$ARGUMENTS" /tmp/triage-$ARGUMENTS-closed.md >/dev/null \
  && bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" issue_close "$ARGUMENTS" completed >/dev/null
```

---

## Phase 6 — Soft handover

For `C-1` only (fan-out path handed off in Phase 5.6 already):

```
I closed report #<ARGUMENTS> about <reported problem> and created
bug brief #<BB_NUM> and implementation ticket #<SLICE_NUM> for <proposed fix>.

Start planning the fix now?
  [N]o, review first (Recommended). Check the scope before planning starts.
  [y]es, reuse this investigation to plan the tasks and tests. The code
        stays unchanged. I may post planning decisions on the ticket.

Default: N
```

**HARD STOP.** Do not invoke any planner. Do not dispatch a subagent.
Do not read further files. End the turn now and wait for the user's
literal next message.

**[Coordinated](../../references/coordination.md):** skip the prompt, run `run_close "$RUN"` and end with
`NEXT_STEP: /stenswf:plan-light <SLICE_NUM>`, or `NEXT_STEP: /stenswf:plan <SLICE_NUM>` when the slice is not lite-eligible.

**On the next user message:**

- `y`, `yes`, `proceed`, `go` (case-insensitive, trimmed) → invoke
  `plan-light <SLICE_NUM>` if `lite_eligible: true`, else `plan
  <SLICE_NUM>`. Treat the slice's preflight as the entry point.
- Any other message → end. Do not plan.

---

## Pre-finalize reflection (before Phase 4 user prompt)

Per
[../../references/reasoning-effects.md](../../references/reasoning-effects.md)
(*pre-finalize-reflection*):

> Before presenting the triage panel, pause and step back:
>
> - Did Phase 2's `repro_status` actually rule out a duplicate I missed
>   (e.g. same symptom, different root cause)?
> - Is every surviving open call genuinely heavy per
>   `decision-escalation.md`, and did each resolved call cite its
>   evidence?
> - Does `affected_source` put the slice over `files>15`, which forces
>   `lite_eligible: false`? A high `affected_total` alone does not.
> - Have I conflated symptom with root cause? (Look for "X happens
>   because Y is unhandled" — if `Y` is itself unexplained, the root
>   cause is incomplete.)
>
> If any answer changes the panel, revise before presenting.

Print this required
[evidence line](../../references/reasoning-effects.md#evidence-line)
directly above the Phase 4.1 panel, outside its fence:
`Reflection triage: missed duplicates <n>; open calls not heavy <n>; uncited resolutions <n>; source files over 15 <yes|no>; symptom as root cause <n>`.
For example:
`Reflection triage: missed duplicates 0; open calls not heavy 1 (config default); uncited resolutions 0; source files over 15 no; symptom as root cause 0`.

---

## Feedback

Log workflow friction per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=triage-issue`.

Categories used by this skill:

- `contract_violation` — already-triaged issue retriaged (Phase 0.3).
- `missing_artifact` — bug body lacks expected/actual/repro (surfaces
  in Phase 4's needs-info comment).
- `tool_failure` — GitHub unreachable, base-SHA unresolvable, issue create
  failed.
- `user_override` — forced CONVERT despite `repro_status:
  cannot-locate`; class disagreement at Phase 0.4.
- `ambiguous_instruction` — Phase 3 root-cause came back without a
  cited origin or symptom site.

Boundary ping at exit (per feedback-session.md).

---

## Out of scope (this skill)

- Quick-fix lane — explicitly excluded (every accepted bug becomes a
  slice).
- Auto-`wontfix` — never decided by the agent. If the agent suspects
  "valid but shouldn't fix", it routes back to the user as a question.
- Severity / priority routing — not modeled. All accepted bugs go
  through identical pipeline.
- Mutating the original issue body — the original stays as the
  intake record.
- Invoking `grill-me` or `prd-from-grill-me` — escalation is a
  recommendation, not a chained call.
- Refactor *requests* — handled by `prd-from-grill-me` Phase 0
  (issue-intake mode), not here.
