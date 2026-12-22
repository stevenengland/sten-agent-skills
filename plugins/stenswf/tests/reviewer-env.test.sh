#!/usr/bin/env bash
# Behavior tests for the reviewer-environment block (`scripts/reviewer-env.sh`,
# #141): the block an owner pastes into an extra reviewer's prompt. The
# repository comes from `git remote get-url origin` in its https and ssh forms,
# the PR head from `gh`; a missing remote or an unreadable PR fails with no
# block, and the script writes nothing.
#
# Run: bash plugins/stenswf/tests/reviewer-env.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ENV_SH="$HERE/../scripts/reviewer-env.sh"
REF="$HERE/../references/reviewer-environment.md"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export GIT_CEILING_DIRECTORIES="$WORK"
SHA=0123456789abcdef0123456789abcdef01234567

# A fake gh: PR 7 has a head; any other PR cannot be read.
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<EOF
#!/usr/bin/env bash
[ "\$1 \$2 \$3" = "pr view 7" ] || { echo "no pull requests found" >&2; exit 1; }
echo "impl/7-widgets $SHA"
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

REPO="$WORK/repo"
git init -q "$REPO"; mkdir -p "$REPO/src"
# run <dir> <args…>: the script's stdout, stderr in $WORK/err, exit code in RC.
run() { local d=$1; shift; OUT=$( cd "$d" && bash "$ENV_SH" "$@" 2>"$WORK/err" ); RC=$?; ERR=$(cat "$WORK/err"); }
origin() { git -C "$REPO" remote remove origin 2>/dev/null; [ -z "$1" ] || git -C "$REPO" remote add origin "$1"; }

# --- the repository from each remote form ---------------------------------------
for url in https://github.com/acme/widgets.git https://github.com/acme/widgets \
           https://github.com/acme/widgets/ git@github.com:acme/widgets.git \
           ssh://git@github.com/acme/widgets.git ssh://git@github.com:22/acme/widgets; do
  origin "$url"
  run "$REPO" 7
  assert_eq "$url: exit 0" "$RC" "0"
  assert_match "$url: names github.com/acme/widgets" "$OUT" "github.com/acme/widgets"
  assert_nomatch "$url: no .git suffix" "$OUT" "widgets.git"
done
origin https://user:token@github.example.com/acme/widgets.git
run "$REPO" 7
assert_match "credentials in an https remote are left out" "$OUT" "github.example.com/acme/widgets"
assert_nomatch "the token never prints" "$OUT" "token"

# --- the PR head and the block ---------------------------------------------------
origin git@github.com:acme/widgets.git
run "$REPO/src" 7
assert_eq "runs from a subdirectory" "$RC" "0"
assert_match "names the PR" "$OUT" "#7"
assert_match "names the head ref" "$OUT" "impl/7-widgets"
assert_match "names the head SHA" "$OUT" "$SHA"
assert_match "says the review is read-only" "$OUT" "Read-only"
assert_match "says to stop when a read fails" "$OUT" "When a read fails"
assert_match "says never to review from memory" "$OUT" "never review from memory"
if [[ "$OUT" =~ \<[A-Z_]+\> ]]; then fail "no slot is left unfilled"; printf '    left: %s\n' "${BASH_REMATCH[0]}"; else ok "no slot is left unfilled"; fi
BLOCK=$(awk '$0 == "## The block" { u = 1; next } u && /^```/ { if (f) exit; f = 1; next } f' "$REF" 2>/dev/null)
assert_match "the reference holds the block" "$BLOCK" "REVIEWER ENVIRONMENT"
assert_eq "the output is the reference's block, filled" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" \
  "$(printf '%s\n' "$BLOCK" | wc -l | tr -d ' ')"
assert_eq "writes nothing" "$(git -C "$REPO" status --porcelain --untracked-files=all)" ""

# --- failures ---------------------------------------------------------------------
origin ""
run "$REPO" 7
assert_eq "a missing origin fails" "$RC" "1"
assert_match "and says so" "$ERR" "no remote 'origin'"
assert_eq "and prints no block" "$OUT" ""

origin git@github.com:acme/widgets.git
run "$REPO" 8
assert_eq "an unreadable PR fails" "$RC" "1"
assert_match "and names it" "$ERR" "cannot read PR 8"
assert_eq "and prints no block" "$OUT" ""

origin /srv/git/widgets.git
run "$REPO" 7
assert_eq "a local-path remote fails" "$RC" "1"
assert_match "and says the form is unsupported" "$ERR" "cannot parse"

run "$REPO"
assert_eq "no PR is a usage error" "$RC" "2"
run "$REPO" abc
assert_eq "a non-numeric PR is a usage error" "$RC" "2"

mkdir "$WORK/nogit"
run "$WORK/nogit" 7
assert_eq "outside git fails" "$RC" "1"
assert_match "and says why" "$ERR" "not inside a git repository"
assert_eq "and writes nothing there" "$(ls -A "$WORK/nogit")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
