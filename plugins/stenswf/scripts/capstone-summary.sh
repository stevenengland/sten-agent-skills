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
#         other caps), and only then posts it. Over the cap it splits the rows
#         into comments `prd-review-comment.<k>.md`, each under the cap and
#         headed `(k/N)`; the first keeps the summary and counts. It checks
#         every part before the first post, posts them in order, and stops
#         with `posted <k> of <N>` when one fails. A re-run posts every part
#         again.
set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" || exit 1
PRBODY="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../skills/visual-pr/scripts" && pwd)/pr-body.sh"
. "$(dirname -- "${BASH_SOURCE[0]}")/forge.sh"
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
        elif $m then "`" + ("\($m.p):\($m.l)" | cut(60) | gsub("\\|"; "\\|")) + "`"
        elif ($e | test("^[^ `]+\\.[A-Za-z0-9]+$")) then "`" + ($e | cut(60) | gsub("\\|"; "\\|")) + "`"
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

# split <comment> <cap> <prefix>: write <prefix>.<k>.md, each at most <cap>
# bytes: the heading numbered (k/N), the summary and counts in the first
# part only, the table header and as many rows as fit, and the closing note.
# Prints N. Byte counts, so multibyte text is measured as GitHub does.
split_rows() {
  LC_ALL=C awk -v cap="$2" -v pre="$3" '
    { line[NR] = $0 }
    $0 ~ /^[|] ID [|]/ && !h { h = NR }
    END {
      if (!h) { print "capstone-summary: no table to split" > "/dev/stderr"; exit 1 }
      for (r = h + 2; r <= NR && line[r] ~ /^[|] /; r++) row[++nr] = line[r]
      tail = ""; for (i = r; i <= NR; i++) tail = tail line[i] "\n"
      top = ""; for (i = 2; i < h; i++) top = top line[i] "\n"
      table = line[h] "\n" line[h + 1] "\n"
      # The heading grows by " (k/N)": reserve room for any k and N.
      fixed = length(line[1]) + length(" (999/999)") + 2 + length(table) + length(tail)
      p = 1; used = fixed + length(top); n[1] = 0
      for (i = 1; i <= nr; i++) {
        if (n[p] && used + length(row[i]) + 1 > cap) { p++; used = fixed; n[p] = 0 }
        part[p, ++n[p]] = row[i]; used += length(row[i]) + 1
      }
      for (k = 1; k <= p; k++) {
        f = pre "." k ".md"
        printf "%s (%d/%d)\n", line[1], k, p > f
        if (k == 1) printf "%s", top > f; else print "" > f
        printf "%s", table > f
        for (i = 1; i <= n[k]; i++) print part[k, i] > f
        printf "%s", tail > f
        close(f)
      }
      print p
    }' "$1"
}

post() {
  [ $# -eq 2 ] && [ -n "$2" ] || usage
  _dir=".stenswf/$1/review"
  _out="$_dir/prd-review-comment.md"
  render "$1" > "$_out.tmp"
  mv "$_out.tmp" "$_out"
  rm -f "$_dir"/prd-review-comment.[0-9]*.md
  if bash "$PRBODY" check comment "$_out" 2>/dev/null; then
    forge_comment pr "$2" "$_out"
    return
  fi
  _n=$(split_rows "$_out" "$(bash "$PRBODY" cap comment)" "$_dir/prd-review-comment")
  for _k in $(seq 1 "$_n"); do
    bash "$PRBODY" check comment "$_dir/prd-review-comment.$_k.md" || {
      echo "capstone-summary: nothing posted; the full review stays at $_dir/prd-review.xml" >&2
      exit 1
    }
  done
  for _k in $(seq 1 "$_n"); do
    forge_comment pr "$2" "$_dir/prd-review-comment.$_k.md" || {
      echo "capstone-summary: posted $((_k - 1)) of $_n comments; part $_k failed — the full review stays at $_dir/prd-review.xml" >&2
      exit 1
    }
  done
}

CMD="${1:-}"
shift || true
case "$CMD" in
  render) render "$@" ;;
  post)   post "$@" ;;
  *)      usage ;;
esac
