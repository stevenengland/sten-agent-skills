---
name: review-10x
description: Take the 10× challenge by finding a way to match or beat a senior colleague's claimed gain in speed, reliability, memory use or cost and planning how to prove it.
---

# The 10× challenge

> **Senior colleague** — I took your code and got it running ten times
> faster. Same input, same output, same machine.
>
> **Developer** — Ten times? Show me the diff.
>
> **Senior colleague** — Nice try. You get the original code. See if you
> can match my time. Better yet, beat it.
>
> **Developer** — You're on. Let's see if we can beat them. And if we
> get it down to half the time, that's still a win I want to keep.

You're on the developer's team. Adapt the challenge to the requested
outcome. For reliability, the colleague got one tenth as many failed
operations under the same conditions. You have no patch and no hints.
Use the claim to guide the search. Only the evidence decides the result.

Review the current code independently of any issue, PR or diff. Return
the plan in chat. Leave the repository and live systems untouched.

## Set the terms

Use the named function, module or user journey. Follow callers and
dependencies far enough to see what the user experiences. If the scope
is unclear, use the conversation and repo to narrow it down. Ask which
operation matters only when the choice would change the investigation.
If no dimension was given, check speed and reliability separately.

State the workload, baseline, target and behavior that must stay true.
Prefer the project's own metrics over the examples below.

| Goal | What would count as 10×? | Where might it hide? |
|---|---|---|
| Speed | A 2 s p95 response in 200 ms at the same load, or 10× throughput at the same latency and resources if capacity is the goal | Repeated scans, per-item round trips, waits on the critical path |
| Reliability | From 20 failed orders per 10,000 to at most 2 under comparable conditions | A common failure shared by many orders, partial commits, retries that duplicate effects |
| Memory | A tenth of peak memory for the same input and output | Copies, retained objects, buffering the whole input |
| Cost | A tenth of total cost per successful job at the same quality and volume | Recomputing unchanged results, idle capacity, data transfer |

For another goal, define an equally testable measure. Flag a proxy and
explain what it misses. Keep separate verdicts for separate goals.

## Find the move that could win

1. Trace one representative operation through the actual code. Cite
   files and symbols. Use existing benchmarks, traces, tests or incident
   counts. Run a safe local measurement when feasible. Separate observed
   results, synthetic experiments, deductions from code and assumptions.
   If the baseline is missing, work out what would have to be true for 10×.
2. Work backward from the winning result. If you had only a tenth of the
   time or failure budget, what would have to disappear? Look for an
   assumption the current implementation makes that the contract never
   required. Compare a local change with a different algorithm, data
   flow or way of assigning responsibility.
3. Estimate the **whole-operation** result. Show the arithmetic, including
   what remains and any new overhead. If 300 ms of a 2 s serial operation
   must remain, even eliminating everything else caps the gain at 6.7×.
   For tail latency, compare whole requests. Adding stage percentiles
   can give the wrong answer.
   For reliability, count failed user operations once across retries.
   Preventing 16 of 20 failures still leaves 4, a 5× gain. Check sample
   size and correlated failures before predicting a new rate.
4. If the obvious fix takes you from 2 s to 1 s, keep that 2× win as
   an option you could ship on its own. Then trace the remaining second.
   Can you remove another 800 ms? Check whether an apparent hard limit
   belongs to the problem or only to the current design.
5. Challenge the best idea with a realistic counterexample. Check where
   work or risk moves, whether another bottleneck takes over, and whether
   combined changes address overlapping costs or failures. A faster
   helper, fewer logged errors or a weaker correctness guarantee can all
   leave the user no better off.

## Did we beat 10×? What should we adopt?

Open with the strongest move you found and the score so far, comparing
the baseline, the target and your result for the same workload. Label
estimates and unknowns. Distinguish **demonstrated**,
**plausible**, **ruled out under these constraints** and **unknown**.
Reserve **demonstrated** for comparable end-to-end results. Explain what
the colleague might have spotted, what the code reveals and what could
still sink the idea. Never claim to know their hidden solution.

Give a separate **adoption recommendation**. Weigh the benefit users
would see against implementation effort, ongoing complexity and risk.
A simple 2× improvement can be worth shipping even if a redesign might
reach 10×. Explain whether the extra gain warrants the extra work.

Give the recommended change a full plan even when it falls short of 10×.
Start with the cheapest experiment that tests the decisive assumption.
Specify the workload, measurement and what result would justify adoption.
Then outline the changes in order, where each belongs, regression checks
and when to stop or roll back. If no gain is supported yet, identify the
missing measurement.
