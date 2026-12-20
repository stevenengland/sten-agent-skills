# Reasoning effects (research-backed prompt primitives)

Last reviewed: 2026-04-25.
Re-evaluate when: a successor paper supersedes s1 (Stanford 2025) or
Renze & Guven 2024 — or when stenswf scope grows beyond personal
tooling and warrants an eval suite.

This file is the single source of truth for the three prompt primitives
inlined into stenswf skills, and for the [evidence line](#evidence-line)
each reflection prints. Skills inline the *templates* below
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
is skipped. Each step in the table below therefore ends with one required
line. The line reports on the reflection's existing questions; it does
not replace them or change what they ask.

- **Fields.** One field per question the reflection asks. A *context*
  field (`<n> slices`, `<n> tasks`, `<n> recommendations (<g> via
  orientation)`, `class <class>`, `yes|no`) is never itemised. A
  *finding* field is a count; when it is not zero, its items follow in
  parentheses. Zeros stay bare. The `ponytail:` tail keeps the format
  [ponytail-pass.md](ponytail-pass.md#visibility) defines.
- **Counts.** A count is what the reflection found, whether or not the
  output was revised for it.
- **Every run.** Print the line in every run, attended, unattended or
  coordinated, zeros included, before the step the table names.
- **Coordinated.** A coordinated worker also repeats the line in its
  final output ([NEXT_STEP](coordination.md#next_step)). The driver
  flags a missing line as friction
  ([Coordinator friction](feedback-log.md#coordinator-friction)).
- **Not a summary.** `brevity`'s no-post-summary rule does not apply:
  the line is evidence, not a recap.
- **Own fields only.** Each skill states its own line and fields; this
  file holds the rule and the table.

Example, `prd-to-issues` with one finding:

    Reflection 5b: 4 slices; horizontal 0; hidden HITL 1 (#S4 → HITL); chains to collapse or split 0; Lite overruns 0

| Step | File | Line | Printed before |
|---|---|---|---|
| Step back and reflect | `skills/prd-from-grill-me/SKILL.md` 4b | `Reflection 4b: class <class>; implicit decisions <n>; unlocked conventions <n>; contested defaults <n>` | any re-approval 4b triggers, and Step 5 |
| Pre-finalize reflection | `skills/prd-to-issues/SKILL.md` 5b | `Reflection 5b: <n> slices; horizontal <n>; hidden HITL <n>; chains to collapse or split <n>; Lite overruns <n>` | the plan review and step 6 |
| Semantic pre-finalize reflection + ponytail | `skills/plan/SKILL.md` Self-review | `Reflection plan: <n> tasks; not zero-context <n>; Done-when gaps <n>; oversized <n>; missing first-read <n>; implicit deps <n>; ponytail: …` | the plan review and the boundary ping |
| Pre-finalize reflection + ponytail | `skills/plan-light/SKILL.md` | `Reflection plan-light: buried complexity <n>; unrecorded decisions <n>; partial ACs <n>; needs owner or re-plan <n>; ponytail: …` | the plan review and the final line; never itself the final line |
| Pre-finalize reflection | `skills/triage-issue/SKILL.md` | `Reflection triage: missed duplicates <n>; open calls not heavy <n>; uncited resolutions <n>; files over 15 <yes\|no>; symptom as root cause <n>` | the Phase 4.1 panel, outside its fence |
| Cross-task seam reflection | `skills/ship/SKILL.md` | `Seams: <n> tasks; unowned <n>` | the handoff to `post-dispatch.md`, the resume path included |
| Pre-mortem | `references/interview-lenses.md` §4 | `Pre-mortem: <n> recommendations (<g> via orientation); flipped <k>` | §5, or the §6 digest when nothing was dispatched |

`Seams:` names each unowned seam with the follow-up task filed for it, e.g.
`unowned 1 (retry config T20↔T30 → T60)`. `Pre-mortem:` prints once per
lens pass; it counts the pre-mortems on easy gate questions (`via
orientation`) and on verified verdicts, and `flipped` names each outcome:
`flipped 2 (Q3 A→B, Q5 easy→heavy)`. In a markdown table `\|` stands
for `|`.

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

| File | Templates used |
|---|---|
| `plugins/stenswf/skills/prd-from-grill-me/SKILL.md` | step-back, pre-finalize-reflection |
| `plugins/stenswf/skills/prd-to-issues/SKILL.md` | pre-finalize-reflection |
| `plugins/stenswf/skills/plan/SKILL.md` | pre-finalize-reflection |
| `plugins/stenswf/skills/plan-light/SKILL.md` | pre-finalize-reflection |
| `plugins/stenswf/skills/triage-issue/SKILL.md` | step-back, constraint-repetition, pre-finalize-reflection |
| `plugins/stenswf/skills/review/SKILL.md` | constraint-repetition |
| `plugins/stenswf/skills/apply/SKILL.md` | constraint-repetition |
| `plugins/stenswf/skills/ship/SKILL.md` | pre-finalize-reflection |
| `plugins/stenswf/references/interview-lenses.md` | pre-finalize-reflection (the §4 pre-mortem) |

Anti-pattern (deliberately not inlined): `architecture`, `clean-code`,
`tdd`, `ship-light`, `bootstrap`, `lint-escape`, `brevity`.
These either already do the equivalent or are deterministic.
