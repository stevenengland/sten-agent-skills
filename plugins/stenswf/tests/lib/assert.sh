# Assertions and Markdown section reading shared by the structural suites.
# Source it after set -uo pipefail; it defines PASS and FAIL.

PASS=0
FAIL=0
fail() { printf 'not ok - %s\n' "$1"; FAIL=$((FAIL + 1)); }
ok()   { printf 'ok - %s\n'     "$1"; PASS=$((PASS + 1)); }
assert_eq()      { [ "$2" = "$3" ] && ok "$1" || { fail "$1"; printf '    expected: %s\n    actual:   %s\n' "$3" "$2"; }; }
# Substring checks without a pipe: under pipefail, "printf | grep -q" can fail
# when grep exits early and printf takes SIGPIPE on a large haystack.
assert_match()   { [[ "$2" == *"$3"* ]] && ok "$1" || { fail "$1"; printf '    missing %q\n' "$3"; }; }
assert_nomatch() { [[ "$2" == *"$3"* ]] && { fail "$1"; printf '    unexpected %q\n' "$3"; } || ok "$1"; }
assert_file()    { [ -f "$2" ] && ok "$1" || { fail "$1"; printf '    missing file %s\n' "$2"; }; }
read_file()      { cat "$1" 2>/dev/null || true; }
# Lines of $2 from the first line matching the regex $1 up to (not including)
# the next line matching the regex $3. Write a literal "." "*" "[" "]" as
# "[.]" "[*]" "[[]" "[]]": awk -v rewrites backslash escapes.
between() { awk -v start="$1" -v stop="$3" '
  !on && $0 ~ start { on = 1; print; next }
  on && $0 ~ stop { exit }
  on { print }' "$2" 2>/dev/null; }
# The first ```bash block of $2 after the line equal to $1, without its fences.
fenced_bash() { awk -v h="$1" '$0 == h { s = 1; next }
  s && $0 == "```bash" { on = 1; next }
  on && $0 == "```" { exit }
  on { print }' "$2" 2>/dev/null; }
# Block $1 with its own setting of each name $2… dropped, so the value the
# caller passes in the environment stands in for what an agent writes there
# (references/paths.md#state-across-shell-calls): a placeholder `NAME=<…>` or
# `NAME="<…>"`, `NAME=$(cat <<'X'` … `)` around one, or a line that only
# recomputes it, `NAME=$(…)` with an optional `|| exit 1`.
given() { local b=$1; shift; printf '%s\n' "$b" | awk -v names="$*" '
  BEGIN { n = split(names, nm, " ") }
  skip { if ($0 ~ /^[[:space:]]*\)[[:space:]]*$/) skip = 0; next }
  { for (i = 1; i <= n; i++) {
      if ($0 ~ "^[[:space:]]*" nm[i] "=[$][(]cat <<") { skip = 1; next }
      if ($0 ~ "^[[:space:]]*" nm[i] "=[$][(][^)]*[)]( [|][|] exit 1)?[[:space:]]*$") next
      gsub("(^|[[:space:]])" nm[i] "=\"?<[^>]*>\"?", "") } }
  { print }'; }
