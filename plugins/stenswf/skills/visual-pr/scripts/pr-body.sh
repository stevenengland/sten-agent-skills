#!/usr/bin/env bash
# Own the visual-pr region of a PR description.
#
# visual-pr writes the reviewer-facing part of a PR body (Why / Special
# things / Change outline) between two marker lines. Everything else in the
# body — links header, closing line, shipper evidence, the `## Decisions`
# block — belongs to other writers, so this script never touches a byte
# outside the markers. Only this script writes the markers: the region file
# holds the inner content, so no caller can misspell them.
#
# Usage:
#   pr-body.sh compose --out <path> --region <file> [--header <file>]
#                      [--closing <line>] [--evidence <file>]
#   pr-body.sh file <body> <region>                  # merged body on stdout
#   pr-body.sh pr <pr> <region> <description-path>   # refresh a PR in place
#   pr-body.sh check <region|evidence|comment|park> <file> # exit 1 when over its cap
#   pr-body.sh decisions <park write-up>             # its Decision: values
#   pr-body.sh cap <region|evidence|comment|park|summary> # the section's cap, in bytes
#   pr-body.sh span <start> <end> <body>             # the lines of a marked region
#
# compose  header, closing line, region block and evidence, one blank line
#          apart; absent parts are omitted. The evidence is appended byte for
#          byte, plus one newline only when it lacks a final one; empty
#          evidence is omitted, a missing evidence file is an error.
# file     replace the marked region in place. An unmarked body that follows
#          upstream's template has its owned sections migrated; any other
#          unmarked body gets the block prepended. Malformed markers (one alone, or out of order)
#          exit 1 and print nothing.
# pr       fetch the body as JSON (never `-q .body`: the CLI appends a
#          newline, so every refresh would grow the body), merge, save the
#          complete result at <description-path>, publish that same file.
#          Nothing is written when the merge fails.
#
# check    exit 0 when the file is within its section's cap, 1 when it is
#          over (or unreadable), 2 for an unknown section. `comment` is the
#          capstone review comment (scripts/capstone-summary.sh), which this
#          script never writes: its cap sits here so every cap is in one place.
#          `park` is a PARK write-up (scripts/park.sh): it lives in its own
#          comment, not in the body, and must also hold a `Decision:` line
#          short enough for the body's one-line link to it.
# decisions each `Decision:` value of a write-up, one per line, in order. The
#          one parser of that line: `check park` measures the first, and
#          park.sh shows the same first one in the body.
# span     `<first line> <last line>` of the region between two marker lines, for
#          another writer's markers (the final PR's summary): nothing without
#          one, exit 1 when it is malformed, as for `file`. CRLF matches too.
# cap      print a section's cap, for a writer that makes its output fit
#          (scripts/capstone-summary.sh; `summary`, what the final PR of a
#          feature branch says about its slices: scripts/feature.sh).
#
# Every mode refuses a region that contains a marker line, and writes nothing.
# Every mode refuses a region or evidence over its cap the same way, before
# it reads or writes anything: a short body is the design, and GitHub's
# 65,536-character limit would otherwise fail late, after the push. These
# caps are the only copy of the numbers; references/pr-ci-merge.md#pr-body-budget
# states the rules that keep a section under them.
set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/../../../scripts/repo-root.sh" || exit 1
. "$(dirname -- "${BASH_SOURCE[0]}")/../../../scripts/forge.sh"
MARK_START='<!-- stenswf:visual-pr:start -->'
MARK_END='<!-- stenswf:visual-pr:end -->'
REGION_CAP=5000
EVIDENCE_CAP=2500
COMMENT_CAP=20000
PARK_CAP=6000
PARK_DECISION_CAP=200
SUMMARY_CAP=45000

usage() {
  echo "usage: pr-body.sh compose --out <path> --region <file> [--header <file>] [--closing <line>] [--evidence <file>] | file <body> <region> | pr <pr> <region> <description-path> | check <region|evidence|comment|park> <file> | decisions <file> | cap <section> | span <start> <end> <body>" >&2
  exit 2
}

# Drop trailing blank lines, and end on a newline even when the file does
# not: agents often write files without one, and a marker glued onto a
# closing fence would swallow everything after it into the code block.
trim() { { cat "$1"; echo; } | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'; }

# A required input that cannot be read stops the run before anything is
# written: inside the trim pipeline its read failure would be masked, and an
# empty region would replace — and publish over — the real description.
readable() {
  for _f in "$@"; do
    [ -f "$_f" ] && [ -r "$_f" ] || { echo "pr-body: cannot read $_f" >&2; exit 1; }
  done
}

# A region that quotes a marker on a line of its own would publish a body
# with two of them, which the next refresh refuses as malformed. Refuse it
# here instead, next to its cause. CRs are dropped first because the body is
# normalised to LF when it is read back.
no_markers() {
  if tr -d '\r' < "$1" | grep -qxF -e "$MARK_START" -e "$MARK_END"; then
    echo "pr-body: region contains a visual-pr marker" >&2
    exit 1
  fi
}

# cap_of <region|evidence|comment|park|summary>: the section's cap, in bytes.
cap_of() {
  case "$1" in
    region)   echo "$REGION_CAP" ;;
    evidence) echo "$EVIDENCE_CAP" ;;
    comment)  echo "$COMMENT_CAP" ;;
    park)     echo "$PARK_CAP" ;;
    summary)  echo "$SUMMARY_CAP" ;;
    *) usage ;;
  esac
}

