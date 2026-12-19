#!/usr/bin/env bash
# Build the prompt of a templated subagent site into a file: one of the three
# interview lenses, thermo or deepening. The prompt is the site's template
# block, copied verbatim from its reference, with the <…> slots filled; the
# script writes it to <dir>/<name>.prompt.md and prints that path. The
# dispatch message is then only "Read `<path>` and follow it exactly."
# Contracts: plugins/stenswf/references/interview-lenses.md#2-gate and
# #3-dispatch-the-lenses, thermo-subagent.md, deepening-subagent.md,
# paths.md#subagents-and-coordinated-briefs.
#
# Usage:
#   subagent-prompt.sh gate <dir>
#       Check <dir>/gate.md against <dir>/questions.md and print the Gate: line.
#   subagent-prompt.sh [<flags>] <design|strategy|precedent> <subject> <dir>
#       Check the gate the same way and print the Gate: line on stderr, then
#       write the lens's prompt, carrying only the questions the gate routed
#       to it. Exit 3, writing no prompt, when the gate routed none.
#   subagent-prompt.sh [<flags>] thermo <N> <diff-path> <dir>
#   subagent-prompt.sh [<flags>] deepening <N> <slice|prd> <diff-path> <dir>
#       Write the thermo or deepening prompt for issue <N> and the diff file.
#
# Flags, before the site:
#   --file-mode          coordinated: end the prompt with the file-mode ending,
#                        which has the subagent write <name>.out.md.tmp in <dir>,
#                        rename it to <name>.out.md and reply with the path
#                        (coordination-dispatch.md step 2)
#   --code-root <root> <sha>
#                        pinned reads: start the prompt with the code-root line
#                        (coordination.md#base-ref); run from the repo root
#
# <name> is the site: design, strategy, precedent, thermo or deepening.
# For a lens, <dir> is the lens directory. It holds questions.md (drafting: one
# block per question, each starting "Q<n> " or "Q<n> [business] "; spaces or
# tabs may separate them), gate.md (one line per drafted question),
# orientation.md and pinned.md. Gate lines:
#   Q<n> settled — <convention|anchor|analog> (<evidence>)
#   Q<n> heavy (<trigger>[, <trigger>…][, uncertain: <what>]) → <angle>[, <angle>…]
# A trigger is a token of the reference's trigger table; "business-intent" is
# named exactly when questions.md tags the question [business], and such a
# question is never settled. "uncertain: <what>" needs text and comes last.
# Each angle is a token of the reference's routing table, which gives its lens;
# two angles of one lens route the question to that lens once. Gate lines carry
# no [business] tag. "--" or "-" may stand for "—", and "->" for "→".
# For thermo and deepening, <dir> is the review's dispatch directory
# (dispatch.sh dispatch_dir), never the work tree.
# Exit 2 on bad usage, an unknown site, an unreadable file, or a gate that
# fails the check; no prompt and no Gate: line is printed then.

set -eu

REFS="$(dirname -- "${BASH_SOURCE[0]}")/../references"
LENSES="$REFS/interview-lenses.md"
USAGE="usage: subagent-prompt.sh gate <dir>
       subagent-prompt.sh [--file-mode] [--code-root <root> <sha>] <design|strategy|precedent> <subject> <dir>
       subagent-prompt.sh [--file-mode] [--code-root <root> <sha>] thermo <N> <diff-path> <dir>
       subagent-prompt.sh [--file-mode] [--code-root <root> <sha>] deepening <N> <slice|prd> <diff-path> <dir>"

die() { echo "subagent-prompt: $1" >&2; exit 2; }
usage() { echo "$USAGE" >&2; exit 2; }

FILE_MODE=""; CODE_ROOT=""; READ_SHA=""
while :; do
  case "${1:-}" in
    --file-mode) FILE_MODE=1; shift ;;
    --code-root) [ "$#" -ge 3 ] && [ -n "$2" ] && [ -n "$3" ] || usage
      CODE_ROOT=$2; READ_SHA=$3; shift 3 ;;
    -*) echo "subagent-prompt: unknown flag '$1'" >&2; usage ;;
    *) break ;;
  esac
