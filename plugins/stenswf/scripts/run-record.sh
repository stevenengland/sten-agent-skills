#!/usr/bin/env bash
# Coordinated run record. Source it, or run `run-record.sh <function> <args>`.
# Contract: plugins/stenswf/references/coordination-recovery.md#run-record.
# Shared: log-issue.sh sources this file for _rr_locked, the day log's lock;
# keep _rr_locked's name and contract.
#
#   run_start <skill>                    print a new run ID, create its record
#   run_phase <run> [<phase> [<issue>]]  print the phase, or record it (and the issue)
#   run_issues <run> [<issue>...]        print the issues the run names, one per line,
#                                        or record each issue its route names, once
#   run_find <skill> <issue>...          print the newest open run of <skill> that
#                                        names any <issue>, or nothing; exit 1 when
#                                        the runs or a run's record cannot be read
#   run_goal <run> [<kind> <issue>...]   print what a driver run drives, `<kind>
#                                        <issue>...`, or record it: kind `parent` (a
#                                        PRD or bug brief, and the request it came
#                                        from) or `slice`, each issue once; exit 1
#                                        on another kind than the one recorded
#   run_find_goal <skill> <kind> <issue>...
#                                        print the newest open run of <skill> whose
#                                        goal has <kind> and any <issue>, or nothing;
#                                        a parent goal also adopts a goal-less
#                                        run an older driver left, by its issues;
#                                        exit 1 as run_find
#   run_restart <run> <step>             record a replacement of the dead worker of
#                                        <step> (its run ID); exit 1, recording
#                                        nothing, once RR_RESTARTS are used
#   run_applied <skill> [--all]          print each applied checkpoint of the open runs
#                                        of <skill> (--all: closed runs too), newest
#                                        run first, one per line:
#                                        `<id>`, its question's first line, then its
#                                        action's type, key and arguments if any,
#                                        tab-separated; exit 1 when the runs or a
#                                        run's record cannot be read
#   run_asked <issue>...                 print each decision a worker still waits for
#                                        on any <issue>, `<id>\t<issue>` per line: a
#                                        pending checkpoint of any run but a driver's
#                                        own and no run_effect, on the issue its
#                                        anchor names, else on
#                                        each of its run's; exit 1 when the runs or a
#                                        run's record cannot be read
#   run_close <run>                      record phase `done`; exit 1, naming each
#                                        checkpoint not applied (`open:`) or applied
#                                        but its anchor not finalized (`unfinalized:`)
#   checkpoint_open <run> [<question> [<issue>]]
#                                        print the next <run>/C<n>, recorded pending,
#                                        and keep its question and context; given the
#                                        issue, also write its pending anchor there,
#                                        titled with the question's first line
#   checkpoint_question <id>             print that question and context
#   checkpoint_status <id>               print its state (pending, answered,
#                                        applied, parked), or nothing for an ID
#                                        the record does not hold; exit 1 when
#                                        the record cannot be read
#   checkpoint_answer <id> [<answer> [<rationale> [<type> <key> [<arg>...]]]]
#                                        mark a pending ID answered (before its
#                                        effects), with its rationale and its
#                                        external action if any; otherwise report
#                                        it ignored, change nothing, exit 1. An
#                                        issue_comment key is scoped to the run
#   checkpoint_act <id>                  run the answer's action through its handler,
#                                        print what the handler prints (or the effect
#                                        found present), then mark it applied and
#                                        finalize its anchor with the recorded
#                                        rationale; exit 3 without a handler
#   checkpoint_applied <id> [<rationale>]
#                                        mark an answered or parked ID applied (after
#                                        its effects) and resolve its pending anchor;
#                                        with a rationale (given, or recorded with the
#                                        answer), finalize it: write the rationale
#                                        there and list the anchor in the
#                                        `## Decided by coordinator` digest
#   checkpoint_unapplied <run>           print `<id> <answer>` per answered ID not applied
#   checkpoint_replay <run>              recover each answered ID not applied: replay a
#                                        registered action, print `redo: <id> <answer>`
#                                        for an answer without one, park the rest (exit 3);
#                                        then finalize each applied anchor from its
#                                        recorded rationale, or print
#                                        `finalize: <id> <answer>` when none is recorded
#   run_effect <run>|<id>|- <type> <key> [<arg>...]
#                                        record an external effect at its phase as an
#                                        answered checkpoint and run it (checkpoint_act);
#                                        given an answer's <id>, link it to that answer;
#                                        `-` runs the handler unrecorded; exit 3, doing
#                                        nothing, for an unregistered type
#   run_dispatch <run> [<dir>|-]         print, record or clear the dispatch directory
#   run_read_sha <run> [<sha>]           print or record the pinned read SHA
#   run_settled <run> [<pr-url> <sha> <kind> [— <reason>]|-]
#                                        print the driver's settled PR verdicts, one
#                                        `<pr-url> <sha> <kind>[ — <reason>]` per line,
#                                        record one (replacing that PR's), or clear
#                                        them all
#   run_evidence <run>|- [<line>]        print the run's evidence lines, one per line,
#                                        in order, or record one (replacing the line
#                                        with its prefix, up to the first `:`, in
#                                        place); `-` records and prints nothing; exit 2
#                                        for a line holding a newline or no `:`
#   run_note <run> [<key>: <text>]       print the run's notes, one per line, in order,
#                                        or record one in place of the last of its key;
#                                        exit 2 for one without a key or holding a
#                                        newline
#   run_envelope <run> <skill> <issue>   remove that worker's old envelope file and
#                                        print its brief's `Envelope: <path>` line
#   run_envelope_pair <run> <issue>      join the loop pair's files, apply-loop's
#                                        first, and print the joined one's path;
#                                        exit 1, a missing one as `MISSING: <loop>`
#   run_unrouted <run>                   print `UNROUTED: <issue> <file> <skill>` per
#                                        ROUTE_HEAVY or BLOCKED report route_next has
#                                        not read yet: nothing else shows those results
#
# The record is .stenswf/_runs/<run>/state.md at the repo root of the working
# directory: `phase:`, `issue:`, `issues:` once a route names more, `restart: <step>`
# per replacement, one `pending: <id>`, `answered: <id> <answer>`
# or `applied: <id> <answer>` line per checkpoint, `dispatch: <dir>` while set,
# `read_sha: <sha>` once reads are pinned, `goal: <kind> <issue>...` for a driver
# run (coordination-route.md#run-goal), and a `settled: <pr-url> <sha> <kind>`
# line per PR a driver settled (coordination-route.md#settled), an
# `evidence: <line>` line per evidence line a worker printed
# (reasoning-effects.md#evidence-line), a `note: <text>` line per note a driver
# keeps for later briefs; a `parked: <id> <answer>` line
# replaces `answered:` when recovery refuses to replay. C<n>.md beside it holds
# a checkpoint's question, C<n>.why its rationale, C<n>.action its external
# action: type, key and arguments, one per line; an empty file beside it says what
# opened it, C<n>.effect run_effect, C<n>.question checkpoint_open; C<n>.anchor `<issue> D<n>`, its
# pending anchor. An anchored checkpoint is finalized once the digest of the
# decisions.md holding it, live or archived, lists it; never while it is lost.
# Every write holds the run's lock and fails loudly.
#
# Replay is default-deny (coordination-recovery.md#replay-policy). Only the
# types registered below run again on recovery:
#   idempotent  push <branch>                                     (git push -u origin)
#               pr_region <pr> <region> <description>     (visual-pr's pr-body.sh pr)
#               prd_pr_close <pr> <slice> <evidence> <issue>...  (pr-threads.sh)
#               publish_pr <issue> <pr>, publish_issue <issue>    (publish-decisions.sh)
#   verifiable  pr_open <head> <base> <title> <body-file>   an existing PR for <head>
#               issue_create <key> <title> <body-file>        an issue carrying <key>
#               issue_comment <key> <issue> <body-file>       a comment carrying <run>/<key>
#               issue_close <issue> <reason>                  the issue is closed
# Bash cannot give exactly-once across external systems: an idempotent action
# may run twice, a verified one is skipped when its effect exists, and any
# other type parks for reconciliation by hand.

