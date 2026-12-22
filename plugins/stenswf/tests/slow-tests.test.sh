#!/usr/bin/env bash
# Behavior tests for scripts/slow-tests.sh, the delivery checkpoint's slow-test
# report (#142). A test that uses a large share of its timeout passes today and
# fails later on a slower runner. The script reads one JUnit XML file and names
# every test over 10 % of the per-test timeout. It reports; it never blocks:
# exit 0 whatever it finds, exit 2 only on a usage error or malformed input.
# The checkpoint's block keeps the gate's exit status and removes the JUnit
# file whatever the reporter does. The runner outputs below are inline fixtures shaped like pytest (xunit1),
# jest-junit, vitest and go-junit-report write them.
#
# Run: bash plugins/stenswf/tests/slow-tests.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SLOW="$HERE/../scripts/slow-tests.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

run() { OUT=$(bash "$SLOW" "$@" 2>&1); RC=$?; }

# --- pytest, junit_family=xunit1: file attribute present ------------------------
cat >"$WORK/pytest.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<testsuites><testsuite name="pytest" errors="0" failures="0" skipped="0" tests="3" time="2.100">
<testcase classname="tests.test_api.TestFetch" file="tests/test_api.py" line="10" name="test_retry" time="1.250" />
<testcase classname="tests.test_api.TestFetch" file="tests/test_api.py" line="20" name="test_fast" time="0.010" />
<testcase classname="tests.test_db" file="tests/test_db.py" line="5" name="test_exactly_ten" time="0.500"><system-out><![CDATA[<testcase name="fake" time="99" />]]></system-out></testcase>
</testsuite></testsuites>
EOF
run "$WORK/pytest.xml" 5
assert_eq "pytest: a slow test is reported and the run still exits 0" "$RC" "0"
assert_eq "pytest: one line per slow test, then the total" "$OUT" \
"slow: tests/test_api.py::tests.test_api.TestFetch.test_retry 1.250s of 5s (25%)
slow-tests: 1 slow"
assert_nomatch "a test at exactly 10 % is not slow" "$OUT" "test_exactly_ten"
assert_nomatch "a testcase inside captured output is not a test" "$OUT" "fake"

run "$WORK/pytest.xml" 100
assert_eq "none over the threshold: the total says 0" "$RC:$OUT" "0:slow-tests: 0 slow"

# --- jest-junit with JEST_JUNIT_ADD_FILE_ATTRIBUTE=true ---------------------------
cat >"$WORK/jest.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites name="jest tests" tests="2" failures="0" errors="0" time="1.9">
  <testsuite name="fetch" errors="0" failures="0" skipped="0" timestamp="2026-12-22T10:00:00" time="1.9" tests="2">
    <testcase classname="fetch retries &amp; backs off" name="fetch retries &amp; backs off" time="0.734" file="src/fetch.test.js">
    </testcase>
    <testcase classname="fetch returns data" name="fetch returns data" time="0.002" file="src/fetch.test.js">
    </testcase>
  </testsuite>
</testsuites>
EOF
run "$WORK/jest.xml" 5
assert_eq "jest: entities are decoded and a fractional share keeps one decimal" "$RC:$OUT" \
"0:slow: src/fetch.test.js::fetch retries & backs off.fetch retries & backs off 0.734s of 5s (14.7%)
slow-tests: 1 slow"

# --- vitest: the classname is the path; it is not repeated -------------------------
cat >"$WORK/vitest.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8" ?>
<testsuites name="vitest tests" tests="1" failures="0" errors="0" time="3.1">
    <testsuite name="src/sum.test.ts" timestamp="2026-12-22T10:00:00" hostname="h" tests="1" failures="0" errors="0" skipped="0" time="3.1">
        <testcase classname="src/sum.test.ts" name="sum &gt; adds large lists"
                  time="3.05">
        </testcase>
    </testsuite>