done

case "${1:-}" in
  gate) [ "$#" -eq 2 ] && [ -z "$FILE_MODE$CODE_ROOT" ] || usage; MODE=gate; DIR=$2 ;;
  design|strategy|precedent) [ "$#" -eq 3 ] || usage
    MODE=$1; SUBJECT=$2; DIR=$3 ;;
  thermo) [ "$#" -eq 4 ] || usage; MODE=$1; ISSUE=$2; DIFF=$3; DIR=$4 ;;
  deepening) [ "$#" -eq 5 ] || usage; MODE=$1; ISSUE=$2; REVIEW_MODE=$3; DIFF=$4; DIR=$5
    case $REVIEW_MODE in slice|prd) ;; *) die "deepening mode must be slice or prd, not '$REVIEW_MODE'" ;; esac ;;
  *) [ -z "${1:-}" ] || echo "subagent-prompt: unknown site '$1'" >&2; usage ;;
esac
[ -d "$DIR" ] || die "no directory $DIR"
case $MODE in
  thermo|deepening)
    case $ISSUE in ''|*[!0-9]*) die "issue must be a number, not '$ISSUE'" ;; esac
    [ -r "$DIFF" ] && [ -f "$DIFF" ] || die "cannot read the diff $DIFF" ;;
  *)
    NEEDED="questions.md gate.md"
    [ "$MODE" = gate ] || NEEDED="orientation.md $NEEDED pinned.md"
    for f in $NEEDED; do
      [ -r "$DIR/$f" ] || die "cannot read $DIR/$f"
    done ;;
esac
if [ -n "$CODE_ROOT" ]; then
  TOP=$(git rev-parse --show-toplevel 2>/dev/null) || die "--code-root: not inside a git repository ($PWD)"
fi

