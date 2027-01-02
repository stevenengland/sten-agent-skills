# plan — task fragment template

Used by `plan` Phase 2 when materialising `.stenswf/$ARGUMENTS/tasks/T<id>.md`.

Tasks are **vertical slices**. Soft cap: >5 test cases or >4 files → split.
A task file has at most 200 lines.

IDs are gap-numbered from `T10` stepping by 10. The final task is
always a documentation task (T<last>).

**AC mapping.** Each AC sits on exactly one task, which carries one
`Done when: (AC<n>)` line per AC it covers (no AC twice, none missing);
the documentation task covers none and carries an unnumbered `Done when`.
`plan-self-review.sh` enforces this, so shape the task split you take to
approval the same way.

Each file is fully self-contained — a subagent receiving only this
file plus `stable-prefix.md` must execute it correctly. Never write
"similar to Task N"; repeat what the implementer needs.

Commit subjects follow the canonical Conventional Commits spec at
[conventional-commits.md](conventional-commits.md). Allowed types for
`ship`-dispatched tasks: `feat|fix|refactor|perf|docs|test|chore|build|ci`.

## Body (full prose — brevity does NOT apply)

```
<task id="T10" name="<slice name>" commit="<type>(<scope>): <subject>">

**Goal:** <one sentence, outcome-level>
**Files:**
- Create: `exact/path/to/new_file.py` — <responsibility>
- Modify: `exact/path/to/existing.py` — <what changes>
- Test:   `tests/exact/path/to/test_file.py`   ← only with a (behavior) AC
- Recorded: `<snapshots, goldens, baselines the change can touch>` — run: `<exactly their tests>`   ← only if any
**Pre-reading (read before editing):**
- `path/to/analogous_code.py::symbol` — existing pattern to mirror
- `tdd` skill — for every `(behavior)` AC
**Done when:** (AC<n>) <crisp criterion>   ← one line per AC this task covers

For the (behavior) ACs, per test, repeat steps 1–4:

- [ ] Step 1 — Write failing test `test_<name>` in `<test file>`:
  ```python
  def test_<name>():
      # given
      ...
      # when
      ...
      # then
      assert ...
  ```
- [ ] Step 2 — Run test, confirm it fails:
  Run: `<exact command>`
  Expected: FAIL with `<expected error substring>`
- [ ] Step 3 — Implement minimal code in `<impl file>`.
  Approach: <1–3 sentences; reference analogous symbol by path>.
- [ ] Step 4 — Run test, confirm it passes:
  Run: `<same command>`
  Expected: PASS

For the (structural) ACs, implement directly — no RED step:

- [ ] Implement the change in `<file>`.
      Approach: <1–3 sentences; reference analogous file by path>.

After all steps are done:

- [ ] Refactor within the slice. Tests stay green.
- [ ] Verify: `<targeted test command: this task's tests>` and
      `<each applicable validator for the changed files>` — all PASS.
      Never the full suite: ship runs it once, at the
      [clean-tree gate](pr-ci-merge.md#clean-tree-gate).
      If user-visible, also run: `<manual check>`.
- [ ] Commit using the task's `commit` attribute with a
      `Refs: #$ARGUMENTS T<id>` trailer:
  ```bash
  git add <paths>   # a tracked file under an ignored directory: git add -u -- <path>
  git commit -m "<commit attribute, or its live-tag adaptation>" -m "Refs: #$ARGUMENTS T<id>"
  ```
      If your prompt carried a `COMMIT TRAILERS` section, append those
      lines to the same paragraph as `Refs:` — verbatim, no blank line.
      Never call `publish-decisions.sh` from here: this file is executed
      by a subagent with no skill directory, so it has no `{plugin}` to
      call a script by (paths.md, "Subagents and coordinated briefs").

</task>
```

The opening `<task id="..." name="..." commit="...">` tag is required —
extractors may parse it.

## Conditional steps

Keep only the blocks the task's AC tags call for:

- **All `(behavior)`** — steps 1–4 per test; drop the structural
  block.
- **All `(structural)`** — the task keeps its AC mapping: `acs` is
  non-empty and `behavior_change` is `false` in the manifest. Drop the
  `Test:` line and steps 1–4; keep the one implementation step,
  refactor and `Verify:`.
- **Mixed** — keep both blocks. The full RED cycle covers only the
  `(behavior)` ACs; the `(structural)` parts are implemented directly.

Whenever the task covers a `(structural)` AC, `Verify:` names the
checks that prove
[Structural completion](behavior-change-signal.md#structural-completion).
They are a starting point; ship adds any other applicable check the
final diff calls for.

## Documentation task (always last)

The documentation task is hardcoded `behavior_change: false` in the
manifest, with `acs: []` (it has no AC of its own). The empty `acs`
array is REQUIRED — `plan-self-review.sh` validates that every
`tasks[]` entry carries an `acs` array.

```
<task id="T<last>" name="Update documentation" commit="docs(<scope>): update docs for issue $ARGUMENTS">

**Goal:** All affected documentation reflects the post-implementation state.
**Files:**
- Modify: `CLAUDE.md` — if new patterns or conventions were introduced
- Modify: `README.md` — if public shape changed
- Modify: `docs/<relevant>.md` — if applicable
**Pre-reading:** Orientation summary from Phase 1.
**Done when:** Every doc file from the orientation summary is either
updated or explicitly noted "no update needed".

- [ ] Review each file from the orientation summary's doc list.
- [ ] Update or note "no update needed" inline.
- [ ] If any doc changed, Verify:
      `<each applicable validator for the changed docs>` — all PASS.
      Doc changes meet Structural completion.
- [ ] Commit with a `Refs: #$ARGUMENTS T<last>` trailer.

</task>
```

## Prescriptiveness rules

- Test steps in `(behavior)` tasks: write the full test code. Be
  prescriptive. `(structural)` ACs get no test steps.
- Implementation steps: describe approach, point at analogous symbols.
  Do not pre-write the full implementation.
- Exact file paths and commands everywhere.
- Anchor by path, symbol (`path::symbol`) or a quoted line, never by
  line number: lines move before the task runs.
- `Expected: FAIL with` names a failure you can read off the test code:
  the assertion, error or missing symbol. Never build or run the
  implementation at plan time to make it exact; counts such as
  `# pass 6 fail 10` are not needed.
- Never: `TBD`, `TODO`, `implement later`, `similar to Task N`, test
  steps without code, references to undefined symbols.
