# Bug-brief-mode — apply slice-mode reviews across children, or the capstone

Without the capstone, no themed cleanup PR: a single-defect fix needs no
axis-grouped cleanup commits.

## Step 0 — Strict gating

Refuse to run while any slice of this bug-brief is still open:

```bash
OPEN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" open) || exit 1
[ -z "$OPEN" ] || { echo "slices still open: $(printf '#%s ' $OPEN)"; exit 1; }
```

If any are listed, stop:

> Bug-brief-apply blocked: slices still open (#A, #B, …). Ship them first.

Then decide the mode, once the gate passed:

```bash
export STENSWF_SKILL=apply STENSWF_ISSUE=$ARGUMENTS
CAPSTONE=$(bash "{plugin}/scripts/delivery.sh" capstone_due "$ARGUMENTS") || exit 1
echo "capstone: $CAPSTONE"
```

`capstone_due` decides by evidence, never by count:
[the rule](../../references/bug-brief-class.md#why-bug-brief-is-not-just-type-prd).
A brief already in the capstone (`capstone_started`: its capstone review on
disk, an open `review` or `apply` run on it, or its open cleanup PR) stays
`yes` until that review is consumed, even when every marker now reads thermo.
`yes` ([capstone](../../references/coordination-route.md#capstone)) → run the
[prerequisites](SKILL.md#prerequisites-slice--prd-modes) in PRD mode, then
load [prd.md](prd.md) and run it from its Step 0 with `$ARGUMENTS` the bug
brief: the cleanup PR `prd/<N>-cleanup`, or with zero findings the close
and `DONE:`; skip the rest of this file. `no` → go on below.

## Step 1 — Enumerate eligible children with reviews

Only the children that count (`delivery_eligible`, the one count rule)
and have a `review/slice.md` artifact:

```bash
ELIG=$(bash "{plugin}/scripts/delivery.sh" delivery_eligible "$ARGUMENTS") || exit 1
CHILDREN=$(awk '{ print $1 }' <<<"$ELIG")
[ -n "$CHILDREN" ] || { echo "Bug-brief-apply stopped: no eligible child of #$ARGUMENTS; close it by hand." >&2; exit 1; }
ELIGIBLE=""
for C in $CHILDREN; do
  if [ -s ".stenswf/$C/review/slice.md" ]; then
    ELIGIBLE="$ELIGIBLE $C"
  fi
done

[ -n "$ELIGIBLE" ] || {
  echo "No reviewed child slices found. Run /stenswf:review on each child first." >&2
  exit 1
}
echo "ELIGIBLE=$ELIGIBLE"
```

None eligible: stop with that line; [coordinated](../../references/coordination.md),
end `BLOCKED: <that line>`.

## Step 2 — Run slice-mode apply per child

For each child issue number `$CHILD` in `$ELIGIBLE`:

1. Re-bind `$ARGUMENTS = $CHILD` for the duration of the loop.
2. Run the freshness check from [slice.md](slice.md) Step 0 (refuse
   if `reviewed-at` SHA does not match current HEAD or if recorded
   `diff-sha256` does not match the live working diff).
3. Run the full slice-mode pipeline: drift-check, `apply-state.json`
   init/load (resume-safe), Phases 1-3.
4. Restore `$ARGUMENTS` to the bug-brief number for the next
   iteration.

Here the bug brief itself receives **no** cleanup PR and no closing
operation — child slices were already closed when their PRs
merged. Tell the user:

> Bug-brief #$ARGUMENTS apply complete: <list of children processed>.
> No bug-brief-level cleanup PR is opened (single-defect
> retrospective).

Emit the feedback-log boundary ping.
