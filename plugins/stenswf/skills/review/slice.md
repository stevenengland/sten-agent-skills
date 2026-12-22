# Slice-mode — per-slice change review

**Ceremony invariant (TDD-as-lens).** This mode MUST NOT (a)
instruct skipping tests for ACs annotated `(behavior)`, (b) remove
`tdd` from any SKILLS TO LOAD list, (c) accept `manual check` or
"rely on existing suite" as completion evidence for a `(behavior)`
AC, unless an explicitly approved verification decision records
what was verified, how, and what uncertainty remains, or (d) emit
guidance that contradicts `tdd/SKILL.md`. Detection
of behavior change is the gate; loading `tdd` is the lens; whether
to write a test follows from the AC tag, not from this skill. See
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md).

Review staged changes against issue number $ARGUMENTS.

**Hard constraint — plan-only.** Read-only against the codebase and
plan artifacts. Permitted writes are limited to `.stenswf/$ARGUMENTS/review/`
(proof files under `review/proofs/` included), the disposable proof copy,
`/tmp/`, the `.stenswf/_feedback/` log, and the drift-continue append
to `.stenswf/$ARGUMENTS/decisions.md` documented in the parent
[SKILL.md](SKILL.md). No `git add`, no `git commit`, no
`gh issue comment`, no edits to source/test files, no edits to plan
fragments outside `review/`. Undocumented decisions surface as
findings.

## Step 0 — Synthesize conventions if missing (lite-path support)

If `.stenswf/$ARGUMENTS/conventions.md` is absent (common on the lite
path where `plan`/`plan-light` didn't run or was skipped), synthesize
`.stenswf/$ARGUMENTS/review/conventions.synth.md` from available
sources before the five-perspective pass. Its header comment records the
sources. This is the lite path working as designed, so it logs no feedback
entry.

```bash
source "{plugin}/scripts/extractors.sh"
D=".stenswf/$ARGUMENTS"
mkdir -p "$D/review"

if [ -s "$D/conventions.md" ]; then
  CONV_FILE="$D/conventions.md"
else
  # Always regenerate .synth from current PRD; prefer real file when present.
  PRD_REF=$(get_fm prd_ref /tmp/slice-$ARGUMENTS.md)
  SYNTH="$D/review/conventions.synth.md"

  {
    printf '<!-- synthesized by review/slice. Sources: '
    [ -n "$PRD_REF" ] && printf 'PRD#%s, ' "$PRD_REF"
    printf 'slice body -->\n\n'

    # 1) From issue body's `## Conventions (from PRD)` section.
    extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS.md

    # 2) If PRD_REF is set and resolves, append current PRD `## Conventions`.
    if [ -n "$PRD_REF" ]; then
      gh issue view "$PRD_REF" --json body -q .body > /tmp/prd-$PRD_REF.md 2>/dev/null \
        && extract_section 'Conventions' /tmp/prd-$PRD_REF.md
    fi
  } > "$SYNTH"
  [ -n "$PRD_REF" ] && get_comments "$PRD_REF"   # lite path's only PRD comment read

  CONV_FILE="$SYNTH"
fi
echo "CONV_FILE=$CONV_FILE"
```

Downstream passes read `$CONV_FILE` — transparent to both real and
synthesized conventions.

## Step 1 — Change Review (inline five-perspective critique)

Inputs (read ranged, not full):

- Diff (staged, or `DIFF_RANGE` when `review-loop` sets it): `git diff ${DIFF_RANGE:---staged} > /tmp/review-$ARGUMENTS-staged.patch`.
- Issue body: `/tmp/slice-$ARGUMENTS.md`.
- `$CONV_FILE` (real or synthesized).
- `.stenswf/$ARGUMENTS/acceptance-criteria.md` if present.
- `.stenswf/$ARGUMENTS/decisions.md` — active entries only
  (`grep -E '^### D[0-9]+ '`). Superseded (`### ~~D<n>~~`) ignored.
  Absence is a context note, not a finding.
- `.stenswf/$ARGUMENTS/lite-notes.md` if present (lite-path assumptions
  from `plan-light` / `ship-light`). Treated as **soft constraints**:
  a staged change that contradicts a listed assumption is a context
  note, not a finding, unless it also contradicts `decisions.md` or an
  AC (then normal severity rules apply). Absence is a context note.
- `.stenswf/$ARGUMENTS/file-structure.md` if present (architectural context).

### Define success

Write one sentence to `/tmp/review-$ARGUMENTS-findings.md`:

