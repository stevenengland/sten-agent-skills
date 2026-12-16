#!/usr/bin/env bash
# Behavior tests for the driver's routing module (scripts/route.sh).
#
# route_next <issue> [<envelope-file>] prints the one action that comes next:
# DISPATCH <skill> <args>, WAIT <what> or HANDBACK <kind> <url>. It runs on
# real git (the sandbox repo, where .stenswf/ lives) and reads GitHub through
# a fake `gh` on PATH that answers from one JSON state file, so a test sets
# the state it needs and reads the action back, as the driver does.
#
# Also here: the lite workers end a tool or environment failure
# `BLOCKED: <reason>`, never `ROUTE_HEAVY`, so the route can tell a failure
# from a re-plan. Their bash blocks are extracted and executed.
#
# Run: bash plugins/stenswf/tests/route.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
# shellcheck source=../scripts/route.sh
source "$ROOT/scripts/route.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
GH="$WORK/gh.json"   # {issues: {<n>: <REST issue>}, pulls: {<url>: {head, checks}}}

# --- fake gh ------------------------------------------------------------------
# Answers the forms route.sh uses: an issue through the REST API (with -q),
# a PR's head and its checks, and the default branch and issue title that
# ship-light's branch block reads. Anything else fails loudly.
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<GHEOF
#!/usr/bin/env bash
GH="$GH"
q() { local p="" a; for a in "\$@"; do case "\$p" in -q|--jq) printf '%s' "\$a"; return;; esac; p="\$a"; done; echo .; }
case "\$1 \$2" in
  "api repos/{owner}/{repo}/issues/"*)
    n=\${2##*/}
    jq -e --arg n "\$n" '.issues[\$n]' "\$GH" >/dev/null || { echo "HTTP 404: Not Found" >&2; exit 1; }
    jq -r --arg n "\$n" ".issues[\\\$n] | \$(q "\$@")" "\$GH" ;;
  "pr view")
    jq -e --arg u "\$3" '.pulls[\$u]' "\$GH" >/dev/null || { echo "no pull requests found" >&2; exit 1; }
    jq -r --arg u "\$3" ".pulls[\\\$u] | {headRefOid: .head} | \$(q "\$@")" "\$GH" ;;
  "pr checks")
    # A push lands while the checks are read: the head moves on.
    [ ! -f "$WORK/push-during-checks" ] || jq --arg u "\$3" '.pulls[\$u].head = "5ccccccccccccccccccccccccccccccccccccccc"' \
      "\$GH" > "\$GH.t" && mv "\$GH.t" "\$GH"
    [ ! -f "$WORK/checks-raw" ] || { cat "$WORK/checks-raw"; exit 0; }
    case "\$*" in *--required*) r=true; what="required checks" ;; *) r=false; what=checks ;; esac
    c=\$(jq -c --arg u "\$3" --argjson r \$r '[.pulls[\$u].checks[] | select((\$r | not) or .required) | {name, state}]' "\$GH")
    [ "\$c" != "[]" ] || { echo "no \$what reported on the 'impl/108-x' branch" >&2; exit 1; }
    printf '%s\n' "\$c" ;;
  "repo view") cat "$WORK/default-branch" ;;
  "issue view") echo "Route test" ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/bin/gh"
PATH="$WORK/bin:$PATH"

# issue <n> <type> <lite> <prd> [<extra front-matter line>]: an issue in the state.
issue() {
  local body
  body=$(printf '<!-- stenswf:v1\ntype: %s\nlite_eligible: %s\nprd_ref: %s\n%s-->\n\n## Acceptance criteria\n\n- [ ] (behavior) it works.\n' \
    "$2" "$3" "$4" "${5:+$5$'\n'}")
  jq --arg n "$1" --arg b "$body" --argjson p "$4" '.issues[$n] = {number: ($n | tonumber), body: $b,
    state: "open", state_reason: null, html_url: ("https://github.com/o/r/issues/" + $n),
    parent_issue_url: ("https://api.github.com/repos/o/r/issues/" + ($p | tostring))}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
}
echo '{"issues": {}, "pulls": {}}' > "$GH"
issue 108 "slice — AFK" true 107

env_file() { printf '%s\n' "$@" > "$WORK/envelope.txt"; echo "$WORK/envelope.txt"; }

