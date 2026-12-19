#!/usr/bin/env bash
# Check an interview-lens gate, or print one lens dispatch message: the lens
# block, the shared context block and the return format, copied verbatim from
# references/interview-lenses.md, with the <…> slots filled.
# Contract: plugins/stenswf/references/interview-lenses.md#2-gate and
# #3-dispatch-the-lenses.
#
# Usage:
#   lens-prompt.sh gate <dir>
#       Check <dir>/gate.md against <dir>/questions.md and print the Gate: line.
#   lens-prompt.sh <design|strategy|precedent> <subject> <dir>
#       Check the gate the same way, then print the lens's message carrying only
#       the questions the gate routed to it. Exit 3, printing nothing, when the
#       gate routed none.
#
# <dir> is the lens directory. It holds questions.md (drafting: one block per
# question, each starting "Q<n> " or "Q<n> [business] "; spaces or tabs may
# separate them), gate.md (one line per drafted question), orientation.md and
# pinned.md. Gate lines:
#   Q<n> settled — <convention|anchor|analog> (<evidence>)
#   Q<n> heavy → <lens> (<angle>)[, <lens> (<angle>)…]
# with "[business]" after Q<n> exactly when questions.md tags the question so.
# A heavy line needs at least one route, and every route must be valid.
# Each angle must be one the reference's routing table gives to that lens, and
# a [business] question is never settled. Exit 2 on bad usage, an unreadable
# file, or a gate that fails the check; no prompt is printed then.

set -eu

LENSES="$(dirname -- "${BASH_SOURCE[0]}")/../references/interview-lenses.md"
USAGE="usage: lens-prompt.sh gate <dir> | lens-prompt.sh <design|strategy|precedent> <subject> <dir>"

die() { echo "lens-prompt: $1" >&2; exit 2; }

case "${1:-}" in
  gate) [ "$#" -eq 2 ] || { echo "$USAGE" >&2; exit 2; }; MODE=gate; DIR=$2 ;;
  design|strategy|precedent) [ "$#" -eq 3 ] || { echo "$USAGE" >&2; exit 2; }
    MODE=$1; SUBJECT=$2; DIR=$3 ;;
  *) [ -z "${1:-}" ] || echo "lens-prompt: unknown lens '$1'" >&2; echo "$USAGE" >&2; exit 2 ;;
esac
NEEDED="questions.md gate.md"
[ "$MODE" = gate ] || NEEDED="orientation.md $NEEDED pinned.md"
for f in $NEEDED; do
  [ -r "$DIR/$f" ] || die "cannot read $DIR/$f"
done

