#!/usr/bin/env bash
# stenswf policy reader. Source it for `stenswf_config <key>` and
# `stenswf_config_sources <key>`, or run `config.sh <key>`.
# Contract: plugins/stenswf/README.md#policy-configuration.
#
# Precedence: STENSWF_<UPPER_SNAKE> env (non-empty), the clone's git config,
# the global git config, then a default that reproduces today's behaviour.
# Unknown keys and invalid values exit 1 and name what is allowed.
# `tiers` resolves per entry across sources
# (references/subagent-tiers.md#overrides): `stenswf_config tiers` refuses,
# and `stenswf_config_sources tiers` prints every source in order instead.

STENSWF_CONFIG_KEYS="publishPrBody publishIssueComment publishTrailers idLabels ciMode baseRef prScope tiers"

# STENSWF_<UPPER_SNAKE> for a camelCase key.
stenswf_config_env() {
  printf 'STENSWF_%s\n' "$(printf '%s' "$1" | sed 's/\([A-Z]\)/_\1/g' | tr '[:lower:]' '[:upper:]')"
}

stenswf_config_known() {
  case " $STENSWF_CONFIG_KEYS " in
    *" ${1:-} "*) [ -n "${1:-}" ] ;;
    *) echo "stenswf_config: unknown key '${1:-}'; allowed keys: $STENSWF_CONFIG_KEYS" >&2
       return 1 ;;
  esac
}

# Every non-empty source of <key>, highest first, one `<label>\t<value>` line
# each; labels: env, git local, git global. Prints nothing when none is set.
stenswf_config_sources() {
  local key="${1:-}" env val
  stenswf_config_known "$key" || return 1
  env=$(stenswf_config_env "$key")
  val="${!env:-}"
  [ -z "$val" ] || printf 'env\t%s\n' "$val"
  val=$(git config --local --get "stenswf.$key" 2>/dev/null) || val=""
  [ -z "$val" ] || printf 'git local\t%s\n' "$val"
  val=$(git config --global --get "stenswf.$key" 2>/dev/null) || val=""
  [ -z "$val" ] || printf 'git global\t%s\n' "$val"
  return 0
}

stenswf_config() {
  local key="${1:-}" def allowed env val
  case "$key" in
    publishPrBody|publishIssueComment|publishTrailers|idLabels)
             def=true;  allowed="true false" ;;
    ciMode)  def=watch; allowed="watch final-only skip" ;;
    prScope) def=slice; allowed="slice prd" ;;
    baseRef) def="";    allowed="" ;;
    tiers)   echo "stenswf_config: tiers resolves per entry across sources; read it with stenswf_config_sources tiers" >&2
             return 1 ;;
    *) echo "stenswf_config: unknown key '$key'; allowed keys: $STENSWF_CONFIG_KEYS" >&2
       return 1 ;;
  esac

  env=$(stenswf_config_env "$key")
  val="${!env:-}"
  [ -n "$val" ] || val=$(git config --local --get "stenswf.$key" 2>/dev/null) || true
  [ -n "$val" ] || val=$(git config --global --get "stenswf.$key" 2>/dev/null) || true
  [ -n "$val" ] || val="$def"

  local a ok=""
  for a in $allowed; do [ "$a" != "$val" ] || ok=1; done   # exact membership
  if [ -n "$allowed" ] && [ -z "$ok" ]; then
    echo "stenswf_config: invalid $key '$val'; allowed values: $allowed" >&2
    return 1
  fi
  printf '%s\n' "$val"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    --sources) shift; stenswf_config_sources "$@" ;;
    *) stenswf_config "$@" ;;
  esac
fi
