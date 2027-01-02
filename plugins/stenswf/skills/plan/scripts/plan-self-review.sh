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
# time"). design-summary.md's last line states the prototype outcome. Each conflict record
# a decision names holds one conflict and shows three failed checked attempts
# or a structural reason with its tool constraint.
if [ -s "$D/design-summary.md" ]; then
  grep -v '^[[:space:]]*$' "$D/design-summary.md" | tail -n 1 \
    | grep -qE '^Prototype: (run|not needed|not run) \(.+\)$' \
    || fail "design-summary.md has no Prototype: line (run|not needed|not run (<reason>))"
  # The prototype is a stub (#164): checker results are its outcome, test
  # results mean the slice was built. Read the line clause by clause, and skip
  # a clause that names a checker. This is a wording check: it misses an odd
  # phrasing rather than refuse an honest plan.
  grep -v '^[[:space:]]*$' "$D/design-summary.md" | tail -n 1 | grep '^Prototype:' \
    | tr '[:upper:]' '[:lower:]' | sed -E 's/tests, ([0-9])/tests \1/g; s/ and /;/g' | tr ';,()' '\n\n\n\n' \
    | grep -vE 'mypy|pyright|ruff|lint|flake8|tsc|clippy|shellcheck|typ(e|ing)|check' \
    | grep -qE -e '(^|[^0-9.])[0-9]+ passed' -e 'tests [0-9]+ fail' -e 'pass:? [0-9]+ fail:? [0-9]+' \
      -e '(tests|suite) ((is|are|all|now|still) )*(green|ok|pass(ed|es|ing)?)( (in|on|with) .*)?[. ]*$' \
      -e '(pass(ed|es)?|ran) (all )?(the )?[0-9]+ ([a-z-]+ )?tests' \
    && fail "Prototype: line reports test results: the prototype is a stub that only the repo's lint and type checks run on; build no slice and run no tests of it, and report the seams and the checker results instead"
fi
# The throwaway copy is not saved (#164). A patch is found by its name, or by
# its content: diff hunks make up most of the file and it starts or ends with
# them. A probe script that embeds a patch has lines of its own on both sides.
if [ -d "$D/evidence" ]; then
  while IFS= read -r f; do
    if ! grep -qiE '\.(patch|diff)(\.[a-z0-9]+)?$' <<<"$f"; then
      awk '{ sub(/\r$/, "") }
        /^[[:space:]]*$/ { next }
        sig && /^[0-9]+\.[0-9]/ { next }   # the git version that ends a format-patch file
        { n++; in_diff = 0; sig = /^-- ?$/ }
        /^diff --git / || /^--- / { inside = 1; in_diff = 1 }
        inside && /^@@ -[0-9,]+ \+[0-9,]+ @@/ { hunk = 1; in_diff = 1 }
        inside && /^([-+ \\]|index |new file |deleted file |old mode |new mode |similarity |rename )/ { in_diff = 1 }
        { inside = in_diff; d += in_diff; if (n == 1) starts = in_diff }
        END { exit !(hunk && 2 * d > n && (starts || in_diff)) }' "$f" || continue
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
