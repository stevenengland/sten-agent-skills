#!/usr/bin/env bash
# Every bash block an agent runs is self-contained.
#
# Each bash block runs in a fresh shell: a variable, an export or a sourced
# function set in an earlier block is gone in the next one (#131: probed in
# Claude Code, Codex and Copilot CLI). So a block sets, on or before the line
# that reads it, every variable it reads, and sources every library whose
# functions it calls (references/paths.md#state-across-shell-calls).
#
# The guard reads every ```bash block of the skills and references. Outside
# single quotes, quoted heredocs and comments, a `$NAME` / `${NAME…}` read
# needs a set of NAME on an earlier line of the block or earlier on the same
# line (an assignment outside double quotes, `local`/`export`/`declare`,
# `for`, `read`, `mapfile`, `printf -v`, or a library call that sets it, such
# as parse_type); `X=${X:-…}` reads X before it sets it. A call of a function
# that a library in scripts/ defines needs a `source "{plugin}/scripts/<lib>.sh"`
# in the block, directly or through a library that sources it, unless the
# block defines the function or runs it through the library's CLI
# (`bash "{plugin}/scripts/<lib>.sh" <function>`).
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

# "<function>=<name>,…": library functions that set variables for their caller.
FSETS='parse_type=TYPE,MODE,SLICE_TYPE'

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

