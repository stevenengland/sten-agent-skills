#!/usr/bin/env bash
# Routing preflight: exit 1, loudly, unless `gh` in the calling environment
# is this harness's fake. It checks the PATH it inherits and fixes nothing.
# The coordinator runs it before every dispatch, and every worker and relay
# runs it as its first command:
#   . $IT/env.sh && $IT/preflight.sh
set -u
IT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
want="$IT/bin/gh"

die() {
  printf 'stenswf-it preflight FAILED: %s\n' "$1" >&2
  printf 'Do not dispatch: a gh call from here could reach real GitHub. Source %s/env.sh and run this again.\n' "$IT" >&2
  exit 1
}

got=$(command -v gh) || die "no gh on PATH"
[ "$got" = "$want" ] || die "gh resolves to $got, not $want"
[ -x "$want" ] || die "$want is not executable"
[ -s "$IT/gh-state/state.json" ] || die "no fake GitHub state at $IT/gh-state/state.json"
echo "preflight ok: gh is $want"
