#!/usr/bin/env bash
# CI-mode wiring: `final_checks` (scripts/pr-threads.sh) through a fake `gh`,
# plus guards that every CI-watching skill honours `ciMode` and that no skill
# cancels a workflow run.
#
# Run: bash plugins/stenswf/tests/ci-mode.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/assert.sh"
ROOT="$HERE/.."
# shellcheck source=../scripts/pr-threads.sh
source "$ROOT/scripts/pr-threads.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Fake gh: the watch may move the head (a push landing mid-watch); the JSON
# query answers from a canned checks list.
cat > "$WORK/gh" <<GHEOF
#!/usr/bin/env bash
case "\$*" in
  "pr checks 7 --required --watch") echo watch >> "$WORK/calls"
    [ -f "$WORK/push-during-watch" ] && echo sha-new > "$WORK/head"; exit 0 ;;
  "pr checks 7 --required --json name,bucket -q "*)
    [ -f "$WORK/read-err" ] && { cat "$WORK/read-err" >&2; exit 1; }; jq -r "\${@: -1}" "$WORK/checks.json" ;;
  "pr view 7 --json headRefOid -q .headRefOid") cat "$WORK/head" ;;
  *) echo "fake gh: unhandled: \$*" >&2; exit 3 ;;
esac
GHEOF
chmod +x "$WORK/gh"
PATH="$WORK:$PATH"

run() { OUT=$(final_checks 7 sha-conv); RC=$?; }

echo sha-conv > "$WORK/head"
echo '[{"name":"lint","bucket":"pass"},{"name":"test","bucket":"pass"}]' > "$WORK/checks.json"
run
assert_eq "green required checks on the converged head pass" "$RC:$OUT" "0:ci-green sha-conv"
assert_eq "final-only watches the required checks" "$(cat "$WORK/calls")" "watch"

echo '[{"name":"lint","bucket":"pass"},{"name":"test","bucket":"fail"},{"name":"e2e","bucket":"cancel"}]' > "$WORK/checks.json"
run
assert_eq "a failed required check is an explicit failure naming it" "$RC:$OUT" "1:ci-failed sha-conv test, e2e"

touch "$WORK/push-during-watch"
run
assert_eq "a head that moves during the watch discards the result" "$RC:$OUT" "2:ci-discarded sha-conv head moved to sha-new"
rm "$WORK/push-during-watch"; echo sha-conv > "$WORK/head"

echo "HTTP 502: Bad Gateway" > "$WORK/read-err"
run
assert_eq "an unreadable check list is unknown, not a failure" "$RC:$OUT" "3:ci-unknown sha-conv HTTP 502: Bad Gateway"
echo "no required checks reported on the 'impl/7-x' branch" > "$WORK/read-err"
run
assert_eq "a branch without required checks is green" "$RC:$OUT" "0:ci-green sha-conv"
rm "$WORK/read-err"

# --- Wiring ------------------------------------------------------------------
MODE=$(between '^## CI mode' "$ROOT/references/pr-ci-merge.md" '^## CI loop')
for m in '`watch`' '`final-only`' '`skip`' 'final_checks' 'CI is left to the caller' 'stenswf_config ciMode'; do
  assert_match "pr-ci-merge CI mode section covers $m" "$MODE" "$m"
done
for f in skills/ship-light/SKILL.md skills/ship/post-dispatch.md skills/apply-loop/SKILL.md; do
  assert_match "$f links the CI mode rules" "$(read_file "$ROOT/$f")" "pr-ci-merge.md#ci-mode"
done
assert_match "apply-loop runs final_checks after convergence" \
  "$(read_file "$ROOT/skills/apply-loop/SKILL.md")" 'final_checks "$PR"'

CANCEL=$(grep -rnE 'gh run cancel|actions/runs/[^ ]*/cancel' "$ROOT/skills" "$ROOT/references" "$ROOT/scripts" || true)
assert_eq "no skill, reference or script cancels a workflow run" "$CANCEL" ""

README=$(read_file "$ROOT/README.md")
assert_match "README documents final-only" "$README" '`ciMode=final-only`'
assert_match "README recommends workflow concurrency" "$README" 'cancel-in-progress'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
