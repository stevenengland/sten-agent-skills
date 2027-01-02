#!/usr/bin/env bash
# The test runner (run.sh) on made-up suites: what counts as a failure, the
# clean environment, the time limit, processes left behind, and the choice of
# jq and of suites.
#
# Run: bash plugins/stenswf/tests/run.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1 TMPDIR="$WORK/tmp"
printf '[user]\n\tname = t\n\temail = t@test.invalid\n' > "$GIT_CONFIG_GLOBAL"
R="$WORK/repo"; P="$R/plugins/stenswf"; mkdir -p "$P/tests/lib" "$P/scripts" "$P/skills/a/scripts" "$TMPDIR"
git init -q "$R"; cp "$HERE/run.sh" "$P/tests/"
# suite <name>, its text on stdin; run <argument>...: sets OUT and RC.
suite() { cat > "$P/tests/$1.test.sh"; }
run() { OUT=$(bash "$P/tests/run.sh" "$@" 2>&1); RC=$?; }
# line <suite>: its line in the output, blanks squeezed.
line() { grep -E "^(ok|FAILED) +$1 " <<<"$OUT" | tr -s ' '; }

suite good <<<'echo "ok - one"; echo "ok - two"'
suite terse <<<'echo "OK: wired up."'
run good terse
assert_eq "suites that pass: exit 0" "$RC" "0"
assert_match "with each one's checks" "$(line good)" "ok good 2 checks"
assert_match "one line OK is a check" "$(line terse)" "ok terse 1 checks"
assert_match "and a summary" "$OUT" "2 suites, 3 checks, 0 failed"
assert_match "that names the jq" "$OUT" "$(jq --version)"

suite red <<<'echo "ok - one"; echo "not ok - two"; exit 1'
suite quietly-red <<<'echo "not ok - one"; exit 0'
suite crash <<<'echo "ok - one"; exit 7'
suite silent <<<':'
run
assert_eq "one that fails: exit 1" "$RC" "1"
assert_match "a failed check" "$(line red)" "FAILED red 1 checks"
assert_match "…also when the suite exits 0" "$(line quietly-red)" "1 failed"
assert_match "a suite that stops half-way" "$(line crash)" "exit 7"
assert_match "a suite that checks nothing" "$(line silent)" "reported no check"
assert_match "the summary counts them" "$OUT" "6 suites, 5 checks, 4 failed"
log=$(sed -n 's/^  red: 1 failed  //p' <<<"$OUT")
assert_match "and names the log" "$(read_file "$log")" "not ok - two"

# Each hanging process sleeps for a time of its own, to be found by: $Z and a digit,
# which another run of this suite does not share.
Z=7$$
trap 'pkill -f "^sleep $Z[0-9]$"; rm -rf "$WORK"' EXIT
suite hangs <<<"echo 'ok - one'; sleep ${Z}1 & sleep ${Z}2"
run --timeout 1 hangs
assert_match "a suite that hangs is stopped" "$RC $(line hangs)" "stopped after 1 s"
assert_eq "with all it started" "$(pgrep -f "^sleep $Z[12]$")" ""
# A runner inside a suite has process groups of its own; a stopped suite takes them along.
suite nested <<<"bash '$P/tests/run.sh' hangs"
run --timeout 2 nested
assert_match "a runner inside a suite that hangs is stopped" "$(line nested)" "stopped after 2 s"
assert_eq "…with the suites it runs" "$(pgrep -f "^sleep $Z[12]$")" ""
# A suite that ends at once: its watchdog goes with it, however early it is.
for i in $(seq 20); do suite "quick$i" <<<'echo "ok - one"'; done
run --timeout "${Z}5" 'quick*'
assert_eq "no watchdog outlives its suite" "$RC:$(pgrep -f "^sleep ${Z}5$")" "0:"
rm "$P/tests/"quick*.test.sh
# A run that is stopped: no suite, worker or watchdog goes on, and none starts.
# -j 1 leaves one suite to come; the watchdog's sleep is told by the limit.
suite later <<<': > "$HOME/later-ran"; echo "ok - one"'
for sig in TERM INT; do
  # Under run.sh this suite ignores INT, which bash cannot undo for what it starts.
  set -m; HOME="$WORK" perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' bash "$P/tests/run.sh" -j 1 --timeout "${Z}4" hangs later > "$WORK/out" 2>&1 & pid=$!; set +m
  for i in $(seq 50); do [ "$(pgrep -fc "^sleep $Z[124]$")" -lt 3 ] || break; sleep 0.1; done
  assert_eq "$sig: a run under way" "$(pgrep -fc "^sleep $Z[124]$")" "3"
  kill -"$sig" "$pid"; wait "$pid"
  assert_eq "$sig: exit 130, and nothing of it goes on" "$?:$(pgrep -f "^sleep $Z[124]$|^bash $P/tests/run.sh --one"):$(ls "$WORK/later-ran" 2>/dev/null)" "130::"
  pkill -f "^sleep $Z[124]$"
