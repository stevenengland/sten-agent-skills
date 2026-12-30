---
name: review-10x
description: Find how to make a named code path 10× better in speed, reliability, memory use or cost, and plan the change most worth adopting.
disable-model-invocation: true
---

# The 10× challenge

A senior colleague says they made this code ten times better, with the same
input, output and machine, and won't share the diff. Try to match or beat
them. The claim sets the ambition; only evidence decides the result.

Review the current code; no issue, PR or diff is needed. Return the result in
chat. Leave the repository and live systems untouched: run measurements,
and a prototype if it helps, in a throwaway copy outside the repository.

## Set the terms

Take the named function, module or user journey and follow it out to what the
user experiences. If the scope is unclear, narrow it from the conversation and
repo; ask only when the answer would change the investigation. With no goal
named, take speed.

State the workload, baseline, target and behavior that must stay true, in the
project's own metrics where it has them. By default, 10× means:

- **Speed:** a tenth of the p95 latency at the same load, or ten times the
  throughput at the same latency and resources.
- **Reliability:** a tenth of the failed user operations under comparable
  conditions, each counted once across retries.
- **Memory:** a tenth of the peak for the same input and output.
- **Cost:** a tenth of the total per successful job at the same quality and volume.

Define any other goal as testably. Flag a proxy and say what it misses. Give
each goal its own verdict.

## Find the move

1. Trace one representative operation through the code, citing files and
   symbols. Use existing benchmarks, traces, tests and incident counts, and
   measure where feasible. Without a baseline, work out what would have to be
   true for 10×.
2. Work backward: with a tenth of the time or failure budget, what would have
   to disappear? Look for an assumption the contract never required. Compare a
   local change with a different algorithm, data flow or split of responsibility.
3. Estimate the **whole operation** and show the arithmetic, including what
   remains and any new overhead: if 300 ms of a serial 2 s must stay, the cap is
   6.7×. Never add stage percentiles. Check sample size and correlated failures
   before predicting a failure rate.
4. Keep a simple partial win as an option of its own, then go after what
   remains. Ask whether each hard limit belongs to the problem or only to the
   current design.
5. Attack the best idea with a realistic counterexample. Where does work or risk
   move? Which bottleneck comes next? Do combined gains overlap? Does any
   guarantee get weaker?

## Report

**Score.** For each goal, the best gain first: the move, with baseline, target
and result for the same workload, marked as measured end to end, estimated or
unknown. Then label 10× itself: **demonstrated** (measured end to end),
**plausible**, **ruled out under these constraints** or **unknown**. A measured
2× stands even when 10× is ruled out. Separate deductions from code and
assumptions, and say what could still sink the idea.

**Adoption.** Recommend one option per
[decision-weighting](../../references/decision-weighting.md), weighing the
benefit users would see against ongoing complexity and risk. A simple 2× can
beat a complex 10×. Show that option's effect on every goal and flag unknowns;
never combine the best numbers from different designs. Plan it in full even when
it falls short of 10×: the cheapest experiment that tests the decisive
assumption, with its workload, measurement and the result that would justify
adoption; then the changes in order, where each belongs, regression checks and
when to stop or roll back. If no gain is supported yet, "unknown" is a valid
outcome: give the decisive experiment.