# --- entry ---------------------------------------------------------------------
assert_eq "an unplanned lite AFK slice: plan it with plan-light" "$(route_next 108)" "DISPATCH plan-light 108"
U=https://github.com/o/r/issues
issue 120 "slice — AFK" false 107
assert_eq "a slice that is not lite-eligible: no entry yet, stop with the reason" "$(route_next 120)" \
  "HANDBACK stopped $U/120 — no entry rule: slice #120 is not lite-eligible"
issue 121 "slice — HITL" true 107
assert_eq "an unresolved HITL slice goes to the owner" "$(route_next 121)" \
  "HANDBACK blocked $U/121 — HITL slice #121 unresolved: resolve its judgment calls with /stenswf:plan-light 121"
issue 122 "PRD" true 107
assert_eq "a PRD: no entry yet, stop with the reason" "$(route_next 122)" \
  "HANDBACK stopped $U/122 — no entry rule: #122 is a prd, not a slice"
jq '.issues["123"] = {body: "a raw request", html_url: "https://github.com/o/r/issues/123"}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
assert_eq "an issue without stenswf front-matter: stop with the reason" "$(route_next 123)" \
  "HANDBACK stopped $U/123 — no entry rule: #123 has no stenswf:v1 front-matter"
issue 124 "slice — AFK" true 107
mkdir -p .stenswf/124 && echo plan > .stenswf/124/plan-light.md
assert_eq "a slice that already has a plan: no re-entry yet, stop with the reason" "$(route_next 124)" \
  "HANDBACK stopped $U/124 — no entry rule: slice #124 already has a plan"
assert_eq "an issue gh cannot read: stop with the reason" "$(route_next 999 2>/dev/null)" \
  "HANDBACK stopped #999 — cannot read issue #999"

# --- NEXT_STEP: the skill's own edge, dispatched as it is -------------------------
assert_eq "NEXT_STEP is dispatched unchanged" \
  "$(route_next 108 "$(env_file "Plan written." "NEXT_STEP: /stenswf:ship-light 108")")" "DISPATCH ship-light 108"
assert_eq "NEXT_STEP to any skill, args and all, is dispatched unchanged" \
  "$(route_next 108 "$(env_file "NEXT_STEP: /stenswf:prd-to-issues 7 --dry")")" "DISPATCH prd-to-issues 7 --dry"
assert_eq "trailing blank lines do not hide the last line" \
  "$(route_next 108 "$(env_file "NEXT_STEP: /stenswf:ship-light 108" "" "  ")")" "DISPATCH ship-light 108"
PR=https://github.com/o/r/pull/130
assert_eq "PR_OPENED, then NEXT_STEP review-loop: the review-loop / apply-loop pair on that PR" \
  "$(route_next 108 "$(env_file "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")")" \
  "DISPATCH review-loop+apply-loop $PR"

# --- BATCH_DONE: ship's own NEXT_STEP, dispatched as it is (#111) ---------------
BD="$WORK/batch-envelope.txt"; printf 'BATCH_DONE T30\nNEXT_STEP: /stenswf:ship 108 --batch 2\n' > "$BD"
assert_eq "BATCH_DONE: the next ship worker, its batch size unchanged" "$(route_next 108 "$BD")" "DISPATCH ship 108 --batch 2"
assert_match "the edge table holds ship's batch edge" "$(route_edges)" "ship ship NEXT_STEP"
# Under `bash -e`, as a driver may run it, route_next still prints its one line.
under_e() { bash -ec 'source "$1/scripts/route.sh"; route_next "$2" "$3"' _ "$ROOT" "$@" 2>/dev/null; }
assert_eq "under bash -e, BATCH_DONE still dispatches" "$(under_e 108 "$BD")" "DISPATCH ship 108 --batch 2"
assert_eq "under bash -e, a missing envelope still stops with the reason" "$(under_e 108 "$WORK/nope.txt")" \
  "HANDBACK stopped $U/108 — no route for the terminal line: (none)"