done
suite leaves <<<"echo 'ok - one'; sleep ${Z}3 & exit 0"
run leaves
assert_match "a process left behind is named" "$(line leaves)" "left running: sleep ${Z}3"
assert_eq "and stopped" "$(pgrep -f "^sleep ${Z}3$")" ""
assert_eq "the suite itself passed" "$RC" "0"

suite env <<<'[ -z "${o:-}${STENSWF_PR_SCOPE:-}" ] && echo "ok - clean" || echo "not ok - o=${o:-}"; : > "$(mktemp)"'
export o=exported STENSWF_PR_SCOPE=prd; run env; unset o STENSWF_PR_SCOPE
assert_eq "nothing exported by the caller reaches a suite" "$RC" "0"
assert_eq "and its temporary files go with it" "$(ls "$(dirname "$(ls -td "$TMPDIR"/stenswf-tests.*/results | head -1)")" | tr '\n' ' ')" "bin env.log results "

mkdir "$WORK/jq"; printf '#!/bin/sh\necho jq-1.6\n' > "$WORK/jq/other"; chmod +x "$WORK/jq/other"
suite which <<<'[ "$(jq --version)" = jq-1.6 ] && echo "ok - the jq given" || echo "not ok - $(jq --version)"'
run --jq "$WORK/jq/other" which
assert_eq "--jq: the suites run on that one" "$RC" "0"
assert_match "an old one is pointed out" "$OUT" "note: jq-1.6 starts"
STENSWF_TEST_JQ="$WORK/jq/other" run which; assert_eq "…as by STENSWF_TEST_JQ" "$RC" "0"
git -C "$R" config stenswf.testJq "$WORK/jq/other"; run which; assert_eq "…and by stenswf.testJq" "$RC" "0"
run --jq "$WORK/none" which; assert_eq "one that does not exist: refused" "$RC" "2"
git -C "$R" config --unset stenswf.testJq

run nope; assert_eq "an unknown suite: exit 2" "$RC $OUT" "2 run.sh: no suite nope"
run --list 'qu*' good.test.sh; assert_eq "suites by glob and by file" "$(sort <<<"$OUT" | paste -sd' ' -)" "good quietly-red"

# --- --changed ------------------------------------------------------------------------
rm "$P/tests/"*.test.sh
echo 'x' > "$P/scripts/deep.sh"; echo '. deep.sh' > "$P/scripts/upper.sh"; echo 'x' > "$P/scripts/alone.sh"
echo 'x' > "$P/skills/a/SKILL.md"; echo 'x' > "$P/tests/README.md"
suite upper <<<'echo "ok - upper.sh"'; suite skill <<<'echo "ok - skills/a/SKILL.md"'; suite other <<<'echo "ok - 1"'; suite runner <<<'echo "ok - run.sh"'
suite shell-state <<<'echo "ok - reads everything"'
git -C "$R" add -A; git -C "$R" commit -qm base; git -C "$R" branch base
picked() { run --list --changed base; git -C "$R" checkout -q .; git -C "$R" clean -fdq; sort <<<"$OUT" | paste -sd' ' -; }
assert_eq "nothing changed: nothing to run" "$(picked)" "nothing in the plugin changed since base"
echo y > "$P/scripts/deep.sh"; assert_eq "a script: the suites that reach it, through another script too" "$(picked)" "shell-state upper"
echo y > "$P/skills/a/SKILL.md"; assert_eq "a skill: the suites that name it" "$(picked)" "shell-state skill"
echo '#' >> "$P/tests/other.test.sh"; assert_eq "a suite: itself" "$(picked)" "other shell-state"
echo 'echo "ok - 1"' > "$P/tests/new.test.sh"; assert_eq "a new suite counts before it is committed" "$(picked)" "new shell-state"
echo "# y" >> "$P/tests/run.sh"; assert_eq "the runner: the suite that tests it" "$(picked)" "runner shell-state"
echo y > "$P/scripts/alone.sh"; assert_eq "a file no suite reaches: all of them" "$(picked)" "other runner shell-state skill upper"
run --changed nowhere; assert_eq "a ref that does not exist: exit 2" "$RC" "2"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
