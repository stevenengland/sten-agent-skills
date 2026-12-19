#!/usr/bin/env bash
# Path rule, script half (references/paths.md#working-directory): a script
# finds its own home from its path and its target repo from the working
# directory. Source it to set STENSWF_TOP to the target repo's top level.
# It returns 1 with a message naming the working directory when that
# directory is inside the plugin root (found from this file's location and
# compared physically, so a symlink or a plugin inside a git checkout is
# caught), or when it is outside a git repository. It never moves the caller:
# an executed script that reads repo paths then runs `cd "$STENSWF_TOP"`.
_stenswf_plugin=$(CDPATH= cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)
if [ -n "$_stenswf_plugin" ]; then
  case "$(pwd -P)/" in
    "$_stenswf_plugin"/*)
      echo "stenswf: the working directory ($PWD) is inside the plugin ($_stenswf_plugin); run from the target repo's root, never cd into the plugin" >&2
      unset _stenswf_plugin
      return 1 ;;
  esac
fi
unset _stenswf_plugin
STENSWF_TOP=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "stenswf: not inside a git repository ($PWD); run from the target repo" >&2
  return 1
}
