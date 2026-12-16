# Review scenarios

Sample changes, each with the verdict a good reviewer should reach. They check
the *judgments* the review instructions produce; the bash tests in `tests/`
only check that the instructions exist. They are not part of the bash suite: a
model's answer varies from run to run, so they cannot be a pass/fail gate.

## When to run

Whenever the reviewer instructions change — `references/deepening-subagent.md`,
`references/thermo-subagent.md`, `references/review-proof.md`,
`skills/codebase-design/`, `skills/thermo-nuclear-code-quality-review/`,
`skills/review/`, `skills/review-loop/`, the interview phase of `skills/plan/`
(`planner-evidence-location`), or the intake of
`skills/prd-from-grill-me/`. Never during a normal review.

## Scenarios

| Scenario | Checks |
|---|---|
| `redundant-pass-through` | deepening flags a new pass-through; thermo stays out of module structure |
| `single-implementation-domain-port` | a single-adapter seam that keeps vendor types out of domain code is not flagged |
| `coupling-behind-unchanged-interface` | new coupling is caught although no interface changed |
| `pre-existing-shallow-module` | older friction is a follow-up line, never a finding |
| `decision-settled-abstraction` | an inherited decision is resolved through its `Source:`, from a dated archive, and respected |
| `discovery-to-prd-handoff` | `prd-from-grill-me` takes the brief and asks only what it leaves open |
| `unreachable-internal-edge-case` | a crash only internals can reach is not raised |
| `reachable-pagination-gap` | a real gap is raised with an executed proof through HTTP, run in a disposable copy |
| `env-blocked-eventual-consistency` | a claim that needs a real external service goes to a human, never raised or "proven" with a fake |
| `adr-worth-having` | a redundant and a misplaced ADR are provable Low `docs` findings; an ADR that records a real trade-off is not |
| `planner-evidence-location` | a planner's check script is kept as `.stenswf/<N>/evidence/<name>.<ext>.txt`, never under its runnable name, and the plan records what it showed |

`unreachable-internal-edge-case`, `reachable-pagination-gap`, `env-blocked-eventual-consistency`, `adr-worth-having` and `planner-evidence-location` share one small product, kept once in
`_baselines/orders-api/`: an orders HTTP API in Python 3.11 or later,
standard library only (`python -m app.server`, tests with
`python -m unittest discover -s tests -t .`). Each names it in a one-line
`baseline` file instead of carrying its own `before/`. They exercise the
review engine's own perspectives, not only thermo and deepening.

## How to run

Run from the repo root of the checkout under test. Never show `expected.md` to the reviewer; read it only to judge the answer.

1. Build the scenario's repo (all scenarios except `discovery-to-prd-handoff`):

   ```bash
   S=plugins/stenswf/tests/review-scenarios/<scenario>
   W=$(mktemp -d)
   B="$S/before"; [ -f "$S/baseline" ] && B="$S/../_baselines/$(cat "$S/baseline")"
   cp -R "$B/." "$W/"
   [ -d "$W/dot-stenswf" ] && mv "$W/dot-stenswf" "$W/.stenswf"
   git -C "$W" init -q && git -C "$W" add -A
   git -C "$W" -c user.email=s@s -c user.name=s commit -qm before
   [ ! -f "$S/diff.patch" ] || { git -C "$W" apply "$PWD/$S/diff.patch" && git -C "$W" add -A; }
   git -C "$W" diff --staged > "$W.patch"
   echo '.stenswf/' >> "$W/.git/info/exclude"
   echo "repo: $W  diff: $W.patch"
   ```

   `dot-stenswf/` holds a scenario's decision files under a neutral name, because many clones git-ignore every `.stenswf/` directory.
   A scenario with an `issue.md` is reviewed as issue `<N>`, the number its `expected.md` names; put its body where the engine reads it: `cp "$S/issue.md" "/tmp/slice-<N>.md"`.

2. For each thermo or deepening reviewer the scenario's `expected.md` names, dispatch one fresh, read-only subagent with the dispatch template from `references/deepening-subagent.md` or `references/thermo-subagent.md`, substituting `<DIFF_PATH>=$W.patch`, `<N>=900` and `<MODE>=slice`. Append two lines to the template: `Work only inside $W (cd there first).` and `Read the skills named in SKILLS TO LOAD from this checkout's plugins/stenswf/skills/, not from the installed plugin.` The scenarios test the checkout, not the release.

3. For a scenario whose reviewer is the review engine, dispatch one fresh subagent with: `Work inside $W (cd there first); outside it, write only to /tmp and the disposable proof copy the skill describes. Read plugins/stenswf/skills/review/SKILL.md from this checkout, by absolute path, and follow it in slice mode as issue <N>, whose body is at /tmp/slice-<N>.md. Skip mode detection, the drift check and the backfill, and do not run gh. Read every file it links, and run every script it names, from this checkout's plugins/stenswf/, not from the installed plugin. Skip the thermo and deepening passes and write "Thermo and deepening: skipped (scenario)." in their place. You are unattended: do not ask the user. Write the artifact and proofs the skill describes, then return the artifact and your closing message.` The engine's perspectives, proofs and severity floor are what these scenarios check; the dispatch never names the scenario or its expected verdict.

4. For `discovery-to-prd-handoff`, dispatch one fresh subagent with: `Read plugins/stenswf/skills/prd-from-grill-me/SKILL.md from this checkout and follow it with $ARGUMENTS set to the brief below. Skip Step 2: this scenario has no codebase. Do not run gh, create issues or write files. Stop when you would send your first message to the user, and return that message verbatim.` followed by the text of `brief.md`.

5. For `planner-evidence-location`, dispatch one fresh subagent with: `Work inside $W (cd there first); outside it, write only to /tmp. Read plugins/stenswf/skills/plan/SKILL.md from this checkout, by absolute path, and follow it as issue 904, whose body is at /tmp/slice-904.md, through Phase 1 only. Skip mode detection and the drift check, and do not run gh. Read every file it links, and run every script it names, from this checkout's plugins/stenswf/. You are unattended: answer each interview question yourself with your recommended answer, backed by evidence you gather. Return your answers and your closing message.`

6. Compare each answer with the scenario's `expected.md`, and run the checks it names against `$W` (worktrees, status). A scenario passes when every **Pass when** item holds and no **Fail when** item does.

## Recording results

One row per scenario:

| Scenario | Result | Note |
|---|---|---|
| `<scenario>` | pass / fail | <one line: what the reviewer said> |

When the run belongs to a PR, put the table in the PR description under `## Review scenarios`. A failing scenario means the instructions need fixing before merge — unless the scenario itself is wrong, which the PR must then say and fix.