# The scanner: for each ```bash block of a file, one event per line:
#   B <line>             a block starts
#   R <line> <name>      a variable read
#   S <line> <name>      a variable set
#   F <line> <name>      a function defined
#   C <line> <text>      the line without single-quoted text and comments
#   Q <line> <text>      the same, also without double-quoted text
#   E                    the block ends
# The fence's indent is stripped from its lines (blocks in list items).
SCAN=$(cat <<'AWK'
function push(s) { stk[++sp] = s }
function pop(   s) { if (sp == 0) return "N"; s = stk[sp]; sp--; return s }
function emit(s, q,   rest, name, pre, n, i, w, qq, ss, p, at, aft) {
  print "C\t" NR "\t" s
  print "Q\t" NR "\t" q
  rest = s
  while (match(rest, /\$\{?[#!]?[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/^\$\{?[#!]?/, "", name)
    print "R\t" NR "\t" name
    rest = substr(rest, RSTART + RLENGTH)
  }
  qq = " " q; ss = " " s; p = 1
  while (match(substr(qq, p), /[^A-Za-z0-9_$.{\/?&:%#@=+-][A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=/)) {
    at = p + RSTART - 1; p = at + RLENGTH
    name = substr(qq, at + 1, RLENGTH - 1); sub(/(\[[^]]*\])?\+?=$/, "", name)
    # X=${X…} reads X before it sets it: the set counts from the next line.
    aft = substr(ss, p)
    print "S\t" (index(aft, "${" name) == 1 || index(aft, "\"${" name) == 1 ? NR + 1 : NR) "\t" name
  }
  rest = q
  while (match(rest, /(^|[^A-Za-z0-9_-])(for|local|declare|export|readonly|typeset)( +-[a-zA-Z]+)* +[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/.* /, "", name)
    print "S\t" NR "\t" name
    rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q
  while (match(rest, /(^|[^A-Za-z0-9_-])(read|mapfile|readarray|getopts)( +[^;|&<>)]*)?/)) {
    pre = substr(rest, RSTART, RLENGTH)
    n = split(pre, w, / +/)
    for (i = 2; i <= n; i++) if (w[i] ~ /^[A-Za-z_][A-Za-z0-9_]*$/) print "S\t" NR "\t" w[i]
    rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q
  while (match(rest, /printf +-v +[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/.* /, "", name)
    print "S\t" NR "\t" name
    rest = substr(rest, RSTART + RLENGTH)
  }
  rest = q
  while (match(rest, /(^|[^A-Za-z0-9_-])[A-Za-z_][A-Za-z0-9_]* *\( *\)/)) {
    name = substr(rest, RSTART, RLENGTH); sub(/^[^A-Za-z_]/, "", name); sub(/ *\( *\)$/, "", name)
    print "F\t" NR "\t" name
    rest = substr(rest, RSTART + RLENGTH)
  }
}
/^[[:space:]]*```bash[[:space:]]*$/ && !on {
  on = 1; st = "N"; sp = 0; hd = ""; pending = ""
  ind = $0; sub(/[^ \t].*/, "", ind); ind = length(ind)
  print "B\t" NR; next }
on && hd == "" && /^[[:space:]]*```[[:space:]]*$/ { on = 0; print "E"; next }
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
  # out: the line without single-quoted text and comments; q: also without
  # double-quoted text, where an assignment is only text.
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

# Every way the blocks of file $1 lean on an earlier shell, one per line:
# "<file>:<line> reads $NAME, set in no earlier line of its block" or
# "<file>:<line> calls <function> without sourcing scripts/<lib>.sh". $2 is
# the name to report the file under (default: its path under the plugin).
state_errors() {
  local f=$1 rel=${2:-${1#"$ROOT"/}} allow
  allow="$ALLOW $(printf '%s\n' "$ALLOW_IN" | awk -v f="$rel" '$1 == f { $1 = ""; print }')"
  awk "$SCAN" "$f" | awk -F'\t' -v rel="$rel" -v allow="$allow" -v funcs="$FUNCS" -v deps="$DEPS" -v fsets="$FSETS" '
    BEGIN {
      n = split(allow, a, /[ \n]+/); for (i = 1; i <= n; i++) ok[a[i]] = 1
      n = split(funcs, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); lib[kv[1]] = kv[2] }
      n = split(deps, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); dep[kv[1]] = kv[2] }
      n = split(fsets, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, "="); fset[kv[1]] = kv[2] }
    }
    $1 == "B" { delete set; delete def; delete src; nr = 0; nc = 0; next }
    $1 == "S" { if (!($3 in set) || set[$3] > $2) set[$3] = $2; next }
    $1 == "F" { def[$3] = 1; next }
    $1 == "R" { rl[++nr] = $2; rn[nr] = $3; next }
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
        if (w in fset) { m = split(fset[w], d, ","); for (j = 1; j <= m; j++) if (!(d[j] in set)) set[d[j]] = $2 }
        if (!(w in lib) || substr(cs, 1, at) ~ /\.sh" *$/) continue
        cl[++nc] = $2; cw[nc] = w
      }
      next
    }
    $1 == "E" {
      for (i = 1; i <= nr; i++)
        if (!(rn[i] in ok) && (!(rn[i] in set) || set[rn[i]] > rl[i]))
          printf "%s:%d reads $%s, set in no earlier line of its block\n", rel, rl[i], rn[i]
      for (i = 1; i <= nc; i++)
        if (!(cw[i] in def) && !(lib[cw[i]] in src))
          printf "%s:%d calls %s without sourcing scripts/%s.sh\n", rel, cl[i], cw[i], lib[cw[i]]
    }'
}

# 1. Every block in the skills and references stands on its own.
nblocks=0
for f in "$ROOT"/references/*.md "$ROOT"/skills/*/*.md "$ROOT"/skills/*/references/*.md; do
  [ -f "$f" ] || continue
  nb=$(awk "$SCAN" "$f" | grep -c '^B')
  [ "$nb" -gt 0 ] || continue
  nblocks=$((nblocks + nb))
  assert_eq "${f#"$ROOT"/}: every bash block sets what it reads and sources what it calls" \
    "$(state_errors "$f")" ""
done

# 2. The scan reaches the blocks, so a broken fence pattern cannot pass empty.
[ "$nblocks" -ge 200 ] && ok "the scan reads $nblocks bash blocks" \
  || fail "the scan reads only $nblocks bash blocks"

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
EOF
assert_eq "the guard flags each read and call that leans on an earlier shell" \
  "$(state_errors sample.md)" \
  'sample.md:2 reads $RUN, set in no earlier line of its block
sample.md:7 reads $ISSUE, set in no earlier line of its block
sample.md:11 reads $RUN, set in no earlier line of its block
sample.md:20 reads $IN_HEREDOC, set in no earlier line of its block
sample.md:34 reads $DIR, set in no earlier line of its block
sample.md:34 calls delib_wait without sourcing scripts/deliberation.sh'

# 4. And on the real text: apply-loop without its placeholders and sources fails.
grep -vE '^(PR|ISSUE|RUN|DIR)=<|^source "\{plugin\}/scripts/(pr-threads|deliberation)[.]sh"' \
  "$ROOT/skills/apply-loop/SKILL.md" > stripped.md
out=$(state_errors stripped.md skills/apply-loop/SKILL.md)
assert_match "a block that reads \$PR it did not set fails the guard" "$out" 'reads $PR, set in no earlier line'
assert_match "a block that calls a pr-threads function it did not source fails the guard" \
  "$out" 'without sourcing scripts/pr-threads.sh'

# 5. The convention is stated once, where the paths rule lives, and the
#    driver's brief no longer says an export reaches every shell.
assert_match "paths.md states the rule" "$(read_file "$ROOT/references/paths.md")" \
  '## State across shell calls'
assert_nomatch "coordinate's brief does not rely on a lasting export" \
  "$(read_file "$ROOT/skills/coordinate/SKILL.md")" 'every shell you run'

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
