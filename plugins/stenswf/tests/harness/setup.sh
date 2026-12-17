#!/usr/bin/env bash
# Build a stenswf-it harness into an empty directory; refuses a Git older than
# 2.38 (see it_git_check in lib.sh). Nothing is installed
# outside it: <dir>/env.sh routes gh to the harness's fake for the shells that
# source it, and <dir>/preflight.sh checks that routing.
#   setup.sh <dir> [<sha>]
# <sha> (default HEAD) is a commit of the source repo: $STENSWF_IT_SRC, else
# the repo this script was recorded from (.src next to an installed copy),
# else the git top level that contains this script. The repo under test
# (origin.git master, repo/) and the frozen plugin copy both come from <sha>;
# master is one harness commit on top of <sha> that drops the directories
# under plugins/stenswf/tests/scenarios/, earlier runs' evidence (see
# it_strip_evidence in lib.sh), and plugin/ is taken from it. .base-sha
# records that commit; .src-sha and plugin/.frozen-sha record <sha>.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$HERE/lib.sh"

usage() { echo "usage: setup.sh <dir> [<sha>]" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
dir=$1 want=${2:-HEAD}
it_git_check || exit 1

if [ -e "$dir" ] && { [ ! -d "$dir" ] || [ -n "$(ls -A -- "$dir")" ]; }; then
  echo "refusing: $dir exists and is not an empty directory" >&2; exit 1
fi
if [ -n "${STENSWF_IT_SRC:-}" ]; then SRC=$STENSWF_IT_SRC
elif [ -f "$HERE/.src" ]; then SRC=$(cat "$HERE/.src")
else SRC=$(git -C "$HERE" rev-parse --show-toplevel)
fi
SRC=$(cd "$SRC" && pwd -P)
sha=$(git -C "$SRC" rev-parse --verify "$want^{commit}")

mkdir -p "$dir"
IT=$(cd "$dir" && pwd -P)

# Harness scripts, so every one of them works on this <dir>.
for f in lib.sh setup.sh refresh.sh reset.sh selftest.sh preflight.sh uninstall-shim.sh merge.sh capture.sh \
         fixtures.sh README.md GAP-CHECK.md bin/gh seed/build-seed.sh seed/issue-1.md seed/issue-1.title; do
  mkdir -p "$IT/$(dirname -- "$f")"
  cp -- "$HERE/$f" "$IT/$f"
done
chmod +x "$IT"/*.sh "$IT/bin/gh" "$IT/seed/build-seed.sh"
printf '%s\n' "$SRC" > "$IT/.src"
printf '%s\n' "$sha" > "$IT/.src-sha"

# The bare "remote": master = <sha> without earlier runs' evidence. Its own
# identity, unsigned, for merge.sh.
git init -q --bare -b master "$IT/origin.git"
git -C "$IT/origin.git" fetch -q --update-shallow "$SRC" "$sha"
base=$(it_strip_evidence "$IT/origin.git" "$sha")
git -C "$IT/origin.git" update-ref refs/heads/master "$base"
printf '%s\n' "$base" > "$IT/.base-sha"
git -C "$IT/origin.git" config user.name "$IT_NAME"
git -C "$IT/origin.git" config user.email "$IT_EMAIL"
git -C "$IT/origin.git" config commit.gpgsign false
git -C "$IT/origin.git" config stenswf-it.state "$IT/gh-state"     # read by the push hook
git -C "$IT/origin.git" config stenswf-it.log "$IT/results/gh.log"
it_post_receive "$IT/origin.git" "$IT/bin/gh"

# The working clone the skills run in.
git clone -q --no-local "$IT/origin.git" "$IT/repo"
it_configure_clone "$IT/repo" "$IT/origin.git"

# The frozen plugin copy the workers read their skills from: plugins/stenswf
# at <sha>, taken from master so it holds no earlier run's evidence either.
mkdir -p "$IT/plugin"
git -C "$IT/origin.git" archive "$base" plugins/stenswf | tar -x -C "$IT/plugin" --strip-components=2
printf '%s\n' "$sha" > "$IT/plugin/.frozen-sha"

# Seeded fake GitHub, empty log.
bash "$IT/seed/build-seed.sh" >/dev/null
mkdir -p "$IT/gh-state" "$IT/results"
cp "$IT/gh-seed/state.json" "$IT/gh-state/state.json"
: > "$IT/results/gh.log"

it_write_env "$IT"
echo "stenswf-it harness at $IT (sha $sha, master $base); route gh with: . $IT/env.sh && $IT/preflight.sh"
if [ -f "$IT_SHIM" ] && grep -q "$IT_SHIM_MARKER" "$IT_SHIM"; then
  echo "note: an older harness's global gh shim is still at $IT_SHIM; remove it with $IT/uninstall-shim.sh" >&2
fi
