#!/usr/bin/env bash
# Behavior tests for the policy reader (`scripts/config.sh`).
#
# Precedence is env > clone git config > global git config > default, and an
# unconfigured reader must reproduce today's behaviour. A typo must fail
# loudly: a silently ignored `ciMode=fianl-only` would keep watching CI.
#
# Run: bash plugins/stenswf/tests/config.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
SCRIPT="$HERE/../scripts/config.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Isolate from the developer's own configuration.
for v in $(env | sed -n 's/^\(STENSWF_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
: > "$GIT_CONFIG_GLOBAL"
git init -q "$WORK/clone"

cfg() { ( cd "$WORK/clone" && bash "$SCRIPT" "$@" ); }

# --- Defaults reproduce today's behaviour -----------------------------------
assert_eq "publishPrBody defaults to true"       "$(cfg publishPrBody)" "true"
assert_eq "publishIssueComment defaults to true" "$(cfg publishIssueComment)" "true"
assert_eq "publishTrailers defaults to true"     "$(cfg publishTrailers)" "true"
assert_eq "idLabels defaults to true"            "$(cfg idLabels)" "true"
assert_eq "ciMode defaults to watch"             "$(cfg ciMode)" "watch"
assert_eq "prScope defaults to slice"            "$(cfg prScope)" "slice"
assert_eq "baseRef defaults to empty (read the working tree)" "$(cfg baseRef)" ""
assert_eq "an unset baseRef still exits 0" "$(cfg baseRef >/dev/null; echo $?)" "0"

# --- Precedence ---------------------------------------------------------------
git config --global stenswf.ciMode skip
assert_eq "global git config beats the default" "$(cfg ciMode)" "skip"
git -C "$WORK/clone" config stenswf.ciMode final-only
assert_eq "clone git config beats global" "$(cfg ciMode)" "final-only"
assert_eq "env override beats clone git config" "$(STENSWF_CI_MODE=watch cfg ciMode)" "watch"
assert_eq "an empty env override counts as unset" "$(STENSWF_CI_MODE= cfg ciMode)" "final-only"

git config --global stenswf.baseRef origin/main
assert_eq "baseRef takes any ref" "$(cfg baseRef)" "origin/main"
assert_eq "camelCase keys map to UPPER_SNAKE env names" \
  "$(STENSWF_PUBLISH_ISSUE_COMMENT=false cfg publishIssueComment)" "false"

# Outside any clone, the global config still applies.
assert_eq "global config applies outside a clone" \
  "$( cd "$WORK" && bash "$SCRIPT" baseRef )" "origin/main"

# Sourcing exposes the function callers use.
assert_eq "sourcing defines stenswf_config" \
  "$( cd "$WORK/clone" && . "$SCRIPT" && stenswf_config prScope )" "slice"

# --- Invalid input -------------------------------------------------------------
ERR=$(cfg noSuchKey 2>&1); RC=$?
assert_eq "an unknown key exits non-zero" "$RC" "1"
assert_match "an unknown key names the allowed keys" "$ERR" "publishPrBody publishIssueComment publishTrailers idLabels ciMode baseRef prScope tiers"

ERR=$(STENSWF_CI_MODE=foo cfg ciMode 2>&1); RC=$?
assert_eq "ciMode=foo exits non-zero" "$RC" "1"
assert_match "ciMode=foo names the allowed values" "$ERR" "watch final-only skip"

git -C "$WORK/clone" config stenswf.publishTrailers yes
ERR=$(cfg publishTrailers 2>&1); RC=$?
assert_eq "a non-boolean publish key exits non-zero" "$RC" "1"
assert_match "a non-boolean publish key names true and false" "$ERR" "true false"

ERR=$(STENSWF_PR_SCOPE=repo cfg prScope 2>&1); RC=$?
assert_eq "prScope=repo exits non-zero" "$RC" "1"
assert_match "prScope=repo names the allowed values" "$ERR" "slice prd"

# Membership is exact: a value holding two allowed words is not one of them.
for kv in publishPrBody:PUBLISH_PR_BODY publishIssueComment:PUBLISH_ISSUE_COMMENT \
  publishTrailers:PUBLISH_TRAILERS idLabels:ID_LABELS ciMode:CI_MODE prScope:PR_SCOPE; do
  case ${kv%%:*} in ciMode) v='watch final-only' ;; prScope) v='slice prd' ;; *) v='true false' ;; esac
  ( export "STENSWF_${kv#*:}=$v"; cfg "${kv%%:*}" ) >/dev/null 2>&1
  assert_eq "${kv%%:*}='$v' exits non-zero" "$?" "1"
done

# --- tiers: one ordered reader, never a collapsed value -----------------------
# Fresh configs, so the precedence checks above leave nothing behind.
: > "$GIT_CONFIG_GLOBAL"; rm -rf "$WORK/t"; git init -q "$WORK/t"
src() { ( cd "$WORK/t" && . "$SCRIPT" && stenswf_config_sources "$@" ); }
TAB=$(printf '\t')
assert_eq "no source set: the reader prints nothing" "$(src tiers)" ""
assert_eq "no source set: the reader exits 0" "$(src tiers >/dev/null; echo $?)" "0"
git config --global stenswf.tiers '*=standard/medium'
git -C "$WORK/t" config stenswf.tiers 'thermo-reviewer=strong/high'
assert_eq "every source comes back in order with its label" \
  "$(STENSWF_TIERS='plan=fast/low' src tiers)" \
  "env${TAB}plan=fast/low
git local${TAB}thermo-reviewer=strong/high
git global${TAB}*=standard/medium"
git -C "$WORK/t" config --unset stenswf.tiers
assert_eq "an empty source is omitted" "$(STENSWF_TIERS= src tiers)" "git global${TAB}*=standard/medium"
assert_eq "the CLI form prints the same" \
  "$( cd "$WORK/t" && STENSWF_TIERS='plan=fast/low' bash "$SCRIPT" --sources tiers )" \
  "env${TAB}plan=fast/low
git global${TAB}*=standard/medium"
ERR=$(src noSuchKey 2>&1); RC=$?
assert_eq "the reader refuses an unknown key" "$RC" "1"
ERR=$( cd "$WORK/t" && STENSWF_TIERS='plan=fast/low' bash "$SCRIPT" tiers 2>&1 ); RC=$?
assert_eq "stenswf_config tiers refuses a collapsed read" "$RC" "1"
assert_match "the refusal names the ordered reader" "$ERR" "stenswf_config_sources tiers"
assert_nomatch "the refusal prints no value" "$ERR" "plan=fast/low"

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