RR_HOME=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# Replacements per step: a second death after this many hands the step back.
RR_RESTARTS=1

_rr_root() { ( . "$RR_HOME/repo-root.sh" && printf '%s\n' "$STENSWF_TOP" ); }

_rr_file() {
  local root f
  root=$(_rr_root) || return 1
  f="$root/.stenswf/_runs/$1/state.md"
  [ -f "$f" ] || { echo "run-record: unknown run '$1'" >&2; return 1; }
  printf '%s\n' "$f"
}

# Rewrite the record through awk, atomically. Values reach awk through the
# environment (V1, V2), verbatim, with each newline folded to a literal \n.
# A failed write returns non-zero and leaves the record as it was.
_rr_edit() {
  V1=${3//$'\n'/\\n} V2=${4//$'\n'/\\n} awk "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# Run a command holding the lock of file $1. mkdir is atomic; as with
# wayfinder's map lock, a lock older than its TTL (a minute) is a crashed
# holder's and is taken over. A lock gone by the time it is checked was
# released: try again at once; only repeated misses mean it cannot be made.
_rr_locked() {
  local l="$1.lock" i=0 miss=0 rc; shift
  until mkdir "$l" 2>/dev/null; do
    if [ ! -d "$l" ]; then
      miss=$((miss + 1)); [ "$miss" -lt 20 ] || { echo "run-record: cannot lock $l" >&2; return 1; }
      continue
    fi
    miss=0
    [ -z "$(find "$l" -maxdepth 0 -mmin +1 2>/dev/null)" ] || rmdir "$l" 2>/dev/null
    i=$((i + 1)); [ "$i" -lt 300 ] || { echo "run-record: $l is held" >&2; return 1; }
    sleep 0.1
  done
  "$@"; rc=$?
  rmdir "$l"; return "$rc"
}

run_start() {
  local skill=${1:?usage: run_start <skill>} base run
  _rr_root >/dev/null || return 1
  base=$(bash "$RR_HOME/ensure-stenswf-dir.sh" _runs) || return 1
  # mkdir is atomic: a second run in the same second waits for the next one.
  until run="$skill-$(date -u +%Y%m%dT%H%M%SZ)"; mkdir "$base/$run" 2>/dev/null; do
    [ -e "$base/$run" ] || { echo "run-record: cannot create $base/$run" >&2; return 1; }
    sleep 1
  done
  printf '# Run %s\n\nphase: intake\nissue: -\n' "$run" > "$base/$run/state.md"
  printf '%s\n' "$run"
}

run_phase() {
  local f
  f=$(_rr_file "${1:?usage: run_phase <run> [<phase> [<issue>]]}") || return 1
  if [ $# -eq 1 ]; then sed -n 's/^phase: //p' "$f"; return; fi
  _rr_locked "$f" _rr_edit "$f" '/^phase: / { $0 = "phase: " ENVIRON["V1"] }
    ENVIRON["V2"] != "" && /^issue: / { $0 = "issue: " ENVIRON["V2"] } { print }' "$2" "${3:-}"
}

# The issue of `issue:`, then each of `issues:`, once each.
run_issues() {
  local f
  f=$(_rr_file "${1:?usage: run_issues <run> [<issue>...]}") || return 1
  if [ $# -eq 1 ]; then _rr_issues "$f"; return; fi
  _rr_locked "$f" _rr_edit "$f" '$1 == "issues:" { l = $0; next } { print }
    END { n = split(substr(l, 8) " " ENVIRON["V1"], a, " "); l = "issues:"
          for (i = 1; i <= n; i++) if (a[i] != "" && !seen[a[i]]++) l = l " " a[i]
          print l }' "${*:2}" ""
}

_rr_issues() {
  awk '$1 == "issue:" && $2 != "-" { print $2 } $1 == "issues:" { for (i = 2; i <= NF; i++) print $i }' "$1" \
    | awk '!seen[$0]++'
}

# The directories of <skill>'s open runs (`all`: every run), newest first.
# Run IDs sort by their start time. An unreadable record is no answer: "no
# open run" must be confirmed, so a run listing or a record that cannot be
# read fails.
_rr_open_runs() {
  local skill=$1 all=${2:-} root d list
  root=$(_rr_root) || return 1
  [ -e "$root/.stenswf/_runs" ] || return 0   # no runs yet
  { [ -d "$root/.stenswf/_runs" ] \
      && list=$(find "$root/.stenswf/_runs" -mindepth 1 -maxdepth 1 -type d -name "$skill-*"); } \
    || { echo "run-record: cannot list the runs in $root/.stenswf/_runs" >&2; return 1; }
  while IFS= read -r d; do
    [[ ${d##*/} =~ ^$skill-[0-9]{8}T[0-9]{6}Z$ ]] || continue
    [ -r "$d/state.md" ] || { echo "run-record: cannot read the record of run ${d##*/}" >&2; return 1; }
    [ -z "$all" ] && [ "$(sed -n 's/^phase: //p' "$d/state.md")" = done ] || printf '%s\n' "$d"
  done < <(sort -r <<<"$list")
}

run_find() {
  local skill=${1:?usage: run_find <skill> <issue>...} d dirs pat=() n
  : "${2:?usage: run_find <skill> <issue>...}"
  for n in "${@:2}"; do pat+=(-e "$n"); done
  dirs=$(_rr_open_runs "$skill") || return 1
  while IFS= read -r d; do
    [ -z "$d" ] || ! _rr_issues "$d/state.md" | grep -xF "${pat[@]}" >/dev/null || { printf '%s\n' "${d##*/}"; return 0; }
  done <<<"$dirs"
  return 0
}

run_goal() {
  local f u="usage: run_goal <run> [parent|slice <issue>...]"
  f=$(_rr_file "${1:?$u}") || return 1
  [ $# -gt 1 ] || { sed -n 's/^goal: //p' "$f"; return; }
  case $2 in parent|slice) ;; *) echo "$u" >&2; return 2 ;; esac
  [ $# -gt 2 ] || { echo "$u" >&2; return 2; }
  _rr_locked "$f" _rr_goal "$f" "$1" "$2" "${*:3}"
}

_rr_goal() {
  local k
  k=$(sed -n 's/^goal: \([a-z]*\).*/\1/p' "$1")
  [ -z "$k" ] || [ "$k" = "$3" ] || { echo "run-record: $2 drives a $k goal, not a $3 goal" >&2; return 1; }
  _rr_edit "$1" '$1 == "goal:" { for (i = 3; i <= NF; i++) l = l " " $i; next } { print }
    END { n = split(l " " ENVIRON["V1"], a, " "); l = "goal: " ENVIRON["V2"]
          for (i = 1; i <= n; i++) if (a[i] != "" && !seen[a[i]]++) l = l " " a[i]
          print l }' "$4" "$3"
}

run_find_goal() {
  local u="usage: run_find_goal <skill> <parent|slice> <issue>..." d dirs
  [ $# -ge 3 ] || { echo "$u" >&2; return 2; }
  dirs=$(_rr_open_runs "$1") || return 1
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    awk -v k="$2" -v want=" ${*:3} " '$1 == "goal:" && $2 == k {
        for (i = 3; i <= NF; i++) if (index(want, " " $i " ")) found = 1 }
      END { exit !found }' "$d/state.md" && { printf '%s\n' "${d##*/}"; return 0; }
    # An older driver's run has no goal: it drove its PRD. A parent goal adopts it by its issues.
    [ "$2" = parent ] && ! grep -q '^goal: ' "$d/state.md" && _rr_issues "$d/state.md" | grep -xF -f <(printf '%s\n' "${@:3}") >/dev/null \
      && { printf '%s\n' "${d##*/}"; return 0; }
  done <<<"$dirs"
  return 0
}

run_restart() {
  local f
  [ $# -eq 2 ] && [ -n "$2" ] || { echo "usage: run_restart <run> <step>" >&2; return 2; }
  f=$(_rr_file "$1") || return 1
  _rr_locked "$f" _rr_restart "$f" "$2"
}

_rr_restart() {
  local n
  n=$(grep -cxF "restart: $2" "$1")
  [ "$n" -lt "$RR_RESTARTS" ] || { echo "exhausted: $2 replaced $n of $RR_RESTARTS" >&2; return 1; }
  _rr_edit "$1" '{ print } END { print "restart: " ENVIRON["V1"] }' "$2" "" && echo "restart: $2 $((n + 1))/$RR_RESTARTS"
}

# The record's format stays here: the route asks for applied checkpoints
# (a re-route, a posted park) through this query.
run_applied() {
  local d dirs id c l all=""
  [ "${2:-}" != --all ] || all=1
  dirs=$(_rr_open_runs "${1:?usage: run_applied <skill> [--all]}" $all) || return 1
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    for id in $(sed -n 's/^applied: \([^ ]*\).*/\1/p' "$d/state.md"); do
      c="$d/${id##*/}"
      printf '%s\t%s' "$id" "$(head -n1 "$c.md" 2>/dev/null)"
      [ ! -f "$c.action" ] || while IFS= read -r l; do printf '\t%s' "$l"; done < "$c.action"
      printf '\n'
    done
  done <<<"$dirs"
}

# Pending is what counts, posted to the owner or not. The record does not hold a
# checkpoint's tier: the worker waits for its answer whoever gives it. An
# effect that was opened and never run is no decision. The mark says which it is,
# never the title, which a worker may have worded alike; only an older version's
# unmarked entry is told by its text (_rr_old_effect). Its anchor names the
# issue; without one, or when a crash left it empty, the run's issues count. An
# empty one in a run without an issue hides what is asked about, so the call fails:
# nobody may go on as if nothing were open.
run_asked() {
  local d dirs id n at a
  : "${1:?usage: run_asked <issue>...}"
  dirs=$(_rr_open_runs '[a-z-]*' all) || return 1
  while IFS= read -r d; do
    [ -n "$d" ] && [[ ${d##*/} != coordinate-* ]] || continue
    for id in $(sed -n 's/^pending: \([^ ]*\).*/\1/p' "$d/state.md"); do
      [ ! -e "$d/${id##*/}.effect" ] || continue
      [ -e "$d/${id##*/}.question" ] || ! _rr_old_effect "$d/${id##*/}.md" || continue
      a="$d/${id##*/}.anchor"
      at=$(awk '{ print $1 }' "$a" 2>/dev/null); [ -n "$at" ] || at=$(_rr_issues "$d/state.md")
      [ -n "$at" ] || [ ! -e "$a" ] || { echo "run-record: cannot tell which issue $id asks about: name it with run_issues ${d##*/} <issue>" >&2; return 1; }
      for n in $at; do [[ " $* " != *" $n "* ]] || printf '%s\t%s\n' "$id" "$n"; done
    done
  done <<<"$dirs"
}

# Whether an unmarked entry's text is exactly what an older run_effect wrote. In
# doubt it is a question, which holds a merge.
#   _rr_old_effect <file>
_rr_old_effect() {
  local q
  q=$(cat "$1" 2>/dev/null) || return 1
  [[ $q != *$'\n'* && $q != *\? && $q =~ ^effect(\ of\ [a-z-]+-[0-9]{8}T[0-9]{6}Z/C[0-9]+)?:\ ([a-z_]+)\ [^\ ] ]] \
    && [ -n "$(_rr_kind "${BASH_REMATCH[2]}")" ]
}

checkpoint_status() {
  local f
  [ $# -eq 1 ] && [ -n "$1" ] || { echo "usage: checkpoint_status <id>" >&2; return 2; }
  f=$(_rr_file "${1%/*}") || return 1
  awk -v id="$1" '$2 == id && $1 ~ /^(pending|answered|applied|parked):$/ { s = substr($1, 1, length($1) - 1) } END { if (s != "") print s }' "$f"
}

run_close() {
  local f
  f=$(_rr_file "${1:?usage: run_close <run>}") || return 1
  _rr_locked "$f" _rr_close "$f" "$1"
}

_rr_close() {
  local open id
  open=$(sed -nE 's/^(pending|answered|parked): ([^ ]*).*/open: \2/p' "$1")
  for id in $(sed -nE 's/^applied: ([^ ]*).*/\1/p' "$1"); do
    _rr_final "$1" "$id" || open+=${open:+$'\n'}"unfinalized: $id"
  done
  [ -z "$open" ] || { printf '%s\n' "$open" >&2; return 1; }
  _rr_edit "$1" '/^phase: / { $0 = "phase: done" } { print }' "" "" && echo "closed: $2"
}

checkpoint_open() {
  local f id
  f=$(_rr_file "${1:?usage: checkpoint_open <run> [<question> [<issue>]]}") || return 1
  id=$(_rr_locked "$f" _rr_open "$f" "$1" "${2:-}") || return 1
  [ -z "${3:-}" ] || _rr_anchor "$f" "$id" "$3" "${2:-}" || return 1
  printf '%s\n' "$id"
}

# The pending anchor (decision-anchor-link.md#parked-decisions) of <id> in
# <issue>'s decisions.md, above a `## Decided by coordinator` digest.
_rr_anchor() {
  local f=$1 id=$2 dir d n
  dir=$(bash "$RR_HOME/ensure-stenswf-dir.sh" "$3") || return 1
  d="$dir/decisions.md"
  [ -f "$d" ] || printf '# Decisions — #%s\n' "$3" > "$d" || return 1
  n=$(awk 'match($0, /^### (~~)?D[0-9]+/) { match($0, /D[0-9]+/); v = substr($0, RSTART + 1, RLENGTH - 1) + 0
    if (v > m) m = v } END { print m + 1 }' "$d")
  E=$(printf '### D%s — %s\n\n- **Category:** decision\n- **Source:** %s\n- **Rationale:** Open checkpoint %s.\n- **Refs:** .stenswf/_runs/%s/state.md\n- **Status:** parked' \
    "$n" "$(head -n1 <<<"$4")" "${id%-*}" "$id" "${id%/C*}") \
    awk '/^## Decided by coordinator/ && !done { print ENVIRON["E"]; print ""; done = 1 } { print }
      END { if (!done) { print ""; print ENVIRON["E"] } }' "$d" > "$d.tmp" && mv "$d.tmp" "$d" \
    && printf '%s D%s\n' "$3" "$n" > "${f%/*}/${id##*/}.anchor"
}

# <effect>, when given, marks the checkpoint as run_effect's, else it is marked as a
# question. The mark comes before the entry, and an ID that a crash left unrecorded
# loses an old one.
#   _rr_open <state-file> <run> <question> [<effect>]
_rr_open() {
  local id m is=question not=effect
  id="$2/C$(( $(grep -cE '^(pending|answered|applied|parked): ' "$1") + 1 ))"
  m="${1%/*}/${id##*/}"
  [ -z "${4:-}" ] || { is=effect; not=question; }
  rm -f "$m.$not" && : > "$m.$is" \
    && printf '%s\n' "$3" > "${1%/*}/${id##*/}.md" \
    && _rr_edit "$1" '{ print } END { print "pending: " ENVIRON["V1"] }' "$id" "" \
    && printf '%s\n' "$id"
}

checkpoint_question() {
  local id=${1:?usage: checkpoint_question <id>} f
  f=$(_rr_file "${id%/C*}") || return 1
  cat "${f%/*}/${id##*/}.md"
}

checkpoint_answer() {
  local id=${1:?usage: checkpoint_answer <id> [<answer> [<rationale> [<type> <key> [<arg>...]]]]} f a run
  f=$(_rr_file "${id%/C*}") || return 1
  local -a act=("${@:4}")
  if [ ${#act[@]} -gt 0 ]; then
    [ ${#act[@]} -ge 2 ] || { echo "run-record: an action needs a type and a key" >&2; return 2; }
    for a in "${act[@]}"; do
      case $a in *$'\n'*) echo "run-record: an action field holds a newline" >&2; return 2 ;; esac
    done
    # A comment's key names one decision: stable for retries in this run,
    # distinct from any other run's comment on the same issue.
    run=${id%/C*}
    [ "${act[0]}" != issue_comment ] || [[ ${act[1]} == "$run/"* ]] || act[1]="$run/${act[1]}"
  fi
  _rr_locked "$f" _rr_answer "$f" "$id" "${2:-}" "${3:-}" "${act[@]}"
}

_rr_answer() {
  local f=$1 id=$2 ans=$3 why=$4 act wf
  if grep -qxF "pending: $id" "$f"; then
    act="${f%/*}/${id##*/}.action"; wf="${f%/*}/${id##*/}.why"
    if [ $# -gt 4 ]; then printf '%s\n' "${@:5}" > "$act" || { rm -f "$act"; return 1; }; fi
    if [ -n "$why" ]; then printf '%s\n' "$why" > "$wf" || { rm -f "$act" "$wf"; return 1; }; fi
    _rr_edit "$f" '$0 == "pending: " ENVIRON["V1"] {
      $0 = "answered: " ENVIRON["V1"] (ENVIRON["V2"] == "" ? "" : " " ENVIRON["V2"]) } { print }' "$id" "$ans" \
      && echo "answered: $id" || { rm -f "$act" "$wf"; return 1; }
  elif awk -v id="$id" '($1 == "answered:" || $1 == "applied:" || $1 == "parked:") && $2 == id { f = 1 } END { exit !f }' "$f"; then
    echo "ignored: $id already answered" >&2; return 1
  else
    echo "ignored: $id unknown" >&2; return 1
  fi
}

checkpoint_applied() {
  local id=${1:?usage: checkpoint_applied <id> [<rationale>]} f
  f=$(_rr_file "${id%/C*}") || return 1
  _rr_locked "$f" _rr_applied "$f" "$id" "${2:-}"
}

_rr_applied() {
  if awk -v id="$2" '($1 == "answered:" || $1 == "parked:") && $2 == id { f = 1 } END { exit !f }' "$1"; then
    _rr_edit "$1" '($1 == "answered:" || $1 == "parked:") && $2 == ENVIRON["V1"] { sub(/^[a-z]+:/, "applied:") } { print }' "$2" "" \
      || return 1
  elif ! awk -v id="$2" '$1 == "applied:" && $2 == id { f = 1 } END { exit !f }' "$1"; then
    echo "ignored: $2 not answered" >&2; return 1
  fi
  _rr_resolve "$1" "$2" "${3:-$(_rr_why "$1" "$2")}" || return 1
  echo "applied: $2"
}

# The rationale recorded with <id>'s answer, if any.
_rr_why() {
  local w="${1%/*}/${2##*/}.why"
  [ ! -s "$w" ] || cat "$w"
}

# The decisions.md holding <id>'s anchor in <issue>: the live tree's, or the
# archived one's once archive-closed.sh has moved a closed issue's tree. Found
# by the checkpoint ID, which the open note or the digest line carries; exit 1,
# saying so, when no file holds it.
_rr_decisions() {
  local d
  for d in "$(_rr_root)/.stenswf/$2/decisions.md" "$(_rr_root)/.stenswf/.archive/$2"-*/decisions.md; do
    [ -f "$d" ] && grep -qF -e "Open checkpoint $1." -e "- $1 " "$d" && { printf '%s\n' "$d"; return 0; }
  done
  echo "run-record: cannot find the anchor of $1 (#$2)" >&2; return 1
}

# Is <id> finalized? True without a pending anchor, or once the digest of the
# decisions.md holding it lists it; false when that file cannot be found.
_rr_final() {
  local a="${1%/*}/${2##*/}.anchor" issue dn d
  [ -s "$a" ] || return 0
  read -r issue dn < "$a"
  d=$(_rr_decisions "$2" "$issue" 2>/dev/null) || return 1
  awk -v id="$2" '/^## Decided by coordinator/ { dig = 1 }
    dig && index($0, "- " id " ") == 1 { f = 1 } END { exit !f }' "$d"
}

# Drop the `Status: parked` line of <id>'s pending anchor, if it has one.
# Given a rationale, write it in the anchor and list the anchor once in the
# digest at the end of its decisions.md, live or archived:
#   - <id> <title> — <answer> — #<issue>/D<n>
# A later rationale rewrites that one digest line in place, so its label follows,
# but only when it rewrote the active anchor's rationale. A superseded anchor
# (`### ~~D<n>~~`) keeps its old line.
# An owner's answer is labelled from the rationale's prefix: `<answer> (owner)`,
# or `<answer> (owner delegated)` for `Human (via coordinator): delegated to`.
# Exit 1 when the anchor cannot be found, so the run stays unfinalized.
_rr_resolve() {
  local a="${1%/*}/${2##*/}.anchor" issue dn d ans
  [ -s "$a" ] || return 0
  read -r issue dn < "$a"
  d=$(_rr_decisions "$2" "$issue") || return 1
  ans=$(awk -v id="$2" '$1 == "applied:" && $2 == id { sub(/^applied: [^ ]+ ?/, ""); print }' "$1")
  case $3 in
    "Human (via coordinator): delegated to"*) ans="$ans (owner delegated)" ;;
    "Human (via coordinator):"*) ans="$ans (owner)" ;;
  esac
  H="### $dn " W=${3//$'\n'/ } ID=$2 A=$ans REF="#$issue/$dn" awk '
    /^#/ { e = index($0, ENVIRON["H"]) == 1
           if (e) { t = substr($0, length(ENVIRON["H"]) + 1); t = substr(t, index(t, " ") + 1) } }
    e && /^- \*\*Status:\*\* parked/ { next }
    e && ENVIRON["W"] != "" && /^- \*\*Rationale:\*\* / { $0 = "- **Rationale:** " ENVIRON["W"]; rw = 1 }
    /^## Decided by coordinator/ { dig = 1 }
    dig && index($0, "- " ENVIRON["ID"] " ") == 1 && !listed {
      listed = 1; if (rw) $0 = line() }
    { print }
    END { if (ENVIRON["W"] == "" || listed) exit
          if (!dig) { print ""; print "## Decided by coordinator"; print "" }
          print line() }
    function line() { return "- " ENVIRON["ID"] " " t " — " ENVIRON["A"] " — " ENVIRON["REF"] }' "$d" > "$d.tmp" && mv "$d.tmp" "$d"
}

checkpoint_unapplied() {
  local f
  f=$(_rr_file "${1:?usage: checkpoint_unapplied <run>}") || return 1
  sed -n 's/^answered: //p' "$f"
}

# --- replay policy ------------------------------------------------------------
# _rr_kind <type>: idempotent | verifiable, or nothing for an unregistered type.
_rr_kind() {
  case $1 in
    push|pr_region|prd_pr_close|publish_pr|publish_issue) echo idempotent ;;
    pr_open|issue_create|issue_comment|issue_close) echo verifiable ;;
  esac
}

# _rr_present <type> <key> <arg>...: 0 the effect exists (printed), 1 it is
# missing, 2 the check could not read the existing state.
_rr_present() {
  local out
  case $1 in
    pr_open) out=$(_rr_forge pr_list all "$2") && out=$(jq -r '.[0].url // empty' <<<"$out") || return 2 ;;
    issue_create)
      out=$(_rr_forge issue_list all 200) && out=$(_rr_marked_url "$2" "$out") || return 2 ;;
    issue_comment)
      out=$(_rr_forge comments issue "$3") && out=$(_rr_marked_url "$2" "$out") || return 2 ;;
    issue_close) out=$(_rr_forge issue_json "$2") && out=$(jq -r 'select(.state == "closed") | .url' <<<"$out") || return 2 ;;
  esac
  [ -n "$out" ] && printf '%s\n' "$out"
}

_rr_forge() { bash "$RR_HOME/forge.sh" "$@"; }

# The URLs in <json-list> whose body carries <key>'s hidden marker.
_rr_marked_url() { jq -r --arg m "<!-- stenswf:action:$1 -->" '.[] | select(.body | contains($m)) | .url' <<<"$2"; }

# _rr_do <type> <key> <arg>...: perform the action.
_rr_do() {
  local t=$1 k=$2 b; shift 2
  case $t in
    push) git push -u origin "$k" >&2 ;;
    pr_region) bash "$RR_HOME/../skills/visual-pr/scripts/pr-body.sh" pr "$k" "$@" ;;
    prd_pr_close) ( . "$RR_HOME/pr-threads.sh" && prd_pr_close "$k" "$@" ) ;;
    publish_pr) bash "$RR_HOME/publish-decisions.sh" pr "$k" "$1" ;;
    publish_issue) bash "$RR_HOME/publish-decisions.sh" issue "$k" ;;
    pr_open) _rr_forge pr_create "$k" "$1" "$2" "$3" ;;
    issue_create) _rr_marked "$k" "$2" _rr_forge issue_create "$1" ;;
    issue_comment) _rr_marked "$k" "$2" _rr_forge comment issue "$1" ;;
    issue_close) _rr_forge issue_close "$k" "$1" ;;
  esac
}

