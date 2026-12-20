# Bug-brief-mode — apply slice-mode reviews across children, or the capstone

Apply behavior:

- Gating mirrors PRD-mode: refuse to run while any child slice is
  still open.
- **Two or more slices** (open or closed as completed; one closed as not
  planned does not count): the PRD-mode capstone apply. Load
  [prd.md](prd.md) and run it with the bug brief as the PRD: the cleanup PR
  `prd/<N>-cleanup` from its `prd-review.xml`, or, with zero findings,
  close the bug brief with no PR and end `DONE:`
  ([capstone](../../references/coordination-route.md#capstone)).
- **One slice:** no themed cleanup PR — a single-defect fix does not need
  axis-grouped cleanup commits. Iterate the child slice and run the full
  slice-mode `apply` logic from [slice.md](slice.md) against it (Steps
  1–2 below).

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

`yes` → run the [prerequisites](SKILL.md#prerequisites-slice--prd-modes)
in PRD mode, then load [prd.md](prd.md) and run it from its Step 0 with
`$ARGUMENTS` the bug brief; skip the rest of this file. `no` → go on below.

## Step 1 — Enumerate children with reviews

Only children that have a `review/slice.md` artifact are eligible:

```bash
CHILDREN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" closed) || exit 1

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

With one slice the bug-brief itself receives **no** cleanup PR and no
closing operation here — child slices were already closed when their PRs
merged. Tell the user:

> Bug-brief #$ARGUMENTS apply complete: <list of children processed>.
> No bug-brief-level cleanup PR is opened (single-defect
> retrospective).

Emit the feedback-log boundary ping.