# --- the loop pair's outcome, and the checks on the converged head ----------------
# Watch mode (the default) unless a test sets STENSWF_CI_MODE.
unset STENSWF_CI_MODE
H=5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
# pr <head> [<name>:<STATE>[:req]...]: the PR's head and its checks.
pr() { local h=$1 c; shift
  c=$(for x in "$@"; do IFS=: read -r n st r <<<"$x"
    jq -nc --arg n "$n" --arg s "$st" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -sc .)
  jq --arg u "$PR" --arg h "$h" --argjson c "$c" '.pulls[$u] = {head: $h, checks: $c}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
CONV="$WORK/converged.txt"; printf 'LOOP_CONVERGED %s %s\n' "$PR" "$H" > "$CONV"
pr "$H" lint:SUCCESS:req test:IN_PROGRESS:req
assert_eq "LOOP_CONVERGED while a check runs: wait for the checks" "$(route_next 108 "$CONV")" "WAIT checks $PR"
pr "$H" lint:SUCCESS:req test:SUCCESS:req docs:SKIPPED
assert_eq "every required check green at the converged head: the merge hand-back" "$(route_next 108 "$CONV")" "HANDBACK merge $PR"
pr "$H" lint:SUCCESS:req test:FAILURE:req e2e:CANCELLED deploy:PENDING
assert_eq "any red check at the converged head: blocked, naming them" "$(route_next 108 "$CONV")" \
  "HANDBACK blocked $PR — CI red at $H: test, e2e"
pr "$H" lint:SUCCESS:req test:SKIPPED:req
assert_eq "a required check skipped: nothing confirms it, blocked" "$(route_next 108 "$CONV")" \
  "HANDBACK blocked $PR — CI unconfirmed at $H: test: skipped"
pr "$H"
assert_eq "no checks at all, nothing to confirm in watch mode: the merge hand-back" "$(route_next 108 "$CONV")" "HANDBACK merge $PR"
pr 5bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb lint:SUCCESS:req
assert_eq "the head moved past the converged SHA: run the pair again" "$(route_next 108 "$CONV")" \
  "DISPATCH review-loop+apply-loop $PR"
pr "$H" lint:SUCCESS:req
touch "$WORK/push-during-checks"
assert_eq "a push lands while the checks are read: the newer head's checks never count, the pair runs again" \
  "$(route_next 108 "$CONV")" "DISPATCH review-loop+apply-loop $PR"
rm "$WORK/push-during-checks"
pr "$H" lint:SUCCESS:req
printf 'HTTP 200 but not JSON\n' > "$WORK/checks-raw"
assert_eq "malformed check output with exit 0: blocked, never merge" "$(route_next 108 "$CONV" 2>/dev/null)" \
  "HANDBACK blocked $PR — CI unknown at $H: malformed check list"
rm "$WORK/checks-raw"
assert_eq "an unreadable PR: blocked, with the reason" \
  "$(route_next 108 "$(env_file "LOOP_CONVERGED https://github.com/o/r/pull/404 $H")" 2>/dev/null)" \
  "HANDBACK blocked https://github.com/o/r/pull/404 — CI unknown at $H: no pull requests found"
# final-only: apply-loop, the writer, watched the deferred checks; its outcome
# line comes before the reviewer's terminal line in the envelope.
pr "$H" lint:SUCCESS:req
assert_eq "final-only: the writer's deferred job missing: blocked, quoting it" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$(env_file "CI: ci-unconfirmed $H actionlint: missing" "LOOP_CONVERGED $PR $H")")" \
  "HANDBACK blocked $PR — the writer's final checks: ci-unconfirmed $H actionlint: missing"
assert_eq "final-only: no outcome from the writer: blocked" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$CONV")" "HANDBACK blocked $PR — the writer's final checks: none reported"
assert_eq "final-only: the writer's checks green at this head: the merge hand-back" \
  "$(STENSWF_CI_MODE=final-only route_next 108 "$(env_file "ci-green $H" "LOOP_CONVERGED $PR $H")")" "HANDBACK merge $PR"
pr "$H" lint:FAILURE:req
assert_eq "skip: CI is left to the caller, said so, and not read" \
  "$(STENSWF_CI_MODE=skip route_next 108 "$CONV")" "HANDBACK merge $PR — CI not checked: ciMode=skip leaves it to the caller"
assert_eq "LOOP_CAPPED: capped, to the owner" "$(route_next 108 "$(env_file "LOOP_CAPPED $PR $H")")" "HANDBACK capped $PR"
assert_eq "CI_BLOCKER, as a shipper ends it: blocked, to the owner" \
  "$(route_next 108 "$(env_file "Posted CI_BLOCKER (ship-light cap reached) on the PR." "CI_BLOCKER $PR")")" "HANDBACK blocked $PR"
assert_match "apply-loop puts final_checks' outcome line in its summary as printed" \
  "$(tr -s '[:space:]' ' ' < "$ROOT/skills/apply-loop/SKILL.md")" "put its outcome line, as printed, in the summary"
for f in references/pr-ci-merge.md skills/ship-light/SKILL.md; do
  assert_nomatch "$f: no NEXT_STEP after CI_BLOCKER" "$(tr -s '[:space:]' ' ' < "$ROOT/$f")" 'after `PR_OPENED` or `CI_BLOCKER`'
  assert_match "$f: CI_BLOCKER ends the turn" "$(tr -s '[:space:]' ' ' < "$ROOT/$f")" 'after `CI_BLOCKER`, run `run_close "$RUN"` and end with it'
done

# --- re-route, blockers and every other terminal line ------------------------------
assert_eq "ROUTE_HEAVY: re-plan the slice with the full planner" \
  "$(route_next 108 "$(env_file "ROUTE_HEAVY: scope >6 tasks — needs heavy plan")")" "DISPATCH plan 108"
assert_eq "ROUTE_HEAVY on an unresolved HITL slice: blocked, for the owner" \
  "$(route_next 121 "$(env_file "ROUTE_HEAVY: HITL slice unresolved and run is unattended — re-run /stenswf:plan-light attended to resolve, or route heavy")")" \
  "HANDBACK blocked $U/121 — HITL slice #121 unresolved: resolve its judgment calls with /stenswf:plan-light 121"
issue 110 "slice — AFK" true 107
assert_eq "BLOCKED by a slice on this run's route: that slice's next step" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")")" \
  "DISPATCH plan-light 110"
