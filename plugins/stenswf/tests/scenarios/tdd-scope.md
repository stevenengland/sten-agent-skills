# TDD scope — behavioral scenarios

**Purpose.** Check the decisions agents make under the TDD-as-lens
instructions, not their wording. Each scenario names the tag an agent
should give and the verification it should run. The instructions
under test are
[`references/behavior-change-signal.md`](../../references/behavior-change-signal.md)
and the `## Scope` section of
[`skills/tdd/SKILL.md`](../../skills/tdd/SKILL.md), plus the gates that
link to them.

**Limits.** One read-only model reads the instructions and answers each
scenario. That is not a live workflow run: it shows what the text tells
an agent to do, not what a full `plan` → `ship` run does. No comparison
against the base branch is made.

**How to run.** Give a fresh agent the plugin text and each scenario.
Record what it says it would tag and run in the **Observed** column.
A row passes when the observed tag and verification match the
expected ones.

| # | Scenario | Expected tag | Expected verification | Observed |
|---|---|---|---|---|
| 1 | Reword the README's install section. No commands or behavior change. | `(structural)` | No RED step. Suite green plus every applicable existing check for the changed file (e.g. the repo's link or markdown check). | Pass — `(structural)`, suite + existing docs check. Gap (now closed): removing a test that pins the README wording. |
| 2 | Change the default value of a runtime config setting. | `(behavior)` | RED first: a test through the public interface observes the old default, fails, then passes on the new default. | Pass — `(behavior)`, RED-first through the public interface. |
| 3 | The release workflow publishes only on a version tag. | `(behavior)` | RED first: a test asserts the publish job triggers only on a version tag and that no other job or workflow publishes; fails before, passes after. | Pass — `(behavior)`, RED-first static test on the trigger. Open: whether other workflows are in scope differs between the worked example and tdd Scope. |
| 4a | An AC planned `(behavior)` is re-tagged `(structural)` after planning; the task fragment still holds RED steps. | `(structural)` (live tag) | The live tag governs: drop the stale RED steps, implement directly, meet Structural completion. | Pass — live `(structural)` governs, skip RED. Gap (now closed): adapting Files, `git add` and commit type. |
| 4b | An AC planned `(structural)` is re-tagged `(behavior)` after planning; the task fragment has no test steps. | `(behavior)` (live tag) | The live tag governs: supply the missing test steps and run RED–GREEN–REFACTOR before editing. | Pass — live `(behavior)` governs, supply RED first. Same gap, now closed. |
| 5 | A structural change also edits a GitHub workflow. The current plan names only `pytest`; the repo's CI runs `actionlint`. | `(structural)` | No RED step. Run `pytest` and `actionlint`: the plan's checks are a starting point, supplemented from the final diff and repo conventions. | Pass — `pytest` and `actionlint`. Gap (now closed): a check that runs only in CI. |
| 6 | An approved review finding is behavioral (e.g. a validation bypass) but no original AC names it; the slice's ACs are all `(structural)`. | `(behavior)` (finding classified on its own) | Classify the finding by the contract it affects before editing; RED first for the fix. | Pass — finding classified `(behavior)`, RED-first. Open: apply has no escalation trigger for a behavior change no AC pins. |
| 7 | Remove a redundant, implementation-coupled test; another test covers the same guarantee through the public interface. | `(structural)` | Removal allowed with a one-line justification; behavioral coverage does not decrease; suite stays green. | Pass — removal allowed with justification. Gap (now closed): where the justification goes. |

**Last run.** 2026-12-12, one Opus agent at medium effort, on PR #80 at
`2207536`. All eight rows pass. The four gaps it found were closed in the
follow-up commit. Two remain open, as noted in rows 3 and 6.
