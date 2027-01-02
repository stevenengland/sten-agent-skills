# Owner questions — ask so the owner can answer

Use this guide for every owner question or approval, including new decisions
during PR review. Ask those separately from the PR description.
For heavy decisions, also follow the [ASK contract](decision-escalation.md#the-ask-contract). Why:
[2026-12-15-owner-questions.md](../../../docs/stenswf/decisions/2026-12-15-owner-questions.md).

---

## The four-part rule

Assume the owner knows the business but has seen none of the investigation,
thread, code or earlier conversation. Check available evidence first. Ask
only for the judgment or information the owner still needs to supply.

On opening, switching or resuming a topic, set the scene. On a follow-up,
restate only the facts and earlier answers the new decision depends on.
From the question alone the owner can tell:

1. **What this is about**, in their words: what they want to do, what
   happens today and where the gap or uncertainty lies. Distinguish what
   someone reported, what you verified and what remains unknown.
2. **Why it matters**: the fact that makes one answer better. Often that is
   what goes wrong if nothing changes, but it may be a deadline, a cost, what
   cannot be undone, who is affected, or what it blocks. Connect the relevant
   finding or earlier decision to the choice now.
3. **What each answer changes for them**: each option as "you would …", with
   one concrete example. The recommended option comes first, marked
   "(Recommended)".
4. **Why you recommend it.** When citing a precedent, name who uses it, what
   they do in plain words, and why it fits this decision.

For approvals say what the owner authorizes, what happens next and any
consequential side effects, such as closing a report or creating tickets.

Then ask the question itself. The problem comes before the options. Merge
parts when one sentence carries both; never drop a part's content. A
one-sentence decision name (a record title, a `PARKED:` line) is a headline,
never the whole question.

Env vars, function names, file paths, role ids and builder words such as
"source", "reader" or "persistence" appear only when the same question
explains them in plain words; otherwise say what the owner does or sees.
`brevity`'s Rules still apply: no filler, hedges or pleasantries. Fewer words,
not fewer facts. There is no length cap: ask one decision per question, and
split rather than squeeze.

## Before sending

Silently check only the text the owner will see, including visible options.
Could they explain what is happening, why it matters, what they must decide
and what their answer changes without opening a link or reading prior turns?
Supply missing facts. Say when a necessary fact is unknown. Use links for
verification. No fixed headings, length or repeated project summary needed.

## Short form

For a simple factual request, self-explanatory confirmation or fully
described list, one line can be enough. "Which issue number holds the PRD?"

- A confirmation names what it sets in motion: "Create 4 issues, one per
  slice of the PRD?"
- Each choice in a list names its item and what it gains the owner, never
  "these" or "the above".
- An open row in a table the owner is confirming is a choice between
  outcomes: it gets the four-part rule.

## Dialogs, parked decisions and relays

- Some harnesses show a question in a dialog (e.g. `AskUserQuestion`) with
  few options, a short label each and little of the earlier conversation. Put
  the context in the question text and keep the labels short; each option's
  "you would …" goes in its description, where the facility has one.
  Otherwise include consequences in the question itself.
- While workers run, ask in a normal message, never in a dialog: a worker's
  report or a restart closes the dialog, and the question is lost. Number the
  questions and letter their options, so that one line answers them all
  ("1a, 2b"). Each question still follows the four-part rule. A dialog is fine
  in a run without workers.
- A parked decision is read later, on the issue or PR, with only that page:
  write it per
  [PARK step 1](decision-escalation.md#park--heavy-decision-no-answer-obtainable),
  and say how to answer and what happens once the owner does.
  When reopening it, check what changed and include the still-relevant
  background in the new question, even if the original comment is linked.
- A relayed decision is reworded from what the worker sent, never forwarded
  in its wire format. Retrieve any missing background or evidence from the
  worker before asking or parking. Never invent facts.

## Example

Reconstructed from the review of #91, as quoted in #92.

Bad:

> Keep persistent tier settings (`STENSWF_TIERS`, `git config stenswf.tiers`)
> … behind one ordered reader?

Good:

> You can choose a model for each helper in chat for this run, or save your
> choices for future runs. If you save a stronger reviewer for this project,
> should other helpers still use your usual lower-cost model?
>
> - **Yes, combine saved choices (Recommended).** You keep your usual model
>   for other helpers without copying it into every project. For each helper,
>   we use the first match in your environment settings, then this project's
>   settings, then your personal defaults. Each run shows which setting won.
> - **No, use only the first place with settings.** You'd need to repeat your
>   usual model there too, or the other helpers would use the built-in
>   defaults.
