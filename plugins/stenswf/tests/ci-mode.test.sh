#!/usr/bin/env bash
# CI-mode wiring: `final_checks` (scripts/pr-threads.sh) through a fake `gh`,
# plus guards that every CI-watching skill honours `ciMode` and that no skill
# cancels a workflow run.
#
# Run: bash plugins/stenswf/tests/ci-mode.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT="$HERE/.."
# shellcheck source=../scripts/pr-threads.sh
source "$ROOT/scripts/pr-threads.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Fake gh: the watch may move the head (a push landing mid-watch); the JSON
# query answers from a canned checks list, `required` marking required ones.
cat > "$WORK/gh" <<GHEOF
#!/usr/bin/env bash
case "\$*" in
  "pr checks 7 --required --watch"|"pr checks 7 --watch") echo "\$*" >> "$WORK/calls"
    [ -f "$WORK/push-during-watch" ] && echo sha-new > "$WORK/head"; exit 0 ;;
  "pr checks 7 --required --json "*)
    [ -f "$WORK/read-err" ] && { cat "$WORK/read-err" >&2; exit 1; }
    [ -f "$WORK/raw" ] && { cat "$WORK/raw"; exit 0; }
    jq -c 'map(select(.required) | del(.required))' "$WORK/checks.json" ;;
  "pr checks 7 --json "*) jq -c 'map(del(.required))' "$WORK/checks.json" ;;
  "pr view 7 --json headRefOid -q .headRefOid") cat "$WORK/head" ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/gh"
PATH="$WORK:$PATH"

run() { : > "$WORK/calls"; OUT=$(final_checks 7 sha-conv "$@"); RC=$?; }
# checks <name>:<STATE>[:req] ...
checks() { local c; for c in "$@"; do IFS=: read -r n st r <<<"$c"
  jq -nc --arg n "$n" --arg s "$st" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -s . > "$WORK/checks.json"; }

echo sha-conv > "$WORK/head"
checks lint:SUCCESS:req test:SUCCESS:req
run
assert_eq "green required checks on the converged head pass" "$RC:$OUT" "0:ci-green sha-conv"
assert_eq "final-only watches the required checks" "$(cat "$WORK/calls")" "pr checks 7 --required --watch"

checks lint:SUCCESS:req test:FAILURE:req e2e:CANCELLED:req
run
assert_eq "a failed required check is an explicit failure naming it" "$RC:$OUT" "1:ci-failed sha-conv test, e2e"

checks lint:SUCCESS:req test:SKIPPED:req e2e:NEUTRAL:req
run
assert_eq "a skipped or neutral required check is unconfirmed, not green" "$RC:$OUT" \
  "4:ci-unconfirmed sha-conv test: skipped, e2e: neutral"

checks lint:SUCCESS:req actionlint:PENDING
run actionlint
assert_eq "a pending deferred check is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: pending"
assert_eq "a deferred check is watched too" "$(tail -1 "$WORK/calls")" "pr checks 7 --watch"

checks lint:SUCCESS:req
run actionlint
assert_eq "a deferred check that never ran is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: missing"

checks lint:SUCCESS:req actionlint:SUCCESS
run actionlint
assert_eq "required and deferred checks all successful are green" "$RC:$OUT" "0:ci-green sha-conv"

touch "$WORK/push-during-watch"
run
assert_eq "a head that moves during the watch discards the result" "$RC:$OUT" "2:ci-discarded sha-conv head moved to sha-new"
rm "$WORK/push-during-watch"; echo sha-conv > "$WORK/head"

echo "HTTP 502: Bad Gateway" > "$WORK/read-err"
run
assert_eq "an unreadable check list is unknown, not a failure" "$RC:$OUT" "3:ci-unknown sha-conv HTTP 502: Bad Gateway"
rm "$WORK/read-err"; echo "<html>502</html>" > "$WORK/raw"
run
assert_eq "malformed check output with exit 0 is unknown, never green" "$RC:$OUT" "3:ci-unknown sha-conv malformed check list"
rm "$WORK/raw"
echo "no required checks reported on the 'impl/7-x' branch" > "$WORK/read-err"
run
assert_eq "no required and no deferred check is never green" "$RC:$OUT" "5:ci-no-checks sha-conv"
checks lint:SUCCESS; run actionlint
assert_eq "but not while a deferred check is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: missing"
rm "$WORK/read-err"

