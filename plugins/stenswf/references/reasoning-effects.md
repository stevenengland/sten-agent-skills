# Reasoning effects (research-backed prompt primitives)

Last reviewed: 2026-04-25.
Re-evaluate when: a successor paper supersedes s1 (Stanford 2025) or
Renze & Guven 2024 — or when stenswf scope grows beyond personal
tooling and warrants an eval suite.

This file is the single source of truth for the three prompt primitives
inlined into stenswf skills, and for the rule of the
[evidence line](#evidence-line) each reflection prints. Skills inline the *templates* below
(customized per phase). The *citations* and *index* live only here, so
updates are a one-file edit.

---

## Templates

### step-back

Force the model to classify the problem before solving it. Separates
comprehension from execution; reduces pattern-matched hallucinations.

> Before producing the answer, step back and identify what *type* of
> problem this is: <axes that matter for this skill>. Name the class
> first; only then produce the artifact.

### pre-finalize-reflection

Force a second pass over the just-produced output before the model
commits to it. Targets premature termination of reasoning. Must ask a
*specific*, phase-grounded question — generic "did I miss anything?"
underperforms.

> Before finalizing, pause and step back: <phase-specific question
> grounded in this skill's failure modes>. If the answer changes the
> output, revise before continuing.

### constraint-repetition

Restate a binding constraint near the point where it must hold,
simulating bidirectional attention on a high-stakes invariant that sits
far from the action site.

> Reminder before proceeding: <verbatim restatement of the constraint
> stated earlier in this file>.

---

## Evidence line

A reflection or step-back that produces no output leaves no trace when it
is skipped. Each step whose file has a prefix in [Inlined-by](#inlined-by)
therefore ends with one required line. The line reports on the
reflection's existing questions; it does not replace them or change what
they ask. Each skill states its own line, its fields and where it is
printed; this file holds only the rule.

- **Fields.** One field per question the reflection asks. A *context*
  field (`<n> slices`, `<n> tasks`, `class <class>`, `yes|no`) is never
  itemised. A *finding* field is a count of what the reflection found,
  whether or not the output was revised for it; when it is not zero, its
  items follow in parentheses. Zeros stay bare. The `ponytail:` tail
  keeps the format [ponytail-pass.md](ponytail-pass.md#visibility)
  defines.
- **Every run.** Print the line in every run, attended, unattended or
  coordinated, zeros included, where the skill says.
- **Not a summary.** `brevity`'s no-post-summary rule does not apply:
  the line is evidence, not a recap.
- **Coordinated.** A coordinated worker records each line it prints. The
  worker whose final output ends the skill run (the
  [`NEXT_STEP`](coordination.md#next_step) to the next stage, or `ship`'s
  `PR_OPENED`) runs `run_evidence <run>` and repeats every line it prints
  above the result envelope, or above the final line when there is none,
  so the lines an earlier or replaced worker of the run printed are in the
  one output the driver [checks](../skills/coordinate/SKILL.md#evidence-lines).
  A missing line is
  [coordinator friction](feedback-log.md#coordinator-friction).

To record a line, right after printing it (attended, `RUN` is empty and
nothing is recorded):

```bash
RUN=<run ID, empty when uncoordinated>
LINE=$(cat <<'EOF'
<the evidence line>
EOF
)
bash "{plugin}/scripts/run-record.sh" run_evidence "${RUN:--}" "$LINE"
```

Example, `prd-to-issues` with one finding:

    Reflection 5b: 4 slices; horizontal 0; hidden HITL 1 (#S4 → HITL); chains to collapse or split 0; Lite overruns 0

---

## Why these exist

- **s1 paper** (Stanford 2025): appending `Wait` to extend reasoning
  raised AIME 2024 scores from 50% → 56.7%, surpassing o1-preview.
  Mechanism: LLMs bias toward early termination; a pause signal
  overrides it.
- **Renze & Guven 2024** ("Self-reflection in LLM agents"): every type
  of self-reflection improved problem-solving with statistical
  significance (p < 0.001) across all tested LLMs. *Rich* reflections
  with specific hints outperformed sparse "retry"-style instructions.
- **Step-back prompting** (Google Research): classifying the problem
  before solving raised accuracy 72% → 89% on standard problems and
  61% → 85% on complex ones (~+17–24% absolute).
- **Prompt repetition**: restating constraints near the action site
  simulates bidirectional attention; reported 47 wins / 0 losses
  across 70 tests.

Underlying mechanism in all four: LLMs process tokens left-to-right and
commit early to a reasoning path. Forcing re-examination — via pause,
reflection, classification, or repetition — gives the model a second
pass over its own logic.

## Phrasing convention

Natural-language framing only. Do **not** use the literal `Wait` token
in instruction position — the s1 mechanism applies to mid-CoT
injection, not markdown instructions.

## Brevity interaction

`brevity` lists internal reasoning in its in-scope list, but no longer
actively rewrites it (the per-message self-check was removed). The
reflection passes generated by these templates may read terser than
ideal but should not be suppressed. If observed reflections collapse
to sparse "did I miss anything? no" outputs, that is the signal to
revisit the brevity/reflection trade-off — do not pre-emptively carve
out per skill.

## Inlined-by

| File | Templates used | Evidence line |
|---|---|---|
| `plugins/stenswf/skills/prd-from-grill-me/SKILL.md` | step-back, pre-finalize-reflection | `Reflection 4b:` |
| `plugins/stenswf/skills/prd-to-issues/SKILL.md` | pre-finalize-reflection | `Reflection 5b:` |
| `plugins/stenswf/skills/plan/SKILL.md` | pre-finalize-reflection | `Reflection plan:` |
| `plugins/stenswf/skills/plan-light/SKILL.md` | pre-finalize-reflection | `Reflection plan-light:` |
| `plugins/stenswf/skills/triage-issue/SKILL.md` | step-back, constraint-repetition, pre-finalize-reflection | `Reflection triage:` |
| `plugins/stenswf/skills/review/SKILL.md` | constraint-repetition | — |
| `plugins/stenswf/skills/apply/SKILL.md` | constraint-repetition | — |
| `plugins/stenswf/skills/ship/SKILL.md` | pre-finalize-reflection | `Seams:` |
| `plugins/stenswf/references/interview-lenses.md` | pre-finalize-reflection (the §4 pre-mortem) | `Pre-mortem:` |

Anti-pattern (deliberately not inlined): `architecture`, `clean-code`,
`tdd`, `ship-light`, `bootstrap`, `lint-escape`, `brevity`.
These either already do the equivalent or are deterministic.
