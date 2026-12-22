# Manual: a simulated run of a new feature

For the person who wants to see how the stenswf workflow handles a feature
before doing it for real. The [README](README.md) describes the harness and
its scripts; the [runbook](run-kit/RUNBOOK.md) is the step-by-step the
assistant follows. This page says what a run is, what you must provide,
what you get back and what it costs. The last section is the assistant's
intake checklist.

## What a simulated run is

A simulated (dry) run takes one raw feature request through the whole
stenswf route — triage-issue → prd-from-grill-me → prd-to-issues → per
slice plan or plan-light → ship or ship-light → review-loop ↔ apply-loop →
merge — and records what happened.

- **Frozen plugin.** The skills run from a copy of `plugins/stenswf` at one
  SHA, so the result describes that commit. The copy leaves out earlier
  runs' evidence, as the repo under test does (below).
- **Throwaway world.** The repo is a disposable clone pushed to a local bare
  remote, and `gh` is a fake GitHub. Setup drops earlier runs' evidence
  from that repo and from the frozen plugin copy (every directory under `tests/scenarios/`, such as
  `full-prd-runs/` with a past owner-intent sheet and acceptance reports),
  so workers cannot take a past run's answers as precedent; see the
  README's [Setup](README.md#setup). Workers and relays get a harness-local
  `PATH` that puts the fake `gh` first, and a preflight aborts a dispatch if
  `gh` would resolve anywhere else (exact commands in the README and
  runbook). Nothing reaches the real repo or real GitHub; merges are done
  by a script standing in for the human.
- **Simulated owner.** A separate agent answers the questions the skills put
  to the human, only from your owner-intent sheet.
- **What it finds:** workflow friction (stalls, misread instructions,
  workarounds, questions the skills should have settled themselves), and
  whether the delivered feature matches your intent, checked by an evaluator
  that implemented nothing.
- **What it is not:** a per-commit test, a CI suite, a controlled benchmark
  or a model comparison. One run is one sample; the code it delivers lives
  only in the harness unless you take it out.

Two modes, run on the same seed one after the other:

- **Attended (run A).** A human answers every question (here the simulated
  owner, through the main session as relay). Repo defaults: one PR per
  slice.
- **Coordinated (run B).** The main session coordinates per the
  [coordinate](../../skills/coordinate/SKILL.md) skill: it answers
  coordinator-tier decisions itself and sends human-tier ones to the owner.
  #86 ran it with one PRD-scope PR.

## How to ask for one

Say what you want run and how, and give the inputs below. For example:

- "Do an attended dry run of the feature in `~/notes/export.md`. Owner
  sheet: `~/notes/export-owner.md`."
- "Coordinated dry run of this request with `prScope=prd`, report only, no
  PR: <request text>. My owner sheet is attached."
- "Run both modes on the request in issue-draft.md at the current HEAD, as
  #86 did, and fix the findings on the branch."

The assistant then asks, in one message, for whatever is missing.

## What you must provide

### (a) The feature request

The raw request as a user would file it: the problem, what they want, the
open questions. It need not be stenswf-shaped; triage-issue does that. Give
a title too, or the assistant derives one from the request. The body
replaces the harness seed `seed/issue-1.md` and the title replaces
`seed/issue-1.title` (one line), both inside the built harness; then the
seed is rebuilt:

```bash
cp <request.md> "$IT/seed/issue-1.md"
printf '%s\n' "<title>" > "$IT/seed/issue-1.title"
"$IT/reset.sh" --reseed --clear-log
```

### (b) The owner-intent sheet

Your answers to the business questions the skills will ask: copy
[run-kit/owner-intent.template.md](run-kit/owner-intent.template.md) and
fill it in. [run-kit/owner-intent.example.md](run-kit/owner-intent.example.md)
is the sheet for the harness's default seed. The template asks for:

- problem and users; what "done" means
- scope and out of scope
- business rules and edge cases
- anything destructive or irreversible, and its safeguards
- defaults and opt-ins
- the failure behaviour the user sees
- what must never be touched
- automation vs manual
- the shape (script, skill, option), if you have a view
- where it is documented
- a "Not the owner's call" section: what you leave to the workflow (names,
  flags, exit codes, test structure, slicing)

The owner answers only from the sheet. A question it does not cover gets the
most conservative answer and is logged as uncovered, so write what you know
and leave out what you would guess.

**Keep the coordinator blind.** In a coordinated run the main session
answers coordinator-tier decisions; if it knows your intent, those answers
are biased toward it and the run overstates how well the workflow decides on
its own. That was the main bias in #86's run B.

- **Best:** give a file path, or attach the file. The assistant copies it
  with `cp` into its private directory without reading it, and hands the
  path only to the simulated-owner agent.
- **Otherwise:** answer the assistant's questions in chat. The assistant then
  writes the sheet itself, and records in the run journal, before the run,
  that the coordinator is not blind. The report lists it as a limit.

### (c) Choices, with defaults

