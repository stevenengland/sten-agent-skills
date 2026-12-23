# Thermo subagent — dispatch + harmonization contract

Shared by `review/slice.md` and `review/prd.md`. Runs the aggressive
maintainability review (`thermo-nuclear-code-quality-review`) in an **isolated,
read-only subagent** so its heavy prompt stays out of the main review session
and runs at full strength. Findings are merged into the caller's existing
output — never a separate artifact.

The thermo skill is **code-quality only**: no correctness, security, or
critical-severity scope. Correctness stays with the native review
perspectives/axes, security with the security pass
([security-subagent.md](security-subagent.md)).
Module structure — whether an abstraction, wrapper or pass-through earns its keep, interface leaks, coupling between modules, which module owns logic — belongs to the deepening subagent ([deepening-subagent.md](deepening-subagent.md)), never to thermo.

Each review dispatches it at most once, and only where it is due: once per
PR, and once per delivery unit, at its end. A slice PR runs it unless it
defers to the capstone (`thermo_waits`, only a cost hint); the capstone of a
PRD or bug brief runs it unless every delivered slice PR's specialists
marker lists thermo (`capstone_specialists`). Recorded runs are skipped; an
unread record or an unposted one reruns it. It starts at `strong/medium` per
[subagent-tiers.md](subagent-tiers.md).

## Dispatch

Build the prompt from the template below, with `<DIFF_PATH>` (the
already-computed diff for this review) and `<N>` (issue number), into the
review's [dispatch directory](#dispatch-directory):

```bash
bash "{plugin}/scripts/subagent-prompt.sh" thermo <N> <DIFF_PATH> "<dir>"
```

The dispatch message is only: "Read `<path>` and follow it exactly."

## Dispatch directory

One rule for the thermo, deepening and security passes of a review. Before the
first pass the review requests, take one directory: uncoordinated,
`bash "{plugin}/scripts/dispatch.sh" dispatch_dir <N>`; coordinated, the
site's dispatch directory ([dispatch](coordination-dispatch.md) step 1). Either
command prints its path: write that path for `<dir>` in every later command,
because no variable survives into the next shell call. Every
pass builds into it with
[scripts/subagent-prompt.sh](../scripts/subagent-prompt.sh), never into the
work tree. Put these flags before the site:

- `--file-mode`, coordinated: the prompt ends with the file-mode ending
  ([coordination.md](coordination.md#subagent_request)).
- `--code-root <CODE_ROOT> <SHA>`, when the review reads a fetched head
  rather than the working tree: `<SHA>` is that head — `review-loop`'s fetched
  PR head `$HEAD_SHA`, or the capstone's `$REVIEW_SHA` — and `<CODE_ROOT>` is
  `$(bash "{plugin}/scripts/base-ref.sh" base_tree <SHA>)`
  ([base ref](coordination.md#base-ref)).

A review requests only the passes due: any of thermo, deepening and
security, or none. None takes no directory.

Uncoordinated, each subagent replies with its full return inline. Once the
review has merged the returns of every pass it requested, remove the
directory with `rm -rf "<dir>"`; coordinated, per
[dispatch](coordination-dispatch.md) step 5.

## Dispatch message template


```
SKILLS TO LOAD: thermo-nuclear-code-quality-review, brevity

Read-only maintainability audit for issue #<N>. You MUST NOT edit any file or
run state-modifying git/gh. Review ONLY the diff at <DIFF_PATH>; read ranged
hunks and ranged file context — never cat whole files needlessly.

Read the decision context before judging, when present. Issue <I>'s anchor is
.stenswf/<I>/decisions.md, else the newest .stenswf/.archive/<I>-*/decisions.md.
- every active entry in <N>'s anchor, of any category (skip struck-through ~~D<n>~~ entries)
- for an inherited entry, its full text in the parent's file: Source #<P>/D<n> means entry D<n> in <P>'s anchor
- when #<N> is a PRD, each slice's anchor
- ADRs in docs/adr/ or any docs/**/decisions/ directory

Apply the thermo-nuclear-code-quality-review skill at full strength.
Leave module structure to the deepening pass; do not flag it.

Do not re-litigate a recorded decision: skip a candidate that a decision
entry or an ADR already settled, unless the cost is real enough to reopen
it — then name that entry or ADR in why.

Return findings as a flat list, highest-conviction first. Each finding is a
four-line block, nothing else between blocks:

  severity: high | medium
  what: <one line — the structural problem>
  why: <one line — maintainability cost, or the code-judo move that removes it>
  evidence: <path:line(s) — repo path, line in the file at the reviewed head>

Cite the line where it sits in the file at the reviewed head SHA (the
diff's new side), never a line number inside the patch at <DIFF_PATH>.

Severity rule:
- high   — presumptive blockers: a file crosses 1000 lines due to this diff;
           spaghetti branch growth bolted onto unrelated flows; a clear
           missed code-judo simplification; cast / optionality churn that
           obscures the contract; duplicate-helper logic.
- medium — other real maintainability cost.

There is NO low severity: drop nits and minor costs, do not list them.
The evidence line is the finding's proof: the concrete cost this diff
introduces, at path:line. No cost you can point to, no finding.

There is NO critical severity and NO security/correctness scope here. Prefer a
small number of high-conviction findings over a long list of cosmetic notes.

Do NOT flag a `// ponytail:`-marked simplification as under-engineering or
recommend re-adding the abstraction it removed — the marker is the author's
recorded decision.

End with exactly one line:
  THERMO_SUMMARY: <H> high | <M> medium

If nothing structural is worth raising, return exactly:
  THERMO_SUMMARY: 0 high | 0 medium
```

## Merge / dedup rules (caller-side)

The caller (slice.md or prd.md) parses the returned blocks and folds survivors
into its own output contract:

1. **Dedup against native findings.** A thermo finding *duplicates* a native
   one when it targets the same `file:line` region AND the same structural
   concern (most often the gated Architect perspective / `architectural-coherence`
   axis). Collapse to a single entry: **higher severity wins**; keep the more
   actionable, structural wording.
2. **Fold survivors in** using the caller's native shape (a `## Suggestions`
   item for slice-mode; an `<axis name="architectural-coherence">` `<finding>`
   for PRD-mode), with class `maintainability` and the evidence as its
   proof ([review-proof.md](review-proof.md)). Severity maps 1:1 — `high|medium`
   are identical to the slice `**Priority:**` levels and the XML `severity`
   attribute. A `low` block that slips through is dropped, never folded in.
3. **Update the caller's counts** (slice `Summary:` line / PRD `<counts>`) so
   the existing schema self-check stays consistent.
4. **All-zero `THERMO_SUMMARY` → add nothing** (and say so, per the guard).
