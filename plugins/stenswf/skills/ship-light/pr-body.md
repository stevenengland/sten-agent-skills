# ship-light — PR evidence template

Write this to `.stenswf/$ARGUMENTS/pr-evidence.md` at Phase 4. Plain
sentences, no brevity compression. `visual-pr` (body-only mode) appends it
byte for byte below its own **Why the change**, **Special things to note**
and **Change outline** sections, after the closing line
`Closes #$ARGUMENTS`. `## Notable assumptions` is omitted entirely if
Phase 3 recorded none.

The evidence is capped at 2,500 bytes by the
[PR body budget](../../references/pr-ci-merge.md#pr-body-budget): one line
per item, tests as a count per test file, no Before/After blocks, and
nothing that repeats the diff.

```
## Validation
- `<test command>` — <result, e.g. "41 passed">
- `<lint / build command>` — <result>
- <manual check, or what validated a change that needed no new test>

## Tests added (red → green)
- `<test file>` — <n> tests

## Not run yet
<each pending check, added by the command of behavior-change-signal.md#a-check-still-to-be-run; else omit section>

## Notable assumptions
- <only include if silent assumptions were recorded; else omit section>
```

What the old *Summary* bullets carried now has a home of its own: *what
changed* is visual-pr's **Change outline**, *how it was tested* is
`## Validation` (an [approved verification decision](../../references/behavior-change-signal.md#no-meaningful-automated-test)
included) plus `## Tests added (red → green)`, and a notable
trade-off goes under **Special things to note**.

`## Decisions` is appended below the whole body by
[../../scripts/publish-decisions.sh](../../scripts/publish-decisions.sh)
at Phase 4, one line per decision, except in a
[PRD-scope](../../references/pr-ci-merge.md#prd-scope) PR, which carries
none. Do not hand-write it, and do not edit inside its
`<!-- stenswf:decisions:… -->` markers; later refreshes replace whatever
sits between them.

The two sections sit next to each other and are not the same thing.
`## Notable assumptions` is a transient review surface for silent
"mirror the analog" guesses; `## Decisions` lists the durable anchor —
rejected alternatives that pass the grep-blame + surfaces test — whose
full entries are on the issue's decisions comment. An assumption that
turns out to have been a decision belongs in the anchor, not here.
