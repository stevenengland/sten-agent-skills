# Shared drift-check procedure

`ship`, `review` and `apply` run the heavy check: re-hash the current
issue body and compare to the plan-time hash. `deliberate` links here to
hand an issue rework back. `ship-light` computes the lite signature
inline (Phase 0.5, Phase 4); the lite check below must match it.
`ship` also pastes [Code drift](#code-drift) into every task as the
DRIFT RULE (heavy path only).

## Inputs

- `$ARGUMENTS` — issue number.
- `$D` = `.stenswf/$ARGUMENTS`.
- `$D/manifest.json` with `.concept_sha256` (heavy path).
- Or `$D/plan-light.json` with `.source_signature` (lite plan-ahead).
- Or `$D/anchor.json` with `.source_signature` (lite shortest —
  seeded by `ship-light` Phase 4 when no prior plan exists).

## Fetch the current body

Both checks read it:

```bash
bash "{plugin}/scripts/forge.sh" issue_get body $ARGUMENTS > /tmp/slice-$ARGUMENTS-now.md
```

## Check (heavy path)

```bash
D=.stenswf/$ARGUMENTS
NOW_SHA=$(sha256sum /tmp/slice-$ARGUMENTS-now.md | cut -d' ' -f1)
PLAN_SHA=$(jq -r .concept_sha256 "$D/manifest.json")

# CLAUDE/AGENTS comparison is best-effort: legacy manifests created
# before claude_md_sha was seeded carry no value. In that case skip
# the comparison and warn once — do NOT treat absent as drift.
CLAUDE_NOW=$(git log -1 --format=%H -- CLAUDE.md AGENTS.md 2>/dev/null | head -1)
CLAUDE_PLAN=$(jq -r '.claude_md_sha // ""' "$D/manifest.json")
if [ -z "$CLAUDE_PLAN" ] || [ "$CLAUDE_PLAN" = "null" ]; then
  echo "warn: $D/manifest.json predates claude_md_sha seeding; CLAUDE/AGENTS drift not checked" >&2
  CLAUDE_PLAN="$CLAUDE_NOW"   # neutralize the comparison below
fi
echo "NOW_SHA=$NOW_SHA PLAN_SHA=$PLAN_SHA CLAUDE_NOW=$CLAUDE_NOW CLAUDE_PLAN=$CLAUDE_PLAN"
```

If `NOW_SHA != PLAN_SHA` OR `CLAUDE_NOW != CLAUDE_PLAN`, show:

```
⚠  Issue #$ARGUMENTS body has changed since plan was written.
   Changed sections: <comma-separated list>
   [diff of changed sections, capped at ~30 lines]

   (r) re-plan       — run /stenswf:plan $ARGUMENTS --resume
   (c) continue      — proceed with stale plan
   (a) abort
```

Actions:

- `r` → stop, tell user to run `plan --resume`.
- `c` → proceed. Append one `decision` meta-entry to
  `$D/decisions.md` (source `<current-skill>`, title `Drift accepted —
  no replan`, rationale names the changed sections) — see
  [Decision Anchor Contract](decision-anchor-link.md).
- `a` → stop.

**[Coordinated](coordination.md):** `Kind: decision`,
`Tier: coordinator` — `Tier: human` when continuing would contradict the
changed spec.

## Check (lite path)

Recompute the source signature over the four canonical sections and
compare to `plan-light.json:source_signature` (lite plan-ahead) or
`anchor.json:source_signature` (lite shortest, seeded by `ship-light`):

```bash
source "{plugin}/scripts/extractors.sh"
D=.stenswf/$ARGUMENTS
CUR_SIG=$( { \
  extract_section 'What to build'            /tmp/slice-$ARGUMENTS-now.md; \
  extract_section 'Conventions \(from PRD\)' /tmp/slice-$ARGUMENTS-now.md; \
  extract_section 'Acceptance criteria'      /tmp/slice-$ARGUMENTS-now.md; \
  extract_section 'Resolved judgment calls'  /tmp/slice-$ARGUMENTS-now.md; \
} | sha256sum | cut -d' ' -f1)

if   [ -s "$D/plan-light.json" ]; then
  PLAN_SIG=$(jq -r .source_signature "$D/plan-light.json")
elif [ -s "$D/anchor.json" ]; then
  PLAN_SIG=$(jq -r .source_signature "$D/anchor.json")
else
  PLAN_SIG=""
fi
echo "CUR_SIG=$CUR_SIG PLAN_SIG=$PLAN_SIG"
```

Lite drift is silent: if `CUR_SIG != PLAN_SIG`, ignore the plan and
proceed from the issue body. Do not prompt, do not delete the plan.
If no anchor exists at all (no plan-light, no anchor), skip the lite
check — the slice was shipped before drift anchors were introduced
or `bootstrap` has not run.

`extract_section` is defined in [extractors.md](extractors.md).

## Code drift

Plans are intent plus anchors, not patches: the code may have moved
since the plan was written. Read each file at HEAD before you edit it.
Adapt to drift that keeps the task's Goal and Done-when: moved lines, a
renamed or moved symbol, a sibling's change to a shared file, a planned
Create path that already exists. Report each adaptation as one
`adapted: <one line>` line. If the task's effect is already on the base,
do not redo it. Report the commit that delivered it:
`TASK_REPORT T<id> DONE <delivering-sha>` and
`adapted: already on the base in <sha> — <why>`. A `(behavior)` AC
still needs Missed-RED recovery: its test fails at `<sha>^` and passes
at HEAD. Report it per AC as
`recovered: <ac> <test> fails at <sha>^, passes at HEAD`. If the base
has no such test, write and commit one, then still send the
already-on-base report: `<sha>` stays the delivering commit. Stop only when the current code contradicts the Goal, an
AC, a Convention or a recorded decision: emit `DECISION_NEEDED`. A
human decides it; an unattended run parks it.