# _rr_marked <key> <body-file> <command>...: run the command on a copy of the
# body that ends with the key's hidden marker, which the check finds.
_rr_marked() {
  local k=$1 body=$2 b rc; shift 2
  b=$(mktemp) || return 1
  { cat "$body" && printf '\n<!-- stenswf:action:%s -->\n' "$k"; } > "$b" && "$@" "$b"; rc=$?
  rm -f "$b"; return "$rc"
}

# Run <id>'s recorded action through its handler, then mark it applied. The
# handler's output (a new URL) goes to stdout; the status line to stderr:
# `present: <id>` when a verifiable effect already exists, else `<verb>: <id>`
# after acting (`acted`, or `replayed` in recovery). Exit 2 without a recorded
# action, 3 for an unregistered type.
checkpoint_act() { _rr_act "${1:?usage: checkpoint_act <id>}" acted; }

_rr_act() {
  local id=$1 verb=$2 f act kind rc
  f=$(_rr_file "${id%/C*}") || return 1
  act="${f%/*}/${id##*/}.action"
  [ -s "$act" ] || { echo "run-record: $id has no recorded action" >&2; return 2; }
  local -a a; mapfile -t a < "$act"
  kind=$(_rr_kind "${a[0]}")
  [ -n "$kind" ] || { echo "refused: $id ${a[0]} has no handler; act by hand, then checkpoint_applied" >&2; return 3; }
  if [ "$kind" = verifiable ]; then
    _rr_present "${a[@]}"; rc=$?
    [ "$rc" -ne 2 ] || { echo "run-record: $id cannot check ${a[0]} ${a[1]}; not acting" >&2; return 1; }
  else rc=1; fi
  if [ "$rc" -eq 0 ]; then echo "present: $id" >&2
  else _rr_do "${a[@]}" || return 1; echo "$verb: $id" >&2; fi
  checkpoint_applied "$id" >/dev/null
}

