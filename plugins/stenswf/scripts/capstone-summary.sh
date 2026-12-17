#!/usr/bin/env bash
# Render the capstone review as a short PR comment, and post it.
#
# `.stenswf/<prd>/review/prd-review.xml` stays the source of truth: `apply`
# reads it, nothing reads the comment back. The comment is for people on
# the PR, so it is a summary, not a copy: raw XML is hard to read, and a
# large review would pass GitHub's 65,536-character comment limit.
#
# Usage:
#   capstone-summary.sh render <prd>        # the comment on stdout
#   capstone-summary.sh post <prd> <pr>     # save it, check the cap, post it
#
# render  a heading, the summary, one counts line, one table row per finding
#         and per coverage gap (`partially covered` / `not covered`), and a
#         note naming the local review. Every field has a fixed budget
#         (title 80 characters, location 60, disposition 40, summary 300), so
#         a row never grows with the review's prose. A row's disposition comes
#         from `.stenswf/<prd>/apply-state.json` when it exists. Proofs, why
#         and follow-up text stay local.
# post    writes `.stenswf/<prd>/review/prd-review-comment.md`, checks it with
#         `pr-body.sh check comment` (the comment cap lives there, with the
#         other caps), and only then calls gh. Over the cap it posts nothing.
set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || exit 1
PRBODY="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../skills/visual-pr/scripts" && pwd)/pr-body.sh"
cd "$STENSWF_TOP"

usage() {
  echo "usage: capstone-summary.sh render <prd> | post <prd> <pr>" >&2
  exit 2
}

# One TSV line per row: kind, id, severity-or-status, title, evidence.
# kind is S (summary), F (finding), U (coverage gap), V (unverified) or
# X (follow-up). The file is read whole so an element may span lines.
extract() {
  awk '
    { s = s " " $0 }
    function inner(b, t,   i, j) {
      i = index(b, "<" t ">"); if (!i) return ""
      b = substr(b, i + length(t) + 2); j = index(b, "</" t ">")
      return j ? substr(b, 1, j - 1) : ""
    }
    function attr(tag, a) {
      if (!match(tag, " " a "=\"[^\"]*\"")) return ""
      return substr(tag, RSTART + length(a) + 3, RLENGTH - length(a) - 4)
    }
    function clean(x) { gsub(/[\t ]+/, " ", x); sub(/^ /, "", x); sub(/ $/, "", x); return x }
    END {
      print "S\t\t\t" clean(inner(s, "summary")) "\t"
      rest = s
      while (match(rest, /<row [^>]*>/)) {
        tag = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
        st = attr(tag, "status")
        if (st == "not covered" || st == "partially covered")
          print "U\t" attr(tag, "id") "\t" st "\t" clean(attr(tag, "gap")) "\t" clean(attr(tag, "evidence"))
      }
      rest = s
      while (match(rest, /<finding [^>]*>/)) {
        tag = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
        e = index(rest, "</finding>"); body = e ? substr(rest, 1, e - 1) : rest
        print "F\t" attr(tag, "id") "\t" attr(tag, "severity") "\t" clean(inner(body, "what")) "\t" clean(inner(body, "evidence"))
      }
      n = gsub(/<unverified[ >]/, "&", s); for (i = 0; i < n; i++) print "V\t\t\t\t"
      n = gsub(/<follow-up[ >]/, "&", s); for (i = 0; i < n; i++) print "X\t\t\t\t"
    }' "$1"
}

render() {
  [ $# -eq 1 ] || usage
  _xml=".stenswf/$1/review/prd-review.xml"
  _state=".stenswf/$1/apply-state.json"
  [ -f "$_xml" ] && [ -r "$_xml" ] || { echo "capstone-summary: cannot read $_xml" >&2; exit 1; }
  if [ -f "$_state" ]; then _entries=$(jq -c '.entries // {}' "$_state"); else _entries='{}'; fi
  extract "$_xml" | jq -Rrs --arg prd "$1" --arg xml "$_xml" --argjson st "$_entries" '
    def text: gsub("&lt;"; "<") | gsub("&gt;"; ">") | gsub("&quot;"; "\"")
              | gsub("&apos;"; "\u0027") | gsub("&amp;"; "&");
    def cut($n): if length > $n then .[:$n - 1] + "…" else . end;
    # A table cell: no pipe ends it early, no angle bracket becomes HTML.
    def cell: gsub("\\|"; "\\|") | gsub("<"; "&lt;") | gsub(">"; "&gt;");
    def where:
      ((split(";")[0] // "") | gsub("^ +| +$"; "")) as $e
      | ($e | capture("^(?<p>[^ `]*[./][^ `]*?)(:| L)(?<l>[0-9]+)") // null) as $m
      | if $e == "" then "—"
        elif $m then "`" + ("\($m.p):\($m.l)" | cut(60)) + "`"
        elif ($e | test("^[^ `]+\\.[A-Za-z0-9]+$")) then "`" + ($e | cut(60)) + "`"
        else $e | cut(60) | cell end;
    def disposition($id):
      ($st[$id] // {}) as $s
      | if $s.status == "applied" and ($s.commit_sha // "") != "" then "applied " + $s.commit_sha[:7]
        elif $s.status == "skipped" then ("skipped: " + ($s.reason // "no reason")) | cut(40) | cell
        elif ($s.status // "") != "" then $s.status | cut(40) | cell
        else "—" end;
    [split("\n")[] | select(length > 0) | split("\t")
      | {k: .[0], id: .[1], sev: .[2], title: (.[3] | text), ev: (.[4] | text)}] as $r
    | [$r[] | select(.k == "F")] as $f
    | [$r[] | select(.k == "U")] as $u
    | def n($v): [$f[] | select(.sev == $v)] | length;
    "## Capstone review — PRD #\($prd)",
    "",
    ($r[] | select(.k == "S" and .title != "") | (.title | cut(300) | gsub("<"; "&lt;") | gsub(">"; "&gt;")), ""),
    "Findings: \(n("critical")) critical · \(n("high")) high · \(n("medium")) medium · \(n("low")) low. Coverage gaps: \($u | length). Unverified: \([$r[] | select(.k == "V")] | length). Follow-ups: \([$r[] | select(.k == "X")] | length).",
    "",
    (if ($f + $u | length) > 0 then
       "| ID | Severity | Finding | Where | Disposition |",
       "|---|---|---|---|---|",
       (($f + $u)[] | "| \(.id | cut(8)) | \(.sev | cut(20) | cell) | \((if .title == "" then .sev else .title end) | cut(80) | cell) | \(.ev | where) | \(disposition(.id)) |"),
       ""
     else "No findings.", "" end),
    "Full review, with proofs: `\($xml)`, local to the clone that ran the review (not committed)."
  '
}

post() {
  [ $# -eq 2 ] && [ -n "$2" ] || usage
  _out=".stenswf/$1/review/prd-review-comment.md"
  render "$1" > "$_out.tmp"
  mv "$_out.tmp" "$_out"
  bash "$PRBODY" check comment "$_out" || {
    echo "capstone-summary: nothing posted; the full review stays at .stenswf/$1/review/prd-review.xml" >&2
    exit 1
  }
  gh pr comment "$2" --body-file "$_out"
}

CMD="${1:-}"
shift || true
case "$CMD" in
  render) render "$@" ;;
  post)   post "$@" ;;
  *)      usage ;;
esac
