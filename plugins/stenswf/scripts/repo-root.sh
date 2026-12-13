#!/usr/bin/env bash
# Path rule, script half (references/coordination.md#path-rule): a script
# finds its own home from its path and its target repo from the working
# directory. Source it to cd to the target repo's top level; outside a git
# repository it says so and returns 1.
_top=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "stenswf: not inside a git repository ($PWD); run from the target repo" >&2
  return 1
}
cd "$_top" || return 1
unset _top
