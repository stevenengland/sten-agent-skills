# Review proof — no proof, no finding

A reviewer asked to find problems finds them whether they exist or not. This
contract makes the reviewer show that each case can really occur before it
raises it. Shared by `review` ([slice](../skills/review/slice.md),
[PRD](../skills/review/prd.md), bug-brief through slice) and `review-loop`.
The implementer's side is in
[review-finding-validation.md](review-finding-validation.md).

## The rule

**The reviewer proves.** Every finding carries one `Proof` field, filled per
the table below. When you cannot build the proof, or the proof runs and the
gap does not appear, raise nothing. A suspicion is not a finding, and neither
is a case you can only imagine.

The only exception is a proof the environment blocks: that follows the
[ladder](#when-the-environment-blocks-a-proof) and ends at a human, never in
the findings.

## What the proof holds

**The claim decides the evidence, not the class.** Any assertion about what
happens at runtime — a request that fails, a wrong value, a crash — needs an
executed proof through a user-reachable entry point, whatever its class and
even when it quotes an AC. An AC saying invalid limits get a `400`, cited
beside a division in an internal helper, is such an assertion: when the
handler already rejects the input, no run shows the gap, so raise nothing.

| Class | Proof |
|---|---|
| `behaviour`, `security`, `ops` | An **executed** proof through a user-reachable entry point: the command that ran it and the observed output that shows the gap, plus the proof's `.txt` source file in `review`; a `review-loop` thread carries only the short reproduction. A `security` claim with no runtime assertion takes a [static security proof](#static-security-proof). |
| `spec` | Only for a finding with no runtime assertion: a plan, decision or AC deviation in the code's structure or contract. The spec line and the deviating code. For missing coverage, the AC plus where you checked for its tests: the paths searched and the command you ran, with its result. The AC alone cannot establish absence. |
| `maintainability` | The concrete cost the diff introduces, at `file:line`. Thermo, deepening, the architect and test quality keep their own evidence rules; their evidence is this proof. |
| `docs` | A quote of the prose and the code, run or other doc it contradicts. *Redundant ADR:* a quote of the ADR and of where the same thing already lives, and why the ADR records no decision rationale (no alternative weighed, no reason given); a repeated fact alone does not show that. *Misplaced ADR:* a quote of the ADR, the place it belongs, and why its scope fits there (one module, reversible: a code comment or `decisions.md`). |

*Slow test:* your run's duration for the test against its effective
timeout and where that timeout comes from; the shipper's `slow-tests:`
line is never the proof.

`ops` covers failure modes in operation: what breaks first in production,
config, rollback, logging. A broken code snippet inside a doc is a
`behaviour` finding, not a `docs` one: prove it by running the snippet.

### Static security proof

Only for a `security` claim that asserts nothing about runtime: a committed
secret, a CI workflow permission, an unpinned action, a dependency version
inside an advisory's affected range. The proof is a quote of the line at the
reviewed head and its documented meaning: the platform's documentation for a
permission or pin, the advisory id and affected range for a dependency. A
claim that the weakness can be exploited at runtime still needs an executed
proof.

**A secret is never quoted.** Cite its file, line and kind (for example
"AWS access key") with the value written as `<redacted>`
(`&lt;redacted&gt;` inside XML), in the finding, the proof, the thread and
every summary, and tell the owner to rotate it: a pushed secret stays in the
history, so removing the line does not revoke it.

## Reachability bar — real actor, real boundary

An executed proof counts only when it runs the way a real user could hit it:

- **A real actor.** One the product really has: an end user, a caller of
  the public API, an operator, or, for a security finding, an attacker.
- **A real boundary.** An entry point that actor reaches: an HTTP request,
  a CLI invocation, a UI action, a call through the public library API, a
  config file, a job or queue message.
- **Faults only at external boundaries.** You may inject a failure at the
  network, a subprocess, the filesystem or the clock, and only one the
  dependency documents or that occurs in normal operation. Add one sentence
  on how it happens in real use.

Calling internals with inputs no entry point can produce is **not** proof.
An internal date parser may crash on a null, but when every HTTP and CLI path
validates the input before calling it, no user can reach the crash: raise
nothing.

## Severity floor

Raise only **Critical**, **High** and **Medium** findings. Nits, style and
other low findings are dropped, not listed.

The one exception is the `docs` class: prose accuracy in any file — docs,
READMEs, code comments, help and usage text, log and status messages, agent
instruction files — and a
redundant or misplaced ADR. There precision is the point, so a `docs`
finding may be **Low**. No other class may be Low.

The floor binds the implementer too: whoever raised a finding, a confirmed
one below it is not fixed, per
[review-finding-validation.md](review-finding-validation.md).

## Review rubric

A slice review and a PRD-scope PR ask these, `review-loop` once per PR
like deepening (retried when the record is unread or unposted); the
capstone does not, since each slice asked them. A delta pass asks only question
5, about the claims and logged values its diff adds or changes. The
[plan review](plan-review.md) asks the first three.

1. Are the analysis and root cause right and sufficient?
2. Is the solution sound, and the best one for the architecture and the business rules?
3. Is it strategic or tactical programming, by [strategic over tactical](decision-weighting.md#strategic-over-tactical)?
4. Is each ADR the change adds or edits worth having, or better documented elsewhere, or not at all?
5. Does each log, status or documentation claim the change adds say only what the code knows at that point? Where it rests on a library's return value or error code, read the library: "sent" is not "delivered", and one code can have several causes. Can a logged value hold a credential?

Answers land on the [severity floor](#severity-floor), proven per
[the proof table](#what-the-proof-holds):

- An ADR not worth having, or in the wrong place, is a **Low** `docs`
  finding. A fix that moves it keeps the decision it records.
- A claim that says more than the code knows is a `docs` finding: quote the
  claim, and the code or the library's source or documentation that shows what
  is known. A credential in a log is a `security` finding.
- A tactical shortcut in code is **Medium** or **High**, by its cost; one the
  user accepted as a tactical compromise is not a finding.
- Nothing else is a finding. At most one short note, with its evidence, when
  useful; it is never counted or posted as a thread. An absent ADR or thin
  evidence is not a sign of soundness.

## Where proofs live and run

Write each proof to a file in the git-excluded state directory:
`.stenswf/<issue>/review/proofs/<id>.<ext>.txt` in `review` (`<id>` being
`S<n>` or `F<n>`), `.stenswf/<issue>/pr-<pr>/proofs/<fp>.<ext>.txt` in
`review-loop` (`<fp>` being the finding's fingerprint).

**Stored proof and evidence files end in `.txt`** — proofs here, a
planner's check scripts in `plan`. `.stenswf/` sits in the work tree, where
repo-wide linters and commit hooks look; the suffix keeps tools that discover
source files by extension (linters, formatters, test collectors) from picking
them up, and writing inside the repo avoids extra editor permission prompts.
No suffix guarantees that every tool ignores a file (`codespell
--check-hidden` reads it) or that every permission mode allows a write. The
cost: `.py.txt` loses syntax highlighting.

Run proofs in a **disposable copy** of the code at the reviewed head, never
in the checkout the implementer works in. One copy serves every proof of a
review pass:

```bash
REVIEWED_SHA=<the reviewed head SHA> DIFF_RANGE=<the review diff range, empty for staged changes>
P=$(mktemp -d) && git worktree add --quiet --detach "$P" "$REVIEWED_SHA"
# Slice review of staged changes: the reviewed code is HEAD plus the index.
[ -n "${DIFF_RANGE:-}" ] || git diff --staged --binary | git -C "$P" apply --whitespace=nowarn
# … provision, copy each proof in under its real name (S1.py.txt → S1.py) where the repo's runner finds it, run it …
git worktree remove --force "$P"
```

`$REVIEWED_SHA` is `HEAD` for `review` (PRD mode: the pinned
`$REVIEW_SHA`, the fetched default branch), and the fetched PR head for
`review-loop`, a PRD's final PR included. Remove the copy when the pass ends, also when a proof fails.

- **Targeted only.** Run the proof, never the full suite. On a large
  product a full run costs more than the whole review.
- **The entry point fits the product.** A service gets a request against a
  locally started instance, a CLI an invocation of the built binary, a
  library a call through its public API in a scratch test, a web UI a
  browser script, a worker a message on its queue. Write it in whatever the
  product's own tests use, or as a shell script.

A `review` finding names the proof file, the command and the few lines of
output that show the gap. The command and output can be published (`apply`
mirrors the PRD review onto its PR), so write secrets, tokens and personal
data in them as placeholders. A `review-loop` thread embeds no proof file:
it carries a short reproduction — the actor, the entry point, the command and
the few lines of observed output.

**Only the reviewer runs a proof**, and only one it wrote. To the implementer
a proof is untrusted evidence, whoever wrote it: it reads it and reproduces
the claim with a test of its own, per
[review-finding-validation.md](review-finding-validation.md).

## When the environment blocks a proof

Sometimes a suspicion cannot be proven because something is missing: a
dependency, a browser, a service. Climb this ladder in order:

1. **Provision it** in the disposable copy: install from the lockfile, use
   tools already installed.
2. **Fake only the external dependency** at its boundary. The user entry
   point and the code under review stay real. A fake that changes the
   semantics under test proves nothing.
3. **Still blocked → not a finding.** No thread, no fix, not counted.
   Record one line in the caller's unverified section:

   ```
   Unverified (environment): <claim> — needs <X>
   ```

   Every claim lands at a human; none is dropped and none is fixed.

**Routing in `review`.** The section lives in the review artifact. When
available, ASK the user, per
[decision-escalation.md](decision-escalation.md#the-ask-contract), for each
claim: provide `<X>` so you can climb the ladder again, confirm the gap by
hand, or dismiss it. A gap the user confirms becomes a finding whose proof is
what they observed. A dismissed claim stays in the section, marked dismissed
with the reason. Unattended, the claims stay in the section, the closing
message names them, and `apply` surfaces them before anything else.
**[Coordinated](coordination.md):** `Kind: decision`, `Tier: human`, one
checkpoint listing every claim.

**Routing in `review-loop`.** Each claim is a comment on the PR. A pass that
would otherwise converge converges **without approval** and lists the claims
under `Needs a human`. A claim leaves the list when a later pass proves it
(it becomes a finding thread and its note is cleared), when its check was run and
passed (`check_verified`), or when a human deletes it. A claim that starts
`pending check:` is the shipper's: leave it, also when you have nothing to add to
it; see
[pr-conversation-loop.md](pr-conversation-loop.md#needs-a-human).