checkpoint_replay() {
  local run=${1:?usage: checkpoint_replay <run>} f id ans act rc=0 t
  f=$(_rr_file "$run") || return 1
  while read -r id ans; do
    act="${f%/*}/${id##*/}.action"
    if [ ! -s "$act" ]; then printf 'redo: %s%s\n' "$id" "${ans:+ $ans}"; continue; fi
    t=$(head -n1 "$act")
    if [ -z "$(_rr_kind "$t")" ]; then
      _rr_locked "$f" _rr_edit "$f" '$1 == "answered:" && $2 == ENVIRON["V1"] { sub(/^answered:/, "parked:") } { print }' "$id" "" \
        || return 1
      printf 'parked: %s %s — not replayed; reconcile by hand, then checkpoint_applied\n' \
        "$id" "$(head -n2 "$act" | paste -sd' ' -)" >&2
      [ "$rc" -ne 0 ] || rc=3
      continue
    fi
    _rr_act "$id" replayed || rc=1
  done < <(checkpoint_unapplied "$run")
  while read -r id ans; do
    _rr_final "$f" "$id" && continue
    if [ -n "$(_rr_why "$f" "$id")" ]; then
      _rr_locked "$f" _rr_resolve "$f" "$id" "$(_rr_why "$f" "$id")" || rc=1
    else
      printf 'finalize: %s%s\n' "$id" "${ans:+ $ans}"
    fi
  done < <(sed -n 's/^applied: //p' "$f")
  return "$rc"
}

