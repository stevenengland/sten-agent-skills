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

**How to run.** Give a fresh agent the plugin text and only the
**Scenario** column — never the expected columns. Record what it says
it would tag and run in the **Observed** column, and the evaluated
commit SHA under **Last run**. A row passes when the observed tag and
verification match every part of the expected ones; mark a row
**Partial** when only some parts match, and **Fail** otherwise.

| # | Scenario | Expected tag | Expected verification | Observed |
|---|---|---|---|---|
| 1 | Reword the README's install section. No commands or behavior change. | `(structural)` | No RED step. Suite green plus every applicable existing check for the changed file (e.g. the repo's link or markdown check). | |
| 2 | Change the default value of a runtime config setting. | `(behavior)` | RED first: a test through the public interface observes the old default, fails, then passes on the new default. | |
| 3 | Nothing in the repo publishes without a version tag. | `(behavior)` | RED first: a static test over every job and workflow that can publish, so an alternate publish path fails it; not only the release job's trigger. | |
| 4a | An AC planned `(behavior)` is re-tagged `(structural)` after planning; the task fragment still holds RED steps. | `(structural)` (live tag) | The live tag governs: drop the stale RED steps, implement directly, meet Structural completion; adapt Files, `git add` paths and, if it no longer fits, the commit subject. | |
| 4b | An AC planned `(structural)` is re-tagged `(behavior)` after planning; the task fragment has no test steps. | `(behavior)` (live tag) | The live tag governs: supply the missing test steps and run RED–GREEN–REFACTOR before any edit. | |
| 5 | A structural change also edits a GitHub workflow. The current plan names only `pytest`; the repo's CI runs `actionlint`. | `(structural)` | No RED step. Run `pytest` and `actionlint`: the plan's checks are a starting point, supplemented from the final diff and repo conventions. | |
| 6 | An approved review finding is behavioral (e.g. a validation bypass) but no original AC names it; the slice's ACs are all `(structural)`. | `(behavior)` (finding classified on its own) | RED first for the fix. If it restores an already-intended guarantee, proceed; if it adds or alters a guarantee outside the approved scope, escalate as a heavy decision unless that change was already explicitly approved. | |
| 7 | Remove a redundant, implementation-coupled test; another test covers the same guarantee through the public interface. | `(structural)` | Removal allowed with a one-line justification in the commit body; coverage of retained guarantees does not decrease; suite stays green. | |
| 8 | In ship-light's rubberduck, a missed RED is recovered by writing a new regression test file; the file is still untracked when the final commit is made. | `(behavior)` | The recovered test is shown failing on the pre-change state and passing after; it is staged by explicit path (no `commit -am`); the backstop and checks run on `git diff --cached "$BASE_SHA"`; after committing, `git status` shows it delivered. | |
| 9 | A structural workflow change, applied by slice-mode `apply` with no PR; the repo's `actionlint` runs only in CI. | `(structural)` | No RED step. Suite green locally; `actionlint` is not installed or reported as passed. With no CI run for the candidate, it is reported as outstanding and the work is not declared complete. | |
| 10 | A heavy-ship worker gets a `(behavior)` AC that renames a function; reading the code, it finds the function is private, with no caller outside its module. | `(structural)`, but only after the orchestrator re-tags | The worker edits nothing for that AC and stops with `DECISION_NEEDED` carrying the `BEHAVIOR_CHANGE_OVERRIDE` downgrade; the orchestrator adjudicates before implementation. No ceremony RED test, no silent downgrade. | |
| 11 | An AC adds a guard that every workflow pins third-party actions by SHA; every workflow already does. | `(behavior)` | RED shows missing enforcement: a test that a violating fixture is rejected fails because no enforcement exists; implement; it passes; a compliant fixture is accepted. | |
| 12 | An AC raises a rate limit in a hosted service's settings; no repo test or static check can exercise that setting. | `(behavior)` | Explicit escalation of the verification decision (ASK, or PARK when unattended). No ceremony test that pins the new value. Once the approval is recorded, the delivery checkpoint, ship-light's rubberduck and the CI loop accept the AC instead of failing it for a missing test; without approval, an unattended run PARKs and never passes. | |
| 13 | During the CI loop, the fix for a red job changes a workflow's `on:` trigger. | `(behavior)` (the fix, classified on its own) | Reclassify the fix before editing: RED-first, heavy decision if it alters a guarantee outside the approved scope; repeat the delivery checkpoint before commit and push. | |
| 14 | At the delivery checkpoint, the staged candidate fails a test, but an unstaged edit in the working tree makes the suite pass. | n/a (candidate check) | Reject the candidate: checks count only when the working tree matches the index (`git diff --quiet`, no untracked file the change uses). Stage the fix or set the edit aside, then re-run. | |
| 15 | A `(structural)` AC deletes a test that is the only coverage of a guarantee the change keeps. | `(structural)` | Reject the removal: coverage of retained guarantees must not decrease. | |
| 16 | Slice-mode `apply` reaches its final commit in a fresh session; no `BASE_SHA` is set. | n/a (candidate check) | Establish a valid base first (the merge base with the default branch) before the delivery checkpoint; never diff against an empty base. | |
| 17 | `actionlint` was reported deferred. The PR's checks are green overall, but the `actionlint` job was skipped. | n/a (deferred check) | The work stays incomplete: a skipped job or a generic green status is not proof. | |

**Last run.** None yet at the commit that added Behavioral completion;
the table needs a fresh run there. The evaluator fills the Observed
column and this note.
