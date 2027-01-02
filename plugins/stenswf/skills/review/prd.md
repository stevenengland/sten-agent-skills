# PRD-mode — 5-axis capstone review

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

PRD-mode reviews an entire delivered PRD: the union of all merged
slices since the PRD was recorded. Strategic review, not per-file.
A bug brief whose `capstone_due` says `yes` is reviewed here too, as the
PRD ([bug-brief.md](bug-brief.md)).

## PR scope (review-loop)

In `review-loop`, PRD mode reviews one PR, read from its
[PR context](../../references/pr-conversation-loop.md#pr-context): the
`CTX` that review-loop's Phase 0 printed.
These rules replace Steps 0–3 and Axis 1's anchor loop; Axes 1–5 and the
findings otherwise run as written.

- **Diff.** The loop's delta, `$DIFF_RANGE`, never `prd_base_sha..HEAD`. No
  open-slice gate. Write it to a path no other run shares, which the thermo
  and deepening passes then read as the `DIFF_PATH` the block prints:

  ```bash
  PR=<PR number> DIFF_RANGE=<the loop delta>
  DIFF_PATH=$(mktemp "/tmp/prd-$ARGUMENTS-pr$PR-diff.XXXXXX")
  git diff "$DIFF_RANGE" > "$DIFF_PATH"
  echo "DIFF_PATH=$DIFF_PATH"
  ```
- **Context.** The parent PRD body (`/tmp/rl-prd-$PR.md`) and the delivered
  slices, for cross-slice coherence.
- **Out of scope.** A `not-in-pr` slice is marked "not in this PR" in the
  coverage matrix, which is not a finding. Abandoned slices leave the review.
- **Full-delivery gate.** Only when the PR closes the parent
  (`jq -e '.parent as $p | .in_scope | index($p)'`): each slice from
  `jq -r '.slices[] | select(.status == "not-in-pr") | .number'` is a
  **High** alignment finding. Null `.slices` (slices unknown) is itself a
  **High** finding, "slices unknown".
- **Reads.** Ranged reads are at the fetched PR head:
  `git show "$HEAD_SHA:<path>"`, never `$REVIEW_SHA`, which only the
  capstone sets.
- **Output.** The PR threads are the record: Step 5 writes no
  `prd-review.xml`, which neither loop reads.
- **Decisions.** Axis 1 reads the anchors of
  `jq -r '.slices[] | select(.status == "delivered" or .status == "proposed") | .number'`.
- **Specialists.** The thermo, deepening and security passes and the full
  rubric run only for the names in the loop's `DUE`: a PRD-scope PR gets all
  four once, the cleanup PR security alone, a PRD's
  [final PR](../../references/coordination-route.md#the-final-pr) security and
  the thermo its slice PRs deferred. The capstone's own rule below
  does not apply.
- **Security.** Run [slice.md's security trigger](slice.md#security-trigger-rule-based)
  with the loop's `PR_RANGE`; when it sets `SECURE_HIT` and `DUE` lists
  `security`, dispatch the pass per [Axis 5](#axis-5--ops-readiness).

## Step 0 — Strict gating

Refuse to run on a PRD with a
[feature branch](../../references/pr-ci-merge.md#feature-branch): its final PR's
review is the capstone, and the default branch holds none of its slices yet.

```bash
F=$(bash "{plugin}/scripts/feature.sh" feature_branch "$ARGUMENTS") || exit 1
[ -z "$F" ] || { echo "BLOCKED: #$ARGUMENTS ships into $F; /stenswf:coordinate $ARGUMENTS reviews it on its final PR"; exit 1; }
```

Refuse to run while any slice of this PRD is still open. Its slices are its
sub-issues and the slices its manifest lists, as the driver counts them
([delivery](../../references/coordination-route.md#delivery)):

```bash
OPEN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" open) || exit 1
[ -z "$OPEN" ] || { echo "slices still open: $(printf '#%s ' $OPEN)"; exit 1; }
```

If any are listed, stop:

> PRD-review blocked: slices still open (#A, #B, …). Ship them first.

[Coordinated](../../references/coordination.md), end
`BLOCKED: PRD-review blocked: slices still open (#A, #B, …)` instead.

Abandoned slices should be closed by hand, as not planned.

## Step 1 — Resolve the PRD base

Resolved exclusively from the PRD issue front-matter `prd_base_sha`, at the
top of Step 2's block, which stops when it is missing.

## Step 2 — Compute the delivered diff

The delivered code is what merged, not the checkout: pin `REVIEW_SHA` to a
freshly fetched `origin/<default>` and diff up to it. The local `HEAD` may
be the last slice's branch, which lacks the other merged slices.

```bash
source "{plugin}/scripts/extractors.sh"
PRD_BASE=$(get_fm prd_base_sha "/tmp/slice-$ARGUMENTS.md")
[ -n "$PRD_BASE" ] || { echo "PRD #$ARGUMENTS missing prd_base_sha in front-matter" >&2; exit 1; }
mkdir -p ".stenswf/$ARGUMENTS/review"
REVIEW_SHA=$(bash "{plugin}/scripts/base-ref.sh" integration_base --fetch) || exit 1
DIFF_PATH="/tmp/prd-$ARGUMENTS-diff.patch"
git diff "$PRD_BASE..$REVIEW_SHA" --stat > "/tmp/prd-$ARGUMENTS-stat.txt"
git diff "$PRD_BASE..$REVIEW_SHA"       > "$DIFF_PATH"
wc -l "$DIFF_PATH"
echo "PRD_BASE=$PRD_BASE REVIEW_SHA=$REVIEW_SHA DIFF_PATH=$DIFF_PATH"
```

Every read of the delivered code and every proof uses `$REVIEW_SHA`: proofs
run in the disposable copy at `REVIEWED_SHA=$REVIEW_SHA`
([review-proof](../../references/review-proof.md)), and ranged reads go
through `git show "$REVIEW_SHA:<path>"`.

**Soft warning** if diff > 50 files OR > 5000 added lines.

## Step 3 — Check for prior review (idempotent delta)

```bash
if [ -s ".stenswf/$ARGUMENTS/review/prd-review.xml" ]; then
  PRIOR_SHA=$(grep -oE 'reviewed-at="[0-9a-f]+' \
    ".stenswf/$ARGUMENTS/review/prd-review.xml" \
    | awk -F'"' '{print $2}' | head -1)
  echo "PRIOR_SHA=$PRIOR_SHA"
fi
```

If the prior review is at `$REVIEW_SHA`: tell the user and stop. Otherwise
write the delta diff `<prior-sha>..$REVIEW_SHA` to `$DIFF_PATH` and review
only the delta. Carry forward unresolved prior findings. Thermo reads the
whole delivered patch when it runs (Axis 3).

## Step 4 — Five-axis review (axis-by-axis)

Do NOT read slice-level plans, logs, or slice review comments. Capstone
reviews delivered code against PRD intent.

**Guard:** No findings on an axis → say so. Do not invent.

**Prove every finding.** Each finding carries a class and the proof
[../../references/review-proof.md](../../references/review-proof.md) asks
for, and only Critical, High and Medium are raised (Low for `docs` only). A
claim about runtime needs an executed proof even when it quotes an AC; write
it to `.stenswf/$ARGUMENTS/review/proofs/F<n>.<ext>.txt`. A `not covered` row of
the matrix needs the paths you searched and the command you ran. A candidate
without a proof is dropped. Still blocked by the environment after the
[ladder](../../references/review-proof.md#when-the-environment-blocks-a-proof)
→ an `<unverified>` element, never a finding.

**Exception — decision anchors.** Axis 1 aggregates active entries
from all slice anchors (live, else the newest archived):

```bash
for S in $(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" closed); do
  ANCHOR=$(bash "{plugin}/scripts/publish-decisions.sh" path "$S" decisions.md) \
    && grep -hE '^### D[0-9]+ ' "$ANCHOR"
done
```

Inputs: PRD body, `/tmp/prd-$ARGUMENTS-stat.txt`, `$DIFF_PATH` (read
ranged). Never `cat` the full patch.

### Axis 1 — Alignment

Delivered code matches PRD intent? User stories / ACs not reflected?
Code with no PRD basis?

**User-story / AC coverage matrix.** Row per PRD user story / AC:
`covered | partially covered | not covered` with `file:line`.
`not covered` → **High**. `partially covered` → **Medium**. Skip matrix
if PRD has no enumerated stories/ACs. For a bug brief, rows are its
restored expected behavior and each `## Invariants Preserved` item.

### Axis 2 — Scope

Scope-creep or scope-cuts?

### Axis 3 — Architectural coherence

Slices form a coherent architecture? Duplicated abstractions, mixed
paradigms, dead code?

**Thermo subagent pass.** In [PR scope](#pr-scope-review-loop), only when
the loop's `DUE` lists `thermo`. In the capstone, thermo runs once per
delivery: not when every delivered slice's PR ran it (`capstone_specialists`,
by evidence, never by count), nor on a re-review whose prior review is still
fresh for the delivered slices (`capstone_fresh`). An unreadable marker runs
it. Ask:

```bash
source "{plugin}/scripts/delivery.sh"
export STENSWF_SKILL=review STENSWF_ISSUE=$ARGUMENTS
PRD_BASE=<the PRD_BASE Step 2 printed> REVIEW_SHA=<the REVIEW_SHA Step 2 printed>
ST=$(delivery_state "$ARGUMENTS") || exit 1
PRS=$(jq -r '.slices[] | select(.member and .merged_by) | .merged_by.number' <<<"$ST")
THERMO=$(capstone_specialists $PRS)
[ "$THERMO" != thermo ] || ! capstone_fresh "$ARGUMENTS" ".stenswf/$ARGUMENTS/review/prd-review.xml" "$ST" 2>/dev/null || THERMO=prior
THERMO_DIFF="/tmp/prd-$ARGUMENTS-thermo.patch"
[ "$THERMO" != thermo ] || git diff "$PRD_BASE..$REVIEW_SHA" > "$THERMO_DIFF"
echo "THERMO=$THERMO THERMO_DIFF=$THERMO_DIFF"
```

- Empty: write `Thermo: skipped (every delivered slice's PR ran it).`
- `prior`: write `Thermo: skipped (the prior capstone review covers the same delivered slices).`
- `thermo`: dispatch a **read-only** thermo subagent on the whole delivered
  patch, even when the axes review a delta, per
  [../../references/thermo-subagent.md](../../references/thermo-subagent.md),
  with `DIFF_PATH=<the printed THERMO_DIFF>` and `<N>=$ARGUMENTS`, starting
  at `strong/medium` per [subagent-tiers.md](../../references/subagent-tiers.md).
  Dedup its findings against this axis's native findings per that
  reference; survivors are emitted into this axis's `<finding>` list at
  Step 5 (continuing the `F`-number sequence). Thermo is code-quality only
  — no `critical`, no `low`.

**Deepening subagent pass.** Only in [PR scope](#pr-scope-review-loop), when the loop's `DUE` lists `deepening`; the capstone runs none: slice PRs run it in their review loop. Dispatch a **read-only** deepening subagent on the diff per
[../../references/deepening-subagent.md](../../references/deepening-subagent.md), with `DIFF_PATH=<the printed DIFF_PATH>`, `<N>=$ARGUMENTS` and `<MODE>=prd`, starting at `strong/medium` per [subagent-tiers.md](../../references/subagent-tiers.md).
Dedup its findings against this axis's native and thermo findings per that reference; survivors are emitted into this axis's `<finding>` list at Step 5 (continuing the `F`-number sequence) with the severity the subagent assigned. Deepening contributes no `critical` and no `low`.

### Axis 4 — Test strategy

Coverage matches PRD risk surface? Critical stories without E2E? Gaps?
Implementation-coupled tests across the delivered slices (per
[../../references/behavior-change-signal.md](../../references/behavior-change-signal.md)
bad-test audit) — list as findings, under the
[coverage invariant](../../references/behavior-change-signal.md#coverage-invariant).
Time the test files the delivered diff added or changed per
[slice.md's slow tests](slice.md#slow-tests), as a `medium` `maintainability`
finding.

### Axis 5 — Ops readiness

Logging, observability, rollback, config, failure modes. Security, zero-trust:
input, callers and dependencies trusted without verifying, secrets, widened
permissions. When the security pass below runs, one line in place of that
check: `Security: see the security pass.`

**Security subagent pass.** Only in [PR scope](#pr-scope-review-loop), per
its **Security** rule; the capstone runs none. Dispatch a **read-only**
security subagent per
[../../references/security-subagent.md](../../references/security-subagent.md),
with `DIFF_PATH=<the printed SECURE_PATCH>`, `<N>=$ARGUMENTS` and
`<MODE>=prd`, starting at `strong/medium` per
[subagent-tiers.md](../../references/subagent-tiers.md), and apply its merge
rules.

### Review rubric

Only in [PR scope](#pr-scope-review-loop), in full when the loop's `DUE` lists
`rubric`, else by its delta-pass rule; the capstone skips it: slice PRs ask it in their review loop. Ask the
[review rubric](../../references/review-proof.md#review-rubric) of the diff. Its findings join the axis they bear on, proven like
any other; a note goes in `<rubric-note>`.

### Hunk-level reads

```bash
DIFF_PATH=<the DIFF_PATH Step 2 or the PR scope printed>
awk '/^diff --git .*<path>/{p=1} p{print} /^diff --git/ && !/<path>/ && p{exit}' \
  "$DIFF_PATH"
```

Or ranged reads at `$REVIEW_SHA` (`git show "$REVIEW_SHA:<path>"`; in
`review-loop`, `$HEAD_SHA`, per [PR scope](#pr-scope-review-loop)). Never
full files/patches.

## Step 5 — Output

Write `.stenswf/$ARGUMENTS/review/prd-review.xml`:

```xml
<prd-review for="#$ARGUMENTS" reviewed-at="<REVIEW_SHA>" base="<PRD_BASE>">
<summary>One paragraph: what was delivered, judgment, top concern.</summary>

<coverage-matrix>
  <row id="US1" status="covered" evidence="src/foo.ts:42"/>
  <row id="US2" status="partially covered" evidence="src/bar.ts:10" gap="error path missing"/>
  <row id="US3" status="not covered"/>
</coverage-matrix>

<axis name="alignment">
<finding id="F1" severity="high" class="behaviour">
<what>...</what>
<why>...</why>
<evidence>file.ts L42–L55; PRD user story #7</evidence>
<proof>.stenswf/<N>/review/proofs/F1.sh.txt — bash F1.sh → observed output</proof>
</finding>
</axis>

<axis name="scope">...</axis>
<axis name="architectural-coherence">...</axis>
<axis name="test-strategy">...</axis>
<axis name="ops-readiness">...</axis>

<unverified needs="<X>">Unverified (environment): <claim> — needs <X></unverified>

<rubric-note>optional: at most one short note, with its evidence</rubric-note>

<counts>critical: 0 | high: 2 | medium: 3 | low: 1</counts>
</prd-review>
```

Every `<finding>` carries `class` (`behaviour`, `security`, `ops`, `spec`,
`maintainability` or `docs`) and one `<proof>` per its class.
`severity="low"` is allowed only with `class="docs"`. `<unverified>`
elements are not findings: no `id`, no `severity`, not counted in
`<counts>`; omit them when every proof ran. Nor is `<rubric-note>`, which is
optional.

Deduped thermo and deepening survivors (from the Axis-3 passes) are emitted as ordinary
`<finding id="F<n>" severity="high|medium" class="maintainability">` elements **inside
`<axis name="architectural-coherence">`**, continuing the `F`-number sequence
so IDs stay unique, and counted in `<counts>`; their evidence is their proof.
Thermo and deepening contribute no `critical` and no `low`.

Deepening `follow-up:` lines become `<follow-up module="<module>">friction — /stenswf:improve-codebase-architecture <module></follow-up>` elements inside `<axis name="architectural-coherence">`, after its findings. They are not findings: no `id`, no `severity`, not counted in `<counts>`.

### Schema validation (self-check)

Portable (no `xmllint` dependency):

```bash
OUT=".stenswf/$ARGUMENTS/review/prd-review.xml"
grep -q '<summary>' "$OUT" || { echo "schema: missing <summary>"; exit 1; }
grep -q '<counts>'  "$OUT" || { echo "schema: missing <counts>"; exit 1; }
# Balanced root tags (cheap structural check).
grep -c '<prd-review'  "$OUT" | grep -q '^1$' || { echo "schema: <prd-review> count != 1"; exit 1; }
grep -c '</prd-review>' "$OUT" | grep -q '^1$' || { echo "schema: </prd-review> count != 1"; exit 1; }
# Unique finding IDs.
DUPES=$(grep -oE 'id="F[0-9]+"' "$OUT" | sort | uniq -d)
[ -z "$DUPES" ] || { echo "schema: duplicate finding IDs: $DUPES"; exit 1; }
# Every finding has a valid severity and class; only docs may be low.
BAD=$(grep -oE '<finding[^>]*>' "$OUT" | grep -vE 'severity="(critical|high|medium|low)"' || true)
[ -z "$BAD" ] || { echo "schema: finding without valid severity"; exit 1; }
BAD=$(grep -oE '<finding[^>]*>' "$OUT" | grep -vE 'class="(behaviour|security|ops|spec|maintainability|docs)"' || true)
[ -z "$BAD" ] || { echo "schema: finding without valid class"; exit 1; }
BAD=$(grep -oE '<finding[^>]*>' "$OUT" | grep 'severity="low"' | grep -v 'class="docs"' || true)
[ -z "$BAD" ] || { echo "schema: low finding that is not docs"; exit 1; }
# Each finding holds exactly one <proof>, and it is not blank.
awk '
  /<finding[ >]/ { on = 1; buf = ""; id = $0; sub(/.*<finding[^>]*id="/, "", id); sub(/".*/, "", id) }
  on { buf = buf $0 "\n" }
  on && /<\/finding>/ { on = 0; n = gsub(/<proof>/, "&", buf)
    if (n != 1) { print "schema: " id " needs exactly one <proof>, has " n; bad = 1; next }
    p = buf; sub(/.*<proof>/, "", p); sub(/<\/proof>.*/, "", p)
    if (p !~ /[^[:space:]]/) { print "schema: " id " has a blank <proof>"; bad = 1 } }
  END { exit bad }' "$OUT" || exit 1
# <counts> matches the findings.
for SEV in critical high medium low; do
  N=$(grep -oE "<finding[^>]*severity=\"$SEV\"" "$OUT" | wc -l | tr -d ' ')
  C=$(grep -oE '<counts>.*</counts>' "$OUT" | grep -oE "$SEV: [0-9]+" | grep -oE '[0-9]+')
  [ "$N" = "${C:-0}" ] || { echo "schema: <counts> $SEV=${C:-0}, findings $N"; exit 1; }
done
# Every coverage gap has its counted finding (Axis 1): `not covered` needs a
# high, `partially covered` a high or a medium.
H=$(grep -oE '<finding[^>]*severity="high"' "$OUT" | wc -l | tr -d ' ')
HM=$(grep -oE '<finding[^>]*severity="(high|medium)"' "$OUT" | wc -l | tr -d ' ')
if { grep -q '<row [^>]*status="not covered"' "$OUT" && [ "$H" = 0 ]; } \
  || { grep -q '<row [^>]*status="partially covered"' "$OUT" && [ "$HM" = 0 ]; }; then
  echo "schema: coverage gap without a counted finding"; exit 1
fi
# Optional XML well-formedness (if xmllint available).
command -v xmllint >/dev/null 2>&1 && xmllint --noout "$OUT" 2>/dev/null \
  || true   # do not fail when xmllint is not installed
```

### Unverified claims

Route each `<unverified>` claim per
[Routing in `review`](../../references/review-proof.md#when-the-environment-blocks-a-proof)
before the closing message, and list them there under `Needs a human:`.

### Zero findings path

Minimal `<prd-review>` with `<summary>` and `<counts>` (zeros only):

> PRD #$ARGUMENTS reviewed. No findings. Run `/stenswf:apply $ARGUMENTS`
> to finalize (no cleanup PR will be opened).

When `apply` opens the cleanup PR, it posts a short summary of
`<prd-review>` on the PR. `review` itself does not touch the PR.

No labels applied anywhere.

Emit the feedback-log boundary ping.

## Coordinated end

The driver applies this review only while it is fresh
([capstone](../../references/coordination-route.md#capstone)): for this PRD,
from `prd_base_sha`, reviewed at a commit that holds every merged slice PR.
A slice that merges later makes it stale, and the driver reviews again.

[Coordinated](../../references/coordination.md) as its own worker (never
inside `review-loop`, whose terminal line ends its turn): after
`run_close "$RUN"`, end with `NEXT_STEP: /stenswf:apply $ARGUMENTS`, with
findings or none. `apply` opens the cleanup PR, or closes the PRD when there
is nothing to clean up.
