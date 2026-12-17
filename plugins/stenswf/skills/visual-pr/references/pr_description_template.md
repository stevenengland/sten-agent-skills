[{RELEVANT LINK}]({RELEVANT LINK})  | [{RELEVANT LINK 2}]({RELEVANT LINK 2})  | ...

Closes #{N}

{The closing line comes from the caller, e.g. "Closes #{N} (capstone cleanup).". Omit it when the PR closes no issue.}

<!-- stenswf:visual-pr:start -->

## Why the change

{Exactly one sentence explaining the problem this PR solves and what becomes possible after it ships.}

## Special things to note

- {List 1-3 reviewer-relevant warnings, migrations, constraints, deliberate omissions, or surprising decisions. Use "None." when there are no special considerations.}

## Change outline

{Use the smallest combination of the following `/show-me`-style views that explains the implementation. Prefer `diff` blocks for changes to existing shapes and complete blocks for mostly new shapes. Do not include headings for views that are not relevant.}

{...short-description...}

```diff|sql|json|etc
{Show changed SQL tables, important columns and relationships, and endpoint request/response contracts.}
```

{...short-description...}

```typescript|python|etc
{show new data structures that are key to the implementation}
```

{...short-description...}

```diff
{Show concise pseudocode for the changed behavior.}
```


{...short-description...}

```diff
{Show a shallow file tree with changed responsibilities.}
```


{...short-description...}

```diff
{Show changed React component trees, important hooks or state, and package boundaries.}
```

{...short-description...}

```diff
{Show changed call trees, call stacks, control flow, or data flow.}
```

{Tell the story in the order that makes it easiest to understand. It may make sense to show files first, or it may make sense to establish a data structure, SQL table, or API contract first. All views and subheadings are optional. Use only the views that help explain the pr, and name or order them based on the change rather than a fixed template. It should be written as one human would write to another. Use `diff` for a focused change to an existing shape. Show the complete target shape in a language-specific or `text` block when it is new, high-level, or clearer without diff notation.}

{Keep everything between the markers under 5,000 bytes; `scripts/pr-body.sh` refuses a longer region. Never list changes old beside new or file by file: the diff already shows that. A PRD-scope PR, which ships several slices of a PRD, gets one outline for the whole PRD, rewritten on each refresh.}
<!-- stenswf:visual-pr:end -->

{Evidence sections from the caller's evidence file — for example `## Validation`, `## Tests added (red → green)`, `## Notable assumptions`, `## Lint escapes`, `## Review-step absences`, `## Findings addressed`, `## Findings skipped` — appended byte for byte by `scripts/pr-body.sh compose`, never retyped. Omit when there is none. The evidence is capped too, at 2,500 bytes.}

{Leave the end of the body to `publish-decisions.sh`: it appends the `## Decisions` block between its own `<!-- stenswf:decisions:… -->` markers, one line per decision. A PRD-scope PR gets no such block. Never write that block or edit inside its markers.}
