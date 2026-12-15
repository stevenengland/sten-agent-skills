#!/usr/bin/env bash
# stenswf policy reader. Source it for `stenswf_config <key>`, or run
# `config.sh <key>`. Contract: plugins/stenswf/README.md#policy-configuration.
#
# Precedence: STENSWF_<UPPER_SNAKE> env (non-empty), the clone's git config,
# the global git config, then a default that reproduces today's behaviour.
# Unknown keys and invalid values exit 1 and name what is allowed.
# `tiers` resolves per entry across sources; this prints only the first
# non-empty one (references/subagent-tiers.md#overrides).

STENSWF_CONFIG_KEYS="publishPrBody publishIssueComment publishTrailers idLabels ciMode baseRef prScope tiers"

stenswf_config() {
  local key="${1:-}" def allowed env val
  case "$key" in
    publishPrBody|publishIssueComment|publishTrailers|idLabels)
             def=true;  allowed="true false" ;;
    ciMode)  def=watch; allowed="watch final-only skip" ;;
    prScope) def=slice; allowed="slice prd" ;;
    baseRef|tiers) def=""; allowed="" ;;
    *) echo "stenswf_config: unknown key '$key'; allowed keys: $STENSWF_CONFIG_KEYS" >&2
       return 1 ;;
  esac

  env="STENSWF_$(printf '%s' "$key" | sed 's/\([A-Z]\)/_\1/g' | tr '[:lower:]' '[:upper:]')"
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
  stenswf_config "$@"
fi
