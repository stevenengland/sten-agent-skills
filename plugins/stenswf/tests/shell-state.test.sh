#!/usr/bin/env bash
# Every bash block an agent runs is self-contained.
#
# Each bash block runs in a fresh shell: a variable, an export or a sourced
# function set in an earlier block is gone in the next one (#131: probed in
# Claude Code, Codex and Copilot CLI). So a block sets every variable it
# reads, sources every library whose functions it calls, exports the
# feedback identity before every step that can log, and reads or prints
# every variable it sets (references/paths.md#state-across-shell-calls).
#
# The guard reads every ```bash block of the skills and references, outside
# single quotes, quoted heredocs and comments, word by word:
# - A `$NAME` / `${NAME…}` read needs a set of NAME before it, in word order:
#   an assignment statement (`X=${X:-…}` reads X first), `local`/`export`/
#   `declare`, `for`, `read`, `mapfile`, `printf -v`, or a library call that
#   sets it, such as parse_type. A prefix assignment (`X=1 cmd`) sets X for
#   cmd alone.
# - A call of a function a library in scripts/ defines needs a
#   `source "{plugin}/scripts/<lib>.sh"` in the block, of that library or of
#   one that sources it, unless the block defines the function or runs it
#   through the library's CLI (`bash "{plugin}/scripts/<lib>.sh" <function>`).
#   It does not check that the source comes before the call.
# - A step that can log reads STENSWF_SKILL and STENSWF_ISSUE from its
#   environment: both are exported before it in the block, or set as a
#   prefix of its command; a plain assignment does not reach log-issue.sh.
#   The steps: log-issue.sh other than --trace; hitl_status, extract_acs,
#   delivery_state and capstone_fresh, which reach it; and a source of
#   route.sh, whose route runs delivery_state. In a skill's own files the
#   skill is the skill's name and the issue the value its ## Feedback
#   section names; shared references use placeholders.
# - A variable an assignment statement sets is read after it in the block;
#   printing it counts. A value set and never read is lost when the block
#   ends. Whether a later step needs it is prose, which the guard cannot
#   read, so a value the block uses but does not print is not caught.
#
# Allowed without a set: $ARGUMENTS (the harness substitutes it into the skill
# text), the shell's and the system's own variables, the tunables below that
# a block reads with a default, and two documentation excerpts of a library
# function's body, which read that function's parameters.
#
# Run: bash plugins/stenswf/tests/shell-state.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
. "$HERE/lib/assert.sh"

# Read without a set in the block.
ALLOW='ARGUMENTS HOME PATH PWD OLDPWD TMPDIR USER SHELL IFS RANDOM LINENO SECONDS
BASH_SOURCE BASH_REMATCH PIPESTATUS REPLY OPTARG OPTIND
DELIB_HANDSHAKE_TIMEOUT WAIT_TIMEOUT WAIT_INTERVAL'
# "<file> <name>...": excerpts of a library function's body, not run as written.
ALLOW_IN='references/pr-conversation-loop.md pr body
references/front-matter-schema.md BODY KEY'

# "<function>=<name>,…": library functions that set variables for their
# caller, and those that read the caller's.
FSETS='parse_type=MODE,SLICE_TYPE'
FREADS='parse_type=TYPE'

# The libraries a block sources: scripts that define functions for a skill to
# call. Each is sourced, or run as `<lib>.sh <function>`.
LIBS='base-ref config deliberation delivery dispatch extractors heartbeat pr-threads
route run-record wayfinder writer-checkout'

# "<function>=<lib>" for every function of every library.
FUNCS=""
for l in $LIBS; do
  for fn in $(grep -oE '^[a-z][a-z0-9_]*\(\)' "$ROOT/scripts/$l.sh" | tr -d '()'); do
    FUNCS="$FUNCS $fn=$l"
  done