# --- verification evidence (#126 review, finding 5) -----------------------------
# A final-only verification that passed holds until the PR's head or ciMode
# changes, not for one driver invocation: final_checks_save keeps its outcome
# outside any run, and final_checks_evidence reads it back for that head and
# mode only.
export STENSWF_CI_MODE=final-only
checks lint:SUCCESS:req
OUT=$(final_checks_save 7 sha-conv); RC=$?
assert_eq "final_checks_save prints and returns what final_checks does" "$RC:$OUT" "0:ci-green sha-conv"
assert_eq "and keeps it for that PR, head and ciMode" "$(final_checks_evidence 7 sha-conv)" "ci-green sha-conv"
assert_eq "a PR URL names the same PR" "$(final_checks_evidence https://github.com/o/r/pull/7 sha-conv)" "ci-green sha-conv"
assert_file "outside any run" "$STENSWF_TOP/.stenswf/_checks/7"
assert_eq "evidence for another head does not count" "$(final_checks_evidence 7 sha-other)" ""
assert_eq "evidence under another ciMode does not count" "$(STENSWF_CI_MODE=watch final_checks_evidence 7 sha-conv)" ""
checks lint:SUCCESS:req test:FAILURE:req
final_checks_save 7 sha-conv >/dev/null
assert_eq "a failed outcome is kept too, as it is" "$(final_checks_evidence 7 sha-conv)" "ci-failed sha-conv test"
touch "$WORK/push-during-watch"
OUT=$(final_checks_save 7 sha-conv); RC=$?
assert_eq "a discarded result is printed" "$RC:$OUT" "2:ci-discarded sha-conv head moved to sha-new"
assert_eq "but never kept" "$(final_checks_evidence 7 sha-conv)" "ci-failed sha-conv test"
rm "$WORK/push-during-watch"; echo sha-conv > "$WORK/head"
# A verification that did not pass is retried on the driver's next
# invocation: a deferred check may have succeeded since on the same head.
# Its step 1 drops it; one that passed stays.
final_checks_drop_failed
assert_eq "final_checks_drop_failed drops a failed outcome" "$(final_checks_evidence 7 sha-conv)" ""
checks lint:SUCCESS:req; final_checks_save 7 sha-conv >/dev/null
final_checks_drop_failed
assert_eq "and keeps a passed one" "$(final_checks_evidence 7 sha-conv)" "ci-green sha-conv"
echo "8 sha-x final-only ci-no-checks sha-x" > "$STENSWF_TOP/.stenswf/_checks/8"
echo "9 sha-x final-only ci-unconfirmed sha-x lint: missing" > "$STENSWF_TOP/.stenswf/_checks/9"
final_checks_drop_failed
assert_eq "no checks at all counts as passed; unconfirmed does not" "$(ls "$STENSWF_TOP/.stenswf/_checks" | paste -sd' ' -)" "7 8"
DRIVER=$(tr -s '[:space:]' ' ' < "$ROOT/skills/coordinate/SKILL.md")
assert_match "the driver drops failed verifications at the start of each invocation" "$DRIVER" "final_checks_drop_failed"
unset STENSWF_CI_MODE

# --- Wiring ------------------------------------------------------------------
MODE=$(between '^## CI mode' "$ROOT/references/pr-ci-merge.md" '^## CI loop' | tr -s '[:space:]' ' ')
for m in '`watch`' '`final-only`' '`skip`' 'final_checks' 'stenswf_config ciMode'; do
  assert_match "pr-ci-merge CI mode section covers $m" "$MODE" "$m"
done
for f in skills/ship-light/SKILL.md skills/ship/post-dispatch.md skills/apply-loop/SKILL.md; do
  assert_match "$f links the CI mode rules" "$(read_file "$ROOT/$f")" "pr-ci-merge.md#ci-mode"
done
assert_match "apply-loop runs final_checks after convergence and keeps its outcome" \
  "$(read_file "$ROOT/skills/apply-loop/SKILL.md")" 'final_checks_save "$PR"'

CANCEL=$(grep -rnE 'gh run cancel|actions/runs/[^ ]*/cancel' "$ROOT/skills" "$ROOT/references" "$ROOT/scripts" || true)
assert_eq "no skill, reference or script cancels a workflow run" "$CANCEL" ""

README=$(read_file "$ROOT/README.md")
assert_match "README documents final-only" "$README" '`ciMode=final-only`'
assert_match "README recommends workflow concurrency" "$README" 'cancel-in-progress'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