# within_cap <region|evidence|comment|park> <file>: refuse a section over its cap.
within_cap() {
  _cap=$(cap_of "$1") || exit 2
  readable "$2"
  _size=$(wc -c < "$2" | tr -d ' ')
  if [ "$_size" -gt "$_cap" ]; then
    echo "pr-body: $1 is $_size bytes; the cap is $_cap — shorten it" >&2
    exit 1
  fi
  [ "$1" != park ] || park_decision "$2"
}

# park_decision <file>: a write-up's first `Decision:` line is the text of
# its line in the PR body, so it must exist and be short.
decisions() {
  readable "$1"
  tr -d '\r' < "$1" | sed -n 's/^[[:space:]]*Decision:[[:space:]]*//p' | sed 's/[[:space:]]*$//'
}

park_decision() {
  _d=$(decisions "$1" | head -n 1)
  if [ -z "$_d" ]; then
    echo "pr-body: park has no Decision: line — include the DECISION_NEEDED block" >&2
    exit 1
  fi
  _dsize=$(printf '%s' "$_d" | wc -c | tr -d ' ')
  if [ "$_dsize" -gt "$PARK_DECISION_CAP" ]; then
    echo "pr-body: park's Decision: line is $_dsize bytes; the cap is $PARK_DECISION_CAP — shorten it" >&2
    exit 1
  fi
}

block() {
  printf '%s\n' "$MARK_START"
  trim "$1"
  printf '%s\n' "$MARK_END"
}

compose() {
  _out=""; _region=""; _header=""; _closing=""; _evidence=""
  while [ $# -gt 1 ]; do
    case "$1" in
      --out)      _out=$2 ;;
      --region)   _region=$2 ;;
      --header)   _header=$2 ;;
      --closing)  _closing=$2 ;;
      --evidence) _evidence=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  [ $# -eq 0 ] && [ -n "$_out" ] && [ -n "$_region" ] || usage
  readable "$_region"
  no_markers "$_region"
  within_cap region "$_region"
  [ -z "$_header" ] || readable "$_header"
  [ -z "$_evidence" ] || within_cap evidence "$_evidence"

  mkdir -p "$(dirname -- "$_out")"
  # Empty evidence is omitted, like every other absent part.
  # Build beside the output and move it in, so a failure leaves nothing.
  {
    if [ -n "$_header" ]; then trim "$_header"; echo; fi
    if [ -n "$_closing" ]; then printf '%s\n\n' "$_closing"; fi
    block "$_region"
    if [ -n "$_evidence" ] && [ -s "$_evidence" ]; then
      echo
      cat "$_evidence"
      if [ -n "$(tail -c1 "$_evidence")" ]; then echo; fi
    fi
  } > "$_out.tmp"
  mv "$_out.tmp" "$_out"
}