> This slice succeeds if [outcome, derived from ACs].

### Architect gate (rule-based)

Reads the same diff as Step 1: staged, or the `DIFF_RANGE` commit range `review-loop` sets.

```bash
DIFF_RANGE=<the range review-loop gives, empty otherwise>
NAMES=$(git diff --name-only ${DIFF_RANGE:---staged})
NEW_NAMES=$(git diff --name-status ${DIFF_RANGE:---staged} | awk '$1=="A"{print $2}')
FILE_COUNT=$(printf '%s\n' "$NAMES" | grep -c . || true)
TOP_DIRS=$(printf '%s\n' "$NAMES" | awk -F/ 'NF>1{print $1}' | sort -u | wc -l)
DEP_HIT=$(echo "$NAMES" | grep -E '(^|/)(package\.json|package-lock\.json|pnpm-lock\.yaml|yarn\.lock|go\.mod|go\.sum|requirements[^/]*\.txt|Pipfile(\.lock)?|pyproject\.toml|Cargo\.(toml|lock)|pom\.xml|build\.gradle(\.kts)?|Gemfile(\.lock)?|composer\.(json|lock)|mix\.exs|Podfile(\.lock)?)$' | head -1)
NEW_SRC=$(echo "$NEW_NAMES" | grep -E '^(src|lib|pkg|cmd|internal|app|apps|packages|services)/' | head -1)

if [ "$FILE_COUNT" -ge 3 ] && [ "$TOP_DIRS" -ge 2 ]; then
  ARCH_GATE=on
elif [ -n "$NEW_SRC" ] || [ -n "$DEP_HIT" ]; then
  ARCH_GATE=on
else
  ARCH_GATE=off
fi
echo "Architect gate: $ARCH_GATE"
```

### Deepening trigger (rule-based)

Runs the deepening subagent (below) when the diff — staged, or the `DIFF_RANGE` commit range `review-loop` sets — changes any file outside docs, data files and test paths.

```bash
DIFF_RANGE=<the range review-loop gives, empty otherwise>
DEEPEN_HIT=$(git diff --name-only ${DIFF_RANGE:---staged} | awk '
  /\.(md|markdown|json|yaml|yml|toml|lock|txt)$/ { next }
  /(^|\/)(tests?|spec|__tests__)\// || /(^|\/)test_[^\/]*$/ || /(_test|\.test|\.spec)\.[^\/]+$/ { next }
  { print; exit }')
echo "Deepening trigger: $([ -n "$DEEPEN_HIT" ] && echo on || echo off)"
```

### Security trigger (rule-based)

Runs the security subagent (below) when the whole change — staged, or in `review-loop` the whole PR, `PR_RANGE`, even on a delta pass — changes any file outside docs and test paths. Unlike deepening, config, manifests and lockfiles count; `.txt` counts only as `requirements*.txt`. The block writes that diff for the subagent.

```bash
PR_RANGE=<the whole-PR range review-loop gives, empty otherwise>
SECURE_HIT=$(git diff --name-only ${PR_RANGE:---staged} | awk '
  /\.(md|markdown)$/ { next }
  /\.txt$/ && !/(^|\/)requirements[^\/]*\.txt$/ { next }
  /(^|\/)(tests?|spec|__tests__)\// || /(^|\/)test_[^\/]*$/ || /(_test|\.test|\.spec)\.[^\/]+$/ { next }
  { print; exit }')
SECURE_PATCH="/tmp/review-$ARGUMENTS-security.patch"
[ -z "$SECURE_HIT" ] || git diff ${PR_RANGE:---staged} > "$SECURE_PATCH"
echo "Security trigger: $([ -n "$SECURE_HIT" ] && echo "on SECURE_PATCH=$SECURE_PATCH" || echo off)"
```

### Five perspectives (axis-by-axis; do not collapse)

**Guard:** If a perspective has no significant findings, say so
explicitly. Do not invent issues.

**Ponytail-marker guard.** A `// ponytail:` comment marks a deliberate,
recorded simplification with its known ceiling and upgrade path. Do NOT
flag a `ponytail:`-marked shortcut as under-engineering, and do NOT
recommend re-adding the abstraction it removed — the marker is the
author's recorded decision (per
[../../references/ponytail-pass.md](../../references/ponytail-pass.md)).

**Perspective 1 — DevOps / SRE.** Deployment complexity, operability
(logging, observability, rollback, config), what breaks first in prod,
silent assumptions about external services.

