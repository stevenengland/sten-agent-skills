#!/usr/bin/env bash
# Remove the gh routing shim, only if it is a stenswf-it shim. After this,
# gh is the real one again.
set -euo pipefail
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$HERE/lib.sh"
if [ -f "$IT_SHIM" ] && grep -q "$IT_SHIM_MARKER" "$IT_SHIM"; then
  rm -f "$IT_SHIM"; echo "removed $IT_SHIM"
elif [ -e "$IT_SHIM" ]; then
  echo "refusing: $IT_SHIM is not a $IT_SHIM_MARKER" >&2; exit 1
else
  echo "no shim at $IT_SHIM"
fi
