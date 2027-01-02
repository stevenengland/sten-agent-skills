#!/usr/bin/env bash
# stenswf policy reader. Source it for `stenswf_config <key>`, or run
# `config.sh <key>`. Contract: plugins/stenswf/README.md#policy-configuration.
#
# Precedence: STENSWF_<UPPER_SNAKE> env (non-empty), the clone's git config,
# the global git config, then a default that reproduces today's behaviour.
# Unknown keys and invalid values exit 1 and name what is allowed. `tiers`
# resolves per entry, so only `stenswf_config_sources tiers` reads it.

STENSWF_CONFIG_KEYS="publishPrBody publishIssueComment publishTrailers idLabels ciMode baseRef prScope ownerReview tiers batchSize"

stenswf_config() {
  local key="${1:-}" def allowed env val
  case "$key" in
    publishPrBody|publishIssueComment|publishTrailers|idLabels)
             def=true;  allowed="true false" ;;
    ciMode)  def=watch; allowed="watch final-only skip" ;;
    prScope) def=slice; allowed="slice prd" ;;
    ownerReview) def=capstone; allowed="capstone slice" ;;
    baseRef) def="";    allowed="" ;;
    batchSize) def=10;  allowed="" ;;
    tiers)   echo "stenswf_config: read tiers with stenswf_config_sources tiers" >&2; return 1 ;;
    *) echo "stenswf_config: unknown key '$key'; allowed keys: $STENSWF_CONFIG_KEYS" >&2
       return 1 ;;
  esac

  env="STENSWF_$(printf '%s' "$key" | sed 's/\([A-Z]\)/_\1/g' | tr '[:lower:]' '[:upper:]')"
  val="${!env:-}"
  [ -n "$val" ] || val=$(git config --local --get "stenswf.$key" 2>/dev/null) || true
  [ -n "$val" ] || val=$(git config --global --get "stenswf.$key" 2>/dev/null) || true
  [ -n "$val" ] || val="$def"

  case "$key:$val" in   # a positive whole number, one spelling: no sign, no leading zero
    batchSize:0*|batchSize:*[!0-9]*)
      echo "stenswf_config: invalid batchSize '$val'; allowed values: a positive whole number" >&2
      return 1 ;;
  esac
  local a ok=""
  for a in $allowed; do [ "$a" != "$val" ] || ok=1; done   # exact membership
  if [ -n "$allowed" ] && [ -z "$ok" ]; then
    echo "stenswf_config: invalid $key '$val'; allowed values: $allowed" >&2
    return 1
  fi
  printf '%s\n' "$val"
}

# Each non-empty source of <key> as `<label>\t<value>`, highest first.
stenswf_config_sources() {
  local env="STENSWF_$(printf '%s' "$1" | sed 's/\([A-Z]\)/_\1/g' | tr '[:lower:]' '[:upper:]')" v
  [ -z "${!env:-}" ] || printf 'env\t%s\n' "${!env}"
  v=$(git config --local --get "stenswf.$1" 2>/dev/null) && [ -n "$v" ] && printf 'git local\t%s\n' "$v"
  v=$(git config --global --get "stenswf.$1" 2>/dev/null) && [ -n "$v" ] && printf 'git global\t%s\n' "$v"
  return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  stenswf_config "$@"
fi
