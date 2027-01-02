---
name: ship-light
description: Implement a single well-scoped slice issue end-to-end in one session — branch, TDD, commit, PR, CI green.
disable-model-invocation: true
---

**Paths:** `{plugin}` is the folder that holds this plugin's `skills/`; write its absolute path in every command, quoted if it has spaces. Run commands from the repo root, never from inside the plugin ([paths](../../references/paths.md)).
**Issue:** write only the first word of `$ARGUMENTS`, without `#`, into paths and commands, also in linked files that do not re-bind it; the rest is flags or owner context.

REASONING STYLE: terse internal reasoning, no pre-summaries, no filler.
Commit messages, PR bodies, error quotes, and the CI hand-off comment
remain verbatim.

Implement issue $ARGUMENTS end-to-end in this single session. No
subagents, no plan comment, no XML extraction. The issue body IS the spec.

**Decisions.** On a **heavy** decision (per
[../../references/decision-escalation.md](../../references/decision-escalation.md))
ASK the user when available, PARK when run unattended
(`STENSWF_UNATTENDED`); **easy** decisions resolve in-line.

**Coordinated:** follow [coordination](../../references/coordination.md); a heavy decision is a
`DECISION_NEEDED` with the tier table's tier instead of ASK or PARK. Heartbeat as `shipper` (waits: the suite, the checks).

## Phase 0 — Preflight gate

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

Capture feedback-session baseline per
[../../references/feedback-session.md](../../references/feedback-session.md).
Apply context-hygiene per
[../../references/context-hygiene.md](../../references/context-hygiene.md).

