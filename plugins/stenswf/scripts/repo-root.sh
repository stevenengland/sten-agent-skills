#!/usr/bin/env bash
# Path rule, script half (references/coordination.md#path-rule): a script
# finds its own home from its path and its target repo from the working
# directory. Source it to set STENSWF_TOP to the target repo's top level;
# outside a git repository it says so and returns 1. It never moves the
# caller: an executed script that reads repo paths then runs `cd "$STENSWF_TOP"`.
STENSWF_TOP=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "stenswf: not inside a git repository ($PWD); run from the target repo" >&2
  return 1
}
