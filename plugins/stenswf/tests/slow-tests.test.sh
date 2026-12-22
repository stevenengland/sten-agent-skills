#!/usr/bin/env bash
# Behavior tests for scripts/slow-tests.sh, the delivery checkpoint's slow-test
# report (#142). A test that uses a large share of its timeout passes today and
# fails later on a slower runner. The script reads one JUnit XML file and names
# every test over 10 % of the per-test timeout. It reports; it never blocks:
# exit 0 whatever it finds, exit 2 only on a usage error or malformed input.
# The runner outputs below are inline fixtures shaped like pytest (xunit1),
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

# --- Errors: exit 2 ------------------------------------------------------------------
printf 'FAILED tests/test_api.py::test_retry\n' >"$WORK/text.xml"
run "$WORK/text.xml" 5
assert_eq "no testsuite element: cannot parse, exit 2" "$RC:$OUT" "2:slow-tests: cannot parse $WORK/text.xml"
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

# --- Wiring ----------------------------------------------------------------------------
PCM="$HERE/../references/pr-ci-merge.md"
CHK=$(between '^## Delivery checkpoint' "$PCM" '^### Clean-tree gate')
SLOW_DOC=$(between '^### Slow tests' "$PCM" '^##')
assert_match "checkpoint step 6 points at the slow-test report" "$CHK" "[slow tests](#slow-tests)"
assert_match "the slow-test block calls the script" "$SLOW_DOC" 'bash "{plugin}/scripts/slow-tests.sh" "$JUNIT" "$TIMEOUT"'
assert_match "the JUnit file lives outside the work tree" "$SLOW_DOC" 'git rev-parse --git-common-dir'
assert_match "the suite writes JUnit to \$1" "$SLOW_DOC" '"$1"'
assert_match "and the gate passes it the JUnit path" "$SLOW_DOC" ' sh "$JUNIT"'
assert_match "the JUnit file is removed after" "$SLOW_DOC" 'rm -f "$JUNIT"'
assert_match "the threshold is stated" "$SLOW_DOC" "10 %"
assert_match "the report never blocks the checkpoint" "$SLOW_DOC" "never fails the checkpoint"
assert_match "no reporter package is added" "$SLOW_DOC" "Never add a reporter package"
assert_match "only the total line goes in the PR evidence" "$SLOW_DOC" "\`slow-tests:\` line goes in the evidence"
gate_at=$(grep -n -m1 '^Only `gate: pass` passes' "$PCM" | cut -d: -f1)
slow_at=$(grep -n -m1 '^### Slow tests' "$PCM" | cut -d: -f1)
[ -n "$gate_at" ] && [ -n "$slow_at" ] && [ "$gate_at" -lt "$slow_at" ] \
  && ok "the slow-test block comes after the gate's pass rule" \
  || fail "the slow-test block comes after the gate's pass rule (gate=$gate_at slow=$slow_at)"
SLOW_RULE=$(between '^### Slow tests' "$HERE/../skills/review/slice.md" '^##')
assert_match "review raises a slow test the slice added or changed" "$SLOW_RULE" "added or changed"
assert_match "as a Medium maintainability finding" "$SLOW_RULE" "\`maintainability\` finding, **Medium**"
assert_match "with the proof review-proof names" "$SLOW_RULE" "review-proof.md#what-the-proof-holds"
PROOF=$(between '^## What the proof holds' "$HERE/../references/review-proof.md" '^## Reachability')
assert_match "review-proof names the slow-test proof: the reviewer's own run" "$PROOF" "Slow test"
assert_match "the shipper's line is never the proof" "$PROOF" "never the proof"
README=$(cat "$HERE/README.md")
assert_match "the suite is listed in tests/README.md" "$README" "[\`slow-tests.test.sh\`](slow-tests.test.sh)"
assert_match "and has its run line" "$README" "bash plugins/stenswf/tests/slow-tests.test.sh"
assert_match "the script is in the plugin README tree" "$(cat "$HERE/../README.md")" "│       │   ├── slow-tests.sh"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
