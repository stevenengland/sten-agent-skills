#!/usr/bin/env bash
# Restart scenarios for apply-loop (#94, #95), with real git and a local
# bare remote. The suite runs the skill's own commands, read from its fenced
# blocks: the step-2 fix commit, the end-of-pass decision commit and push,
# and the reference's trailer lookup. Rewording a block changes what runs.
#
#   1. Stopped after its last fix commit, before the push: the next pass
#      finds the commit by its trailer and publishes it before any reply,
#      though it makes no commit of its own.
#   2. Stopped with a staged failing test beside a human's staged edit: the
#      resumed fix, a later fix and a decision commit all leave the human's
#      edit staged and out of every commit.
#   3. A fix that renames a file commits the deletion with the addition.
#   4. A leftover for no eligible thread stays in place, uncommitted and
#      reported, while another thread's fix is committed and pushed.
#
# Run:  bash plugins/stenswf/tests/apply-loop-restart.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
SKILL="$ROOT/skills/apply-loop/SKILL.md"
LOOP="$ROOT/references/pr-conversation-loop.md"

assert_ne() { [ "$2" != "$3" ] && ok "$1" || { fail "$1"; printf '    both were: %s\n' "$2"; }; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# The first ```bash block (indented or not) after the first line matching
# the regex $1 in file $2, without its fences and indent.
block() { awk -v h="$1" '!s && $0 ~ h { s = 1; next }
  s && !on && $0 ~ /^ *```bash$/ { on = 1; match($0, /^ */); ind = RLENGTH; next }
  on && $0 ~ /^ *```$/ { exit }
  on { print substr($0, ind + 1) }' "$2"; }

# The decision trailer comes from a stub: this suite pins git, not anchors.
FIX=$(given "$(block 'Commit by path' "$SKILL")" ISSUE \
  | sed -e 's#bash "{plugin}/scripts/publish-decisions\.sh" trailer "\$ISSUE"#printf ""#' \
        -e 's#<fix paths that exist>#${ADD_PATHS:-$FIX_PATHS}#' -e 's#<fix paths>#$FIX_PATHS#g' -e 's#"<thread-id>"#"$NODE"#' \
        -e 's#<type>(<scope>): <imperative summary>#fix: resolve $NODE#')
END=$(given "$(block '^### End of pass' "$SKILL")" ISSUE \
  | sed 's#bash "{plugin}/scripts/publish-decisions\.sh" trailer "\$ISSUE"#printf "%s" "$DECISIONS"#')
LOOKUP=$(block '^[*][*]Commits from the stopped run' "$LOOP" | sed 's#<thread-id>#$NODE#')
[ -n "$FIX" ] && [ -n "$END" ] && [ -n "$LOOKUP" ] \
  && ok "the fix commit, end-of-pass and lookup blocks are found" \
  || fail "the fix commit, end-of-pass and lookup blocks are found"

# run <script> [VAR=value ...] — one step, in the clone, as its own shell,
# stopping at the first failing command as an agent would.
run() { local s="$1"; shift; (cd "$WORK/me" && env ISSUE=7 "$@" bash -ec "$s"); }
remote_head() { git -C "$WORK/origin.git" rev-parse pr; }

setup() {
  rm -rf "$WORK/origin.git" "$WORK/me"
  git init -q --bare "$WORK/origin.git"
  git clone -q "$WORK/origin.git" "$WORK/me" 2>/dev/null
  (cd "$WORK/me" && git config user.email t@t && git config user.name t \
    && git checkout -q -b pr && printf 'base\n' > src.sh && printf 'h\n' > human.txt \
    && git add . && git commit -q -m base && git push -q -u origin pr 2>/dev/null)
}

# --- 1. Stopped after the last fix commit, before the push ------------------
setup
printf 'fixed\n' > "$WORK/me/src.sh"
run "$FIX" FIX_PATHS=src.sh NODE=PRRT_1 >/dev/null 2>&1
F=$(git -C "$WORK/me" rev-parse HEAD)
assert_ne "the stopped run left its fix unpushed" "$(remote_head)" "$F"

# The restart: the pass finds the fix by its trailer and makes no commit.
assert_eq "the trailer lookup finds the stopped run's fix, and prints it" "$(run "$LOOKUP" NODE=PRRT_1)" "SHA=$F"
assert_eq "a miss prints an empty SHA and still succeeds" "$(run "$LOOKUP; echo \"rc=\$?\"" NODE=PRRT_9)" $'SHA=\nrc=0'
run "$END" DECISIONS= >/dev/null 2>&1
assert_eq "End of pass publishes it before any reply, with no new commit" "$(remote_head)" "$F"

# --- 2. A staged failing test beside a human's staged edit ------------------
setup
(cd "$WORK/me" && printf 'test\n' > fix_test.sh && git add fix_test.sh \
  && printf 'human edit\n' >> human.txt && git add human.txt)
BASE=$(git -C "$WORK/me" rev-parse HEAD)
printf 'fixed\n' > "$WORK/me/src.sh"
run "$FIX" FIX_PATHS="fix_test.sh src.sh" NODE=PRRT_1 >/dev/null 2>&1
printf 'other\n' > "$WORK/me/other.sh"
run "$FIX" FIX_PATHS=other.sh NODE=PRRT_2 >/dev/null 2>&1
run "$END" DECISIONS="Decision: D1" >/dev/null 2>&1

assert_eq "the resumed fix carries the test and the fix" \
  "$(git -C "$WORK/me" show --name-only --format= "$BASE..HEAD" --grep=PRRT_1 | sort | tr '\n' ' ')" "fix_test.sh src.sh "
assert_eq "two fixes and a decision commit were made" \
  "$(git -C "$WORK/me" log --format=%s "$BASE..HEAD" | sed 's/ .*//' | tr '\n' ' ')" "chore(decisions): fix: fix: "
assert_eq "the human's edit is in no commit" \
  "$(git -C "$WORK/me" log --name-only --format= "$BASE..HEAD" | grep -c human.txt)" "0"
assert_eq "and is still staged, unchanged" \
  "$(git -C "$WORK/me" diff --cached --name-only)/$(git -C "$WORK/me" show :human.txt | tail -1)" "human.txt/human edit"
assert_eq "all three commits are on the remote" "$(remote_head)" "$(git -C "$WORK/me" rev-parse HEAD)"

# --- 3. A fix that renames a file -----------------------------------------
# Its source and destination are both fix paths. The commit must carry the
# deletion with the addition, or the deletion stays staged and the PR ends
# up holding both files.
setup
(cd "$WORK/me" && git mv src.sh lib.sh && printf 'human edit\n' >> human.txt && git add human.txt)
run "$FIX" FIX_PATHS="src.sh lib.sh" ADD_PATHS=lib.sh NODE=PRRT_3 >/dev/null 2>&1
assert_eq "a renamed file is committed whole" \
  "$(git -C "$WORK/me" show --name-status --format= HEAD | tr '\t\n' '  ')" "R100 src.sh lib.sh "
assert_eq "and only the human's edit is left staged" "$(git -C "$WORK/me" diff --cached --name-only)" "human.txt"

# --- 4. A leftover for no eligible thread ---------------------------------
# The stopped run's draft for a thread that is no longer eligible, and an
# untracked file, sit beside a fix for another thread. Both stay as they
# are, out of every commit, and leftover_changes still reports them.
setup
(cd "$WORK/me" && printf 'draft\n' >> human.txt && printf 'n\n' > notes.txt)
BASE=$(git -C "$WORK/me" rev-parse HEAD)
printf 'fixed\n' > "$WORK/me/src.sh"
run "$FIX" FIX_PATHS=src.sh NODE=PRRT_4 >/dev/null 2>&1
run "$END" DECISIONS="Decision: D1" >/dev/null 2>&1
assert_eq "the fix and decision commits touch only the fix" \
  "$(git -C "$WORK/me" log --name-only --format= "$BASE..HEAD" | sort -u | tr '\n' ' ')" "src.sh "
assert_eq "the leftover stays in place and is reported" \
  "$(cd "$WORK/me" && . "$ROOT/scripts/pr-threads.sh" && leftover_changes | tr '\n' ' ')" " M human.txt ?? notes.txt "

printf '\n1..%d\n# pass %d fail %d\n' $((PASS + FAIL)) "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