# The driven slice stays the goal across its blocker: once the blocker has
# pushed, the goal is retried, and review waits for it.
seq_step() { STENSWF_ROUTE_GOAL=108 route_next "$1" "$(env_file "${@:2}")"; }
assert_eq "goal 108 blocked by #110: route #110" \
  "$(seq_step 108 "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")" "DISPATCH plan-light 110"
assert_eq "#110 planned: ship it" "$(seq_step 110 "NEXT_STEP: /stenswf:ship-light 110")" "DISPATCH ship-light 110"
assert_eq "#110 pushed: back to the goal, review held" \
  "$(seq_step 110 "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")" "DISPATCH plan-light 108"
assert_eq "the goal pushed: now the review pair" \
  "$(seq_step 108 "PR_OPENED $PR" "NEXT_STEP: /stenswf:review-loop $PR")" "DISPATCH review-loop+apply-loop $PR"
mkdir -p .stenswf/110 && echo plan > .stenswf/110/plan-light.md
assert_eq "a blocker already in flight cannot be routed again: blocked, naming it" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #110 — re-run /stenswf:plan-light 108 once it is met")")" \
  "HANDBACK blocked $U/108 — blocked by #110 — re-run /stenswf:plan-light 108 once it is met"
rm -rf .stenswf/110
issue 210 "slice — AFK" true 200
assert_eq "BLOCKED by an issue off the route: blocked, with the reason" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #210 — re-run /stenswf:plan-light 108 once it is met")")" \
  "HANDBACK blocked $U/108 — blocked by #210 — re-run /stenswf:plan-light 108 once it is met"
assert_eq "BLOCKED by an issue gh cannot read: blocked, with the reason" \
  "$(route_next 108 "$(env_file "BLOCKED: blocked by #998 — re-run once it is met")" 2>/dev/null)" \
  "HANDBACK blocked $U/108 — blocked by #998 — re-run once it is met"
assert_eq "any other BLOCKED: blocked, with its reason" \
  "$(route_next 108 "$(env_file "BLOCKED: could not resolve default branch")")" \
  "HANDBACK blocked $U/108 — could not resolve default branch"
