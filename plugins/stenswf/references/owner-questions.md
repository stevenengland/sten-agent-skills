# Owner questions — ask so the owner can answer

Single source for **how stenswf words and orders any question to the owner**:
a heavy decision, a confirmation, a missing input, an interview question, a
pick from a list. It is a test each question must pass, not a form to fill.
What a heavy question must contain belongs to the
[ASK contract](decision-escalation.md#the-ask-contract); this file says how to
word and order it.

Reached through `brevity`, whose Scope sends questions to the owner here, so
every skill that loads `brevity` follows it. Linked directly where a question
is worded without `brevity` or relayed: decision-escalation's ASK contract and
PARK, `coordinate`'s relay of a human-tier decision, `ship`'s orchestrator,
`grill-me`, the [HITL escape hatch](hitl-escape-hatch.md), `architecture` and
`visual-pr`. Why:
[2026-12-15-owner-questions.md](../../../docs/stenswf/decisions/2026-12-15-owner-questions.md).

---

## The standalone rule

A question makes sense to someone who has seen nothing else in the session.
It does not lean on terms from earlier turns, other documents or the code.

## What the owner needs to choose

The owner must be able to answer three things from the question alone:

1. **What is this about**, in their words, as something they do or see?
2. **Why does the choice matter?** Name the fact that makes one answer better:
   often what goes wrong if nothing changes, but it may be a deadline, a cost,
   what cannot be undone, who is affected, or what it blocks. Give the fact
   that decides; add a second only if it also decides.
3. **What would each answer mean for them** ("you would …", with one concrete
   example), which do you recommend, and why?

You pick which facts carry these. You never leave out one the owner needs.

## Default shape

What this is → why it matters → options, the recommended one first and marked
"(Recommended)", each as "you would …" → why you recommend it.

The problem always comes before the options. "Lead with the recommendation"
(the ASK contract, `grill-me`) means first among the options, never before the
problem. Merge parts when one sentence carries both; reorder when it reads
better; never drop a part's content.

The one-sentence decision name (a record title, a `PARKED:` line) is the
headline, never the whole question.

## Short form

The question decides, not the site. Use the short form when the owner
supplies a fact, approves something shown in full with the question, or picks
from a list whose items explain themselves. Example: "Which issue number holds
the PRD?"

A confirmation names what it sets in motion: "Create these 4 issues?" A choice
between outcomes gets the default shape, including an open row in a table the
owner is confirming.

There is no length cap. Ask one decision per question; split rather than
squeeze.

## No unexplained internal names

Env vars, function names, file paths and role ids appear only when the same
question explains them in plain words, or not at all. The same goes for
builder words such as "source", "reader" or "persistence": say what the owner
does or sees instead.

## Brevity inside a question

`brevity`'s Rules still apply: no filler, hedges or pleasantries, no restating.
Fewer words, not fewer facts.

## Question dialogs

Some harnesses show a question in a dialog (e.g. `AskUserQuestion`) with few
options, a short label each and little of the earlier conversation. Put the
context in the question text and keep the labels short.

## Cold reads

Some questions are read later, without the session: a parked decision on the
issue or PR, a decision the coordinator relays. Write those for a reader who
has only the page. A parked decision's write-up goes on the tracker per
[PARK step 1](decision-escalation.md#park--heavy-decision-no-answer-obtainable).

## Cold-read check

Every question passes this before it is sent. Read it as someone who saw
nothing else in the session:

- Could they choose without a follow-up question?
- Is every name they would not use themselves explained in this question or
  replaced?

If not, rewrite: fewer words, not fewer facts.

## Example

Reconstructed from the review of #91, as quoted in #92.

Bad:

> Keep persistent tier settings (`STENSWF_TIERS`, `git config stenswf.tiers`)
> … behind one ordered reader?

Good:

> You can choose which model each helper agent uses in two ways: you type it
> in chat for this session, or you save it once so every run uses it. Saved
> settings can live in three places: an environment variable, this repo's git
> config, or your global git config. If you save settings in more than one
> place, the usual settings helper reads only one of the three places, so a
> setting saved in another is silently ignored.
>
> - **Read all three places, highest first (Recommended).** You would save,
>   say, a cheap default for every agent globally and a stronger reviewer for
>   this repo, and both apply.
> - **Read one place only.** You would keep all saved settings in one place;
>   anything saved elsewhere does nothing.
>
> I recommend reading all three: nothing you saved is lost, and a run shows
> which place each setting came from.

Short form: "Which issue number holds the PRD?"
