#!/usr/bin/env bash
# Slow-test report: name every test in one JUnit XML file that took more than
# 10 % of the per-test timeout. It reports and never blocks. Usage:
#   slow-tests.sh <junit.xml> <timeout-seconds>
# A timeout of 0 means the runner has none. Parsed with awk, no new dependency.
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

LC_ALL=C awk -v timeout="$TIMEOUT" -v pct="$PCT" -v file="$FILE" '
  { doc = doc $0 "\n" }
  # Drop the spans that hold text, not tags: CDATA (captured output) and comments.
  function cut(s, op, cl,   i, j, out) {
    out = ""
    while ((i = index(s, op)) > 0) {
      j = index(substr(s, i + length(op)), cl)
      if (j == 0) return out substr(s, 1, i - 1)
      out = out substr(s, 1, i - 1); s = substr(s, i + length(op) + j - 1 + length(cl))
    }
    return out s
  }
  function attr(tag, key,   m, v) {
    if (!match(tag, "[[:space:]]" key "=(\"[^\"]*\"|\047[^\047]*\047)")) return ""
    v = substr(tag, RSTART + length(key) + 3, RLENGTH - length(key) - 4)
    gsub(/&lt;/, "<", v); gsub(/&gt;/, ">", v); gsub(/&quot;/, "\"", v); gsub(/&apos;/, "\047", v)
    gsub(/&amp;/, "\\&", v)
    return v
  }
  END {
    doc = cut(cut(doc, "<![CDATA[", "]]>"), "<!--", "-->")
    if (doc !~ /<testsuite/) { print "slow-tests: cannot parse " file; exit 2 }
    n = 0; slow = 0
    while (match(doc, /<testcase[[:space:]/>][^>]*>/)) {
      tag = substr(doc, RSTART, RLENGTH); doc = substr(doc, RSTART + RLENGTH); n++
      t = attr(tag, "time"); if (t == "" || t * 100 <= timeout * pct) continue
      cls = attr(tag, "classname"); name = attr(tag, "name"); f = attr(tag, "file")
      if (f == "" && cls ~ /\//) f = cls
      id = (f == "" ? "file unknown" : f) "::" (cls == "" || cls == f ? name : cls "." name)
      share = sprintf("%.1f", t * 100 / timeout); sub(/[.]0$/, "", share)
      printf "slow: %s %ss of %ss (%s%%)\n", id, t, timeout, share
      slow++
    }
    if (n == 0) { print "slow-tests: skipped (empty junit)"; exit 0 }
    print "slow-tests: " slow " slow"
  }' "$FILE"