# Check the gate and build the Gate: summary line. In gate mode print it; in a
# lens mode print it on stderr, then the text of each question routed to that
# lens, in question order, or exit 3. The routing and trigger tables are read
# from the reference, under their header rows.
check_gate() {
  awk -v mode="$MODE" '
    function fail(msg) { print "subagent-prompt: " msg > "/dev/stderr"; failed = 1; exit 2 }
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    FNR == 1 { file++ }
    file == 1 {
      sub(/^[ \t]+/, "")
      if ($0 == "| Angle of the question | Lens |") { table = "angle"; next }
      if ($0 == "| Trigger | decision-escalation heavy trigger |") { table = "trigger"; next }
      if (table != "" && $0 !~ /^\|/) table = ""
      if (table == "angle" && $0 ~ /^\| `/) {
        lens = $0; sub(/ *\| *$/, "", lens); sub(/.*\| */, "", lens); lens = tolower(lens)
        rest = $0
        while ((i = index(rest, "`")) > 0) {
          rest = substr(rest, i + 1); j = index(rest, "`")
          angle[substr(rest, 1, j - 1)] = lens; rest = substr(rest, j + 1)
        }
      }
      if (table == "trigger" && $0 ~ /^\| `/) {
        t = $0; sub(/^\| `/, "", t); sub(/`.*/, "", t); trigger[t] = 1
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
      if (rest ~ /^\[business\]/)
        fail("gate.md: Q" n " carries a [business] tag; the [business] tag lives in questions.md only")
      if (rest ~ /^settled (—|--?) /) {
        if (business[n]) fail("gate.md: Q" n " is [business] in questions.md; the gate never settles one")
        sub(/^settled (—|--?) /, "", rest)
        if (rest !~ /^(convention|anchor|analog) \(.*[^[:space:]].*\)$/)
          fail("gate.md: Q" n " settled needs convention|anchor|analog (<evidence>): " rest)
        settled++
      } else if (rest ~ /^heavy \(/) {
        sub(/^heavy \(/, "", rest)
        if (!match(rest, /\)[ \t]*(→|->)[^()]*$/))
          fail("gate.md: Q" n " heavy needs \"heavy (<trigger>[, …]) → <angle>[, …]\": " $0)
        triggers = substr(rest, 1, RSTART - 1); angles = substr(rest, RSTART + 1)
        sub(/^[ \t]*(→|->)/, "", angles)
        # uncertain: <what> may hold commas, so it is cut off before splitting.
        uncertain = ""
        if (triggers ~ /^[ \t]*uncertain:/) { uncertain = triggers; triggers = "" }
        else if ((u = index(triggers, ", uncertain:")) > 0) {
          uncertain = substr(triggers, u + 2); triggers = substr(triggers, 1, u - 1)
        }
        if (uncertain != "") {
          what = uncertain; sub(/^[ \t]*uncertain:/, "", what)
          if (trim(what) == "") fail("gate.md: Q" n " uncertain: needs the text of what is uncertain")
          k = split(what, parts, /,/)
          for (p = 2; p <= k; p++)
            if (trim(parts[p]) in trigger)
              fail("gate.md: Q" n " names trigger \047" trim(parts[p]) "\047 after uncertain:, which must come last")
        }
        if (trim(triggers) == "" && uncertain == "") fail("gate.md: Q" n " heavy names no trigger")
        intent = 0
        if (trim(triggers) != "") {
          k = split(triggers, parts, /,/)
          for (p = 1; p <= k; p++) {
            t = trim(parts[p])
            if (t == "") fail("gate.md: Q" n " heavy has an empty trigger in its list")
            if (!(t in trigger))
              fail("gate.md: Q" n " names trigger \047" t "\047, which is not in the trigger table")
            if (t == "business-intent") intent = 1
          }
        }
        if (business[n] && !intent)
          fail("gate.md: Q" n " is [business] in questions.md; its heavy line needs the business-intent trigger")
        if (!business[n] && intent)
          fail("gate.md: Q" n " names business-intent, but questions.md does not tag it [business]")
        if (trim(angles) == "") fail("gate.md: Q" n " heavy names no angle")
        k = split(angles, parts, /,/)
        for (p = 1; p <= k; p++) {
          a = trim(parts[p])
          if (a == "") fail("gate.md: Q" n " heavy has an empty angle in its list")
          if (!(a in angle))
            fail("gate.md: Q" n " names angle \047" a "\047, which is not in the routing table")
          lens = angle[a]
          if (!((n, lens) in routed)) { routed[n, lens] = 1; per[lens]++ }
        }
        heavy++
      } else fail("gate.md: Q" n " needs \"settled — <kind> (<evidence>)\" or \"heavy (<trigger>[, …]) → <angle>[, …]\"")
      next
    }
    END {
      if (failed) exit 2
      for (i = 1; i <= drafted; i++)
        if (!(order[i] in gated)) fail("gate.md: drafted Q" order[i] " has no gate line")
      line = "Gate: " drafted + 0 " drafted, " settled + 0 " settled via orientation, " heavy + 0 " routed"
      split("design strategy precedent", names, " "); list = ""
      for (i = 1; i <= 3; i++)
        if (per[names[i]]) list = list (list == "" ? "" : ", ") names[i] " " per[names[i]]
      if (list != "") line = line " (" list ")"
      if (mode == "gate") { print line; exit 0 }
      print line > "/dev/stderr"
      for (i = 1; i <= drafted; i++)
        if ((order[i], mode) in routed) { print text[order[i]]; any = 1 }
      exit any ? 0 : 3
    }' "$LENSES" "$DIR/questions.md" "$DIR/gate.md"
}

# The first fenced block under the heading <heading> in <file>; fails when absent.
block() {
  awk -v h="$1" '
    $0 == h { under = 1; next }
    under && /^```/ { if (fenced) { found = 1; exit } fenced = 1; next }
    fenced { print }
    END { exit !found }' "$2" \
    || { echo "subagent-prompt: no '$1' block in $2" >&2; return 1; }
}

# Replace every <SLOT> named in the arguments (SLOT=value) on each line.
fill_inline() {
  awk 'BEGIN { for (i = 1; i < ARGC; i++) { k = ARGV[i]; sub(/=.*/, "", k); v = ARGV[i]; sub(/^[^=]*=/, "", v)
         slot["<" k ">"] = v; ARGV[i] = "" } }
    {
      for (s in slot) {
        out = ""
        while ((i = index($0, s)) > 0) { out = out substr($0, 1, i - 1) slot[s]; $0 = substr($0, i + length(s)) }
        $0 = out $0
      }
      print
    }' "$@"
}