</testsuites>
EOF
run "$WORK/vitest.xml" 5
assert_eq "vitest: a path classname is the file, and a tag across lines is read" "$RC:$OUT" \
"0:slow: src/sum.test.ts::sum > adds large lists 3.05s of 5s (61%)
slow-tests: 1 slow"

# --- go-junit-report: the classname is the package path ---------------------------
cat >"$WORK/go.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<testsuites tests="2" failures="0">
	<testsuite name="example.com/app/store" tests="2" failures="0" errors="0" time="4.200">
		<testcase classname="example.com/app/store" name="TestSave" time="4.100"></testcase>
		<testcase classname="example.com/app/store" name="TestLoad" time="0.100"></testcase>
	</testsuite>
</testsuites>
EOF
run "$WORK/go.xml" 10
assert_eq "go: the package path stands for the file" "$RC:$OUT" \
"0:slow: example.com/app/store::TestSave 4.100s of 10s (41%)
slow-tests: 1 slow"

# --- pytest default xunit2: no file attribute, a dotted classname ------------------
cat >"$WORK/xunit2.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<testsuites><testsuite name="pytest" tests="1"><testcase classname='tests.test_api' name='test_slow' time='2.0'/></testsuite></testsuites>
EOF
run "$WORK/xunit2.xml" 2.5
assert_eq "no file attribute and no path: file unknown, still reported" "$RC:$OUT" \
"0:slow: file unknown::tests.test_api.test_slow 2.0s of 2.5s (80%)
slow-tests: 1 slow"

# --- Skips: one visible line, exit 0 -------------------------------------------------
run "$WORK/missing.xml" 5
assert_eq "a missing file: skipped (no junit)" "$RC:$OUT" "0:slow-tests: skipped (no junit)"
: >"$WORK/untouched.xml"
run "$WORK/untouched.xml" 5
assert_eq "an empty file, as mktemp left it: skipped (no junit)" "$RC:$OUT" "0:slow-tests: skipped (no junit)"
printf '<testsuites><testsuite name="none" tests="0"></testsuite></testsuites>\n' >"$WORK/empty.xml"
run "$WORK/empty.xml" 5
assert_eq "zero testcases: skipped (empty junit)" "$RC:$OUT" "0:slow-tests: skipped (empty junit)"
run "$WORK/pytest.xml" 0
assert_eq "a timeout of 0: skipped (no timeout)" "$RC:$OUT" "0:slow-tests: skipped (no timeout)"

# --- Only timed testcases count --------------------------------------------------------
cat >"$WORK/untimed.xml" <<'EOF'
<testsuites><testsuite name="t"><testcase classname="a" name="no_time"/><testcase classname="a" name="bad" time="n/a"/><testcase classname="a" name="nan" time="nan"/></testsuite></testsuites>
EOF
run "$WORK/untimed.xml" 5
assert_eq "testcases without a valid time: skipped (no timings), never 0 slow" "$RC:$OUT" "0:slow-tests: skipped (no timings)"

# --- No XML reader: skipped, never guessed ---------------------------------------------
mkdir -p "$WORK/nopath"
OUT=$(PATH="$WORK/nopath" "$BASH" "$SLOW" "$WORK/pytest.xml" 5 2>&1); RC=$?
assert_eq "no python3 on PATH: skipped (no xml reader)" "$RC:$OUT" "0:slow-tests: skipped (no xml reader)"

