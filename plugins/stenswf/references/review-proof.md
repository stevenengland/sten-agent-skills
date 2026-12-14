# Review proof — no proof, no finding

A reviewer asked to find problems finds them whether they exist or not. This
contract makes the reviewer show that each case can really occur before it
raises it. Shared by `review` ([slice](../skills/review/slice.md),
[PRD](../skills/review/prd.md), bug-brief through slice) and `review-loop`.
The implementer's side is in
[review-finding-validation.md](review-finding-validation.md).

## The rule

**The reviewer proves.** Every finding carries one `Proof` field, filled per
its class below. When you cannot build the proof, or the proof runs and the
gap does not appear, raise nothing. A suspicion is not a finding, and neither
is a case you can only imagine.

The only exception is a proof the environment blocks: that follows the
[ladder](#when-the-environment-blocks-a-proof) and ends at a human, never in
the findings.

## Proof by class

Each finding names one class. The class decides what its proof must hold.

| Class | Proof |
|---|---|
| `behaviour`, `security`, `ops` | An **executed** proof through a user-reachable entry point: the proof file, the command that ran it, and the observed output that shows the gap. |
| `spec` | The spec line (AC, plan, recorded decision) and the code or run that deviates from it. An AC that no test covers needs no executed proof: the AC is the proof, since the test simply does not exist yet. |
| `maintainability` | The concrete cost the diff introduces, at `file:line`. Thermo, deepening, the architect and test quality keep their own evidence rules; their evidence is this proof. |
| `docs` | A quote of the prose and the code, run or other doc it contradicts. |

`ops` covers failure modes in operation: what breaks first in production,
config, rollback, logging. A broken code snippet inside a doc is a
`behaviour` finding, not a `docs` one: prove it by running the snippet.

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
READMEs, code comments, help and usage text, agent instruction files. There
precision is the point, so a `docs` finding may be **Low**. No other class
may be Low.

## Where proofs live and run

Write each proof to a file in the git-excluded state directory:

- `review`: `.stenswf/<issue>/review/proofs/<id>.<ext>`, `<id>` being the
  finding's ID (`S<n>` in slice mode, `F<n>` in PRD mode);
- `review-loop`: `.stenswf/<issue>/pr-<pr>/proofs/<fp>.<ext>`, `<fp>` being
  the finding's fingerprint.

Run proofs in a **disposable copy** of the code at the reviewed head, never
in the checkout the implementer works in. One copy serves every proof of a
review pass:

```bash
P=$(mktemp -d) && git worktree add --quiet --detach "$P" "$REVIEWED_SHA"
# Slice review of staged changes: the reviewed code is HEAD plus the index.
[ -n "${DIFF_RANGE:-}" ] || git diff --staged --binary | git -C "$P" apply --whitespace=nowarn
# … provision, copy each proof file in where the repo's runner finds it, run it …
git worktree remove --force "$P"
```

`$REVIEWED_SHA` is `HEAD` for `review`, and the fetched PR head for
`review-loop`. Remove the copy when the pass ends, also when a proof fails.

- **Targeted only.** Run the proof, never the full suite. On a large
  product a full run costs more than the whole review.
- **The entry point fits the product.** A service gets a request against a
  locally started instance. A CLI gets an invocation of the built binary. A
  library gets a call through its public API, in a scratch test the repo's
  runner accepts. A web UI gets a browser script, such as a Playwright
  test. A worker gets a message on its queue.
- **Any language.** Write the proof in whatever the product's own tests use,
  or as a shell script when that is simpler.

The finding names the proof file, the command and the observed output — the
few lines that show the gap, not the whole log.

## When the environment blocks a proof

Sometimes a suspicion cannot be proven because something is missing: a
dependency, a browser, a service. Climb this ladder in order:

1. **Provision it** in the disposable copy: install from the lockfile, use
   tools already installed.
2. **Fake only the external dependency** at its boundary. The user entry
   point and the code under review stay real. A fake that changes the
   semantics under test proves nothing.
3. **Still blocked → not a finding.** No thread, no fix, not counted.
   Record one line in the caller's uncounted section:

   ```
   Unverified (environment): <claim> — needs <X>
   ```

   Log it as `env_blocked` per [feedback-log.md](feedback-log.md), then
   route it to a human. Every claim lands at a human; none is dropped and
   none is fixed.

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

**Routing in `review-loop`.** The claims live on the PR. A pass that would
otherwise converge converges **without approval**, and the convergence
comment lists them under `Needs a human`, so a person must look before
merging; see [pr-conversation-loop.md](pr-conversation-loop.md#needs-a-human).
