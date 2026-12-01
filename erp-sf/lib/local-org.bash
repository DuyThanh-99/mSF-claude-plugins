# shellcheck shell=bash
# The one definition of a "local scratch org", shared by hooks/guard-shared-org.sh, bin/sf-demo and
# skills/demo/demo-kit.mjs (which calls `org-is-local`). Source it; runs under macOS /bin/bash 3.2.
#
# An org is local when its alias starts with one of the local_org_prefixes plugin option's prefixes
# (default local_), or its username (the alias resolved through ~/.sfdx/alias.json) ends in @example.com.

LOCAL_ORG_ALIAS_MAP=""   # lines "alias<TAB>username", loaded once
local_org_load() {
  [[ -n "${LOCAL_ORG_LOADED:-}" ]] && return 0
  LOCAL_ORG_LOADED=1
  [[ -f "$HOME/.sfdx/alias.json" ]] && command -v jq >/dev/null 2>&1 \
    && LOCAL_ORG_ALIAS_MAP=$(jq -r '.orgs // {} | to_entries[] | "\(.key)\t\(.value)"' "$HOME/.sfdx/alias.json" 2>/dev/null)
  return 0
}

org_is_local() {  # $1 = alias or username; exit 0 when local
  local t=$1 username=$1 a u pre prefixes
  [[ -z "$t" ]] && return 1
  local_org_load
  if [[ "$t" != *@* ]]; then
    while IFS=$'\t' read -r a u; do [[ "$a" == "$t" ]] && { username=$u; break; }; done <<<"$LOCAL_ORG_ALIAS_MAP"
  fi
  [[ "$username" == *@example.com ]] && return 0
  IFS=',' read -r -a prefixes <<<"${CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES:-local_}"
  for pre in ${prefixes[@]+"${prefixes[@]}"}; do
    pre="${pre// /}"; [[ -n "$pre" && "$t" == "$pre"* ]] && return 0
  done
  return 1
}

# Run as a script: `bash local-org.bash <org>` exits 0 when local, 1 otherwise (used by demo-kit.mjs).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then org_is_local "${1:-}"; exit $?; fi
