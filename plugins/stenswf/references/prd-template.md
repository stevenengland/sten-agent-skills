# PRD body template

Used by `prd-from-grill-me` at Step 5. Substitute `<PRD_BASE>` with the
actual SHA. The issue number is assigned when the issue is created; the
front-matter has no field for it.

```markdown
<!-- stenswf:v1
type: PRD
class: capability
prd_base_sha: <PRD_BASE>
request_ref: <the original request's issue number; omit the line without one>
-->

## Problem Statement

The problem that the user is facing, from the user's perspective.

## Solution

The solution to the problem, from the user's perspective.

## User Stories

Numbered list. Each in the format:

1. As an <actor>, I want a <feature>, so that <benefit>

Cover all aspects of the feature extensively.

## Implementation Decisions

- Modules to build/modify
- Interfaces being modified
- Technical clarifications
- Architectural decisions
- Schema changes
- API contracts
- Specific interactions
- Why this is the best solution for the underlying problem, the architecture and the business rules, and its trade-off against the strongest plausible alternative

Do NOT include specific file paths or code snippets — they go stale fast.

## Change outline

Optional. The planned shape, illustrative only: it adds no obligations —
Acceptance criteria and Conventions are authoritative. Use any `show-me`
view that clarifies (file tree, call tree, pseudocode, data flow, types,
Mermaid, `diff`) in fences GitHub renders — never HTML, no line numbers.
Unlike Implementation Decisions, it may name modules or files. Usually the
design agreed in Step 4, kept as a renderable view (translate an accepted
HTML view rather than pasting it). `prd-to-issues` may trim it into slices.

## Conventions

Bikeshed decisions resolved upfront so individual slices do not
re-litigate them. `prd-to-issues` copies this section verbatim into
every slice's body as `## Conventions (from PRD)`. Plans and ship
dispatches read it as hard spec.

- One bullet per decision. Concrete and terse.
- If nothing qualifies, write exactly:
  `None — slice-local decisions only.`

## Out of Scope

Explicitly list what this PRD does NOT cover. Prevents slice scope-creep.

## Testing Decisions

Test strategy at PRD scope (integration boundaries, happy-path
coverage targets). Not test case enumeration.

## Invariants Preserved (refactor / bug-brief only)

Optional. Required when `class: refactor` or `class: bug-brief`.
List behaviors that MUST stay unchanged (e.g. "public API stable",
"all green tests stay green", "persisted state shape unchanged").

## Risks of Not Doing This (refactor only)

Optional. For `class: refactor` PRDs that lack user-stories, document
what continues to break / drift if this work is deferred.
```

## Class shapes which sections carry the load

| Class | Required | N/A or de-emphasised |
|---|---|---|
| `capability`  | Problem, Solution, User Stories, Implementation Decisions, Conventions, Out of Scope, Testing Decisions | Invariants Preserved, Risks of Not Doing This |
| `integration` | Problem, Solution, Implementation Decisions, Conventions, Out of Scope, Testing Decisions | (User Stories optional) |
| `migration`   | Problem, Implementation Decisions, Invariants Preserved, Conventions, Out of Scope, Testing Decisions | (Solution may be a sequenced rollout) |
| `refactor`    | Problem, Implementation Decisions, Invariants Preserved, Risks of Not Doing This, Conventions, Out of Scope, Testing Decisions | User Stories (replaced by Invariants) |
| `bug-brief`   | Problem (= report summary), Root Cause, Implementation Decisions, Invariants Preserved, Conventions, Out of Scope, Testing Decisions | User Stories, Solution (the slice IS the solution) |

`## Change outline` is optional for every class: recommended for `capability`, `integration` and `refactor`, rarely needed for `migration` and `bug-brief`. It is never a gate for `review` or `apply`.

For `class: bug-brief`, see also
[bug-brief-class.md](bug-brief-class.md) for the section-by-section
spec, the `## Root Cause` block, and `affects_prd` semantics.

## Post-create step

The `prd_base_sha` front-matter field is the durable anchor for
`review` and `apply` in PRD-mode (and bug-brief-mode). No remote tag is
created.
