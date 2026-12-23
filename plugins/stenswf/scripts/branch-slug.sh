#!/usr/bin/env bash
# The slug of a branch name impl/<n>-<slug>, from the issue title on stdin:
# lower case, each run of other characters one dash, no dash at either end,
# and at most 40 characters, cut after a whole word.
#
# Usage, from the target repository's root:
#   bash "{plugin}/scripts/forge.sh" issue_get title <n> | bash "{plugin}/scripts/branch-slug.sh"
set -eu

MAX=40
slug=$(tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-')
slug=${slug#-}; slug=${slug%-}
if [ "${#slug}" -gt "$MAX" ]; then
  head=${slug:0:MAX+1}   # a dash in the extra character ends a whole word
  case "$head" in
    *-*) slug=${head%-*} ;;
    *)   slug=${slug:0:MAX} ;;   # one word longer than the cap
  esac
fi
printf '%s\n' "$slug"