run_effect() {
  local f run=${1:?usage: run_effect <run>|<id>|- <type> <key> [<arg>...]} id what=effect; shift
  [ $# -ge 2 ] || { echo "usage: run_effect <run>|<id>|- <type> <key> [<arg>...]" >&2; return 2; }
  # Every effect writes to Git or GitHub: refuse inside the plugin or outside a repo first.
  _rr_root >/dev/null || return 1
  [ -n "$(_rr_kind "$1")" ] || { echo "refused: $1 has no handler; act by hand" >&2; return 3; }
  if [ "$run" = - ]; then _rr_do "$@"; return; fi
  case $run in */C[0-9]*) what="effect of $run"; run=${run%/C*} ;; esac
  f=$(_rr_file "$run") && id=$(_rr_locked "$f" _rr_open "$f" "$run" "$what: $*" effect) || return 1
  checkpoint_answer "$id" effect "" "$@" >/dev/null && checkpoint_act "$id"
}

# Print the record's <key> line, or set it (`-` clears it).
_rr_kv() {
  local key=$1 f
  f=$(_rr_file "$2") || return 1
  if [ $# -eq 2 ]; then sed -n "s/^$key: //p" "$f"; return; fi
  _rr_locked "$f" _rr_edit "$f" '$0 !~ "^" ENVIRON["V2"] ": " { print }
    END { if (ENVIRON["V1"] != "-") print ENVIRON["V2"] ": " ENVIRON["V1"] }' "$3" "$key"
}

run_dispatch() { _rr_kv dispatch "${1:?usage: run_dispatch <run> [<dir>|-]}" "${@:2}"; }
run_read_sha() { _rr_kv read_sha "${1:?usage: run_read_sha <run> [<sha>]}" "${@:2}"; }

# A spent budget only an envelope can tell about a PR at one head
# (LOOP_CAPPED, CI_BLOCKER), kept for one driver invocation. Verification
# evidence is not kept here (final_checks_save, pr-threads.sh).
run_settled() {
  local f u="usage: run_settled <run> [<pr-url> <sha> <kind> [— <reason>]|-]"
  f=$(_rr_file "${1:?$u}") || return 1
  case $# in
    1) sed -n 's/^settled: //p' "$f" ;;
    2) [ "$2" = - ] || { echo "$u" >&2; return 2; }
       _rr_locked "$f" _rr_edit "$f" '!/^settled: / { print }' "" "" ;;
    3) echo "$u" >&2; return 2 ;;
    *) _rr_locked "$f" _rr_edit "$f" 'index($0, "settled: " ENVIRON["V2"] " ") != 1 { print }
         END { print "settled: " ENVIRON["V1"] }' "${*:2}" "$2" ;;
  esac
}

