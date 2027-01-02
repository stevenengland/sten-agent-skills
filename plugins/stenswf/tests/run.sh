#!/usr/bin/env bash
# Runs the stenswf test suites in parallel, each in a clean environment with a
# time limit, and prints one line per suite and a summary.
#
#   bash plugins/stenswf/tests/run.sh [<option>...] [<suite>...]
#
#   <suite>            a name, with or without .test.sh, or a glob: 'route*'.
#                      Default: all of them
#   -j, --jobs <n>     how many at once (default 8)
#   -t, --timeout <s>  seconds each suite may take (default 900; 3600 on jq 1.6)
#   --jq <path>        the jq to run them with. Default: $STENSWF_TEST_JQ, else
#                      `git config stenswf.testJq`, else the one on PATH
#   --changed [<ref>]  only the suites that reach a file changed since <ref>
#                      (default origin/master), uncommitted changes included.
#                      For work in progress: it follows file names in scripts
#                      and suites, not in Markdown. Before a push, run them all
#   --list             print the suites it would run, and run none
#
# A suite fails when it exits non-zero, reports no passed check, prints a
# failed one, or takes too long. Whatever processes it leaves behind are
# stopped and named. Exit 0: all passed; 1: one failed; 2: bad arguments.
# The logs stay in the directory the summary names.
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
die() { echo "run.sh: $1" >&2; exit 2; }

# --- one suite: run.sh --one <suite>, called by xargs below -----------------------

one() {
  local s=$1 log="$RUN_LOGS/$1.log" t0=$SECONDS pid rc ok bad why="" left="" i dog
  mkdir -p "$RUN_LOGS/tmp/$s"
  # From jobs, not from $pid and $dog: the signal may come before they are set.
  trap 'for i in $(jobs -p); do kill -KILL -- "-$i" 2>/dev/null; done; exit 130' INT TERM HUP
  set -m   # the suite and its watchdog get process groups of their own, to be stopped whole
  # Nothing of the caller's environment but what a login needs: an exported
  # variable is inherited by a function's local one of the same name.
  env -i HOME="$HOME" PATH="$PATH" TMPDIR="$RUN_LOGS/tmp/$s" USER="${USER:-}" LANG="${LANG:-C.UTF-8}" \
    ${LC_ALL:+LC_ALL="$LC_ALL"} bash "$HERE/$s.test.sh" > "$log" 2>&1 < /dev/null &
  pid=$!
  # TERM first: a runner inside the suite then stops its own suites. Its output goes
  # nowhere, so that it never keeps the caller's pipe open.
  ( sleep "$RUN_TIMEOUT"; : > "$RUN_LOGS/$s.late"
    kill -TERM -- "-$pid"; sleep 1; kill -KILL -- "-$pid" ) > /dev/null 2>&1 < /dev/null &
  dog=$!
  set +m
  wait "$pid" 2>/dev/null; rc=$?
  [ -e "$RUN_LOGS/$s.late" ] || kill -KILL -- "-$dog" 2>/dev/null   # late: it finishes the suite off
  wait "$dog" 2>/dev/null
  # A child that is just ending gets a second.
  for i in 1 2 3 4 5; do kill -0 -- "-$pid" 2>/dev/null || break; sleep 0.2; done
  if kill -0 -- "-$pid" 2>/dev/null; then
    left=$(ps -A -o pgid= -o args= 2>/dev/null | awk -v g="$pid" '$1 == g { $1 = ""; print substr($0, 2, 60); exit }')
    kill -KILL -- "-$pid" 2>/dev/null
  fi
  ok=$(grep -cE "$OK_RE" "$log"); bad=$(grep -c '^not ok' "$log")
  if [ -e "$RUN_LOGS/$s.late" ]; then why="stopped after ${RUN_TIMEOUT} s"
  elif [ "$bad" -gt 0 ]; then why="$bad failed"
  elif [ "$rc" -ne 0 ]; then why="exit $rc"
  elif [ "$ok" -eq 0 ]; then why="reported no check"; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$s" "$((SECONDS - t0))" "$ok" "$why" "$left" >> "$RUN_LOGS/results"
  printf '%-7s %-28s %5s checks %5s s%s%s\n' "$([ -z "$why" ] && echo ok || echo FAILED)" "$s" "$ok" "$((SECONDS - t0))" \
    "${why:+  $why}" "${left:+  left running: $left}"
  rm -rf "$RUN_LOGS/tmp/$s"
}
# A passed check, or the one line of a suite that prints no more.
OK_RE='^(ok\b|OK: )'
[ "${1:-}" != --one ] || { one "$2"; exit 0; }