**Perspective 2 — Peer Reviewer.** Logical contradictions, problem-vs-proxy,
E2E coverage of user-facing paths, edge cases, simpler approach ignored,
and **Plan / AC / decision deviation** — does staged diff match issue
body + `$CONV_FILE` + `acceptance-criteria.md` + active `decisions.md`?
Plan deviations tagged **High** by default. Decision-anchor contradictions:
`arch` → **High**, `decision` → **Medium** (→ **High** if `Refs:`
contains `AC#`). A `decisions.md` anchor carrying `status: parked` is an
unresolved heavy decision → **High / blocking**: surface it as a finding; the
slice is not done until it is resolved (per
[../../references/decision-escalation.md](../../references/decision-escalation.md)).
Superseded entries are not findings.

**Peer must produce an AC coverage matrix** — one row per AC, tagged
`covered | partially covered | not covered` with `file:line` citation.
`partially covered` auto-promotes to **High** or **Medium**.
`not covered` auto-promotes to **High**. If `acceptance-criteria.md`
absent or empty, skip the matrix (note absence as a context line).

**Perspective 3 — Security Engineer.** When the security subagent pass
below runs, one line: `Security: see the security pass.` Otherwise check the
reviewed diff zero-trust: input, callers and dependencies it newly trusts
without verifying, new trust boundaries, secrets, widened permissions. No
enterprise checklist padding.

**Perspective 4 — Software Architect.** *Only if `ARCH_GATE=on`.*
Structural fit, coupling, abstraction level, doc updates required.
Module-structure judgments — shallow modules, single-adapter seams, leaks across an interface — come from the deepening subagent pass below.

If `ARCH_GATE=off`: one line — `Architect: skipped (diff below structural threshold).`

