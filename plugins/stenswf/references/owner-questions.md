# Owner questions — ask so the owner can answer

Single source for **how stenswf words and orders any question to the owner**:
a heavy decision, a confirmation, a missing input, an interview question, a
pick from a list. What a heavy question must contain belongs to the
[ASK contract](decision-escalation.md#the-ask-contract); this file says how to
word and order it. Why:
[2026-12-15-owner-questions.md](../../../docs/stenswf/decisions/2026-12-15-owner-questions.md).

---

## The four-part rule

From the question alone, the owner can tell:

1. **What this is about**, in their words: something they do or see.
2. **Why it matters**: the fact that makes one answer better. Often that is
   what goes wrong if nothing changes, but it may be a deadline, a cost, what
   cannot be undone, who is affected, or what it blocks. Give the deciding
   fact; add a second only if it also decides.
3. **What each answer changes for them**: each option as "you would …", with
   one concrete example. The recommended option comes first, marked
   "(Recommended)".
4. **Why you recommend it.**

Then ask the question itself. The problem comes before the options: "lead
with the recommendation" means first among the options. Merge parts when one
sentence carries both; reorder when it reads better; never drop a part's
content. A one-sentence decision name (a record title, a `PARKED:` line) is a
headline, never the whole question.

Env vars, function names, file paths, role ids and builder words such as
"source", "reader" or "persistence" appear only when the same question
explains them in plain words; otherwise say what the owner does or sees.
`brevity`'s Rules still apply: no filler, hedges or pleasantries. Fewer words,
not fewer facts. There is no length cap: ask one decision per question, and
split rather than squeeze.

## Short form

The question decides, not the site. When the owner supplies a fact, approves
something shown in full with the question, or picks from a list whose items
explain themselves, one line is enough: "Which issue number holds the PRD?"

- A confirmation names what it sets in motion: "Create these 4 issues?"
- Each choice in a list names its item and what it gains the owner, never
  "these" or "the above".
- An open row in a table the owner is confirming is a choice between
  outcomes: it gets the four-part rule.

## Dialogs, parked decisions and relays

- Some harnesses show a question in a dialog (e.g. `AskUserQuestion`) with
  few options, a short label each and little of the earlier conversation. Put
  the context in the question text; keep the labels short.
- A parked decision is read later, on the issue or PR, with only that page:
  write it per
  [PARK step 1](decision-escalation.md#park--heavy-decision-no-answer-obtainable),
  and say how to answer and what happens once the owner does.
- A relayed decision is reworded from what the worker sent, never forwarded
  in its wire format. Never invent a fact: when the deciding fact is missing,
  get it from the worker.

## Before you send

Read the question as someone who saw nothing else: no earlier turns, no
other documents, no code.

- Could they choose without a follow-up question?
- Does it end in a question they can answer?
- Is every name they would not use themselves explained or replaced?

If not, rewrite: fewer words, not fewer facts.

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
