# Decision: Owner questions (2026-12-15)

Status: **adopted**. Source: issue #92.
Rules: [owner-questions.md](../../../plugins/stenswf/references/owner-questions.md).

## Decision

**Why a test, not a form.** Questions to the owner came out cryptic:
`brevity` compressed them, and they used the builder's words. A fixed set of
fields would force one kind of fact into every question, when the fact that
decides may be a failure, a deadline, a cost or what cannot be undone. The
guide states what the owner must be able to answer and leaves the agent to
pick the facts that carry it.

**Why the problem comes first.** The owner cannot weigh options before
knowing what is wrong. The recommended option still leads the options,
marked, so the ASK contract, `grill-me` and question dialogs agree.

**Why a `Context:` line in `DECISION_NEEDED`.** A title and trade-offs can
leave out the fact that decides, and the worker that knows the code is the
only one that can supply it. The fact travels once: where the checkpoint's
recorded context already carries it, the line is left out. The relayer words
the question from it and gets a missing fact from the worker, resuming or
re-dispatching one that has exited.

**Why a plain write-up on parked decisions.** The owner reads a parked
decision cold, later. The raw envelope stays folded below it for the resumed
run.

## Rejected alternatives

- **A fixed `At stake:` field** — the owner rejected the corset; it forces one fact type.
- **No envelope change; the relayer works out the facts** — the relayer lacks the code knowledge, so the compression moves up a level.
- **The worker writes the whole owner question** — duplicates the fields; the relay rewords anyway.
- **Bottom line up front** — the answer before the problem is the cryptic one-liner again.
- **Neutral options, recommendation last** — contradicts the ASK contract, `grill-me` and the dialog convention.
- **`Context:` on every envelope** — duplicates the checkpoint's recorded context for simple coordinated confirmations.
- **A length cap** — brings back compression.
- **A direct link at every question site** — ten copies that drift; `brevity` reaches them all, and a test pins that.
