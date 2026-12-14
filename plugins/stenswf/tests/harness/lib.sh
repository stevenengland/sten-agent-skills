# Shared helpers for the stenswf-it harness scripts. Sourced, never run.

IT_SLUG=test-owner/stenswf-it
IT_NAME="stenswf IT"
IT_EMAIL=it@example.invalid
IT_SHIM=${STENSWF_IT_SHIM:-/root/.local/bin/gh}   # override for the selftest only
IT_SHIM_MARKER='stenswf-it routing shim'
IT_REAL_GH=/usr/local/bin/gh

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

# it_check_shim: refuse (exit 1) when IT_SHIM exists and is not ours.
it_check_shim() {
  if [ -e "$IT_SHIM" ] && ! grep -q "$IT_SHIM_MARKER" "$IT_SHIM" 2>/dev/null; then
    echo "refusing: $IT_SHIM exists and is not a $IT_SHIM_MARKER" >&2
    return 1
  fi
}

# it_install_shim <harness-dir>: fail-closed routing shim.
it_install_shim() {
  it_check_shim || return 1
  mkdir -p "$(dirname -- "$IT_SHIM")"
  cat > "$IT_SHIM.tmp.$$" <<EOF
#!/usr/bin/env bash
# $IT_SHIM_MARKER (installed by $1/setup.sh; remove with $1/uninstall-shim.sh).
# Fail closed: every gh call goes to the fake gh of the harness below,
# whatever the cwd. Only GH_REAL=1 reaches the real gh at $IT_REAL_GH.
IT=$1
if [ "\${GH_REAL:-}" = 1 ]; then exec $IT_REAL_GH "\$@"; fi
exec "\$IT/bin/gh" "\$@"
EOF
  chmod +x "$IT_SHIM.tmp.$$"
  mv -f "$IT_SHIM.tmp.$$" "$IT_SHIM"
}
