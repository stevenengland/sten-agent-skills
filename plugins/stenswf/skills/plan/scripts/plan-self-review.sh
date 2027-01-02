#!/usr/bin/env bash
# plan, plan-light — self-review validation for .stenswf/$1/ tree.
# Exits non-zero if any structural check fails.
# Usage: plan-self-review.sh <issue-number> [light]

set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/../../../scripts/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
ARG="${1:-}"
if [ -z "$ARG" ]; then
  echo "usage: plan-self-review.sh <issue-number> [light]" >&2
  exit 2
fi

D=".stenswf/$ARG"
FAIL=0
fail() { echo "FAIL: $*" >&2; FAIL=1; }
short() { [ "$(grep -c '' "$1")" -le 200 ]; }

if [ "${2:-}" = light ]; then
  FILES="plan-light.md plan-light.json lite-notes.md" F=plan-light.md
  P=$(sed -n 's/^[-* ]*\(Prototype:\)/\1/p' "$D/$F" 2>/dev/null) || true
else
  FILES="manifest.json concept.md stable-prefix.md conventions.md decisions.md
    house-rules.md design-summary.md acceptance-criteria.md file-structure.md review-step.md"
  F=design-summary.md
  P=$(grep -v '^[[:space:]]*$' "$D/$F" 2>/dev/null | tail -n 1)
  P=${P:-none}
  ls "$D/tasks"/T*.md >/dev/null 2>&1 || fail "no task fragments"
fi

# 1. Required files exist and non-empty.
for f in $FILES; do [ -s "$D/$f" ] || fail "$f missing or empty"; done

if [ "$F" = plan-light.md ]; then
  # What ship-light reads; without the signature it ignores the plan.
  jq -e '(.source_signature | strings | test("^[0-9a-f]{64}$")) and (.behavior_change_acs | type == "array" and all(.[]; type == "string" and test("^AC[1-9][0-9]*$")))' \
    "$D/plan-light.json" >/dev/null 2>&1 || fail "plan-light.json has no valid source_signature or behavior_change_acs"