# --- arguments --------------------------------------------------------------------

jobs=8 limit="" jq_bin=${STENSWF_TEST_JQ:-} changed="" base=origin/master list="" want=()
[ -n "$jq_bin" ] || jq_bin=$(git -C "$HERE" config stenswf.testJq) || jq_bin=""
while [ $# -gt 0 ]; do
  case $1 in
    -j|--jobs) jobs=${2:-}; shift ;;
    -t|--timeout) limit=${2:-}; [ -n "$limit" ] || die "--timeout needs a number"; shift ;;
    --jq) jq_bin=${2:-}; [ -n "$jq_bin" ] || die "--jq needs a path"; shift ;;
    --changed) changed=1; case ${2:-} in ''|-*) ;; *) base=$2; shift ;; esac ;;
    --list) list=1 ;;
    -h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p;}' "${BASH_SOURCE[0]}"; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) want+=("${1%.test.sh}") ;;
  esac
  shift
done
case $jobs in ''|*[!0-9]*|0) die "--jobs needs a number" ;; esac
case $limit in *[!0-9]*|0) die "--timeout needs a number" ;; esac
[ -z "$changed" ] || [ ${#want[@]} -eq 0 ] || die "--changed picks the suites itself; name none"

# --- which suites ------------------------------------------------------------------

# reached: the suites that reach a file changed since $base, by name: a file
# reaches every script and suite whose text names it, and on from there. A
# change none of them names runs everything.
reached() {
  local root files nodes f n hit key seen=" " queue=()
  root=$(git -C "$HERE" rev-parse --show-toplevel) || return 1
  files=$({ git -C "$root" diff --name-only "$base" -- plugins/stenswf && git -C "$root" ls-files -o --exclude-standard -- plugins/stenswf; }) \
    || die "cannot compare with $base"
  # Suites that read the whole plugin, whatever changed in it.
  [ -z "$files" ] || ls "$HERE" | grep -E '^(plugin-paths|shell-state|skill-arguments|coordination)\.test\.sh$'
  nodes=$(cd "$HERE/.." && find scripts tests skills -type f \( -name '*.sh' -o -path '*/scripts/*' -o -path '*/bin/*' \) \
    ! -path 'tests/scenarios/*' ! -path 'tests/run.sh')
  while IFS= read -r f; do
    f=${f#plugins/stenswf/}
    case $f in ''|tests/README.md|tests/scenarios/*) ;; *) queue+=("$f") ;; esac
  done <<<"$files"
  while [ ${#queue[@]} -gt 0 ]; do
    f=${queue[0]}; queue=("${queue[@]:1}")
    case $seen in *" $f "*) continue ;; esac; seen+="$f "
    case $f in tests/*.test.sh) [ ! -e "$HERE/../$f" ] || echo "${f#tests/}" ;; esac
    # SKILL.md and the like are told apart by their folder.
    case $f in *.md) key=${f#"${f%/*/*}/"} ;; *) key=${f##*/} ;; esac
    hit=$(cd "$HERE/.." && grep -lF -- "$key" $nodes | grep -vxF -- "$f")
    case $f in tests/*.test.sh) ;; *) [ -n "$hit" ] || { (cd "$HERE" && ls ./*.test.sh | sed 's|^\./||'); return; } ;; esac
    for n in $hit; do queue+=("$n"); done
  done
}

suites=()
if [ -n "$changed" ]; then
  found=$(reached) || exit 2
  while IFS= read -r s; do [ -z "$s" ] || suites+=("${s%.test.sh}"); done < <(sort -u <<<"$found")
  [ ${#suites[@]} -gt 0 ] || { echo "nothing in the plugin changed since $base"; exit 0; }
else
  [ ${#want[@]} -gt 0 ] || want=('*')
  for w in "${want[@]}"; do
    n=0
    for f in "$HERE"/${w##*/}.test.sh; do [ -f "$f" ] || continue; f=${f##*/}; suites+=("${f%.test.sh}"); n=1; done
    [ "$n" = 1 ] || die "no suite $w"
  done
fi

# Longest first, by the last run on this clone; a suite it does not know leads.
times=$(cd "$HERE" && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" && pwd)/stenswf-test-times
ordered=$(printf '%s\n' "${suites[@]}" | sort -u \
  | awk -v t="$times" 'BEGIN { while ((getline l < t) > 0) { split(l, a, "\t"); s[a[1]] = a[2] } } { print ($1 in s ? s[$1] : 99999) "\t" $1 }' \
  | sort -k1,1nr -k2,2 | cut -f2)
[ -z "$list" ] || { printf '%s\n' "$ordered"; exit 0; }

# --- the run -----------------------------------------------------------------------

RUN_LOGS=$(mktemp -d "${TMPDIR:-/tmp}/stenswf-tests.XXXXXX") || exit 1
mkdir "$RUN_LOGS/tmp" "$RUN_LOGS/bin"; : > "$RUN_LOGS/results"
if [ -n "$jq_bin" ]; then
  jq_bin=$(command -v -- "${jq_bin/#\~/$HOME}") || die "no jq at the path given (--jq, STENSWF_TEST_JQ or git config stenswf.testJq)"
  ln -s "$(CDPATH= cd -- "$(dirname -- "$jq_bin")" && pwd)/$(basename -- "$jq_bin")" "$RUN_LOGS/bin/jq"
  PATH="$RUN_LOGS/bin:$PATH"
fi
ver=$(jq --version 2>/dev/null) || die "jq is not installed"
slow=""; case $ver in jq-1.[0-6]|jq-1.[0-6][!0-9]*) slow=1 ;; esac
RUN_TIMEOUT=${limit:-$([ -n "$slow" ] && echo 3600 || echo 900)}
export HERE RUN_LOGS RUN_TIMEOUT PATH
n=$(grep -c . <<<"$ordered")
at=$(git -C "$HERE" rev-parse --short HEAD 2>/dev/null || echo none)
[ -z "$(git -C "$HERE" status --porcelain 2>/dev/null)" ] || at+=" with uncommitted changes"
echo "$n suites, $jobs at once, $ver, commit $at"
[ -z "$slow" ] || echo "note: $ver starts about ten times slower than jq 1.7; see tests/README.md#running-the-suites"

SECONDS=0
xargs -n 1 -P "$jobs" bash "$HERE/run.sh" --one <<<"$ordered" &
x=$!
# Ctrl-C reaches this shell only: what a script starts in the background ignores it.
# xargs is frozen first, so that it starts no other suite and keeps its workers, which
# stop their suites; they are gone before this ends.
stop() {
  local w i
  trap '' INT TERM
  kill -STOP "$x" 2>/dev/null; w=$(pgrep -P "$x")
  [ -z "$w" ] || kill -TERM $w 2>/dev/null
  kill -KILL "$x" 2>/dev/null; wait "$x" 2>/dev/null
  for i in $(seq 30); do [ -n "$w" ] && kill -0 $w 2>/dev/null || break; sleep 0.1; done
  rm -rf "$RUN_LOGS/tmp"
  echo "stopped; logs: $RUN_LOGS" >&2; exit 130
}
trap stop INT TERM
wait "$x"
took=$SECONDS
rm -rf "$RUN_LOGS/tmp"

# The times of the suites that passed set the next run's order.
{ awk -F'\t' '$4 == "" { print $1 "\t" $2 }' "$RUN_LOGS/results"; cat "$times" 2>/dev/null || :; } | awk -F'\t' '!seen[$1]++' > "$RUN_LOGS/times" \
  && mv "$RUN_LOGS/times" "$times" 2>/dev/null

awk -F'\t' -v n="$n" -v took="$took" -v logs="$RUN_LOGS" '
  { done++; checks += $3 } $4 != "" { bad++; names = names "\n  " $1 ": " $4 "  " logs "/" $1 ".log" }
  END { if (done < n) { bad += n - done; names = names "\n  " (n - done) " suite(s) gave no result" }
    printf "\n%d suites, %d checks, %d failed, %d:%02d min; logs: %s%s\n", n, checks, bad, took / 60, took % 60, logs, names
    exit bad > 0 }' "$RUN_LOGS/results"
