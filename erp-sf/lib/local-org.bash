# shellcheck shell=bash
# The one definition of a "local scratch org", and of which org the tools use by default. Sourced by
# hooks/guard-shared-org.sh, bin/sf-demo, bin/sf-mcp and mlocal/lib/common.bash; run as a script by
# skills/demo/demo-kit.mjs and the mlocal Node and Python steps. Runs under macOS /bin/bash 3.2.
#
# An org is local when it is a scratch org: sf recorded isScratch in ~/.sfdx/<username>.json, or its
# username ends in @example.com (the scratch default). The alias name alone proves nothing: "local_x" may
# point at a sandbox. Only an alias sf doesn't know yet is judged by the local_org_prefixes option.
#
# The plugin options reach hooks as CLAUDE_PLUGIN_OPTION_*, but not the commands Claude runs in Bash, so
# hooks/export-options.sh exports them there as ERP_SF_*.

default_local_org() { echo "${ERP_SF_LOCAL_ORG:-${CLAUDE_PLUGIN_OPTION_LOCAL_ORG:-local_manabie}}"; }

# The org mlocal uses: an ORG_ALIAS= given for the run, else config.env, else the local_org option.
mlocal_effective_org() {  # $1 = ORG_ALIAS given for the run ("" for none)
  local f="${ML_HOME:-$HOME/.manabie-local}/config.env" o=${1:-}
  [[ -z "$o" && -f "$f" ]] && o=$(sed -nE "s/^[[:space:]]*(export[[:space:]]+)?ORG_ALIAS=[\"']?([^\"'[:space:]#;]*).*/\2/p" "$f" | tail -1)
  echo "${o:-$(default_local_org)}"
}

LOCAL_ORG_ALIAS_MAP=""   # lines "alias<TAB>username", loaded once
local_org_load() {
  [[ -n "${LOCAL_ORG_LOADED:-}" ]] && return 0
  LOCAL_ORG_LOADED=1
  local f="$HOME/.sfdx/alias.json"
  [[ -f "$f" ]] || return 0
  if command -v jq >/dev/null 2>&1; then
    LOCAL_ORG_ALIAS_MAP=$(jq -r '.orgs // {} | to_entries[] | "\(.key)\t\(.value)"' "$f" 2>/dev/null)
  else   # without this, every alias would look unknown and its prefix alone would decide
    LOCAL_ORG_ALIAS_MAP=$(tr ',' '\n' < "$f" | sed -nE 's/.*"([^"]+)"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1'$'\t''\2/p')
  fi
  return 0
}

org_username() {  # prints the username of an alias (or the username itself); nothing when sf doesn't know it
  local a u
  [[ "$1" == *@* ]] && { echo "$1"; return; }
  local_org_load
  while IFS=$'\t' read -r a u; do [[ "$a" == "$1" ]] && { echo "$u"; return; }; done <<<"$LOCAL_ORG_ALIAS_MAP"
}

org_is_local() {  # $1 = alias or username; exit 0 when local
  local t=$1 username pre prefixes
  [[ -z "$t" ]] && return 1
  local_org_load   # here, not only inside $(...), so the map is loaded once
  username=$(org_username "$t")
  if [[ -n "$username" ]]; then
    [[ "$username" == *@example.com ]] && return 0
    grep -Eq '"isScratch"[[:space:]]*:[[:space:]]*true' "$HOME/.sfdx/$username.json" 2>/dev/null
    return
  fi
  IFS=',' read -r -a prefixes <<<"${ERP_SF_LOCAL_ORG_PREFIXES:-${CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES:-local_}}"
  for pre in ${prefixes[@]+"${prefixes[@]}"}; do
    pre="${pre// /}"; [[ -n "$pre" && "$t" == "$pre"* ]] && return 0
  done
  return 1
}

# Run as a script: `bash local-org.bash <org>` exits 0 when local, 1 otherwise;
# `bash local-org.bash --default` prints the local_org option;
# `bash local-org.bash --mlocal-org` prints the org mlocal uses (ORG_ALIAS in the environment, config.env, the option).
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  [[ "${1:-}" == --default ]] && { default_local_org; exit 0; }
  [[ "${1:-}" == --mlocal-org ]] && { mlocal_effective_org "${ORG_ALIAS:-}"; exit 0; }
  org_is_local "${1:-}"; exit $?
fi