if [ "$MODE" = gate ]; then
  check_gate
  exit
fi

BODY=$(mktemp)
trap 'rm -f "$BODY" "$BODY.q"' EXIT

case "$MODE" in
  design|strategy|precedent)
    rc=0; check_gate > "$BODY.q" || rc=$?
    case $rc in
      0) ;;
      3) echo "subagent-prompt: the gate routed no question to $MODE; do not dispatch it" >&2; exit 3 ;;
      *) exit 2 ;;
    esac
    case "$MODE" in
      design) LENS="Design lens" ;;
      strategy) LENS="Strategy lens" ;;
      precedent) LENS="Precedent lens" ;;
    esac
    LENS_BLOCK=$(block "### $LENS" "$LENSES") || exit 2
    CONTEXT_BLOCK=$(block "### Shared context block" "$LENSES") || exit 2
    RETURN_BLOCK=$(block "### Return format" "$LENSES") || exit 2
    # <SUBJECT> anywhere; a file slot as the whole line.
    printf '%s\n\n%s\n\n%s\n' "$LENS_BLOCK" "$CONTEXT_BLOCK" "$RETURN_BLOCK" \
      | awk -v o="$DIR/orientation.md" -v q="$BODY.q" -v p="$DIR/pinned.md" '
          function paste(file,  line) { while ((getline line < file) > 0) print line; close(file) }
          $0 == "<ORIENTATION>" { paste(o); next }
          $0 == "<QUESTIONS>"   { paste(q); next }
          $0 == "<PINNED>"      { paste(p); next }
          { print }' \
      | fill_inline "SUBJECT=$SUBJECT" > "$BODY" ;;
  thermo)
    block "## Dispatch message template" "$REFS/thermo-subagent.md" \
      | fill_inline "N=$ISSUE" "DIFF_PATH=$DIFF" > "$BODY" || exit 2 ;;
  deepening)
    block "## Dispatch message template" "$REFS/deepening-subagent.md" \
      | fill_inline "N=$ISSUE" "MODE=$REVIEW_MODE" "DIFF_PATH=$DIFF" > "$BODY" || exit 2 ;;
esac

OUT="$DIR/$MODE.prompt.md"
{
  if [ -n "$CODE_ROOT" ]; then
    printf 'Code root: `%s` (snapshot of `%s`); read code there, not in the working tree. Working directory (repo root): `%s`.\n\n' \
      "$CODE_ROOT" "$READ_SHA" "$TOP"
  fi
  cat "$BODY"
  if [ -n "$FILE_MODE" ]; then
    printf '\nWrite your full return to `%s`, rename it to `%s`, and reply with only that\npath, your return'"'"'s summary line if it has one, and at most five bullets.\n' \
      "$DIR/$MODE.out.md.tmp" "$DIR/$MODE.out.md"
  fi
} > "$OUT.tmp" && mv "$OUT.tmp" "$OUT" || { rm -f "$OUT.tmp"; die "cannot write $OUT"; }
printf '%s\n' "$OUT"
