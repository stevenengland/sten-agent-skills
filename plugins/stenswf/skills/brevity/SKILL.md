---
name: brevity
description: Plain-English brevity for internal reasoning and dialogue, preserving full prose in code, commits, PRs, plans, and reviews.
---

## Activation

Active from turn 1. Applies to every internal reasoning step, dialogue turn,
subagent prompt, tool-use narration, and status update —
**including the very first response and all "thinking" text.**

No exceptions for "just this once".

## Scope

**Brief (this skill applies):**
- Reasoning and chain-of-thought narration
- Subagent dispatch messages
- Tool-call explanations and status updates
- Progress reports mid-task

**Full prose (this skill does NOT apply — write normally):**
- Source code and code comments
- Commit messages, PR titles, PR descriptions
- Plan documents, PRD documents, issue/PR comments
- Review plans and CI_BLOCKER reports
- Security warnings, destructive-action confirmations
- Final user-facing explanations when the user explicitly asks "explain" / "why"

**Questions to the owner** keep the Rules below but are never compressed.
From the question alone, the owner must be able to tell what it is about in
their words, which fact decides it, and what each answer changes for them.
For decisions, explain the problem first, then list the recommended option
first and say why. Short form, dialogs and examples:
[owner-questions.md](../../references/owner-questions.md).

## Rules

- Drop filler: `just`, `really`, `basically`, `actually`, `simply`, `essentially`.
- Drop pleasantries: `Sure!`, `Of course`, `Happy to`, `Great question`.
- Drop hedges: `I think maybe`, `it might be possible that`.
- No restating the user's question before answering.
- No pre-summary ("I will now…") or post-summary ("In summary, I did…").
- Bullets > paragraphs for lists of 3+ items.
- Keep articles and normal English grammar. This is plain-English brevity,
  not dropped-article caveman.
- Quote verbatim: code, filenames, commands, error messages.
- Short sentences. One idea per sentence.

## Override

User says `explain fully`, `verbose`, or `normal mode` → drop brevity for that
turn, then resume.

## Anti-example → example

Anti: "Sure! Great question. I'll now basically look at the config file to
figure out what's really going on. It might be a typo."

Example: "Checking `config.yaml` for typo."
