# Thermo subagent — dispatch + harmonization contract

Shared by `review/slice.md` and `review/prd.md`. Runs the aggressive
maintainability review (`thermo-nuclear-code-quality-review`) in an **isolated,
read-only subagent** so its heavy prompt stays out of the main review session
and runs at full strength. Findings are merged into the caller's existing
output — never a separate artifact.

The thermo skill is **code-quality only**: no correctness, security, or
critical-severity scope. Those stay with the native review perspectives/axes.
Module structure — whether an abstraction, wrapper or pass-through earns its keep, interface leaks, coupling between modules, which module owns logic — belongs to the deepening subagent ([deepening-subagent.md](deepening-subagent.md)), never to thermo.

Each review dispatches it at most once. It starts at `strong/medium` per
[subagent-tiers.md](subagent-tiers.md).

## Dispatch

Build the prompt into the review's dispatch directory with
[scripts/subagent-prompt.sh](../scripts/subagent-prompt.sh). It copies the
template below and fills `<DIFF_PATH>` (the already-computed diff for this
review) and `<N>` (issue number). Uncoordinated, create the directory once per
review, before this pass; the deepening pass builds into the same one.
Coordinated, use the site's dispatch directory
([dispatch](coordination-dispatch.md) step 1) and put `--file-mode` before
`thermo`: the prompt then ends with the file-mode ending
([coordination.md](coordination.md#subagent_request)).

```bash
DIR=$(bash {plugin}/scripts/dispatch.sh dispatch_dir <N>)
bash {plugin}/scripts/subagent-prompt.sh thermo <N> <DIFF_PATH> "$DIR"
```

The script prints the prompt's path. The dispatch message is only: "Read
`<path>` and follow it exactly." Uncoordinated, the subagent replies with its
full return inline; once the review has merged the thermo and deepening
returns, remove the directory with `rm -rf`.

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