done
# "<lib>=<lib>,<lib>…": each library and every library it sources, transitively.
lib_deps() {
  local seen=" $1 " l d grew=1
  while [ "$grew" = 1 ]; do
    grew=0
    for l in $seen; do
      for d in $(grep -E '^\. ' "$ROOT/scripts/$l.sh" | grep -oE '[a-z-]+\.sh"' | sed 's/\.sh"//'); do
        case $seen in *" $d "*) ;; *) seen="$seen$d "; grew=1 ;; esac
      done
    done
  done
  echo $seen | tr ' ' ','
}
DEPS=""
for l in $LIBS; do DEPS="$DEPS $l=$(lib_deps "$l")"; done

# The scanner: for each ```bash block of a file, one event per line. A <pos>
# is line * 10000 + column, the order the shell meets it.
#   B <line>                      a block starts
#   R <pos> <name>                a variable read
#   S <pos> <name>                a variable set, from <pos> on
#   A <pos> <name> <kind> <cmd> <value>
#                                 an assignment: plain, export or prefix (set
#                                 for the command it heads alone); <cmd> is
#                                 the command, <line>.<column> (cid)
#   X <pos> <name>                a bare `export NAME`
#   F <pos> <name>                a function defined
#   L <pos> <cmd>                 a step that can log
#   C <line> <text>               the line without single-quoted text and comments
#   Q <line> <text>               the same, also without double-quoted text
#   E                             the block ends
# The fence's indent is stripped from its lines (blocks in list items).
SCAN=$(cat <<'AWK'
function push(s) { stk[++sp] = s }
function pop(   s) { if (sp == 0) return "N"; s = stk[sp]; sp--; return s }
# The index just past the shell word that starts at index i of t (t is a
# line with double-quoted text blanked; its quote marks stay).
function wend(t, i,   n, c, d, inq) {
  n = length(t); d = 0; inq = 0
  for (; i <= n; i++) {
    c = substr(t, i, 1)
    if (inq) { if (c == "\"") inq = 0; continue }
    if (c == "\\") { i++; continue }
    if (c == "\"") { inq = 1; continue }
    # A placeholder, <like this>, is one word.
    if (c == "<" && match(substr(t, i), /^<[^<>]*>/)) { i += RLENGTH - 1; continue }
    if (c == "(" || c == "{") { d++; continue }
    if (c == ")" || c == "}") { if (d == 0) return i; d--; continue }
    if (d == 0 && c ~ /[ \t;&|<>]/) return i
  }
  return i
}
# The start of the simple command that holds index at of t: just past the
# nearest separator or opening parenthesis before it, outside parentheses.
function cstart(t, at,   j, c, d) {
  d = 0
  for (j = at - 1; j >= 1; j--) {
    c = substr(t, j, 1)
    if (c == ")") d++
    else if (c == "(") { if (d == 0) return j + 1; d-- }
    else if (d == 0 && (c ~ /[;&|]/ || (c == "{" && substr(t, j + 1, 1) ~ /[ \t]/))) return j + 1
  }
  return 1
}
# The simple command that holds index at of t, as "<line>.<column of its
# start>"; sh is 1 when t carries a leading space. A command a backslash
# carried over from an earlier line keeps that line's id (ocid), so a prefix
# and the command it heads match, and two commands on one line do not.
function cid(t, at, sh,   c) {
  c = cstart(t, at); c = (c == 1) ? 0 : c - 1 - sh
  return (c == 0 && lid != NR) ? ocid : NR "." c
}
# Strip leading assignments from t; what is left.
function noassign(t,   e) {
  while (1) {
    sub(/^[ \t]+/, "", t)
    if (!match(t, /^[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=/)) return t
    e = wend(t, RLENGTH + 1); t = substr(t, e)
  }
}
# Settle the assignments a backslash left open: a command on the next line
# makes them its prefix; an operator there, statements.
function flush(nxt,   i, kind, a) {
  sub(/^[ \t]+/, "", nxt)
  kind = (nxt == "" || nxt ~ /^[;&|)}]/) ? "plain" : "prefix"
  for (i = 1; i <= np; i++) {
    a = pa[i]; sub(/%s/, kind, a); print "A\t" a
    if (kind != "prefix") print "S\t" ps[i] "\t" substr(a, index(a, "\t") + 1, index(substr(a, index(a, "\t") + 1), "\t") - 1)
  }
  np = 0
}
function emit(s, q,   rest, name, pre, n, i, w, qq, ss, p, at, aft, ve, kind, decl, post, val, off) {
  if (np) flush(q)
  print "C\t" NR "\t" s
  print "Q\t" NR "\t" q
  rest = s; off = 0
  while (match(rest, /\$\{?[#!]?[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/^\$\{?[#!]?/, "", name)
    print "R\t" (NR * 10000 + off + RSTART) "\t" name
    off += RSTART + RLENGTH - 1; rest = substr(rest, RSTART + RLENGTH)
  }
  # Assignments. qq/ss carry a leading space, so index k of qq is column k-1.
  qq = " " q; ss = " " s; p = 1
  while (match(substr(qq, p), /[^A-Za-z0-9_$.{\/?&:%#@=+-][A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=/)) {
    at = p + RSTART - 1; p = at + RLENGTH
    name = substr(qq, at + 1, RLENGTH - 1); sub(/(\[[^]]*\])?\+?=$/, "", name)
    ve = wend(qq, p)
    # What precedes it in its command: only assignments, after an optional
    # declaration, makes it an assignment; anything else, an argument.
    pre = substr(qq, cstart(qq, at + 1), at + 1 - cstart(qq, at + 1))
    # Keywords and a case arm's pattern head the command.
    while (sub(/^[ \t]*(then|do|else|elif|if|while|until|!|\{)[ \t]+/, "", pre) \
      || sub(/^[ \t]*[^ \t()]+\)[ \t]+/, "", pre)) ;
    decl = ""
    if (match(pre, /^[ \t]*(export|local|declare|readonly|typeset)( +-[a-zA-Z]+)*( +|$)/)) {
      decl = substr(pre, RSTART, RLENGTH); sub(/^[ \t]*/, "", decl); sub(/[ -].*/, "", decl)
      pre = substr(pre, RSTART + RLENGTH)
    }
    if (noassign(pre) != "") { print "S\t" (NR * 10000 + at) "\t" name; continue }
    # A command after the assignments makes them its prefix, set for it alone.
    post = noassign(substr(qq, ve))
    val = substr(ss, p, ve - p); gsub(/^"|"$/, "", val)
    # A line that ends in a backslash: the next line tells.
    if (decl == "" && post ~ /^\\$/) { pa[++np] = (NR * 10000 + at) "\t" name "\t%s\t" cid(qq, at + 1, 1) "\t" val; ps[np] = NR * 10000 + ve - 1; continue }
    if (decl == "export") kind = "export"
    else if (decl == "" && post ~ /^[^;&|)}]/) kind = "prefix"
    else kind = "plain"
    print "A\t" (NR * 10000 + at) "\t" name "\t" kind "\t" cid(qq, at + 1, 1) "\t" val
    if (kind != "prefix") print "S\t" (NR * 10000 + ve - 1) "\t" name
  }
  rest = q; off = 0
  while (match(rest, /(^|[^A-Za-z0-9_-])(for|local|declare|export|readonly|typeset)( +-[a-zA-Z]+)* +[A-Za-z_][A-Za-z0-9_]*=?/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/.* /, "", name)
    if (name !~ /=$/) {
      print "S\t" (NR * 10000 + off + RSTART + RLENGTH) "\t" name
      if (substr(rest, RSTART, RLENGTH) ~ /export/) print "X\t" (NR * 10000 + off + RSTART + RLENGTH) "\t" name
    }
    off += RSTART + RLENGTH - 1; rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q; off = 0
  while (match(rest, /(^|[^A-Za-z0-9_-])(read|mapfile|readarray|getopts)( +[^;|&<>)]*)?/)) {
    pre = substr(rest, RSTART, RLENGTH)
    n = split(pre, w, / +/)
    for (i = 2; i <= n; i++) if (w[i] ~ /^[A-Za-z_][A-Za-z0-9_]*$/) print "S\t" (NR * 10000 + off + RSTART + RLENGTH) "\t" w[i]
    off += RSTART + RLENGTH - 1; rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q; off = 0
  while (match(rest, /printf +-v +[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/.* /, "", name)
    print "S\t" (NR * 10000 + off + RSTART + RLENGTH) "\t" name
    off += RSTART + RLENGTH - 1; rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q; off = 0
  while (match(rest, /(^|[^A-Za-z0-9_-])[A-Za-z_][A-Za-z0-9_]* *\( *\)/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/^[^A-Za-z_]/, "", name); sub(/ *\( *\)$/, "", name)
    print "F\t" (NR * 10000 + off + RSTART) "\t" name
    off += RSTART + RLENGTH - 1; rest = substr(rest, RSTART + RLENGTH)
  }
  # A step that can log: log-issue.sh (but --trace), a library function that
  # logs, or a source of route.sh, whose route reaches delivery_state.
  if (match(s, /log-issue[.]sh"/) && s !~ /--trace/) print "L\t" (NR * 10000 + RSTART) "\t" cid(q, RSTART, 0)
  else if (match(" " q " ", /[^A-Za-z0-9_.\/-](hitl_status|extract_acs|delivery_state|capstone_fresh)[^A-Za-z0-9_.\/-]/)) print "L\t" (NR * 10000 + RSTART) "\t" cid(q, RSTART, 0)
  else if (match(s, /(source|\.) +"\{plugin\}\/scripts\/route[.]sh"/)) print "L\t" (NR * 10000 + RSTART) "\t" cid(q, RSTART, 0)
  # A backslash carries the last command on to the next line.
  if (cont) ocid = cid(q, length(q) + 1, 0)
}
/^[[:space:]]*```bash[[:space:]]*$/ && !on {
  on = 1; st = "N"; sp = 0; hd = ""; pending = ""; cont = 0; np = 0
  ind = $0; sub(/[^ \t].*/, "", ind); ind = length(ind)
  print "B\t" NR; next }
on && hd == "" && /^[[:space:]]*```[[:space:]]*$/ { if (np) flush(""); on = 0; print "E"; next }
!on { next }
{
  line = $0
  for (k = 0; k < ind && substr(line, 1, 1) ~ /[ \t]/; k++) line = substr(line, 2)
  if (hd != "") {
    t = line; if (hdtab) sub(/^\t+/, "", t)
    if (t == hd) { hd = ""; next }
    if (!hdq) emit(line, "")
    next
  }
  # A line continued from the one before belongs to the same command.
  if (!cont) lid = NR
  cont = (line ~ /\\$/)
  out = ""; q = ""; i = 1; L = length(line)
  while (i <= L) {
    c = substr(line, i, 1)
    if (st == "S") { if (c == "'") st = pop(); i++; continue }
    if (c == "\\") { out = out substr(line, i, 2); q = q (st == "D" ? "  " : substr(line, i, 2)); i += 2; continue }
    if (st == "D") {
      if (c == "\"") { st = pop(); out = out c; q = q c; i++; continue }
      if (substr(line, i, 2) == "$(") { push(st); st = "N"; out = out "$("; q = q "$("; i += 2; continue }
      out = out c; q = q " "; i++; continue
    }
    if (c == "'") { push(st); st = "S"; out = out "''"; q = q "''"; i++; continue }
    if (c == "\"") { push(st); st = "D"; out = out c; q = q c; i++; continue }
    if (substr(line, i, 2) == "$(") { push(st); st = "N"; out = out "$("; q = q "$("; i += 2; continue }
    if (c == "(") { push("N"); out = out c; q = q c; i++; continue }
    if (c == ")" && sp > 0) { st = pop(); out = out c; q = q c; i++; continue }
    if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;(]/)) break
    if (substr(line, i, 2) == "<<" && substr(line, i, 3) != "<<<") {
      rest = substr(line, i + 2)
      if (match(rest, /^-? *['"]?[A-Za-z_][A-Za-z0-9_]*['"]?/)) {
        tok = substr(rest, RSTART, RLENGTH)
        hdtab = (tok ~ /^-/); sub(/^-? */, "", tok)
        hdq = (tok ~ /^['"]/); gsub(/['"]/, "", tok)
        pending = tok
      }
    }
    out = out c; q = q c; i++
  }
  emit(out, q)
  if (pending != "") { hd = pending; pending = "" }
}
AWK
)

# The STENSWF_ISSUE value skill directory $1's ## Feedback section names, or
# nothing.
feedback_issue() {
  between '^## Feedback' "$1/SKILL.md" '^## ' | grep -oE 'STENSWF_ISSUE=[^`]*' \
    | head -1 | sed 's/^STENSWF_ISSUE=//'
}

# Every way the blocks of file $1 lean on an earlier shell or lose a value,
# one per line:
#   "<file>:<line> reads $NAME, set in no earlier line of its block"
#   "<file>:<line> calls <function> without sourcing scripts/<lib>.sh"
#   "<file>:<line> logs without STENSWF_SKILL exported in its block"
#   "<file>:<line> logs as STENSWF_SKILL=<value>, not <skill>"
#   "<file>:<line> sets $NAME, which nothing after it in its block reads"
# $2 is the name to report the file under (default: its path under the
# plugin); a file under skills/<skill>/ logs as that skill.
state_errors() {
  local f=$1 rel=${2:-${1#"$ROOT"/}} allow skill="" issue=""
  case $rel in
    skills/*) skill=${rel#skills/}; skill=${skill%%/*}
              issue=$(feedback_issue "$ROOT/skills/$skill") ;;
  esac
  allow="$ALLOW $(printf '%s\n' "$ALLOW_IN" | awk -v f="$rel" '$1 == f { $1 = ""; print }')"
  awk "$SCAN" "$f" | awk -F'\t' -v rel="$rel" -v allow="$allow" -v funcs="$FUNCS" -v deps="$DEPS" \
    -v fsets="$FSETS" -v freads="$FREADS" -v skill="$skill" -v issue="$issue" '
    function ln(pos) { return int(pos / 10000) }
    BEGIN {
      n = split(allow, a, /[ \n]+/); for (i = 1; i <= n; i++) ok[a[i]] = 1
      n = split(funcs, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); lib[kv[1]] = kv[2] }
      n = split(deps, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); dep[kv[1]] = kv[2] }
      n = split(fsets, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); fset[kv[1]] = kv[2] }
      n = split(freads, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); fread[kv[1]] = kv[2] }
      want["STENSWF_SKILL"] = skill; want["STENSWF_ISSUE"] = issue
    }
    $1 == "B" { delete set; delete def; delete src; nr = 0; nc = 0; na = 0; nl = 0; nx = 0; next }
    $1 == "S" { if (!($3 in set) || set[$3] > $2) set[$3] = $2; next }
    $1 == "F" { def[$3] = 1; next }
    $1 == "R" { rp[++nr] = $2; rn[nr] = $3; next }
    $1 == "A" { ap[++na] = $2; an[na] = $3; ak[na] = $4; ac[na] = $5; av[na] = $6; next }
    $1 == "X" { xp[++nx] = $2; xn[nx] = $3; next }
    $1 == "L" { lp[++nl] = $2; lc[nl] = $3; next }
    # C carries the line, Q the same line with double-quoted text blanked:
    # a call is a word of Q; the CLI form shows in C at the same place.
    $1 == "C" || $1 == "Q" { txt = $0; sub(/^[^\t]*\t[^\t]*\t/, "", txt) }
    $1 == "C" {
      cs = " " txt " "
      if (match(txt, /(source|\.) +"\{plugin\}\/scripts\/[a-z-]+\.sh"/)) {
        x = substr(txt, RSTART, RLENGTH); sub(/.*scripts\//, "", x); sub(/\.sh"$/, "", x)
        m = split(dep[x], d, ","); for (j = 1; j <= m; j++) src[d[j]] = 1
      }
      next
    }
    $1 == "Q" {
      t = " " txt " "; p = 1
      while (match(substr(t, p), /[^A-Za-z0-9_.\/<-][a-z][a-z0-9_]*[^A-Za-z0-9_.\/>-]/)) {
        at = p + RSTART - 1; w = substr(t, at + 1, RLENGTH - 2); p = at + RLENGTH - 1
        if (w in fset) { m = split(fset[w], d, ","); for (j = 1; j <= m; j++) if (!(d[j] in set)) set[d[j]] = $2 * 10000 + at }
        if (w in fread) { m = split(fread[w], d, ","); for (j = 1; j <= m; j++) { rp[++nr] = $2 * 10000 + at; rn[nr] = d[j] } }
        if (!(w in lib) || substr(cs, 1, at) ~ /\.sh" *$/) continue
        cl[++nc] = $2 * 10000 + at; cw[nc] = w
      }
      next
    }
    $1 == "E" {
      for (i = 1; i <= nr; i++)
        if (!(rn[i] in ok) && (!(rn[i] in set) || set[rn[i]] >= rp[i]))
          printf "%s:%d reads $%s, set in no earlier line of its block\n", rel, ln(rp[i]), rn[i]
      for (i = 1; i <= nc; i++)
        if (!(cw[i] in def) && !(lib[cw[i]] in src))
          printf "%s:%d calls %s without sourcing scripts/%s.sh\n", rel, ln(cl[i]), cw[i], lib[cw[i]]
      # Each step that can log: the identity its environment carries.
      for (i = 1; i <= nl; i++) for (q = 1; q <= 2; q++) {
        nm = q == 1 ? "STENSWF_SKILL" : "STENSWF_ISSUE"
        v = ""; got = 0
        for (j = 1; j <= na; j++) {
          if (an[j] != nm || ap[j] >= lp[i]) continue
          e = (ak[j] == "export") || (ak[j] == "prefix" && ac[j] == lc[i])
          for (k = 1; k <= nx && !e; k++) if (xn[k] == nm && xp[k] > ap[j] && xp[k] < lp[i]) e = 1
          if (e) { got = 1; v = av[j] } else if (ak[j] == "plain") { got = 0 }
        }
        if (!got) printf "%s:%d logs without %s exported in its block\n", rel, ln(lp[i]), nm
        else if (want[nm] != "" && v != want[nm])
          printf "%s:%d logs as %s=%s, not %s\n", rel, ln(lp[i]), nm, v, want[nm]
      }
      # Each assignment statement: read after it, or its value is lost.
      for (j = 1; j <= na; j++) {
        if (ak[j] != "plain" || an[j] ~ /^STENSWF_/ || an[j] in ok) continue
        r = 0; for (i = 1; i <= nr && !r; i++) if (rn[i] == an[j] && rp[i] > ap[j]) r = 1
        for (k = 1; k <= nx && !r; k++) if (xn[k] == an[j] && xp[k] > ap[j]) r = 1
        if (!r) printf "%s:%d sets $%s, which nothing after it in its block reads\n", rel, ln(ap[j]), an[j]
      }
    }' | awk '!seen[$0]++'
}

# 1. Every block in the skills and references stands on its own.
nblocks=0; logging=""
for f in "$ROOT"/references/*.md "$ROOT"/skills/*/*.md "$ROOT"/skills/*/references/*.md; do
  [ -f "$f" ] || continue
  ev=$(awk "$SCAN" "$f")
  nb=$(grep -c '^B' <<<"$ev")
  [ "$nb" -gt 0 ] || continue
  nblocks=$((nblocks + nb))
  ! grep -q '^L' <<<"$ev" || logging="$logging ${f#"$ROOT"/}"
  assert_eq "${f#"$ROOT"/}: every bash block sets what it reads, sources what it calls, exports its identity and reads what it sets" \
    "$(state_errors "$f")" ""
done

# 2. The scan reaches the blocks and the steps that log, so a broken fence or
#    logging pattern cannot pass empty.
[ "$nblocks" -ge 200 ] && ok "the scan reads $nblocks bash blocks" \
  || fail "the scan reads only $nblocks bash blocks"
for rel in skills/triage-issue/SKILL.md skills/apply/slice.md skills/apply/prd.md \
           skills/plan-light/SKILL.md skills/ship-light/SKILL.md skills/ship/post-dispatch.md \
           skills/coordinate/SKILL.md references/extractors.md references/feedback-session.md; do
  assert_match "the scan finds the steps that log in $rel" "$logging " " $rel "
done

# 3. The guard bites, rule by rule, on a sample file.
cat > sample.md <<'EOF'
```bash
echo "$RUN"
```

```bash
PR=$(gh pr view --json number -q .number)
echo "$PR ${ISSUE:-none}"
```

```bash
RUN=${RUN:--}
export TRACE=${TRACE:--}
echo "$RUN $TRACE"
echo "$GOAL"; GOAL=x
```

```bash
echo '$QUOTED' && awk '{ print $1 }' f
cat <<'EOF2'
$IN_QUOTED_HEREDOC
EOF2
cat <<EOF2
$IN_HEREDOC
EOF2
```

```bash
source "{plugin}/scripts/route.sh"
get_fm type body.md
bash "{plugin}/scripts/run-record.sh" run_close "$ARGUMENTS"
```

1. In a list:

   ```bash
   x() { :; }
   x; delib_wait "$DIR" A
   for n in 1 2; do echo "$n"; done
   ```

```bash
STENSWF_SKILL=a STENSWF_ISSUE=1
bash "{plugin}/scripts/log-issue.sh" tool_failure x
STENSWF_SKILL=a STENSWF_ISSUE=1 \
  bash "{plugin}/scripts/log-issue.sh" tool_failure x
export STENSWF_SKILL=a STENSWF_ISSUE=1
bash "{plugin}/scripts/log-issue.sh" tool_failure x
bash "{plugin}/scripts/log-issue.sh" --trace x
```

```bash
OUT=$(gh pr view --json url -q .url); RC=$?
URL=$(gh pr view --json url -q .url)
echo "URL=$URL"
```

```bash
SELF=$SELF
echo "$SELF"
LIT=example; echo "$LIT"
```

```bash
STENSWF_SKILL=a STENSWF_ISSUE=1 true; bash "{plugin}/scripts/log-issue.sh" tool_failure x
true; STENSWF_SKILL=a STENSWF_ISSUE=1 bash "{plugin}/scripts/log-issue.sh" tool_failure x
```
EOF
assert_eq "the guard flags each read and call that leans on an earlier shell, each step that logs without its identity, and each value it loses" \
  "$(state_errors sample.md)" \
  'sample.md:2 reads $RUN, set in no earlier line of its block
sample.md:7 reads $ISSUE, set in no earlier line of its block
sample.md:11 reads $RUN, set in no earlier line of its block
sample.md:12 reads $TRACE, set in no earlier line of its block
sample.md:14 reads $GOAL, set in no earlier line of its block
sample.md:14 sets $GOAL, which nothing after it in its block reads
sample.md:23 reads $IN_HEREDOC, set in no earlier line of its block
sample.md:28 logs without STENSWF_SKILL exported in its block
sample.md:28 logs without STENSWF_ISSUE exported in its block
sample.md:37 reads $DIR, set in no earlier line of its block
sample.md:37 calls delib_wait without sourcing scripts/deliberation.sh
sample.md:43 logs without STENSWF_SKILL exported in its block
sample.md:43 logs without STENSWF_ISSUE exported in its block
sample.md:52 sets $OUT, which nothing after it in its block reads
sample.md:52 sets $RC, which nothing after it in its block reads
sample.md:58 reads $SELF, set in no earlier line of its block
sample.md:64 logs without STENSWF_SKILL exported in its block
sample.md:64 logs without STENSWF_ISSUE exported in its block'

# 4. And on the real text: apply-loop without its placeholders and sources
#    fails, ship-light without its identity fails, as does the driver
#    sourcing route.sh without it, and ship-light logging under another
#    skill's name or issue.
grep -vE '^(PR|ISSUE|RUN|DIR)=<|^source "\{plugin\}/scripts/(pr-threads|deliberation)[.]sh"' \
  "$ROOT/skills/apply-loop/SKILL.md" > stripped.md
out=$(state_errors stripped.md skills/apply-loop/SKILL.md)
assert_match "a block that reads \$PR it did not set fails the guard" "$out" 'reads $PR, set in no earlier line'
assert_match "a block that calls a pr-threads function it did not source fails the guard" \
  "$out" 'without sourcing scripts/pr-threads.sh'
grep -v 'STENSWF_SKILL=' "$ROOT/skills/ship-light/SKILL.md" > stripped.md
assert_match "a block that logs without its identity fails the guard" \
  "$(state_errors stripped.md skills/ship-light/SKILL.md)" 'logs without STENSWF_SKILL exported'
grep -v 'STENSWF_SKILL=' "$ROOT/skills/coordinate/SKILL.md" > stripped.md
assert_match "the driver sourcing route.sh without its identity fails the guard" \
  "$(state_errors stripped.md skills/coordinate/SKILL.md)" 'logs without STENSWF_SKILL exported'
sed 's/STENSWF_SKILL=ship-light STENSWF_ISSUE=\$ARGUMENTS/STENSWF_SKILL=ship STENSWF_ISSUE=1/' \
  "$ROOT/skills/ship-light/SKILL.md" > stripped.md
out=$(state_errors stripped.md skills/ship-light/SKILL.md)
assert_match "a block that logs under another skill's name fails the guard" "$out" 'logs as STENSWF_SKILL=ship, not ship-light'
assert_match "a block that logs under another issue than its Feedback section's fails the guard" \
  "$out" 'logs as STENSWF_ISSUE=1, not $ARGUMENTS'

# 5. End to end, the #87 path in a fresh shell: plan-light's HITL block, alone,
#    on a slice whose front-matter contradicts itself. Nothing is exported
#    beforehand (the sandbox unsets every STENSWF_*). The entry carries
#    plan-light and the issue, its summary names the issue, and plan-light's
#    boundary ping counts it. The fixture path moves into the sandbox before
#    {plugin} is written in, so a plugin under /tmp keeps its path.
BLOCK=$(awk '/^```bash$/ { on = 1; b = ""; next }
  on && /^```$/ { on = 0; if (b ~ /hitl_status/) { printf "%s", b; exit } next }
  on { b = b $0 "\n" }' "$ROOT/skills/plan-light/SKILL.md")
BLOCK=${BLOCK//\/tmp\/slice-/$PWD\/slice-}
BLOCK=${BLOCK//\{plugin\}/$ROOT}
BLOCK=${BLOCK//\$ARGUMENTS/87}
printf '<!-- stenswf:v1\ntype: slice — AFK\ndisqualifier: hitl-cat3\n-->\n\n## What to build\n\nx\n' \
  > slice-87.md
SINCE=$(date -u +%FT%TZ)
bash -c "$BLOCK" >/dev/null 2>&1
assert_eq "the invalid HITL front-matter is logged as plan-light on #87" \
  "$(tail -qn1 .stenswf/_feedback/*.jsonl 2>/dev/null | jq -c '[.skill, .issue, .category, .summary]')" \
  '["plan-light",87,"contract_violation","hitl contract violated on #87"]'
assert_eq "and plan-light's boundary ping counts it" \
  "$(STENSWF_SKILL=plan-light STENSWF_ISSUE=87 bash "$ROOT/scripts/log-issue.sh" --ping "$SINCE" 2>&1)" \
  "stenswf: 1 workflow issues reported this session — see .stenswf/_feedback/"

# 6. The convention is stated once, where the paths rule lives, and the
#    driver's brief no longer says an export reaches every shell.
paths=$(read_file "$ROOT/references/paths.md")
assert_match "paths.md states the rule" "$paths" '## State across shell calls'
assert_match "paths.md says a block prints what a later step needs" "$paths" \
  'A block prints every value a later step needs'
assert_match "paths.md states the feedback identity rule" "$paths" '### Feedback identity'
for rel in references/feedback-session.md references/extractors.md; do
  t=$(read_file "$ROOT/$rel")
  assert_match "$rel links to the rule" "$t" 'paths.md#feedback-identity'
  assert_nomatch "$rel does not restate it" "$t" 'fresh shell'
done
assert_nomatch "coordinate's brief does not rely on a lasting export" \
  "$(read_file "$ROOT/skills/coordinate/SKILL.md")" 'every shell you run'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