# The evidence lines the run's workers printed, so the worker that ends the
# run can repeat them all in the one output `route_next` checks
# (coordination.md#next_step). A resumed worker may print a line again, or
# an updated one: the latest line per prefix (up to the first `:`) is kept,
# in the place of the first.
run_evidence() {
  local f u="usage: run_evidence <run>|- [<line>]"
  [ $# -ge 1 ] && [ $# -le 2 ] && [ -n "$1" ] || { echo "$u" >&2; return 2; }
  case ${2:-} in
    *$'\n'*) echo "run-record: an evidence line holds a newline" >&2; return 2 ;;
    ''|*:*) ;;
    *) echo "run-record: an evidence line starts with its prefix and a colon" >&2; return 2 ;;
  esac
  [ "$1" != - ] || return 0
  f=$(_rr_file "$1") || return 1
  if [ $# -eq 1 ]; then sed -n 's/^evidence: //p' "$f"; return; fi
  [ -n "$2" ] || { echo "$u" >&2; return 2; }
  _rr_locked "$f" _rr_edit "$f" 'index($0, "evidence: " ENVIRON["V2"]) != 1 { print; next }
    !seen { print "evidence: " ENVIRON["V1"]; seen = 1 }
    END { if (!seen) print "evidence: " ENVIRON["V1"] }' "$2" "${2%%:*}:"
}

