#!/usr/bin/env bash
# Slow-test report: name every test in one JUnit XML file that took more than
# 10 % of the per-test timeout. It reports and never blocks. Usage:
#   slow-tests.sh <junit.xml> <timeout-seconds>
# A timeout of 0 means the runner has none. The file is read with python3's
# standard XML reader; without python3 the report is skipped, never guessed.
# Output lines and rules: ../references/pr-ci-merge.md#slow-tests.
set -u

PCT=10   # a test is slow above this share of its timeout, in percent
usage() { echo "slow-tests: usage: slow-tests.sh <junit.xml> <timeout-seconds>"; exit 2; }
[ $# -eq 2 ] || usage
FILE=$1 TIMEOUT=$2
[[ "$TIMEOUT" =~ ^[0-9]+([.][0-9]+)?$ ]] || usage
[ -e "$FILE" ] && [ -s "$FILE" ] || { echo "slow-tests: skipped (no junit)"; exit 0; }
[ -r "$FILE" ] || { echo "slow-tests: cannot parse $FILE"; exit 2; }
[[ "$TIMEOUT" =~ ^0*([.]0*)?$ ]] && { echo "slow-tests: skipped (no timeout)"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "slow-tests: skipped (no xml reader)"; exit 0; }

exec python3 -I - "$FILE" "$TIMEOUT" "$PCT" <<'PY'
import math, sys
import xml.etree.ElementTree as ET

path, timeout_arg, pct = sys.argv[1], sys.argv[2], float(sys.argv[3])
timeout = float(timeout_arg)
try:
    root = ET.parse(path).getroot()
except (ET.ParseError, OSError, ValueError):
    root = None
if root is None or next(root.iter("testsuite"), None) is None:
    print("slow-tests: cannot parse %s" % path)
    sys.exit(2)

cases = list(root.iter("testcase"))
if not cases:
    print("slow-tests: skipped (empty junit)")
    sys.exit(0)

def seconds(raw):
    try:
        t = float(raw)
    except (TypeError, ValueError):
        return None
    return t if math.isfinite(t) and t >= 0 else None

timed = [(c, seconds(c.get("time"))) for c in cases]
timed = [(c, t) for c, t in timed if t is not None]
if not timed:
    print("slow-tests: skipped (no timings)")
    sys.exit(0)

slow = 0
for case, t in timed:
    if t * 100 <= timeout * pct:
        continue
    cls, name, f = case.get("classname", ""), case.get("name", ""), case.get("file", "")
    if not f and "/" in cls:
        f = cls
    test = name if not cls or cls == f else "%s.%s" % (cls, name)
    share = "%.1f" % (t * 100 / timeout)
    if share.endswith(".0"):
        share = share[:-2]
    print("slow: %s::%s %ss of %ss (%s%%)" % (f or "file unknown", test, case.get("time"), timeout_arg, share))
    slow += 1
print("slow-tests: %d slow" % slow)
PY