assert_eq "ROUTE_HEAVY on an issue gh cannot read: blocked, never re-planned blind" \
  "$(route_next 999 "$(env_file "ROUTE_HEAVY: scope >6 tasks")" 2>/dev/null)" \
  "HANDBACK blocked #999 — cannot read or validate the HITL status of #999"
issue 125 "slice — AFK" true 107 "disqualifier: hitl-cat3"
assert_eq "ROUTE_HEAVY on invalid HITL front-matter: blocked" \
  "$(route_next 125 "$(env_file "ROUTE_HEAVY: scope >6 tasks")" 2>/dev/null)" \
  "HANDBACK blocked $U/125 — cannot read or validate the HITL status of #125"
assert_eq "PARKED: parked, with the decision" \
  "$(route_next 108 "$(env_file "PARKED: retry policy for webhooks")")" "HANDBACK parked $U/108 — retry policy for webhooks"
assert_eq "ABORT_NOT_SLICE: stopped, with the reason" \
  "$(route_next 108 "$(env_file "ABORT_NOT_SLICE: route to prd-to-issues")")" \
  "HANDBACK stopped $U/108 — ABORT_NOT_SLICE: route to prd-to-issues"
assert_eq "a line no rule knows (READY with no NEXT_STEP): stopped, quoting it" \
  "$(route_next 108 "$(env_file "Plan written." "READY")")" "HANDBACK stopped $U/108 — no route for the terminal line: READY"
: > "$WORK/empty.txt"
assert_eq "an empty envelope: stopped" "$(route_next 108 "$WORK/empty.txt")" "HANDBACK stopped $U/108 — no route for the terminal line: (none)"
assert_eq "a missing envelope file: stopped" "$(route_next 108 "$WORK/nope.txt")" "HANDBACK stopped $U/108 — no route for the terminal line: (none)"

# --- route.sh never merges ------------------------------------------------------
assert_eq "route.sh holds no merge command" \
  "$(grep -nE 'gh pr merge|git merge|merge[.]sh' "$ROOT/scripts/route.sh")" ""

# --- the lite workers end tool failures BLOCKED, never ROUTE_HEAVY -----------------
# Each block runs as the skill runs it, from the repo root, with the scripts
# path made absolute and /tmp moved into the work directory.
SL="$ROOT/skills/ship-light/SKILL.md"; PL="$ROOT/skills/plan-light/SKILL.md"
# The indented bash block of the list item starting with $1.
item_bash() { awk -v h="$1" 'index($0, h) == 1 { s = 1; next }
  s && $0 == "  ```bash" { on = 1; next } on && $0 == "  ```" { exit } on { print substr($0, 3) }' "$2"; }
run_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//..\/..\/scripts\//$ROOT/scripts/}   # /tmp first: $ROOT may be under /tmp
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1) | awk 'NF { l = $0 } END { print l }'; }
SHIP="$WORK/ship"
git init -q -b master "$SHIP" && git -C "$SHIP" commit -q --allow-empty -m init
git clone -q --bare "$SHIP" "$WORK/origin.git" && git -C "$SHIP" remote add origin "$WORK/origin.git"
BRANCH_BLOCK=$(item_bash "- Branch off default" "$SL")
assert_match "ship-light's branch block is found" "$BRANCH_BLOCK" 'git checkout -b "$BR"'
: > "$WORK/default-branch"
assert_eq "ship-light: an unresolved default branch ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: could not resolve default branch"
echo master > "$WORK/default-branch"; git -C "$SHIP" branch impl/108-route-test
assert_match "ship-light: a failed branch creation ends BLOCKED" \
  "$(run_block "$BRANCH_BLOCK" ARGUMENTS=108)" "BLOCKED: branch creation failed"