**Perspective 5 — Test quality (capstone).** Did the slice introduce
tests that mock internal collaborators, assert on private state,
re-implement production logic in fixture form, or would break under
hypothetical refactor of code with no observable behavior change?
List each as a candidate for `apply` to rewrite to the public
interface or remove with justification, under the
[coverage invariant](../../references/behavior-change-signal.md#coverage-invariant).
Severity: implementation-coupled tests → **Medium** by default,
**High** when the AC they purportedly cover is `(behavior)`.

### Review rubric

Ask the [review rubric](../../references/review-proof.md#review-rubric) of
the diff; in `review-loop`, only when the loop's `DUE` lists `rubric`. Its findings are proven below like any other; a note goes under
`## Rubric note (not counted)`.

### Thermo subagent pass (aggressive maintainability)

Thermo runs at the end of the delivery unit. In `review-loop`, when `DUE`
lists `thermo`. Outside it, ask the same rule:

```bash
source "{plugin}/scripts/extractors.sh"
PRD_REF=$(get_fm prd_ref /tmp/slice-$ARGUMENTS.md)
WAITS=$(bash "{plugin}/scripts/delivery.sh" thermo_waits "$PRD_REF" no) \
  || { echo "cannot tell whether thermo waits; it runs" >&2; WAITS=no; }
echo "PRD_REF=$PRD_REF WAITS=$WAITS"   # yes: thermo waits for the capstone
```

`yes`: write this line in its place and go on to the deepening pass:

`Thermo: skipped (runs once in the capstone review of #<PRD_REF>).`

Otherwise, after the five perspectives, dispatch a **read-only** thermo subagent on the
staged diff per
[../../references/thermo-subagent.md](../../references/thermo-subagent.md),
with `DIFF_PATH=/tmp/review-$ARGUMENTS-staged.patch` and `<N>=$ARGUMENTS`,
starting at `strong/medium` per [subagent-tiers.md](../../references/subagent-tiers.md).
It is additive — it does not replace any perspective.

Parse the returned finding blocks and apply the merge/dedup rules from that
reference: dedup against the five-perspective findings (most overlap is with
Perspective 4 — Architect), then carry survivors into the `## Suggestions`
list below. Thermo `severity` maps 1:1 to `**Priority:**`. If
`THERMO_SUMMARY` is all-zero, add nothing and say so.

### Deepening subagent pass (codebase-design lens)

*Only if `DEEPEN_HIT` is set*, and in `review-loop` only when the loop's
`DUE` lists `deepening`. After the thermo pass, dispatch a **read-only** deepening subagent on the staged diff per
[../../references/deepening-subagent.md](../../references/deepening-subagent.md), with `DIFF_PATH=/tmp/review-$ARGUMENTS-staged.patch`, `<N>=$ARGUMENTS` and `<MODE>=slice`, starting at `strong/medium` per [subagent-tiers.md](../../references/subagent-tiers.md).
It judges module structure and replaces no perspective.

Parse the returned blocks and apply that reference's merge/dedup rules:
dedup across Architect, thermo and deepening findings (higher severity wins), carry survivors into the `## Suggestions` list below, and fold them into the `Summary:` counts.
Deepening `severity` carries over to `**Priority:**` unchanged. If `DEEPENING_SUMMARY` is all-zero, add no findings and say so.
List any `follow-up:` lines under `## Follow-ups (not counted)` in the output, never as suggestions.

If `DEEPEN_HIT` is empty: one line — `Deepening: skipped (no production code in diff).`

### Security subagent pass (zero trust)

*Only if `SECURE_HIT` is set*, and in `review-loop` only when the loop's
`DUE` lists `security`. After the deepening pass, dispatch a **read-only**
security subagent on the whole change per
[../../references/security-subagent.md](../../references/security-subagent.md),
with `DIFF_PATH=<the printed SECURE_PATCH>`, `<N>=$ARGUMENTS` and
`<MODE>=slice`, starting at `strong/medium` per
[subagent-tiers.md](../../references/subagent-tiers.md). Apply that
reference's merge rules: its candidates are proven below like any other, and
its `pre-existing:` lines go only into the closing message.

If `SECURE_HIT` is empty: one line — `Security: skipped (no code or config in the change).`

### Slow tests

Run the test files the slice added or changed once, in your throwaway copy, with the runner's durations shown. A test over 10 % of its effective timeout (a per-test override, else the file's default such as `jest.setTimeout`, else the runner config, else the runner default) is a **Medium** `maintainability` finding, proven per [review-proof.md](../../references/review-proof.md#what-the-proof-holds). No timeout: skip, with one line saying so. A slow test the slice did not touch is never a finding.

### Prove every finding

Before a candidate from any perspective or subagent enters `## Suggestions`,
give it a class and the proof
[../../references/review-proof.md](../../references/review-proof.md) asks for;
a security subagent candidate is proven here from its `reproduction:` line.
A claim about runtime needs an executed proof even when it quotes an AC; write
it to `.stenswf/$ARGUMENTS/review/proofs/S<n>.<ext>.txt`. A `not covered` row of
the matrix needs the paths you searched and the command you ran. No proof, or
a proof that runs without showing the gap → drop the candidate. Still blocked
by the environment after the
[ladder](../../references/review-proof.md#when-the-environment-blocks-a-proof)
→ `## Unverified (environment, not counted)`, never the suggestions.

### Severity guide

- **Critical** — data loss, security breach, or crash on happy path.
- **High** — incorrect behavior, runtime bug, or plan deviation.
- **Medium** — maintainability, clarity, coverage gap with real cost.
- **Low** — `docs` class only, proven per [its row](../../references/review-proof.md#what-the-proof-holds). Any other Low is dropped.

Critical enters as `high`, a security pass finding included. Thermo and
deepening findings are maintainability only (no Critical, no Low); they enter
as ordinary suggestions at their mapped Priority.

## Slice-mode Output

Single numbered list of suggestions. Per item:

1. **What:** what should change.
2. **Why:** why it improves the code.
3. **Class:** `behaviour` | `security` | `ops` | `spec` |
   `maintainability` | `docs`.
4. **Proof:** exactly one, per
   [review-proof.md](../../references/review-proof.md#what-the-proof-holds).
5. **Priority:** `high` | `medium` | `low` (`low` for `docs` only) — on
   its own line as `**Priority:** <level>`, like every field as
   `**<Field>:** <value>` (schema check below depends on this).

Include the AC coverage matrix (if produced) as its own section above
the suggestions. Close with: `Summary: N high | M medium | K low`.

**In `review-loop`** the PR threads are the record: each suggestion becomes
a thread per its Phase 1, and the file below, its freshness stamp, the
schema check and the closing message are skipped. `apply-loop` reads the
threads, never this file.

Write to `.stenswf/$ARGUMENTS/review/slice.md`:

```
# Review plan for issue <N>

## AC coverage matrix
<!-- omit entire section if acceptance-criteria.md was absent -->

## Suggestions
1. **What:** …
   **Why:** …
   **Class:** behaviour
   **Proof:** `.stenswf/<N>/review/proofs/S1.sh.txt` — `bash S1.sh` → `<observed output>`
   **Priority:** high

Summary: N high | M medium | K low

## Follow-ups (not counted)
<!-- omit when the deepening pass returned no follow-up lines -->
- follow-up: <module> — <friction> — /stenswf:improve-codebase-architecture <module>

## Unverified (environment, not counted)
<!-- omit when every proof ran -->
- Unverified (environment): <claim> — needs <X>

## Rubric note (not counted)
<!-- optional: at most one short note, with its evidence -->

<!-- reviewed-at: <HEAD-SHA> diff-sha256: <staged-diff-sha256> -->
```

**Freshness stamp.** Append the trailer comment at write time so
`apply` can detect a stale review when the working diff has moved
since:

```bash
OUT=".stenswf/$ARGUMENTS/review/slice.md"
HEAD_SHA=$(git rev-parse HEAD)
DIFF_SHA=$(git diff --staged | sha256sum | cut -d' ' -f1)
printf '\n<!-- reviewed-at: %s diff-sha256: %s -->\n' "$HEAD_SHA" "$DIFF_SHA" >> "$OUT"
```

### Schema validation (self-check)

```bash
OUT=".stenswf/$ARGUMENTS/review/slice.md"
grep -q '^## Suggestions' "$OUT" || { echo "schema: missing Suggestions"; exit 1; }
HIGH=$(grep -cE '\*\*Priority:\*\*[[:space:]]*high'    "$OUT" || true)
MED=$(grep -cE  '\*\*Priority:\*\*[[:space:]]*medium'  "$OUT" || true)
LOW=$(grep -cE  '\*\*Priority:\*\*[[:space:]]*low'     "$OUT" || true)
SUM=$(grep -oE 'Summary:[[:space:]]*[0-9]+[[:space:]]*high[[:space:]]*\|[[:space:]]*[0-9]+[[:space:]]*medium[[:space:]]*\|[[:space:]]*[0-9]+[[:space:]]*low' "$OUT")
[ -n "$SUM" ] || { echo "schema: missing Summary"; exit 1; }
SH=$(echo "$SUM" | grep -oE '[0-9]+[[:space:]]*high'   | grep -oE '[0-9]+')
SM=$(echo "$SUM" | grep -oE '[0-9]+[[:space:]]*medium' | grep -oE '[0-9]+')
SL=$(echo "$SUM" | grep -oE '[0-9]+[[:space:]]*low'    | grep -oE '[0-9]+')
[ "$HIGH" = "$SH" ] && [ "$MED" = "$SM" ] && [ "$LOW" = "$SL" ] \
  || { echo "schema: Summary counts mismatch (found H=$HIGH M=$MED L=$LOW vs summary H=$SH M=$SM L=$SL)"; exit 1; }
# Every suggestion carries a class and a proof; only docs may be low.
awk '
  /^## / { on = ($0 == "## Suggestions") }
  !on { next }
  /^[0-9]+\. \*\*What:\*\*/ { n++; c[n] = ""; p[n] = 0; e[n] = 0 }
  /\*\*Class:\*\*/ { c[n] = $0; sub(/.*\*\*Class:\*\*[[:space:]]*`?/, "", c[n]); sub(/[`[:space:]].*/, "", c[n]) }
  /\*\*Proof:\*\*/ { p[n]++; if ($0 !~ /\*\*Proof:\*\*[[:space:]]*[^[:space:]]/) e[n] = 1 }
  /\*\*Priority:\*\*[[:space:]]*low/ && c[n] != "docs" { print "schema: S" n " is low but not docs"; bad = 1 }
  END { for (i = 1; i <= n; i++) {
          if (c[i] !~ /^(behaviour|security|ops|spec|maintainability|docs)$/) { print "schema: S" i " has no valid Class"; bad = 1 }
          if (p[i] != 1) { print "schema: S" i " needs exactly one Proof, has " p[i]; bad = 1 }
          else if (e[i]) { print "schema: S" i " has a blank Proof"; bad = 1 } }
        exit bad }' "$OUT" || exit 1
```

If `acceptance-criteria.md` was present, also require `## AC coverage matrix`.

If `## Unverified (environment, not counted)` lists a claim, route it per
[Routing in `review`](../../references/review-proof.md#when-the-environment-blocks-a-proof)
before the closing message.

Tell the user:

> Slice review written to `.stenswf/$ARGUMENTS/review/slice.md`. Run
> `/stenswf:apply $ARGUMENTS` to walk suggestions interactively.

When claims remain unverified, add one line per claim after it, under
`Needs a human:`.

Emit the feedback-log boundary ping.
