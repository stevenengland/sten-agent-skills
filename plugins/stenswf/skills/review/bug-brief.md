# Bug-brief-mode — slice-mode review on children, or the capstone

A bug-brief is PRD-shaped and usually owns one slice (the fix).
Review behavior:

- Gating mirrors PRD-mode: refuse to run while any child slice is
  still open.
- **Two or more slices** (open or closed as completed; one closed as not
  planned does not count): the bug brief gets the PRD-mode capstone. Load
  [prd.md](prd.md) and run it with the bug brief as the PRD: its
  `prd_base_sha`, its slices, its `prd-review.xml`. Its end of the
  delivery is the capstone, as a PRD's
  ([capstone](../../references/coordination-route.md#capstone)).
- **One slice:** no capstone synthesis. Iterate the child slice and run
  the full slice-mode logic from [slice.md](slice.md) against it (Steps
  1–2 below).

## Step 0 — Strict gating

Refuse to run while any slice of this bug-brief is still open:

```bash
OPEN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" open) || exit 1
[ -z "$OPEN" ] || { echo "slices still open: $(printf '#%s ' $OPEN)"; exit 1; }
```

If any are listed, stop:

> Bug-brief-review blocked: slices still open (#A, #B, …). Ship them first.

(The bug brief plays the PRD role: its slices are its sub-issues and the
slices its manifest lists — see
[../../references/bug-brief-class.md](../../references/bug-brief-class.md).)

Abandoned slices should be manually closed
(`gh issue close <N> --reason "not planned"`).

Then decide the mode, once the gate passed:

```bash
export STENSWF_SKILL=review STENSWF_ISSUE=$ARGUMENTS
CAPSTONE=$(bash "{plugin}/scripts/delivery.sh" capstone_due "$ARGUMENTS") || exit 1
echo "capstone: $CAPSTONE"
```

`yes` → load [prd.md](prd.md) and run it from its Step 0 with
`$ARGUMENTS` the bug brief; skip the rest of this file. Its
[coordinated end](prd.md#coordinated-end) names `apply` on the bug brief.
`no` → go on below.

## Step 1 — Enumerate children

```bash
CHILDREN=$(bash "{plugin}/scripts/delivery.sh" delivery_members "$ARGUMENTS" closed) || exit 1

[ -n "$CHILDREN" ] || {
  echo "No child slices found for bug-brief #$ARGUMENTS." >&2
  exit 1
}
echo "CHILDREN=$(echo $CHILDREN)"
```

## Step 2 — Run slice-mode review per child

For each child issue number `$CHILD` in `$CHILDREN`:

1. Re-bind `$ARGUMENTS = $CHILD` for the duration of the loop.
2. Fetch the child body and run the full slice-mode pipeline as
   defined in [slice.md](slice.md): Step 0 (synthesize conventions if
   missing), Step 1 (five-perspective inline critique), output
   artifact at `.stenswf/$CHILD/review/slice.md`, schema validation.
3. After the child review completes, restore `$ARGUMENTS` to the
   bug-brief number for the next iteration.

With one slice the bug-brief itself receives **no** `prd-review.xml` and
**no** `review/slice.md`. It is purely an orchestration step over its
children.

Tell the user:

> Bug-brief #$ARGUMENTS reviewed via children: <list>. Run
> `/stenswf:apply <child-N>` per child to walk suggestions
> interactively, or `/stenswf:apply $ARGUMENTS` to apply all
> children sequentially.

Emit the feedback-log boundary ping.
