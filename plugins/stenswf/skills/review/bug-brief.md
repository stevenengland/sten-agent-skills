# Bug-brief-mode — slice-mode review on children, or the capstone

A bug brief is PRD-shaped and usually owns one slice (the fix).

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

`capstone_due` decides by evidence, never by count:
[the rule](../../references/bug-brief-class.md#why-bug-brief-is-not-just-type-prd).
A brief already in the capstone (`capstone_started`: its capstone review on
disk, an open `review` or `apply` run on it, or its open cleanup PR) stays
`yes` until that review is consumed, even when every marker now reads thermo.
`yes` ([capstone](../../references/coordination-route.md#capstone)) → load
[prd.md](prd.md) and run it from its Step 0 with `$ARGUMENTS` the bug brief
(its `prd_base_sha`, its slices, its `prd-review.xml`); skip the rest of
this file. Its [coordinated end](prd.md#coordinated-end) names `apply` on
the bug brief. `no` → go on below.

## Step 1 — Enumerate eligible children

Only the children that count (`delivery_eligible`, the one count rule):

```bash
ELIG=$(bash "{plugin}/scripts/delivery.sh" delivery_eligible "$ARGUMENTS") || exit 1
CHILDREN=$(awk '{ print $1 }' <<<"$ELIG")
[ -n "$CHILDREN" ] || { echo "Bug-brief-review stopped: no eligible child of #$ARGUMENTS; close it by hand." >&2; exit 1; }
echo "CHILDREN=$(echo $CHILDREN)"
```

None eligible: stop with that line; [coordinated](../../references/coordination.md),
end `BLOCKED: <that line>`.

## Step 2 — Run slice-mode review per child

For each child issue number `$CHILD` in `$CHILDREN`:

1. Re-bind `$ARGUMENTS = $CHILD` for the duration of the loop.
2. Fetch the child body and run the full slice-mode pipeline as
   defined in [slice.md](slice.md): Step 0 (synthesize conventions if
   missing), Step 1 (five-perspective inline critique), output
   artifact at `.stenswf/$CHILD/review/slice.md`, schema validation.
3. After the child review completes, restore `$ARGUMENTS` to the
   bug-brief number for the next iteration.

Here the bug brief itself receives **no** `prd-review.xml` and **no**
`review/slice.md`. It is purely an orchestration step over its
children.

Tell the user:

> Bug-brief #$ARGUMENTS reviewed via children: <list>. Run
> `/stenswf:apply <child-N>` per child to walk suggestions
> interactively, or `/stenswf:apply $ARGUMENTS` to apply all
> children sequentially.

Emit the feedback-log boundary ping.