# --- Errors: exit 2 ------------------------------------------------------------------
printf 'FAILED tests/test_api.py::test_retry\n' >"$WORK/text.xml"
run "$WORK/text.xml" 5
assert_eq "not XML: cannot parse, exit 2" "$RC:$OUT" "2:slow-tests: cannot parse $WORK/text.xml"
printf '<report><testcase name="x" time="9"/></report>\n' >"$WORK/nosuite.xml"
run "$WORK/nosuite.xml" 5
assert_eq "no testsuite element: cannot parse, exit 2" "$RC:$OUT" "2:slow-tests: cannot parse $WORK/nosuite.xml"
if [ "$(id -u)" != 0 ]; then
  cp "$WORK/pytest.xml" "$WORK/locked.xml" && chmod 000 "$WORK/locked.xml"
  run "$WORK/locked.xml" 5
  assert_eq "an unreadable file: cannot parse, exit 2" "$RC:$OUT" "2:slow-tests: cannot parse $WORK/locked.xml"
fi
run "$WORK/pytest.xml"
assert_eq "a missing timeout argument is a usage error" "$RC" "2"
assert_match "and says how to call it" "$OUT" "usage: slow-tests.sh <junit.xml> <timeout-seconds>"
run "$WORK/pytest.xml" 5s
assert_eq "a timeout that is not a number is a usage error" "$RC" "2"
run "$WORK/pytest.xml" 5 extra
assert_eq "an extra argument is a usage error" "$RC" "2"

# --- It writes nothing and needs no repo ---------------------------------------------
OUT=$(cd "$WORK" && GIT_CEILING_DIRECTORIES="$WORK" bash "$SLOW" pytest.xml 5 2>&1); RC=$?
assert_eq "a relative path outside any git repo works" "$RC:$(tail -1 <<<"$OUT")" "0:slow-tests: 1 slow"

# --- The checkpoint block: the gate's status wins, the JUnit file goes ---------------
# Run the documented block with stub scripts in a throwaway repo: the stub gate
# writes JUnit to the path it is given and exits $GATE_STUB; the stub reporter
# exits $REPORT_STUB. Under errexit too, since an agent's shell may set it.
PCM="$HERE/../references/pr-ci-merge.md"
STUB="$WORK/stub"; mkdir -p "$STUB/scripts"
cat >"$STUB/scripts/clean-tree-gate.sh" <<'EOF'
for a; do last=$a; done
printf '%s\n' "$last" >"$SEEN"
printf '<testsuites><testsuite name="s"><testcase name="t" time="1"/></testsuite></testsuites>\n' >"$last"
exit "$GATE_STUB"
EOF
printf 'exit "$REPORT_STUB"\n' >"$STUB/scripts/slow-tests.sh"
BLOCK=$(given "$(fenced_bash '### Slow tests' "$PCM")" TIMEOUT)
BLOCK=${BLOCK//\{plugin\}/$STUB}
git init -q "$WORK/repo"
block() { # <shell flag> <gate rc> <reporter rc>
  rm -f "$WORK/seen"
  (cd "$WORK/repo" && SEEN="$WORK/seen" TIMEOUT=5 GATE_STUB=$2 REPORT_STUB=$3 bash $1 -c "$BLOCK" >/dev/null 2>&1); RC=$?
  JUNIT_LEFT=$( [ -s "$WORK/seen" ] && [ -e "$(cat "$WORK/seen")" ] && echo left || echo gone )
}
for flag in +e -e; do
  block "$flag" 1 2
  assert_eq "bash $flag: a failed gate keeps its status when the reporter fails, and the JUnit file goes" "$RC:$JUNIT_LEFT" "1:gone"
  block "$flag" 0 2
  assert_eq "bash $flag: a reporter error never fails a passing gate" "$RC:$JUNIT_LEFT" "0:gone"
done
[ -s "$WORK/seen" ] && ok "the gate was handed the JUnit path" || fail "the gate was handed the JUnit path"

README=$(cat "$HERE/README.md")
assert_match "the suite is listed in tests/README.md" "$README" "[\`slow-tests.test.sh\`](slow-tests.test.sh)"
assert_match "and has its run line" "$README" "bash plugins/stenswf/tests/slow-tests.test.sh"
assert_match "the script is in the plugin README tree" "$(cat "$HERE/../README.md")" "│       │   ├── slow-tests.sh"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
