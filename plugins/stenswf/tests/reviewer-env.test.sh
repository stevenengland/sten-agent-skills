#!/usr/bin/env bash
# Behavior tests for the reviewer-environment block (`scripts/reviewer-env.sh`,
# #141), on the ways it can break: the repository from each origin form, never
# with its credentials; a diff pinned to the PR's base and head commits, never
# the PR's live diff; a value holding a slot token cannot loop forever; an
# unparsable URL is never echoed; a missing remote or an unreadable PR fails
# with no block; and nothing is written.
#
# Run: bash plugins/stenswf/tests/reviewer-env.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ENV_SH="$HERE/../scripts/reviewer-env.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export GIT_CEILING_DIRECTORIES="$WORK"
BASE=1111111111111111111111111111111111111111
HEAD=2222222222222222222222222222222222222222

# A fake gh: PR 7 has a base and a head; any other PR cannot be read.
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<EOF
#!/usr/bin/env bash
[ "\$1 \$2 \$3" = "pr view 7" ] || { echo "no pull requests found" >&2; exit 1; }
echo "$BASE $HEAD"
EOF
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

REPO="$WORK/repo"
git init -q "$REPO"; mkdir -p "$REPO/src"
# run <dir> <args…>: stdout in OUT, stderr in ERR, exit code in RC; 10 s cap.
run() { local d=$1; shift; OUT=$( cd "$d" && timeout 10 bash "$ENV_SH" "$@" 2>"$WORK/err" ); RC=$?; ERR=$(cat "$WORK/err"); }
origin() { git -C "$REPO" remote remove origin 2>/dev/null; [ -z "$1" ] || git -C "$REPO" remote add origin "$1"; }

# --- the repository from each remote form ---------------------------------------
for url in https://github.com/acme/widgets.git git@github.com:acme/widgets.git \
           ssh://git@github.com:22/acme/widgets; do
  origin "$url"
  run "$REPO" 7
  assert_eq "$url: exit 0" "$RC" "0"
  assert_match "$url: names github.com/acme/widgets" "$OUT" "github.com/acme/widgets"
  assert_nomatch "$url: no .git suffix" "$OUT" "widgets.git"
done
origin https://user:s3cret@github.example.com/acme/widgets.git
run "$REPO" 7
assert_match "credentials in an https remote are left out" "$OUT" "github.example.com/acme/widgets"
assert_nomatch "the token never prints" "$OUT" "s3cret"

# --- the diff is pinned ----------------------------------------------------------
origin git@github.com:acme/widgets.git
run "$REPO/src" 7
assert_eq "runs from a subdirectory" "$RC" "0"
assert_match "the diff is pinned to the base and head commits" "$OUT" "git diff $BASE...$HEAD"
assert_nomatch "never the PR's live diff" "$OUT" "gh pr diff"
if [[ "$OUT" =~ \<[A-Z_]+\> ]]; then fail "no slot is left unfilled"; printf '    left: %s\n' "${BASH_REMATCH[0]}"; else ok "no slot is left unfilled"; fi
assert_eq "writes nothing" "$(git -C "$REPO" status --porcelain --untracked-files=all)" ""

# --- a value that holds a slot token -------------------------------------------
origin 'https://github.com/acme/<REPO>x.git'
run "$REPO" 7
assert_eq "a slot token in a value does not hang" "$RC" "0"
assert_match "and is printed as is" "$OUT" "github.com/acme/<REPO>x"

# --- failures ---------------------------------------------------------------------
origin https://user:s3cret@github.com/widgets
run "$REPO" 7
assert_eq "an unparsable URL fails" "$RC" "1"
assert_match "and says so" "$ERR" "cannot parse"
assert_nomatch "without echoing its credentials" "$ERR" "s3cret"
assert_eq "and prints no block" "$OUT" ""

origin ""
run "$REPO" 7
assert_eq "a missing origin fails with no block" "$RC/$OUT" "1/"

origin git@github.com:acme/widgets.git
run "$REPO" 8
assert_eq "an unreadable PR fails with no block" "$RC/$OUT" "1/"

run "$REPO" abc
assert_eq "a non-numeric PR is a usage error" "$RC" "2"

mkdir "$WORK/nogit"
run "$WORK/nogit" 7
assert_eq "outside git fails" "$RC" "1"
assert_eq "and writes nothing there" "$(ls -A "$WORK/nogit")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