Fetch and read front-matter via
[../../references/extractors.md](../../references/extractors.md)
(canonical source: `{plugin}/scripts/extractors.sh`). Each blocker must be
met, as in [plan-light](../plan-light/SKILL.md#phase-0--preflight);
otherwise end with
`BLOCKED: blocked by #<n> — re-run /stenswf:ship-light $ARGUMENTS once it is met`:

```bash
export STENSWF_SKILL=ship-light STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
bash "{plugin}/scripts/forge.sh" issue_get body $ARGUMENTS > /tmp/slice-$ARGUMENTS.md
get_comments $ARGUMENTS
TYPE=$(get_fm type /tmp/slice-$ARGUMENTS.md)
LITE=$(get_fm lite_eligible /tmp/slice-$ARGUMENTS.md)
DISQ=$(get_fm disqualifier /tmp/slice-$ARGUMENTS.md)
OVERRIDE=$(get_fm lite_override /tmp/slice-$ARGUMENTS.md)
HITL_OK=$(get_fm hitl_resolved /tmp/slice-$ARGUMENTS.md)
BLOCKED=$(get_fm blocked_by /tmp/slice-$ARGUMENTS.md)
parse_type   # normalises $TYPE, exports MODE + SLICE_TYPE
# Classify the HITL blocker once: not-hitl | open | cleared. Hard-errors on
# contradictory front-matter or a malformed attestation, having logged it.
HITL_STATE=$(hitl_status /tmp/slice-$ARGUMENTS.md) || {
  echo "aborting — invalid HITL front-matter; see log"; exit 1; }
printf 'TYPE=%s MODE=%s LITE=%s DISQ=%s OVERRIDE=%s HITL_OK=%s BLOCKED=%s HITL_STATE=%s\n' \
  "$TYPE" "$MODE" "$LITE" "$DISQ" "$OVERRIDE" "$HITL_OK" "$BLOCKED" "$HITL_STATE"
source "{plugin}/scripts/pr-threads.sh"
UNMET=$(blockers_unmet "$ARGUMENTS" $BLOCKED) || exit 1
echo "UNMET=$UNMET"
```

Abort to `/stenswf:plan` + `/stenswf:ship` (one-line reason to user,
nothing posted to issue) if any:

- Body lacks an `Acceptance criteria` section with ≥1 checkbox. Log `contract_violation`.
- `LITE == "false"`. Echo the disqualifier: `aborting — $DISQ`.
  Exception: `TYPE == "slice — spike"` ignores `arch-unknown`.
  Exception: `lite_override` is non-empty AND `DISQ` is `files>15` or
  `cross-module` — honor the override and continue. Log `user_override`
  with the reason as evidence:
  ```bash
  export STENSWF_SKILL=ship-light STENSWF_ISSUE=$ARGUMENTS
  source "{plugin}/scripts/extractors.sh"
  LITE=$(get_fm lite_eligible /tmp/slice-$ARGUMENTS.md)
  DISQ=$(get_fm disqualifier /tmp/slice-$ARGUMENTS.md)
  OVERRIDE=$(get_fm lite_override /tmp/slice-$ARGUMENTS.md)
  if [ "$LITE" = "false" ] && [ -n "$OVERRIDE" ]; then
    case "$DISQ" in
      files\>15|cross-module)
        bash "{plugin}/scripts/log-issue.sh" user_override \
          "lite_override honored on #$ARGUMENTS ($DISQ)" "$OVERRIDE"
        LITE=true
        ;;
    esac
  fi
  echo "LITE=$LITE"
  ```
  `lite_override` is NOT honored for `schema-migration` or
  `arch-unknown` — these signal work the lite path is structurally
  unfit to handle. `hitl-cat3` means HITL is the *only* blocker, so it
  is cleared by the HITL gate below, not by `lite_override`.
- Scope plausibly exceeds the Lite envelope (`files>15` or `cross-module`, as
  [defined in the schema](../../references/front-matter-schema.md#blast-radius-disqualifiers),
  schema migration, unresolved arch decision). When `lite_override`
  was honored above, the blast-radius sub-clauses (`files>15`,
  `cross-module`) are waived for this run; schema-migration and
  unresolved arch decision remain disqualifying.

**HITL gate (LAST — every abort clause above must have passed).**
Reaching here means HITL is the sole remaining blocker, the hatch's
precondition; running it earlier would write resolutions onto an issue
another blocker then routes heavy anyway. `hitl_status` classifies
`$HITL_STATE` again here, as in Phase 0 (contract in
[../../references/extractors.md](../../references/extractors.md); protocol in
[../../references/hitl-escape-hatch.md](../../references/hitl-escape-hatch.md)).

```bash
export STENSWF_SKILL=ship-light STENSWF_ISSUE=$ARGUMENTS
source "{plugin}/scripts/extractors.sh"
HITL_OK=$(get_fm hitl_resolved /tmp/slice-$ARGUMENTS.md)
HITL_STATE=$(hitl_status /tmp/slice-$ARGUMENTS.md) || exit 1   # already logged
case "$HITL_STATE" in
  not-hitl) : ;;                    # nothing to clear
  cleared)  bash "{plugin}/scripts/log-issue.sh" user_override \
              "hitl_resolved honored on #$ARGUMENTS" "$HITL_OK" ;;
  open)     : ;;                    # hatch (available) / abort (unattended), below
esac
# HITL_STATE never assigns LITE — that is the envelope result, decided above.
```

- `cleared` → continue. `## Resolved judgment calls` is spec, on equal
  footing with `## Conventions (from PRD)`, and binding for Phase 2.
- `open`, run **available** → run the hatch; on success re-fetch the body
  and continue, on its bail-out abort to `/stenswf:plan` + `/stenswf:ship`
  echoing its reason.
- `open`, run **unattended** → abort. Echo:
  `aborting — HITL slice unresolved and run is unattended; re-run attended to resolve, or route heavy`.

**[Coordinated](../../references/coordination.md):** `open` runs the hatch, whose calls go to the human.

When in doubt, proceed — the Phase 3 rubberduck will catch drift.

## Phase 0.5 — Plan-light detection (optional)

`lite_override` (Phase 0) waives **blast-radius** disqualifiers only;
behavior-change detection and `tdd`-loading are unaffected by the
override. Honoring the override does NOT skip AC-tag re-validation.

On a slice that was closed and reopened, first put its spent plan away
([Archive](../../references/pr-ci-merge.md#archive)); stop if that fails:

```bash
[ ! -e ".stenswf/$ARGUMENTS/spent" ] || bash "{plugin}/scripts/archive-closed.sh" "$ARGUMENTS"
```

If `plan-light` has been run, its pair of artifacts is on disk. Detect
and (if current) consume as advisory:

```bash
source "{plugin}/scripts/extractors.sh"
PLAN_MD=".stenswf/$ARGUMENTS/plan-light.md"
PLAN_JSON=".stenswf/$ARGUMENTS/plan-light.json"

if [ -s "$PLAN_MD" ] && [ -s "$PLAN_JSON" ]; then
  # The 4th section is empty on every slice the HITL escape hatch did not
  # touch, so pre-existing signatures are unchanged.
  CUR_SIG=$( { \
    extract_section 'What to build'            /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Acceptance criteria'      /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Resolved judgment calls'  /tmp/slice-$ARGUMENTS.md; \
  } | sha256sum | cut -d' ' -f1)
  PLAN_SIG=$(jq -r .source_signature "$PLAN_JSON")

  if [ "$CUR_SIG" = "$PLAN_SIG" ]; then
    echo "plan-light current; using as advisory guidance"
    # Capture the planner's behavior tag list for cross-check in Phase 2.
    PLAN_BEHAVIOR_ACS=$(jq -r '.behavior_change_acs[]?' "$PLAN_JSON" \
      | tr '\n' ' ' | sed 's/ *$//')
  else
    echo "plan-light stale; ignoring, proceeding from issue body"
    PLAN_BEHAVIOR_ACS=""
  fi
else
  PLAN_BEHAVIOR_ACS=""
fi
echo "PLAN_BEHAVIOR_ACS=$PLAN_BEHAVIOR_ACS"
```

**Precedence.** Issue body ACs are authoritative for "done."
`plan-light.md` is advisory only. If they disagree, issue body wins.
`PLAN_BEHAVIOR_ACS` (when set) is consumed by Phase 2 as a
planner-vs-shipper cross-check — divergence from the live issue body
fires `behavior_change_override`.

## Phase 1 — Setup

- Read `CLAUDE.md` (or `AGENTS.md`) once. **Honour throughout.**
- Extract the slice's `## Conventions (from PRD)`. When the slice
  front-matter sets `conventions_source: none`, skip the extraction
  and leave the conventions file empty:

  ```bash
  source "{plugin}/scripts/extractors.sh"
  CONV_SRC=$(get_fm conventions_source /tmp/slice-$ARGUMENTS.md)
  if [ "$CONV_SRC" = "none" ]; then
    : > /tmp/slice-$ARGUMENTS-conventions.md
  else
    extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md \
      > /tmp/slice-$ARGUMENTS-conventions.md
  fi
  wc -l /tmp/slice-$ARGUMENTS-conventions.md
  ```

  If content is `None — slice-local decisions only.`, no cross-cutting
  conventions — proceed normally.
- Archive the plan trees of issues closed since the last run, per
  [Archive](../../references/pr-ci-merge.md#archive):

  ```bash
  bash "{plugin}/scripts/archive-closed.sh"
  ```

- Not [coordinated](../../references/coordination.md): close the slices of this
  PRD whose PR has merged into its
  [feature branch](../../references/pr-ci-merge.md#feature-branch), which GitHub
  leaves open. It does nothing for a PRD without one; pass a `BLOCKED:` line on:

  ```bash
  bash "{plugin}/scripts/integration.sh" feature_reconcile "$ARGUMENTS"
  ```

- Load exactly: `tdd`, `clean-code`, `lint-escape`.
- Branch off default (portable across branch names), or off the PRD's feature
  branch when it has one: `TARGET`, the branch the slice's PR goes into:

  ```bash
  set -euo pipefail
  ORIG_HEAD=$(git rev-parse HEAD)              # pre-checkout HEAD (informational)
  DEFAULT=$(bash "{plugin}/scripts/forge.sh" default_branch)
  [ -n "$DEFAULT" ] || { echo "BLOCKED: could not resolve default branch"; exit 1; }
  TARGET=$(bash "{plugin}/scripts/feature.sh" slice_base "$ARGUMENTS") || {
    echo "BLOCKED: cannot tell which branch #$ARGUMENTS ships into"; exit 1; }
  git fetch origin "$TARGET"
  SLUG=$(bash "{plugin}/scripts/forge.sh" issue_get title $ARGUMENTS | bash "{plugin}/scripts/branch-slug.sh")
  BR="impl/$ARGUMENTS-$SLUG"
  git checkout -b "$BR" "origin/$TARGET" || {
    echo "BLOCKED: branch creation failed (likely stale $BR from prior run; delete it or check it out manually, then re-run)"
    exit 1
  }
  BASE_SHA=$(git rev-parse HEAD)               # branch base — used for scope-drift diff in Phase 3
  echo "TARGET=$TARGET BR=$BR BASE_SHA=$BASE_SHA ORIG_HEAD=$ORIG_HEAD"
  ```

  With `prScope=prd`, establish the branch per
  [PRD scope](../../references/pr-ci-merge.md#prd-scope) in place of the
  `git checkout -b` above, then set `BASE_SHA` the same way.

## Phase 1 exit gate — HARD INVARIANT

Before any Phase 2 work (no test, no code, no commit) the following
MUST hold:

```bash
source "{plugin}/scripts/pr-threads.sh"
TARGET=$(slice_base "$ARGUMENTS") && git fetch -q origin "$TARGET" || {
  echo "BLOCKED: cannot fetch the branch #$ARGUMENTS ships into"; exit 1; }
T=$(prd_scope "$ARGUMENTS") || exit 1
BR=<the branch Phase 1 checked out>
CUR=$(git branch --show-current)
UP="origin/$TARGET"   # PRD scope: earlier slices already on origin/$BR are not "ahead"
[ -z "${T:-}" ] || ! git rev-parse -q --verify "origin/$BR" >/dev/null || UP="origin/$BR"
AHEAD=$(git rev-list HEAD ^"$UP" --count)
[ "$CUR" = "$BR" ] && [ "$AHEAD" = "0" ] || {
  echo "If commits are local-only, recover with:"
  echo "  git branch $BR && git reset --hard $UP && git checkout $BR"
  echo "BLOCKED: phase 1 gate failed (on=$CUR, ahead=$AHEAD) — recover with the command above"
  exit 1
}
```

Do NOT "fix" a violation by retroactively branching off a dirty HEAD.
Abort.

## Phase 2 — TDD per acceptance criterion

**AC-tag re-validation.** Use `extract_acs` from
[../../references/extractors.md](../../references/extractors.md) to
parse `/tmp/slice-$ARGUMENTS.md` into `AC<n>\t<tag>\t<text>`
records. The extractor itself hard-errors and logs
`contract_violation` on any untagged AC — abort with
`BLOCKED: untagged AC — re-run prd-to-issues / triage-issue`
in that case. Re-evaluate every parsed tag against the classifier
in
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md#heuristic-ladder).
Disagreement with the issue body → re-tag for this run before any
edit for that AC, and log `behavior_change_override` with
`<ac> <old>→<new> <reason>` as evidence.

**Planner-vs-shipper cross-check (when plan-light is current).** If
`PLAN_BEHAVIOR_ACS` was populated in Phase 0.5, compare it
set-equal against the live `BEHAVIOR_ACS` from `extract_acs`. Any
AC present in one set and absent from the other fires a
`behavior_change_override` log entry with `<ac> <old>→<new>
plan-light vs issue body divergence` as evidence. Live `BEHAVIOR_ACS`
wins (ship is authoritative). When `plan-light` was not current or
absent, this cross-check is skipped.

Per-AC gate based on the tag:

- **`(behavior)` AC** — failing test → minimal code → green →
  refactor (`clean-code`) → commit. Done only per
  [Behavioral completion](../../references/behavior-change-signal.md#behavioral-completion).
- **`(structural)` AC** — skip RED. Meet
  [Structural completion](../../references/behavior-change-signal.md#structural-completion).
  Commit.

**ACs that share one implementation.** When one piece of code meets
several `(behavior)` ACs (a current plan-light task groups them, or the
code shows it), take them as one step: write each AC's failing test and
see each fail for its own reason, then one minimal implementation, one
commit. Otherwise one step per AC. Grouping moves only the commit
boundary; each AC still needs its own completion evidence.

Every per-AC commit passes the
[before-commit checkpoint](../../references/behavior-change-signal.md#verification-checkpoints).
For each AC, or group, in order, follow the gate above. Names, shapes, layouts
match `## Conventions (from PRD)` verbatim — on conflict, stop and
hand off to `/stenswf:plan` + `/stenswf:ship`. Log
`contract_violation` if the conflict was discovered late.

Conventional Commits (full spec at
[../../references/conventional-commits.md](../../references/conventional-commits.md)):

```bash
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
git commit -m "<type>(<scope>): <imperative subject>" \
           -m "$(printf 'Refs: #%s\n%s' "$ARGUMENTS" "$DEC")"
```

`type`: `feat|fix|refactor|perf|docs|test|chore|build|ci`. Subject
lower-case, no period, ≤72 chars. Apply `lint-escape` if blocked. No squash;
amend only a commit not yet pushed
([rule](../../references/conventional-commits.md#why-no-squashing)). A commit
that removes or replaces a test carries its one-line justification
([coverage invariant](../../references/behavior-change-signal.md#coverage-invariant))
as an extra `-m "<justification>"` between the subject and the `Refs:`
paragraph.

`$DEC` carries the decisions this branch has not recorded yet — the first
commit takes the whole `plan-light` backlog, later ones only what was added
since. Empty when there is nothing new, which leaves a bare `Refs:` line.
`.stenswf/` is gitignored; this is what puts the reasoning in the repo.

**Local-ID hygiene.** Never write `AC<n>` into source, comments, test
names, or commit subjects — describe the behavior in plain language. See
[../../references/local-id-hygiene.md](../../references/local-id-hygiene.md).

**Ambiguity handling (easy decide, heavy ASK/PARK).** Two materially
different implementations, no codebase tiebreaker → **heavy decision** per
[../../references/decision-escalation.md](../../references/decision-escalation.md):
ASK (alternatives + recommendation) when available; PARK (`PARKED: <decision>`
as FINAL line) when unattended. Reserve `ROUTE_HEAVY` for a genuine full
re-plan. Log `ambiguous_instruction`. Minor implementation choices (naming
within conventions, local helpers, test shape) are easy — record in PR body's
`## Notable assumptions` and proceed.
**[Coordinated](../../references/coordination.md):** `Kind: decision`, the tier table's tier.

`## Notable assumptions` is NOT the decision anchor — the anchor
captures rejected alternatives.

## Phase 3 — Pre-push rubberduck

Same session, no subagent. Orthogonal to `clean-code`:

- **AC → evidence mapping.** Each `(behavior)` AC meets
  [Behavioral completion](../../references/behavior-change-signal.md#behavioral-completion);
  a missing test without an approved decision → recover per
  [Missed-RED recovery](../../references/behavior-change-signal.md#missed-red-recovery).
  Each `(structural)` AC meets
  [Structural completion](../../references/behavior-change-signal.md#structural-completion).
  The
  [coverage invariant](../../references/behavior-change-signal.md#coverage-invariant)
  holds.
- **Convention drift.** Grep diff for new symbols; confirm every new
  module path, function name, class name, and field set matches
  `## Conventions (from PRD)` verbatim. Drift → fix or hand off.
- **Scope drift + ponytail (subtractive).** `git diff $BASE_SHA..HEAD`
  — anything not required by an AC → delete or justify in one sentence.
  In PRD scope `$BASE_SHA` is Phase 1's branch tip, before this slice's first
  commit; the delivery checkpoint still runs the full suite.
  Then run the subtractive ladder per
  [../../references/ponytail-pass.md](../../references/ponytail-pass.md).
  A contentious cut is a heavy decision: ASK when available, PARK when
  unattended — per
  [../../references/decision-escalation.md](../../references/decision-escalation.md).
  Broken tests feed the bad-test audit below. The reference owns the
  safe/contentious test and the never-override rule.
  **[Coordinated](../../references/coordination.md):** `Kind: decision`, the tier table's tier.
- **Bad-test audit.** Classify any test that broke during the
  rubberduck refactor per the
  [bad-test audit](../../references/behavior-change-signal.md#bad-test-audit-refactor-time-diagnostic).
  Implementation-coupled: rewrite to the public interface or delete,
  with a one-line justification appended to `lite-notes.md`'s
  `## Assumptions (ship-light)` section. **No green-by-deletion.**
- **Leftover smell.** Grep diff for
  `TODO|FIXME|print(|console\.log|debugger` and commented-out blocks.

**Self-critique commit.** After all of the above, stage and commit per
the
[before-commit checkpoint](../../references/behavior-change-signal.md#verification-checkpoints).
Phase 4's
[delivery checkpoint](../../references/pr-ci-merge.md#delivery-checkpoint)
then checks the whole candidate; its semantic backstop overrides the
per-AC gate. Commit only when something is staged:

```bash
git add <every intended path, new files included>
DEC=$(bash "{plugin}/scripts/publish-decisions.sh" trailer "$ARGUMENTS")
git commit -m "<type>(<scope>): <what the pass changed>" \
           -m "$(printf 'Refs: #%s\n%s' "$ARGUMENTS" "$DEC")"
```

`<type>` is what the pass changed: usually `refactor`, `docs` or `test` when
it touched only those.

If the rubberduck rejected a concrete alternative, append one
`decision` entry (source `ship-light`) to
`.stenswf/$ARGUMENTS/decisions.md` per
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md)
**before** committing — that ordering is what lets this commit carry the
rejection into the permanent record instead of the next one.

Non-decision "minor guesses" go in both the PR body's
`## Notable assumptions` AND `lite-notes.md`'s
`## Assumptions (ship-light)` section (create the file with an empty
`## Assumptions (plan-light)` heading if plan-light was not run):

```bash
LN=".stenswf/$ARGUMENTS/lite-notes.md"
if [ ! -f "$LN" ]; then
  mkdir -p "$(dirname "$LN")"
  printf '# Lite Notes — #%s\n\n## Assumptions (plan-light)\n\n## Assumptions (ship-light)\n' \
    "$ARGUMENTS" > "$LN"
fi
# append each guess as "- <one-sentence assumption>" under the ship-light section
```

## Phase 4 — Push and PR

The shared procedure below passes the delivery checkpoint before it
pushes: full suite and lint (or `lint-escape`-justified); name the files
its [clean-tree gate](../../references/pr-ci-merge.md#clean-tree-gate)
restored or moved in the final report.

**Drift anchor for direct path.** When `ship-light` was invoked
directly (no prior `plan-light` run), seed a minimal anchor so later
`/stenswf:review` and `/stenswf:apply` have a drift baseline. Reuses
the `plan-light.json` shape with `kind: "slice-shipped"`. Skip if a
`plan-light.json` is already present (the lite plan-ahead path):

```bash
source "{plugin}/scripts/extractors.sh"
ANCHOR=".stenswf/$ARGUMENTS/anchor.json"
PLAN_JSON=".stenswf/$ARGUMENTS/plan-light.json"
if [ ! -s "$PLAN_JSON" ] && [ ! -s "$ANCHOR" ]; then
  mkdir -p ".stenswf/$ARGUMENTS"
  SIG=$( { \
    extract_section 'What to build'            /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Acceptance criteria'      /tmp/slice-$ARGUMENTS.md; \
    extract_section 'Resolved judgment calls'  /tmp/slice-$ARGUMENTS.md; \
  } | sha256sum | cut -d' ' -f1)
  cat > "$ANCHOR" <<EOF
{
  "issue": $ARGUMENTS,
  "kind": "slice-shipped",
  "plan_created_at": "$(date -u +%FT%TZ)",
  "source_signature": "$SIG",
  "behavior_change_acs": []
}
EOF
fi
```

With an open [PRD-scope](../../references/pr-ci-merge.md#prd-scope) PR
(`.pr` set in `T`), follow its open-PR order instead of the body and
decision-block steps below.

**Build the PR body with `visual-pr`.** Write this run's evidence to
`.stenswf/$ARGUMENTS/pr-evidence.md` using [pr-body.md](pr-body.md),
within the [PR body budget](../../references/pr-ci-merge.md#pr-body-budget):
one line per finding, test or check, and nothing that repeats the diff.
Plain sentences, no brevity compression. A check you could not run (on a device, by
hand) is a
[pending check](../../references/behavior-change-signal.md#a-check-still-to-be-run):
record it, and add it with the commands there. Then Load `visual-pr` in body-only mode
with these inputs:

- issue context: `/tmp/slice-$ARGUMENTS.md`
- base ref: `origin/$TARGET`
- evidence: `.stenswf/$ARGUMENTS/pr-evidence.md`
- closing line: `Closes #$ARGUMENTS`; in
  [PRD scope](../../references/pr-ci-merge.md#prd-scope) one per `.closes[]`
- output: `.stenswf/$ARGUMENTS/pr-description.md`; with an open PRD-scope PR,
  the region only ([refreshed](../../references/pr-ci-merge.md#push-and-open-pr) after the push)

visual-pr writes the one-sentence **Why the change**, **Special things to
note** and the **Change outline** (the change actually delivered) inside
its marker region, appends your evidence byte for byte, and never touches
GitHub.

**Publish the decision anchor.** `.stenswf/` is gitignored, so the
anchor does not survive this working copy. Point `PR_BODY_FILE` at the
visual-pr output and append the rendered block **before** the PR is created,
so the PR carries the decisions from its first render
(`scripts/publish-decisions.sh`). In
[PRD scope](../../references/pr-ci-merge.md#prd-scope) (`T` set) nothing is
appended: a PRD-scope PR carries no decisions block.

```bash
PR_BODY_FILE=".stenswf/$ARGUMENTS/pr-description.md"
source "{plugin}/scripts/pr-threads.sh"
T=$(prd_scope "$ARGUMENTS") || exit 1
[ -n "$T" ] || bash "{plugin}/scripts/publish-decisions.sh" pr-body "$ARGUMENTS" >> "$PR_BODY_FILE"
```

The block is one line per decision this slice made; the PRD's decisions are
one count line. Phase 6 puts the full entries on the issue's decisions
comment. Empty anchor or `publishPrBody=false` → nothing appended. See
[../../references/decision-anchor-link.md](../../references/decision-anchor-link.md).

Then run the shared PR+CI procedure with `CI_MAX_CYCLES=2` and
`WAIT_FOR_MERGE=no`:
[../../references/pr-ci-merge.md](../../references/pr-ci-merge.md).

## Phase 5 — CI (via shared procedure)

Per [CI mode](../../references/pr-ci-merge.md#ci-mode); with `watch`,
wait for the checks (`pr_checks_wait`). Green, with each deferred CI-only check
confirmed per the [CI loop](../../references/pr-ci-merge.md#ci-loop) →
done. Red → up to 2 fix cycles there. On cap reached,
post `CI_BLOCKER (ship-light cap reached)` and log `tool_failure`.

`ship-light` does NOT wait for merge — user handles async.

## Phase 6 — Decision comment

```bash
RUN=<run ID, empty when uncoordinated>
bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
```

Upserts the issue's single decisions comment — creating it, or updating
the one `plan-light` already posted. Empty anchor → nothing posted.

Then run the [last-slice check](../../references/pr-ci-merge.md#last-slice-of-a-prd)
with `PARENT=$(get_fm prd_ref /tmp/slice-$ARGUMENTS.md)`.

Unlike `ship`, `ship-light` does not wait for merge, so its plan tree stays
until a later [archive sweep](../../references/pr-ci-merge.md#archive), and
without this a rejected alternative lives only in a gitignored file on one
machine. The PR body's one-line list (Phase 4) covers the review window;
the comment holds the full entries and outlives the branch. A PRD-scope PR
has no list, so there the comment is the only published copy.

## Out of scope (deliberate)

No plan comment, `<task>` blocks, XML/awk extraction. No subagent
dispatch (except optional Cycle-2 `/clear`). No content-review step or
multi-axis review (use `/stenswf:review $ARGUMENTS` separately). No
labels. No implementation-log table. No worktrees.

(Phase 1 exit gate is a workflow invariant, not a review gate — it
guards branch identity, not code quality.)

If the slice grows past the preflight envelope mid-flight: stop, hand
off to `/stenswf:plan` + `/stenswf:ship`. Do not silently re-plan.
Log `ambiguous_instruction`.

## Envelope form

Final line must be exactly one of:

```
PR_OPENED <pr-url>
CI_BLOCKER <pr-url> <sha>
PARKED: <one-sentence decision>
ROUTE_HEAVY: <one-sentence reason>
BLOCKED: blocked by #<n> — re-run once it is met
BLOCKED: <one-sentence reason>
```

A failing tool or environment ends `BLOCKED: <reason>`, never `ROUTE_HEAVY` ([NEXT_STEP](../../references/coordination.md#next_step)).

**[Coordinated](../../references/coordination.md):** after `PR_OPENED`, run
`run_close "$RUN"` and end with `NEXT_STEP: /stenswf:review-loop <pr-url>`;
after `CI_BLOCKER`, run `run_close "$RUN"` and end with it. `<sha>` is the
head whose checks spent the budget
([envelope](../../references/pr-ci-merge.md#envelope-when-dispatched-as-a-subagent)).

`PARKED` — a heavy decision was hit while unattended; the tension is in
a comment on the PR (or on the issue if no PR exists) and a pending `parked` anchor
in `decisions.md` (per
[../../references/decision-escalation.md](../../references/decision-escalation.md)).

`PR_OPENED` (not `MERGED`) — `ship-light` runs with `WAIT_FOR_MERGE=no`,
so "merged" would be a lie. `<pr-url>` is the canonical `$PR_URL`
captured and validated by [pr-ci-merge.md](../../references/pr-ci-merge.md);
never improvise a URL from a tool's stderr.

---

## Feedback

Log friction throughout per
[../../references/feedback-session.md](../../references/feedback-session.md)
with `STENSWF_SKILL=ship-light` and `STENSWF_ISSUE=$ARGUMENTS`.