GATE_BLOCK=$(fenced_bash "## Phase 1 exit gate — HARD INVARIANT" "$SL")
# replay <issue> <output>: a worker's output through route_next, as the driver passes it.
replay() { printf '%s\n' "$2" > "$WORK/replay.txt"; route_next "$1" "$WORK/replay.txt"; }
# The whole output of a block, run as run_block runs it.
out_block() { local b=$1; shift
  b=${b//\/tmp\//$WORK/}; b=${b//..\/..\/scripts\//$ROOT/scripts/}
  (cd "$SHIP" && env "$@" bash -c "$b" 2>&1); }
assert_eq "ship-light: a failed phase-1 gate, replayed, hands back blocked (its hint comes first)" \
  "$(replay 108 "$(out_block "$GATE_BLOCK" BR=impl/108-route-test DEFAULT=master)")" \
  "HANDBACK blocked $U/108 — phase 1 gate failed (on=master, ahead=0) — recover with the command above"
PUSH_BLOCK=$(fenced_bash 'When `$PR_URL` is still empty:' "$ROOT/references/pr-ci-merge.md")
assert_match "the shared push block is found" "$PUSH_BLOCK" '$EFFECT push "$BR"'
git -C "$SHIP" checkout -q -b impl/108-route-test-2
git -C "$SHIP" remote set-url origin "$WORK/no-such-remote.git"
assert_eq "the shared push block, remote unavailable, replayed: blocked, not re-planned" \
  "$(replay 108 "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — git push failed (network or branch protection rejected)"
git -C "$SHIP" remote set-url origin "$WORK/origin.git"
assert_eq "the shared push block, PR creation failing, replayed: blocked, not re-planned" \
  "$(replay 108 "$(out_block "$PUSH_BLOCK" ARGUMENTS=108 PR_TITLE=t PR_BODY_FILE=/dev/null)")" \
  "HANDBACK blocked $U/108 — gh pr create failed"
for loop in review-loop apply-loop; do
  LOOP_BLOCK=$(fenced_bash "## Phase 0 — Resolve target + mode" "$ROOT/skills/$loop/SKILL.md")
  assert_eq "$loop without a PR, replayed: blocked, not re-planned" \
    "$(replay 108 "$(out_block "$LOOP_BLOCK" ARGUMENTS=)")" "HANDBACK blocked $U/108 — no PR for arg/current branch"
done
assert_eq "no ROUTE_HEAVY line left in the shipping, loop and PR scripts" "$(grep -nE 'ROUTE_HEAVY: [^<]' \
  "$ROOT/references/pr-ci-merge.md" "$ROOT/skills/review-loop/SKILL.md" "$ROOT/skills/apply-loop/SKILL.md" "$ROOT/scripts/pr-threads.sh")" ""
assert_match "slice-e2e passes any BLOCKED through" "$(tr -s '[:space:]' ' ' < "$ROOT/skills/slice-e2e/SKILL.md")" \
  '**`BLOCKED: <reason>`** → print it and exit'
HITL_BLOCK=$(fenced_bash "Gate:" "$PL")
assert_match "plan-light's type block is found" "$HITL_BLOCK" "hitl_status"
printf '<!-- stenswf:v1\ntype: slice — AFK\ndisqualifier: hitl-cat3\n-->\n' > "$WORK/slice-108.md"
assert_eq "plan-light: invalid HITL front-matter ends BLOCKED" \
  "$(run_block "source ../../scripts/extractors.sh; TYPE='slice — AFK'; $HITL_BLOCK" ARGUMENTS=108)" \
  "BLOCKED: invalid HITL front-matter — see log"
assert_match "plan-light: a failed artifact write ends BLOCKED" \
  "$(tr -s '[:space:]' ' ' < "$PL")" \
  'Print `BLOCKED: plan-light artifact write failed — <which files>`'
for f in "$PL" "$SL"; do
  assert_eq "${f#"$ROOT"/}: no ROUTE_HEAVY line names a tool or environment failure" \
    "$(grep -nE 'ROUTE_HEAVY: (could not resolve|branch creation|phase 1 gate|invalid HITL|plan-light artifact write)' "$f")" ""
  assert_match "${f#"$ROOT"/}: its final lines include BLOCKED: <reason>" "$(read_file "$f")" "BLOCKED: <one-sentence reason>"
done

# --- under bash -e, every terminal line gives the same action ------------------
for e in "ROUTE_HEAVY: x" "BLOCKED: blocked by #110 — y" "BLOCKED: blocked by #998 — y" "PARKED: z" "READY"; do
  printf '%s\n' "$e" > "$WORK/e.txt"
  assert_eq "under bash -e, $e gives the same line" "$(under_e 108 "$WORK/e.txt")" "$(route_next 108 "$WORK/e.txt" 2>/dev/null)"
done

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