else
  # 2. manifest.json parses and every listed task file exists.
  if [ -s "$D/manifest.json" ]; then
    if ! jq -e . "$D/manifest.json" >/dev/null 2>&1; then
      fail "manifest.json does not parse"
    else
      # Count missing task files via a temp marker (subshell can't mutate FAIL).
      MISS=$(jq -r '.tasks[].file' "$D/manifest.json" | while read -r f; do
        [ -s "$D/$f" ] || printf 'x'
      done)
      [ -z "$MISS" ] || fail "manifest-listed task file(s) missing: ${#MISS} entries"

      # 2a. TDD-as-lens: every task must carry a boolean `behavior_change`
      # and an `acs[]` array (each AC: id + boolean + text). Per-task
      # `behavior_change` must be `any(acs.behavior_change)`.
      BAD_TASK=$(jq -r '
        .tasks[] | select(
          (.behavior_change | type) != "boolean"
          or (.acs | type)          != "array"
          or any(.acs[]?;
               (.id            | type) != "string"
            or (.behavior_change| type) != "boolean"
            or (.text          | type) != "string")
        ) | .id' "$D/manifest.json")
      [ -z "$BAD_TASK" ] || fail "tasks missing/invalid behavior_change|acs[]: $BAD_TASK"

      BAD_AGG=$(jq -r '
        .tasks[]
        | select((.acs | length) > 0)
        | select(.behavior_change != ([.acs[].behavior_change] | any))
        | .id' "$D/manifest.json")
      [ -z "$BAD_AGG" ] || fail "tasks where behavior_change != any(acs.behavior_change): $BAD_AGG"
    fi
  fi

  # 3. Every <task> opening tag has id, name, commit attributes, and no task
  # file is over 200 lines.
  DONE=$(jq -r '.tasks[] | select(.status == "done") | .file' "$D/manifest.json" 2>/dev/null) || true
  for f in "$D"/tasks/T*.md; do
    [ -s "$f" ] || continue
    if ! head -1 "$f" | grep -qE '<task id="T[0-9]+" name="[^"]+" commit="[^"]+">'; then
      fail "malformed opening tag in $f"
    fi
    # A resume leaves the files of done tasks in place.
    short "$f" || grep -qxF "${f#"$D/"}" <<<"$DONE" \
      || fail "${f#"$D/"} is over 200 lines: split the task, and pre-write no implementation"
  done

  # 4. Task IDs unique across fragments.
  DUPES=$(grep -ohE 'id="T[0-9]+"' "$D"/tasks/*.md 2>/dev/null | sort | uniq -d || true)
  [ -z "$DUPES" ] || fail "duplicate task IDs: $DUPES"

  # 5. AC mapping (plan-task-template.md): each AC of acceptance-criteria.md
  # (positional IDs AC1..ACn) sits on exactly one task, each task's
  # `Done when: (ACn)` lines name exactly the ACs it covers, and the last task
  # is the documentation task with no AC.
  if [ -s "$D/acceptance-criteria.md" ] && jq -e . "$D/manifest.json" >/dev/null 2>&1; then
    AC_COUNT=$(grep -cE '^[-*] ' "$D/acceptance-criteria.md" || true)
    MAPPED=$(jq -r '.tasks[].acs[]?.id' "$D/manifest.json" | sort)
    UNMAPPED=$(for i in $(seq 1 "$AC_COUNT"); do
      grep -qx "AC$i" <<<"$MAPPED" || printf 'AC%s ' "$i"
    done)
    [ -z "$UNMAPPED" ] || fail "AC on no task: $UNMAPPED"
    SHARED=$(uniq -d <<<"$MAPPED" | paste -sd' ' -)
    [ -z "$SHARED" ] || fail "AC on more than one task: $SHARED"
    jq -e '.tasks[-1].acs == []' "$D/manifest.json" >/dev/null \
      || fail "last task is not the documentation task (its acs must be [])"
    # Implementation tasks: the sorted `Done when: (ACn)` IDs must equal the
    # sorted manifest IDs, duplicates included. The documentation task (no
    # AC) carries an unnumbered `Done when` line instead.
    MISMATCH=$(jq -r '.tasks[] | select(.acs != []) | "\(.id) \(.file) \([.acs[].id] | sort | join(" "))"' \
        "$D/manifest.json" |
      while read -r id file want; do
        got=$(sed -nE 's/^\*\*Done when:\*\* \((AC[0-9]+)\).*/\1/p' "$D/$file" 2>/dev/null | sort | paste -sd' ' -)
        [ "$got" = "$want" ] || printf '%s ' "$id"
      done)
    [ -z "$MISMATCH" ] || fail "Done-when ACs do not match the manifest: $MISMATCH"
    NODOC=$(jq -r '.tasks[-1] | select(.acs == []) | "\(.id) \(.file)"' "$D/manifest.json" |
      while read -r id file; do
        grep -qE '^\*\*Done when:\*\* [^(]' "$D/$file" 2>/dev/null || printf '%s ' "$id"
      done)
    [ -z "$NODOC" ] || fail "documentation task has no unnumbered Done-when line: $NODOC"
  fi
fi

# 6. Seam prototype and plan-time lint conflicts (#140; lint-escape "Plan
# time"). design-summary.md's last line states the prototype outcome;
# plan-light.md has the line only when one was considered. Each conflict record
# a decision names holds one conflict and shows three failed checked attempts
# or a structural reason with its tool constraint.
if [ -n "$P" ]; then
  SEAM='[^ ,;]+( -> [^ ,;]+)*'
  RESULT='; ([0-9]+ [a-z]+ )?(pass|fail) [A-Za-z./][^ ;]*'
  if grep -qvE "^Prototype: (run \($SEAM(, $SEAM)*($RESULT)+\)|(not needed|not run) \(.+\))\$" <<<"$P" \
    || grep -qiE "^Prototype: run .*; ([0-9]+ [a-z]+ )?(pass|fail) ([^ ;]*/)?([a-z-]*tests?|jest|mocha|rspec|phpunit)(@[^ ;)]*)?[;)]" <<<"$P"; then
    fail "$F: the Prototype: line must be 'run (<seam>[, <seam>]; pass|fail <one-word checker>[; ...])', 'not needed (<reason>)' or 'not run (<reason>)'; run no tests on the prototype"
  fi
fi
# The throwaway copy is not saved (#164). A patch is found by its name, or by
# its content: diff hunks make up most of the file. A script that feeds a patch
# to a tool, known by its shebang or heredoc, is a probe.
if [ -d "$D/evidence" ]; then
  while IFS= read -r f; do
    short "$f" || fail "${f#"$D/"} is over 200 lines: keep only the output that proves the claim, and no implementation"
    if ! grep -qiE '\.(patch|diff)(\.[a-z0-9]+)?$' <<<"$f"; then
      awk '{ sub(/\r$/, "") }
        /^[[:space:]]*$/ { next }
        { n++ }
        !d && (/^#!/ || /<</) { script = 1 }
        /^diff --git / || /^--- / { inside = 1; d++; next }
        inside && /^@@ -[0-9,]+ \+[0-9,]+ @@/ { hunk = 1; d++; next }
        inside && /^([-+ \\]|index |new file |deleted file |old mode |new mode |similarity |rename )/ { d++; next }
        { inside = 0 }
        END { exit !(hunk && !script && 2 * d > n) }' "$f" || continue
    fi
    fail "${f#"$D/"} is a patch: do not save the prototype or an implementation; delete it, and keep a claim's proof as a small probe script plus its output"
  done < <(find "$D/evidence" -type f | sort)
fi
for r in $(grep -ohE 'evidence/lint-[A-Za-z0-9._-]+\.txt' "$D/decisions.md" 2>/dev/null | sort -u); do
  f="$D/$r"
  [ "$(grep -c '^LINT_CONFLICT |' "$f" 2>/dev/null)" = 1 ] || { fail "$r is missing or does not hold exactly one conflict"; continue; }
  grep -qE '^structural: .+ \| tool constraint: .*[^ ]' "$f" && continue
  A=$(grep -E '^LINT_ATTEMPT [123]/3 \|.*\| check: fail$' "$f") || true
  # Three distinct ordinals and three distinct design changes.
  [ "$(printf '%s\n' "$A" | cut -c14-16 | sort -u | wc -l)" -eq 3 ] \
    && [ "$(printf '%s\n' "$A" | sed -E 's/^LINT_ATTEMPT [123]\/3 \| (.*) \| check: fail$/\1/' | sort -u | wc -l)" -eq 3 ] \
    || fail "$r shows neither three failed checked attempts nor a structural reason with its tool constraint"
done

if [ "$FAIL" -eq 0 ]; then
  echo "plan self-review: OK"
else
  exit 1
fi