# What a later brief needs, so that a fresh driver session loses nothing
# (context-hygiene.md#6-the-coordinator).
run_note() {
  local f u="usage: run_note <run> [<key>: <text>]"
  [ $# -ge 1 ] && [ $# -le 2 ] && [ -n "$1" ] || { echo "$u" >&2; return 2; }
  case ${2:-} in *$'\n'*) echo "run-record: a note holds a newline; record one line per note" >&2; return 2 ;; esac
  f=$(_rr_file "$1") || return 1
  if [ $# -eq 1 ]; then sed -n 's/^note: //p' "$f"; return; fi
  [[ $2 == ?*": "* ]] || { echo "$u" >&2; return 2; }
  _rr_locked "$f" _rr_edit "$f" 'index($0, "note: " ENVIRON["V2"]) != 1 { print }
    END { print "note: " ENVIRON["V1"] }' "$2" "${2%%: *}: "
}

# One envelope file per worker (coordination.md#final-output).
run_envelope() {
  local f e u="usage: run_envelope <run> <skill> <issue>"
  f=$(_rr_file "${1:?$u}") || return 1
  e="${f%/*}/envelope-${2:?$u}-${3:?$u}.txt"
  rm -f "$e" "$e.tmp" "$e.routed" && echo "Envelope: $e"
}

run_envelope_pair() {
  local f e l u="usage: run_envelope_pair <run> <issue>"
  f=$(_rr_file "${1:?$u}") || return 1
  f="${f%/*}/envelope-" e="${f}review-loop+apply-loop-${2:?$u}.txt"
  rm -f "$e" || return 1
  for l in apply-loop review-loop; do [ -e "$f$l-$2.txt" ] || { echo "MISSING: $l"; return 1; }; done
  { cat "${f}apply-loop-$2.txt" && echo && cat "${f}review-loop-$2.txt"; } > "$e.tmp" && mv "$e.tmp" "$e" && echo "$e"
}

run_unrouted() {
  local f e n
  f=$(_rr_file "${1:?usage: run_unrouted <run>}") || return 1
  for e in "${f%/*}"/envelope-*.txt; do
    case $e in */envelope-apply-loop-*|*/envelope-review-loop-*) continue ;; esac   # routed joined
    [ -e "$e" ] && [ ! -e "$e.routed" ] || continue
    [[ $(grep '[^[:space:]]' "$e" | tail -n1) == @(ROUTE_HEAVY|BLOCKED):* ]] || continue
    n=${e##*/envelope-} n=${n%.txt}
    echo "UNROUTED: ${n##*-} $e ${n%-*}"
  done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    run_start|run_phase|run_issues|run_find|run_goal|run_find_goal|run_applied|run_asked|run_restart|run_close|checkpoint_open|checkpoint_question|checkpoint_status|checkpoint_answer|checkpoint_act|checkpoint_applied|checkpoint_unapplied|checkpoint_replay|run_effect|run_dispatch|run_read_sha|run_settled|run_evidence|run_note|run_envelope|run_envelope_pair|run_unrouted) "$@" ;;
    *) echo "usage: run-record.sh run_start|run_phase|run_issues|run_find|run_goal|run_find_goal|run_applied|run_asked|run_restart|run_close|checkpoint_open|checkpoint_question|checkpoint_status|checkpoint_answer|checkpoint_act|checkpoint_applied|checkpoint_unapplied|checkpoint_replay|run_effect|run_dispatch|run_read_sha|run_settled|run_evidence|run_note|run_envelope|run_envelope_pair|run_unrouted <args>" >&2; exit 2 ;;
  esac
fi
