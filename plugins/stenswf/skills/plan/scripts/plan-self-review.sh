#!/usr/bin/env bash
# plan — self-review validation for .stenswf/$1/ tree.
# Exits non-zero if any structural check fails.
# Usage: plan-self-review.sh <issue-number>

set -eu

. "$(dirname -- "${BASH_SOURCE[0]}")/../../../scripts/repo-root.sh" && cd "$STENSWF_TOP" || exit 1
ARG="${1:-}"
if [ -z "$ARG" ]; then
  echo "usage: plan-self-review.sh <issue-number>" >&2
  exit 2
fi

D=".stenswf/$ARG"
FAIL=0
fail() { echo "FAIL: $*" >&2; FAIL=1; }

# 1. Required files exist and non-empty.
for f in manifest.json concept.md stable-prefix.md conventions.md decisions.md \
         house-rules.md design-summary.md acceptance-criteria.md \
         file-structure.md review-step.md; do
  [ -s "$D/$f" ] || fail "$f missing or empty"
done
[ -d "$D/tasks" ] || fail "tasks/ dir missing"
ls "$D/tasks"/T*.md >/dev/null 2>&1 || fail "no task fragments"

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

# 3. Every <task> opening tag has id, name, commit attributes.
for f in "$D"/tasks/T*.md; do
  [ -s "$f" ] || continue
  if ! head -1 "$f" | grep -qE '<task id="T[0-9]+" name="[^"]+" commit="[^"]+">'; then
    fail "malformed opening tag in $f"
  fi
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

# 6. Seam prototype and plan-time lint conflicts (#140; lint-escape "Plan
# time"). design-summary.md states the prototype outcome. Every active
# decision whose Refs: name an evidence/lint-*.txt record needs that record,
# holding one conflict. A `Source: lint-escape` decision (a suppression,
# config exception or LINT_BLOCKER) must name one, and it must show three
# failed checked attempts or a structural reason with a tool constraint.
if [ -s "$D/design-summary.md" ]; then
  grep -qE '^Prototype: (run|not needed|not run) \(.+\)$' "$D/design-summary.md" \
    || fail "design-summary.md has no Prototype: line (run|not needed|not run (<reason>))"
fi
if [ -s "$D/decisions.md" ]; then
  while IFS=$'\t' read -r id src refs; do
    recs=$(grep -oE 'evidence/lint-[A-Za-z0-9._-]+\.txt' <<<"$refs" || true)
    if [ "$src" = "lint-escape" ] && [ -z "$recs" ]; then
      fail "$id (Source: lint-escape) names no evidence/lint-<conflict>.txt record in Refs:"
    fi
    for r in $recs; do
      f="$D/$r"
      if [ ! -s "$f" ]; then fail "$id names a missing conflict record: $r"; continue; fi
      N=$(grep -c '^LINT_CONFLICT |' "$f" || true)
      [ "$N" -eq 1 ] || { fail "$r must hold exactly one LINT_CONFLICT line (has $N): write one record per conflict"; continue; }
      [ "$src" = "lint-escape" ] || continue
      grep -qE '^structural: .+ \| tool constraint: .*[^ ]' "$f" && continue
      FAILED=$(grep -oE '^LINT_ATTEMPT [123]/3 \| .* \| check: fail$' "$f" | cut -c14-16 | sort -u | wc -l)
      [ "$FAILED" -eq 3 ] \
        || fail "$id escalates without three failed checked attempts or a structural: ... | tool constraint: line: $r"
    done
  done < <(awk '
    function emit() { if (id != "") printf "%s\t%s\t%s\n", id, src, refs }
    /^### / { emit(); id = ""; src = ""; refs = ""
              if (match($0, /^### D[0-9]+ /)) id = substr($0, 5, RLENGTH - 5); next }
    /^- \*\*Source:\*\*/ { src = $0; sub(/^- \*\*Source:\*\* */, "", src); sub(/ +$/, "", src); next }
    /^- \*\*Refs:\*\*/   { refs = $0; sub(/^- \*\*Refs:\*\* */, "", refs); next }
    END { emit() }' "$D/decisions.md")
fi

if [ "$FAIL" -eq 0 ]; then
  echo "plan self-review: OK"
else
  exit 1
fi