# Check the gate. In gate mode print the summary line; in a lens mode print the
# text of each question routed to that lens, in question order, or exit 3.
# The routing table is read from the reference, under its header row.
check_gate() {
  awk -v mode="$MODE" '
    function fail(msg) { print "lens-prompt: " msg > "/dev/stderr"; failed = 1; exit 2 }
    FNR == 1 { file++ }
    file == 1 {
      if ($0 == "| Angle of the question | Lens |") { table = 1; next }
      if (table && $0 !~ /^\|/) table = 0
      if (table && $0 ~ /^\| `/) {
        lens = $0; sub(/ *\| *$/, "", lens); sub(/.*\| */, "", lens); lens = tolower(lens)
        rest = $0
        while ((i = index(rest, "`")) > 0) {
          rest = substr(rest, i + 1); j = index(rest, "`")
          angle[substr(rest, 1, j - 1)] = lens; rest = substr(rest, j + 1)
        }
      }
      next
    }
    file == 2 {
      if ($0 ~ /^Q[0-9]+([ \t]|$)/) {
        n = $0; sub(/^Q/, "", n); sub(/[^0-9].*/, "", n)
        if (n in text) fail("questions.md: Q" n " is drafted twice")
        order[++drafted] = n; cur = n; text[n] = $0
        business[n] = ($0 ~ /^Q[0-9]+[ \t]+\[business\]/)
      } else if (cur != "") text[cur] = text[cur] "\n" $0
      else if ($0 ~ /[^ \t]/) fail("questions.md: text before the first Q<n> line")
      next
    }
    file == 3 {
      if ($0 !~ /[^ \t]/) next
      if ($0 !~ /^Q[0-9]+[ \t]/) fail("gate.md: not a gate line: " $0)
      n = $0; sub(/^Q/, "", n); sub(/[^0-9].*/, "", n)
      if (!(n in text)) fail("gate.md: Q" n " was not drafted in questions.md")
      if (n in gated) fail("gate.md: Q" n " has more than one line")
      gated[n] = 1
      rest = $0; sub(/^Q[0-9]+[ \t]+/, "", rest)
      tagged = (rest ~ /^\[business\][ \t]/)
      if (tagged) sub(/^\[business\][ \t]+/, "", rest)
      if (tagged != business[n])
        fail("gate.md: Q" n "\047s [business] tag does not match questions.md")
      if (rest ~ /^settled (—|--?) /) {
        if (tagged) fail("gate.md: Q" n " is [business]; the gate never settles one")
        sub(/^settled (—|--?) /, "", rest)
        if (rest !~ /^(convention|anchor|analog) \(.*[^ ].*\)$/)
          fail("gate.md: Q" n " settled needs convention|anchor|analog (<evidence>): " rest)
        settled++
      } else if (rest ~ /^heavy (→|->) /) {
        sub(/^heavy (→|->) /, "", rest)
        k = split(rest, parts, /, /)
        if (k == 0) fail("gate.md: Q" n " heavy names no <lens> (<angle>)")
        for (p = 1; p <= k; p++) {
          if (parts[p] !~ /^(design|strategy|precedent) \([a-z-]+\)$/)
            fail("gate.md: Q" n " route needs <lens> (<angle>): " parts[p])
          lens = parts[p]; sub(/ .*/, "", lens)
          a = parts[p]; sub(/^[a-z]+ \(/, "", a); sub(/\)$/, "", a)
          if (angle[a] != lens)
            fail("gate.md: Q" n " routes " lens " for angle \047" a "\047, which the routing table gives to " \
              ((a in angle) ? angle[a] : "no lens"))
          if ((n, lens) in routed) fail("gate.md: Q" n " names " lens " twice")
          routed[n, lens] = 1; per[lens]++
        }
        heavy++
      } else fail("gate.md: Q" n " needs \"settled — <kind> (<evidence>)\" or \"heavy → <lens> (<angle>)\"")
      next
    }
    END {
      if (failed) exit 2
      for (i = 1; i <= drafted; i++)
        if (!(order[i] in gated)) fail("gate.md: drafted Q" order[i] " has no gate line")
      if (mode == "gate") {
        line = "Gate: " drafted + 0 " drafted, " settled + 0 " settled via orientation, " heavy + 0 " routed"
        split("design strategy precedent", names, " "); list = ""
        for (i = 1; i <= 3; i++)
          if (per[names[i]]) list = list (list == "" ? "" : ", ") names[i] " " per[names[i]]
        if (list != "") line = line " (" list ")"
        print line
        exit 0
      }
      for (i = 1; i <= drafted; i++)
        if ((order[i], mode) in routed) { print text[order[i]]; any = 1 }
      exit any ? 0 : 3
    }' "$LENSES" "$DIR/questions.md" "$DIR/gate.md"
}

if [ "$MODE" = gate ]; then
  check_gate
  exit
fi

QUESTIONS=$(mktemp)
trap 'rm -f "$QUESTIONS"' EXIT
rc=0; check_gate > "$QUESTIONS" || rc=$?
case $rc in
  0) ;;
  3) echo "lens-prompt: the gate routed no question to $MODE; do not dispatch it" >&2; exit 3 ;;
  *) exit 2 ;;
esac

case "$MODE" in
  design) LENS="Design lens" ;;
  strategy) LENS="Strategy lens" ;;
  precedent) LENS="Precedent lens" ;;
esac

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
printf '%s\n\n%s\n\n%s\n' "$LENS_BLOCK" "$CONTEXT_BLOCK" "$RETURN_BLOCK" \
  | fill "$DIR/orientation.md" "$QUESTIONS" "$DIR/pinned.md"
