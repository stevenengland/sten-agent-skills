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

# Fake GitHub: PR 7 at the head in $WORK/head, its checks from checks.json,
# `required` marking the ones the base asks for. The <k>th read of the checks in
# a run takes at-<k>.json instead when a test sets it (`at`), as a check moves on.
cat > "$WORK/gh" <<GHEOF
#!/usr/bin/env bash
. "$HERE/lib/gh-api.sh"
gh_api "\$@"
case "\$METHOD \$P" in
  "GET pulls/7") jq -n --arg h "\$(cat "$WORK/head")" "\$REST_JQ"'{number: 7, headRefOid: \$h} | rest_pull("master")' ;;
  "GET branches/master") jq "\$REST_JQ rest_required" "$WORK/checks.json" ;;
  "GET rules/branches/master") echo '[]' ;;
  "GET commits/"*/status) echo '{"statuses": []}' ;;
  "GET commits/"*/check-runs)
    [ ! -f "$WORK/push-during-watch" ] || echo sha-new > "$WORK/head"
    [ ! -f "$WORK/read-err" ] || http 502 "Bad Gateway"
    [ ! -f "$WORK/raw" ] || { cat "$WORK/raw"; exit 0; }
    echo read >> "$WORK/reads"; c="$WORK/at-\$(grep -c . "$WORK/reads").json"; [ -f "\$c" ] || c="$WORK/checks.json"
    jq "\$REST_JQ rest_checks" "\$c" ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/gh"
PATH="$WORK:$PATH"
export STENSWF_CHECKS_INTERVAL=0

run() { : > "$WORK/reads"; OUT=$(final_checks 7 sha-conv "$@"); RC=$?; rm -f "$WORK"/at-*.json; }
# at <k> <check>...: what the <k>th read of the next run finds
at() { cp "$WORK/checks.json" "$WORK/saved"; checks "${@:2}"; mv "$WORK/checks.json" "$WORK/at-$1.json"; mv "$WORK/saved" "$WORK/checks.json"; }
# checks <name>:<STATE>[:req] ...
checks() { local c; for c in "$@"; do IFS=: read -r n st r <<<"$c"
  jq -nc --arg n "$n" --arg s "$st" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -s . > "$WORK/checks.json"; }

echo sha-conv > "$WORK/head"
checks lint:SUCCESS:req test:SUCCESS:req
run
assert_eq "green required checks on the converged head pass" "$RC:$OUT" "0:ci-green sha-conv"
at 1 lint:SUCCESS:req test:IN_PROGRESS:req; at 2 lint:QUEUED:req test:SUCCESS:req
run
assert_eq "final-only waits for the required checks" "$RC:$OUT" "0:ci-green sha-conv"

checks lint:SUCCESS:req test:FAILURE:req e2e:CANCELLED:req
run
assert_eq "a failed required check is an explicit failure naming it" "$RC:$OUT" "1:ci-failed sha-conv test, e2e"

checks lint:SUCCESS:req test:SKIPPED:req e2e:NEUTRAL:req
run
assert_eq "a skipped or neutral required check is unconfirmed, not green" "$RC:$OUT" \
  "4:ci-unconfirmed sha-conv test: skipped, e2e: neutral"

checks lint:SUCCESS:req actionlint:SUCCESS
at 2 lint:SUCCESS:req actionlint:PENDING   # started again once the wait was over
run actionlint
assert_eq "a pending deferred check is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: pending"
at 1 lint:SUCCESS:req actionlint:PENDING
run actionlint
assert_eq "a deferred check is waited for too" "$RC:$OUT" "0:ci-green sha-conv"

checks lint:SUCCESS:req
run actionlint
assert_eq "a deferred check that never ran is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: missing"
jq '. + [{name: "never", state: "SUCCESS", required: true}]' "$WORK/checks.json" > "$WORK/c" && mv "$WORK/c" "$WORK/checks.json"
for k in 1 2; do at $k lint:SUCCESS:req; done
STENSWF_CHECKS_EXPECTED=0 run
assert_eq "so is a required check that never reported" "$RC:$OUT" "4:ci-unconfirmed sha-conv never: expected"
for k in 1 2; do at $k lint:SUCCESS:req; done
STENSWF_CHECKS_EXPECTED=0 run lint
assert_eq "with a deferred check named, that wait still runs once" "$OUT:$(grep -c . "$WORK/reads")" "ci-unconfirmed sha-conv never: expected:2"

checks lint:SUCCESS:req actionlint:SUCCESS
run actionlint
assert_eq "required and deferred checks all successful are green" "$RC:$OUT" "0:ci-green sha-conv"

touch "$WORK/push-during-watch"
run
assert_eq "a head that moves during the watch discards the result" "$RC:$OUT" "2:ci-discarded sha-conv head moved to sha-new"
rm "$WORK/push-during-watch"; echo sha-conv > "$WORK/head"

touch "$WORK/read-err"
run
assert_eq "an unreadable check list is unknown, not a failure" "$RC:$OUT" "3:ci-unknown sha-conv gh: Bad Gateway (HTTP 502)"
rm "$WORK/read-err"; echo "<html>502</html>" > "$WORK/raw"
run
assert_match "malformed check output with exit 0 is unknown, never green" "$RC:$OUT" "3:ci-unknown sha-conv forge: GitHub's answer for commits/sha-conv/check-runs?filter=latest is not the list expected"
rm "$WORK/raw"
checks
run
assert_eq "no required and no deferred check is never green" "$RC:$OUT" "5:ci-no-checks sha-conv"
checks lint:SUCCESS; run actionlint
assert_eq "but not while a deferred check is unconfirmed" "$RC:$OUT" "4:ci-unconfirmed sha-conv actionlint: missing"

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