| Choice | Default |
|---|---|
| Which runs | Both: attended (A), then coordinated (B), on the same seed |
| Policy per run | A: repo defaults (`prScope=slice`, `ciMode=watch`). B: `prScope=prd`, `ciMode=watch` |
| Plugin SHA under test | `HEAD` of the source repo |
| Model and effort | The host's strongest model for every agent; each worker at its role's default effort ([routing](../../README.md#recommended-tier-routing)). #86 ran its workers at medium effort, so any cost estimate taken from it is a lower bound. Tiers the skills name are recorded when the host cannot honour them |
| Review pair per slice PR | Yes: review-loop and apply-loop on every PR the run opens |
| Budget | About one #86 run per mode (see Cost); the stall watch stops a worker idle for 20 minutes |
| Acceptance | An evaluator reads and runs the delivered code against your sheet and builds its own test cases. `fixtures.sh` covers only #86's feature (the `.stenswf/` cleanup); give fixtures if you have them |
| Findings | Your standing rule: fix each finding right away on the branch and annotate the report with the fix. Alternative: report only |
| Pull request | None: the report and evidence are committed on a branch, and a PR is opened only if you ask |

## What you get back

Per #86 ([full-prd-runs.md](../scenarios/full-prd-runs.md)):

- **A report** under `tests/scenarios/`: setup, limits, each route skill per
  run as passed, passed with intervention, failed, blocked or not exercised,
  and the delivered feature.
- **Acceptance verdicts:** Accepted, Accepted with defects or Rejected, with
  Pass / Partial / Fail per numbered item of your sheet, and product defects.
- **A findings catalogue:** skill and workflow findings with file:line
  evidence, severity and source (worker note, audit, or both), harness
  findings kept apart, and the fix commit or "report only" for each.
- **Metrics:** tokens per agent, slice, skill invocation and review cycle;
  wall time; human interventions per slice; relay or coordinator overhead.
- **Evidence:** the sheet, seed, journals, audits, acceptance reports,
  friction notes and the skills' feedback logs, committed beside the report.

## Cost

From #86, per run:

- about 80–95 M subagent tokens plus about 60 M for the main session (mostly
  cache reads)
- 1 to 2.5 hours of wall time; slice-scope PRs (one review cycle per slice)
  are the slow end

Both modes together cost roughly 300 M tokens and most of an afternoon. The
main session must stay up for the whole run: it relays, coordinates and
merges.

## Host requirements

Git 2.38 or later (the harness merges diverged PRs with `git merge-tree
--write-tree --name-only`), plus the tools in the runbook's
[prerequisites](run-kit/RUNBOOK.md#prerequisites). The harness's setup and
preflight refuse an older Git with a message naming the minimum.

## Cleanup

After the evidence is committed, remove the harness and the assistant's
private directory as the README's Teardown says. The report, journals and
acceptance reports stay in the repo; captures, transcripts and fixtures do
not.

## Intake checklist for the assistant

You are the assistant asked for a simulated, dry or full run. Follow these
rules before you build the harness.

1. Check every input in "What you must provide" against what the user has
   given: the request, the title, the owner sheet, and each choice in (c).
2. For each one not given, ask. Ask all missing questions in **one**
   message, grouped as below, each with the default you would use and why.
3. Never invent a business answer. The request and the sheet are the user's;
   only the choices in (c) have defaults.
4. Never read the owner sheet. Copy it with `cp` into the private directory
   (`$PRIV`, outside the harness) and give its path only to the owner agent.
   Do not open it to check it; the owner agent says if it is unreadable.
5. If the user cannot supply a sheet, offer to interview them from the
   template, write the sheet from their answers, and record in the journal,
   before the run, that the coordinator is not blind.
6. Do not start until the user has answered or accepted the stated defaults.
   Silence on a question is not acceptance.
7. Check the [host requirements](#host-requirements) (`git --version` at
   least 2.38) before you build the harness; if they are not met, say so in
   the intake message instead of starting.
8. Then follow the [runbook](run-kit/RUNBOOK.md).

The questions:

**Feature**

- What is the feature request, as a user would file it? (A file path or the
  text.)
- What title should the issue have? Default: one derived from the request,
  shown to you first.

**Owner intent**

- Where is your owner-intent sheet? Give a path or attach it; I will copy it
  without reading it, so the coordinator stays blind. No sheet yet: fill in
  `run-kit/owner-intent.template.md`, or let me interview you, in which case
  I write the sheet and the report says the coordinator was not blind.

**Runs and policy**

- Which runs: attended, coordinated, or both? Default: both, as #86, since
  they exercise different paths.
- Which policy per run? Default: attended `prScope=slice`, coordinated
  `prScope=prd`, both `ciMode=watch`, so the two PR scopes are both covered.
- Which plugin SHA do I test? Default: the source repo's `HEAD`.
- Which model and effort? Default: the strongest model I have, each worker at
  its role's default effort
  ([routing](../../README.md#recommended-tier-routing)). #86 ran its workers
  at medium effort, so any cost estimate taken from it is a lower bound.
- Should every slice PR get review-loop and apply-loop? Default: yes; that
  is where most findings were in #86, and the largest share of the cost.

**Budget**

- What time and token budget per run? Default: about 150 M tokens and
  2.5 hours per run, the #86 figures; I stop a worker idle for 20 minutes
  and tell you if a run will clearly overrun.

**Acceptance and results**

- How should acceptance be checked? Default: an evaluator that reads and
  runs the delivered code against your sheet and builds its own cases,
  since `fixtures.sh` fits only #86's feature. Do you have fixtures or
  test data to use instead?
- What happens to the findings? Default: your standing rule, fix each right
  away on the branch and annotate the report; or report only.
- Should I open a PR? Default: no; I commit the report and evidence on a
  branch and tell you its name.