# legacy_span <body>: for an unmarked body that follows upstream's template,
# print "<first line> <last line>" of the content visual-pr demonstrably owns
# (Why / Special things / Change outline). Prints nothing when in doubt, and
# the caller then prepends instead. Conservative by design:
#   - CommonMark fences: nothing inside one counts; an unclosed fence is doubt.
#   - The three headings occur once each, in order, outside fences.
#   - The span stops before the first `#`/`##` heading (up to three leading
#     spaces, as CommonMark allows), HTML comment, closing-keyword line,
#     thematic break or `Generated with` attribution line after the outline,
#     so a trailing `Closes #N` or tool footer survives.
#   - An unrelated section or comment between the headings, or a closing
#     keyword reference inside the span, is doubt.
# No {n,m} intervals: mawk lacks them.
legacy_span() {
  awk '
    function kw(l) { l = tolower(l)
      return l ~ /(^|[^a-z0-9_])(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?[ \t]+([a-z0-9_.-]+\/[a-z0-9_.-]+)?#[0-9]+/ ||
             l ~ /(^|[^a-z0-9_])(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?[ \t]+https?:\/\/[^ ]*\/issues\/[0-9]+/ }
    function footer(l) {
      return l ~ /^(   |  | )?((-[ \t]*)(-[ \t]*)(-[ \t]*)+|(\*[ \t]*)(\*[ \t]*)(\*[ \t]*)+|(_[ \t]*)(_[ \t]*)(_[ \t]*)+)$/ ||
             l ~ /^[^A-Za-z0-9]*[Gg]enerated with / }
    { line = $0
      if (infence) {
        if (match(line, /^(   |  | )?(`+|~+)[ \t]*$/)) {
          run = line; sub(/^ +/, "", run); sub(/[ \t]+$/, "", run)
          if (substr(run, 1, 1) == fch && length(run) >= flen) infence = 0
        }
        if (cl && !stop) last = NR
        next
      }
      if (match(line, /^(   |  | )?(```+|~~~+)/)) {
        run = substr(line, RSTART, RLENGTH); sub(/^ +/, "", run)
        fch = substr(run, 1, 1); flen = length(run)
        if (!(fch == "`" && index(substr(line, RSTART + RLENGTH), "`"))) {
          infence = 1; if (cl && !stop) last = NR; next }
      }
      if (line == "## Why the change")              { w++; if (!wl) wl = NR }
      else if (line == "## Special things to note")  { s++; if (!sl) sl = NR }
      else if (line == "## Change outline")          { c++; if (!cl) cl = NR }
      else if (line ~ /^(   |  | )?##?([ \t]|$)/ || line ~ /^(   |  | )?<!--/ ||
               tolower(line) ~ /^[ \t]*(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?[ \t]/) {
        if (cl && !stop) stop = NR; else if (wl && !cl) other++ }
      else if (cl && !stop && footer(line)) stop = NR
      if (wl && !stop && kw(line)) keyword++
      if (cl && !stop && line ~ /[^ \t]/) last = NR }
    END { if (infence) exit
          if (w == 1 && s == 1 && c == 1 && wl < sl && sl < cl && !other && !keyword) print wl, last }
  ' "$1"
}

# Bodies edited on the GitHub website arrive with CRLF line endings, where the
# marker lines would not match and a second region would be prepended.
# Normalise to LF, as publish-decisions.sh does.
lf() { tr -d '\r' < "${1:-/dev/stdin}"; }

# span <start> <end> <body>: see above; the one test of a marker pair.
span() {
  _starts=$(grep -cxF -- "$1" "$3" || true)
  _ends=$(grep -cxF -- "$2" "$3" || true)
  [ "$_starts$_ends" != 00 ] || return 0
  if [ "$_starts" -eq 1 ] && [ "$_ends" -eq 1 ]; then
    _s=$(grep -nxF -- "$1" "$3" | cut -d: -f1)
    _e=$(grep -nxF -- "$2" "$3" | cut -d: -f1)
    [ "$_s" -ge "$_e" ] || { echo "$_s $_e"; return 0; }
  fi
  echo "pr-body: malformed markers: not one $1 before one $2" >&2
  return 1
}

# merge <body> <region>: merged body on stdout, or exit 1 on malformed markers.
merge() {
  _pair=$(span "$MARK_START" "$MARK_END" "$1" 2>/dev/null) || {
    echo "pr-body: malformed visual-pr markers" >&2
    return 1
  }
  if [ -z "$_pair" ]; then
    _span=$(legacy_span "$1")
    if [ -n "$_span" ]; then
      _w=${_span% *}; _last=${_span#* }
      awk -v n=$((_w - 1)) 'NR <= n' "$1"
      block "$2"
      tail -n +$((_last + 1)) "$1"
    else
      block "$2"
      echo
      cat "$1"
    fi
    return 0
  fi
  awk -v n=$((${_pair% *} - 1)) 'NR <= n' "$1"
  block "$2"
  tail -n +$((${_pair#* } + 1)) "$1"
}

span_of() {
  readable "$3"
  _tmp=$(mktemp)
  trap 'rm -f "$_tmp"' EXIT
  lf "$3" > "$_tmp"
  span "$1" "$2" "$_tmp"
}

merge_file() {
  [ $# -eq 2 ] || usage
  readable "$1" "$2"
  no_markers "$2"
  within_cap region "$2"
  _tmp=$(mktemp)
  trap 'rm -f "$_tmp" "$_tmp.body"' EXIT
  lf "$1" > "$_tmp.body"
  merge "$_tmp.body" "$2" > "$_tmp"
  cat "$_tmp"
}

refresh_pr() {
  [ $# -eq 3 ] || usage
  _pr=$1; _region=$2; _desc=$3
  readable "$_region"
  no_markers "$_region"
  within_cap region "$_region"
  _tmp=$(mktemp)
  trap 'rm -f "$_tmp" "$_tmp.raw" "$_tmp.body" "$_tmp.merged"' EXIT

  forge pr_json "$_pr" > "$_tmp" \
    && jq -j .body "$_tmp" > "$_tmp.raw" || {
    echo "pr-body: cannot read PR $_pr" >&2
    exit 1
  }
  lf "$_tmp.raw" > "$_tmp.body"
  merge "$_tmp.body" "$_region" > "$_tmp.merged"
  mkdir -p "$(dirname -- "$_desc")"
  cp "$_tmp.merged" "$_desc"
  forge pr_edit_body "$_pr" "$_desc"
}

CMD="${1:-}"
shift || true
case "$CMD" in
  compose) compose "$@" ;;
  file)    merge_file "$@" ;;
  pr)      refresh_pr "$@" ;;
  check)   [ $# -eq 2 ] || usage; within_cap "$@" ;;
  decisions) [ $# -eq 1 ] || usage; decisions "$1" ;;
  cap)     [ $# -eq 1 ] || usage; cap_of "$1" ;;
  span)    [ $# -eq 3 ] || usage; span_of "$@" ;;
  *)       usage ;;
esac
