#!/usr/bin/env bash
# Print one interview-lens dispatch message: the lens block, the shared context
# block and the return format, copied verbatim from
# references/interview-lenses.md, with the <…> slots filled.
# Contract: plugins/stenswf/references/interview-lenses.md#2-dispatch-the-lenses.
#
# Usage: lens-prompt.sh <design|strategy|precedent> <subject> <orientation-file> <questions-file> <pinned-file>
#   <subject> fills <SUBJECT>; each file's content replaces the line holding
#   its slot (<ORIENTATION>, <QUESTIONS>, <PINNED>).

set -eu

LENSES="$(dirname -- "${BASH_SOURCE[0]}")/../references/interview-lenses.md"
USAGE="usage: lens-prompt.sh <design|strategy|precedent> <subject> <orientation-file> <questions-file> <pinned-file>"

[ "$#" -eq 5 ] || { echo "$USAGE" >&2; exit 2; }
case "$1" in
  design) LENS="Design lens" ;;
  strategy) LENS="Strategy lens" ;;
  precedent) LENS="Precedent lens" ;;
  *) echo "lens-prompt: unknown lens '$1'" >&2; echo "$USAGE" >&2; exit 2 ;;
esac
SUBJECT=$2
for f in "$3" "$4" "$5"; do
  [ -r "$f" ] || { echo "lens-prompt: cannot read $f" >&2; exit 2; }
done

# The first fenced block under the heading "### <title>"; fails when absent.
block() {
  awk -v h="### $1" '
    $0 == h { under = 1; next }
    under && /^```/ { if (fenced) { found = 1; exit } fenced = 1; next }
    fenced { print }
    END { exit !found }' "$LENSES" \
    || { echo "lens-prompt: no '### $1' block in $LENSES" >&2; return 1; }
}

# Fill the slots: <SUBJECT> anywhere, a file slot as the whole line.
fill() {
  awk -v subject="$SUBJECT" -v o="$1" -v q="$2" -v p="$3" '
    function paste(file,  line) { while ((getline line < file) > 0) print line; close(file) }
    $0 == "<ORIENTATION>" { paste(o); next }
    $0 == "<QUESTIONS>"   { paste(q); next }
    $0 == "<PINNED>"      { paste(p); next }
    {
      out = ""
      while ((i = index($0, "<SUBJECT>")) > 0) {
        out = out substr($0, 1, i - 1) subject
        $0 = substr($0, i + length("<SUBJECT>"))
      }
      print out $0
    }'
}

LENS_BLOCK=$(block "$LENS")
CONTEXT_BLOCK=$(block "Shared context block")
RETURN_BLOCK=$(block "Return format")
printf '%s\n\n%s\n\n%s\n' "$LENS_BLOCK" "$CONTEXT_BLOCK" "$RETURN_BLOCK" | fill "$3" "$4" "$5"
