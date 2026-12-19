# Plan review

A planner (`plan`, `plan-light`, `prd-to-issues`) requests it once, at its
self-review hook, only when its brief carries `Plan review: required`. Only
the driver adds that line ([brief](../skills/coordinate/SKILL.md#brief)); any
other run requests nothing.

## Request

One item, per the [dispatch steps](coordination-dispatch.md):
`name: plan-review`, `agent: general-purpose`, `read_only: true`,
`role: plan-review`, `tier: strong/medium`. `prd-to-issues` first writes its
slice set, in the Step-5 form, to `<dir>/slices.md`. The prompt, with
`<PLAN>` the plan (`.stenswf/<N>/`, `.stenswf/<N>/plan-light.md` or
`<dir>/slices.md`) and `<REF>` the ref the planner read code at:

```
Plan review for issue #<N>. Make no edits except writing your output file;
run no state-modifying git or gh, and no tests. Read code at <REF>.

Review <PLAN> against issue #<N>, its parent PRD, and the decisions in
.stenswf/<N>/decisions.md and docs/adr/ or docs/**/decisions/. Ask the
analysis, soundness and strategy questions of the review rubric
({plugin}/references/review-proof.md, "Review rubric") and say what you
would do differently. Check each change you propose against the settled
decisions.

For each change: what, why, the evidence (issue, decision, plan section or
path:line), the recorded decision it revises (or none), and whether it is a
fork with no clearly better option. Add at most one short note, with its
evidence, when useful. Raise nothing you cannot support. If you would change
nothing, write `No changes.`
```

## After the review

```bash
bash "{plugin}/scripts/dispatch.sh" dispatch_output "<dir>" plan-review || echo "BLOCKED: plan review failed"
```

`<dir>` is the path the dispatch directory's setup printed
([dispatch](coordination-dispatch.md) step 1). On success the command prints
the output file's path; read it.

1. **Failure.** When `dispatch_output` fails (the item failed or timed out,
   or wrote nothing), or the output is neither findings nor `No changes.`,
   the review is not retried: the planner ends its turn on
   `BLOCKED: plan review failed`, before shipping or creating issues.
   `No changes.` skips to the planner's next step.
2. **Owner first.** Before any edit, open the checkpoints the
   [tier table](decision-escalation.md#checkpoint-tiers-coordinated-runs)
   makes human-tier.
3. **Revise.** With those answers, the planner applies the findings that
   hold in one revision round; no second review follows. Its report lists
   each finding it rejected, with the reason. Its own after-change check
   then runs. When the revision changed `decisions.md`, `plan` and
   `plan-light` publish again at once:

   ```bash
   RUN=<run ID>
   bash "{plugin}/scripts/run-record.sh" run_effect "${RUN:--}" publish_issue "$ARGUMENTS"
   ```
