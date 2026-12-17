# Shared helpers for the stenswf-it harness scripts. Sourced, never run.

IT_SLUG=test-owner/stenswf-it
IT_NAME="stenswf IT"
IT_EMAIL=it@example.invalid
# The global gh shim an older setup.sh installed; uninstall-shim.sh removes it.
# Routing no longer uses it: see it_write_env.
IT_SHIM=${STENSWF_IT_SHIM:-/root/.local/bin/gh}   # override for the selftest only
IT_SHIM_MARKER='stenswf-it routing shim'

# it_configure_clone <clone> <origin-path>: pin the test identity, turn
# signing off, make origin the local bare repo only, and exclude .stenswf/
# the way the plugin's bootstrap skill does.
it_configure_clone() {
  local c=$1 o=$2 ex
  git -C "$c" config user.name "$IT_NAME"
  git -C "$c" config user.email "$IT_EMAIL"
  git -C "$c" config commit.gpgsign false
  git -C "$c" config tag.gpgsign false
  git -C "$c" remote set-url origin "$o"
  git -C "$c" config --unset-all remote.origin.pushurl 2>/dev/null || true
  ex=$(git -C "$c" rev-parse --git-path info/exclude)
  case $ex in /*) ;; *) ex="$c/$ex" ;; esac
  mkdir -p "$(dirname -- "$ex")"
  touch "$ex"
  grep -qxF '.stenswf/' "$ex" \
    || printf '\n# stenswf local planning + execution state (per-clone; not committed)\n.stenswf/\n' >> "$ex"
}

# it_post_receive <bare-repo> <fake-gh>: install the hook that keeps the
# fake's PR head SHAs and refs/pull/<n>/head current after every push.
it_post_receive() {
  cat > "$1/hooks/post-receive" <<EOF
#!/bin/sh
# Keep fake-gh PR head SHAs and refs/pull/<n>/head current after every push.
# State and log: this repo's stenswf-it.state/.log config when set, else the
# pusher's GH_FAKE_STATE/GH_FAKE_LOG, else the fake's own harness.
unset GIT_DIR
st=\$(git config --get stenswf-it.state) && export GH_FAKE_STATE="\$st"
lg=\$(git config --get stenswf-it.log) && export GH_FAKE_LOG="\$lg"
GH_FAKE_ORIGIN=\$(pwd -P) "$2" __sync >/dev/null 2>&1 || true
EOF
  chmod +x "$1/hooks/post-receive"
}

# Earlier runs' evidence (an owner-intent sheet, acceptance reports, audits,
# journals) lives in the subdirectories of this path. The repo under test
# must not hold it: workers read it and cite it as precedent.
IT_EVIDENCE=plugins/stenswf/tests/scenarios

# it_strip_evidence <bare-repo> <sha> [<parent>...]: print a commit whose tree
# is <sha>'s without the directories under $IT_EVIDENCE/ (its top-level files
# stay), or <sha> itself when it has none and no parent is given. Parents:
# the given ones, then <sha>. Test identity, dated as <sha>, so the same input gives the same commit.
it_strip_evidence() {
  local g=$1 sha=$2 dirs tmp tree when msg p rc=0; shift 2
  dirs=$(git --git-dir="$g" ls-tree -d --name-only "$sha" "$IT_EVIDENCE/") || return 1
  [ -n "$dirs" ] || [ $# -gt 0 ] || { printf '%s\n' "$sha"; return 0; }
  tmp=$(mktemp -d) || return 1
  mkdir "$tmp/wt"
  # update-index needs a work tree; the empty one is never written.
  { GIT_INDEX_FILE="$tmp/index" git --git-dir="$g" read-tree "$sha" \
    && printf '%s\n' "$dirs" | while IFS= read -r p; do
         [ -z "$p" ] || GIT_INDEX_FILE="$tmp/index" git --git-dir="$g" --work-tree="$tmp/wt" ls-files -z -- "$p/"
       done | GIT_INDEX_FILE="$tmp/index" git --git-dir="$g" --work-tree="$tmp/wt" update-index -z --force-remove --stdin \
    && tree=$(GIT_INDEX_FILE="$tmp/index" git --git-dir="$g" write-tree); } || rc=1
  rm -rf "$tmp"
  [ "$rc" = 0 ] || return 1
  when=$(git --git-dir="$g" log -1 --format=%cI "$sha") || return 1
  msg=${dirs//$'\n'/, }
  set -- "$@" "$sha"
  for p in "$@"; do set -- "$@" -p "$p"; shift; done
  GIT_AUTHOR_NAME=$IT_NAME GIT_AUTHOR_EMAIL=$IT_EMAIL GIT_AUTHOR_DATE=$when \
  GIT_COMMITTER_NAME=$IT_NAME GIT_COMMITTER_EMAIL=$IT_EMAIL GIT_COMMITTER_DATE=$when \
    git --git-dir="$g" commit-tree --no-gpg-sign "$tree" "$@" \
      -m "stenswf-it: drop earlier runs' evidence from the repo under test" \
      -m "Removed: ${msg:-nothing}"
}

# it_write_env <harness-dir>: write <harness-dir>/env.sh, the harness-local
# routing every worker and relay command sources first. It puts the fake gh
# first on PATH and fails (status 1) unless gh then resolves to it. Nothing
# outside the harness changes: a shell that does not source it keeps its gh.
it_write_env() {
  local q; q=$(printf '%q' "$1")
  cat > "$1/env.sh" <<EOF
# stenswf-it harness environment. Source it at the start of every worker and
# relay command:  . $q/env.sh && <command>
# It puts this harness's fake gh first on PATH and fails unless gh then
# resolves to it. Shells that do not source it are untouched.
export STENSWF_IT=$q
export PATH="\$STENSWF_IT/bin:\$PATH"
hash -r
if [ "\$(command -v gh)" != "\$STENSWF_IT/bin/gh" ]; then
  echo "stenswf-it: gh resolves to '\$(command -v gh)', not \$STENSWF_IT/bin/gh; run nothing, report a harness failure" >&2
  return 1 2>/dev/null || exit 1
fi
EOF
}

# merge.sh merges diverged PRs with `git merge-tree --write-tree --name-only`,
# which Git gained in 2.38. Older Git prints merge-tree usage instead.
IT_GIT_MIN=2.38
IT_GIT_NEED="git merge-tree --write-tree --name-only"

# it_git_check: status 0 when this git supports $IT_GIT_NEED; otherwise say
# so on stderr, naming the minimum, and return 1. It probes a throwaway bare
# repo, so it needs no harness and leaves nothing behind.
it_git_check() {
  local d t c ok=1
  d=$(mktemp -d) || return 1
  if git init -q --bare "$d" 2>/dev/null \
     && t=$(git --git-dir="$d" mktree </dev/null) \
     && c=$(git --git-dir="$d" -c user.name=probe -c user.email=probe@example.invalid \
              commit-tree --no-gpg-sign -m probe "$t") \
     && git --git-dir="$d" merge-tree --write-tree --name-only "$c" "$c" >/dev/null 2>&1; then
    ok=0
  fi
  rm -rf "$d"
  [ "$ok" = 0 ] && return 0
  echo "stenswf-it: $(git --version 2>/dev/null || echo 'git') lacks '$IT_GIT_NEED'; the harness needs Git $IT_GIT_MIN or later (merge.sh uses it to merge diverged PRs)" >&2
  return 1
}
