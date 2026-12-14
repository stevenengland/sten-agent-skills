# Owner-intent sheet — <feature title>

Your answers, as the owner, to the business questions the workflow skills
will put to you about the feature in the seed issue. Write it before the run
and keep it short: one numbered item per answer, in plain words. Workers and
the coordinator never see this file; only the simulated owner reads it, and
a question it does not cover gets the most conservative answer (keep, don't
delete, don't widen scope, change nothing automatically). See
[owner-intent.example.md](owner-intent.example.md) for a filled-in sheet.

Delete the prompts in italics as you answer them. Leave an item out rather
than guess; an uncovered question is a finding, a guessed answer is not.

## What the owner wants

1. **Problem and users:** *who has the problem, what they do today, and what
   should be different afterwards.*
2. **Done means:** *what a user can do when this is delivered; how you would
   check it yourself.*
3. **In scope:** *what the feature covers.*
4. **Business rules:** *the rules that decide the outcome (what counts as X,
   when Y applies), with the edge cases you know of: missing data, unknown
   state, a lookup that fails, a repeat run.*
5. **Destructive or irreversible actions:** *anything that deletes, moves,
   overwrites, closes or publishes; whether it is allowed at all, and the
   safeguards (a preview first, an explicit flag, a backup, skip when the
   target exists).*
6. **Defaults and opt-ins:** *what happens with no options given; what needs
   an explicit choice.*
7. **Failure behaviour the user sees:** *what the user is told when something
   fails, and whether one failure stops the rest.*
8. **Never touched:** *files, folders, data or behaviour the feature must
   leave alone.*
9. **Automation vs manual:** *whether it runs only when the user asks, or
   also on its own (from another command, a hook, a schedule).*
10. **Shape:** *a script, a command, a skill, a config option or a change to
    an existing one, if you have a view; otherwise "not the owner's call".*
11. **Documented where:** *where users already look for this topic, and how
    much text it deserves.*
12. **Out of scope:** *what the feature must not grow into.*

## Not the owner's call

*What you leave to the workflow. Keep the default below unless you care
about one of these; move anything you do care about into a numbered item.*

Names, flags, exit codes, file layout, test structure, slicing, and how the
output is laid out beyond what the numbered items say it shows: the owner
answers "your call; follow the repo's existing scripts". A skill that asks
the human any of these has asked a question it should have settled itself,
and the journal records it.
