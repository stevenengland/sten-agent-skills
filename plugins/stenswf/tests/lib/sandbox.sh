# Run the sourcing suite from a throwaway git repo, with the feedback-log
# variables unset, so nothing it logs reaches the real .stenswf/_feedback.
# log-issue.sh writes to the repo holding the working directory. Source it
# right after HERE is set; the suite reruns itself and this shell exits with
# its status. Suites reach plugin files by absolute path, never by cwd.
if [ -z "${STENSWF_SANDBOXED:-}" ]; then
  _sb_suite=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[1]}")" && pwd)/$(basename -- "${BASH_SOURCE[1]}")
  _sb_dir=$(mktemp -d) && git init -q "$_sb_dir" || exit 1
  (cd "$_sb_dir" && unset STENSWF_SKILL STENSWF_PHASE STENSWF_ISSUE STENSWF_TRACE \
    && STENSWF_SANDBOXED=1 bash "$_sb_suite" "$@")
  _sb_rc=$?
  rm -rf "$_sb_dir"
  exit "$_sb_rc"
fi
