#!/usr/bin/env bash
# PreToolUse(Bash): ask before any command that
#   1. writes to a Salesforce org other than a local scratch org (lib/local-org.bash says which are), or
#   2. reaches the shared Manabie staging backend (mlocal all/sync/student/reset, make sync-local-data),
#      whatever the org: the mapping there is shared and the last writer wins.
#
# Writes: deploy/validate/cancel, delete source, package installs and Dev Hub package changes, data writes,
# anonymous Apex and test runs, trace flags (apex tail log), agent publish/activate, users and passwords,
# permission-set assignment, sandbox create/delete/refresh, non-GET REST calls, changing the default org or
# an alias, repo scripts, make targets that deploy/sync/load, mlocal and its step files, and demos (sf-demo,
# or a demo script run with node: both click through the real UI, dry runs included). Node and Python
# scripts under scripts/ count when they name an org.
#
# How it decides: lib/shell-writes.pl parses the command like a shell would and prints what it writes to;
# this file judges those orgs with lib/local-org.bash. What names the org depends on the program:
#   sf, sf-demo   -o/--target-org/--org, `config set target-org X`, `alias set a=X`
#   make          ORG=/ORG_ALIAS=/USERNAME=/o=/org=
#   scripts       those flags and assignments, or an argument that is a known org
#   mlocal        ORG_ALIAS=, then config.env, then the local_org option (it has no -o)
# A write that names none uses the default org: SF_TARGET_ORG, then .sf/config.json walking up from the
# folder the command has cd'ed to, then ~/.sf.
#
# A hook that fails or times out (10 s) lets the command through, so everything here fails towards asking: no
# jq, input jq can't read, a missing file, or a parser that stops or takes over 6 s all ask about anything
# that looks like a write. Out of reach: what a script file does, and raw HTTP calls such as curl.
# Cases: tests/guards.sh. Runs under macOS /bin/bash 3.2: no associative arrays, no mapfile.
set -u
export PATH="/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

json_str() {  # JSON string literal without jq
  local s=$1
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/ }; s=${s//$'\r'/ }; s=${s//$'\t'/ }
  printf '"%s"' "$s"
}
ask() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":%s}}\n' "$(json_str "erp-sf guard: $1")"
  exit 0
}

# Anything that could be a write names one of these. Most commands don't, and stop here.
hint='sfdx|sf|salesforce/cli|mlocal|make|scripts/|steps/|/demo/|demo-kit|DEMO_[A-Z]+=|sync_local_data|update_sf_|\.(ba|z)?sh'
# A rough test for when the command can't be parsed: it looks at whole lines, with quotes, commas and brackets
# read as spaces, and leans towards asking.
w='(^|[^[:alnum:]_.-])'; e='([[:space:];&|]|$)'
rough="${w}(sf|sfdx|@?salesforce/cli[^[:space:]]*)[[:space:]].*(deploy|push|create|update|upsert|delete|import|bulk|resume|run|execute|install|promote|assign|generate|login|activate|publish|refresh|clone|request|tail|set)"
rough+="|${w}mlocal[[:space:]]+(all|perm|cert|cred|data|fix|sync|student|reset|[\$])|=[^[:space:]]*(mlocal|sf|sfdx|make)${e}"
rough+="|${w}make[[:space:]].*(deploy|push|sync|start|seed|load|import|assign|install|setup|data|delete|test-(class|method)|core-|(build|upgrade|test).* p=|p=.* (build|upgrade|test))"
rough+="|(scripts|steps)/[^[:space:]]+\.(bash|sh)${e}|steps/[^[:space:]]+\.(py|mjs)${e}|[^[:space:]]+\.(ba|z)?sh[[:space:]].*(staging|preprod|@)"
rough+="|scripts/[^[:space:]]+\.(py|[cm]?js)[[:space:]].*(org|staging|preprod|@)|${w}([A-Z_]*ORG|o)=[^[:space:]]+[[:space:]].*scripts/|sf-demo|DEMO_[A-Z]+=|sync_local_data|update_sf_"
ask_roughly() {  # $1 = command text, $2 = why it can't be checked
  awk '/\\$/ { sub(/\\+$/, " "); printf "%s", $0; next } 1' <<<"$1" | tr "\"'\`,()[]\\\\" '          ' | grep -Eq -- "$rough" \
    && ask "$2 Confirm this command does not write to a shared org."
  exit 0
}

input=$(cat)
if command -v jq >/dev/null 2>&1; then
  cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null); ok=$?
  why="the command could not be read, so the target org cannot be checked."
else
  ok=1; why="jq is not installed, so the target org cannot be checked. Install jq (brew install jq)."
fi
if [[ $ok -ne 0 ]]; then   # work on the JSON text itself, with its escapes turned back
  raw=${input//\\n/$'\n'}; raw=${raw//\\t/ }; raw=${raw//\\\"/\"}
  ask_roughly "$raw" "$why"
fi
[[ "$cmd" =~ $hint ]] || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)

lib="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" 2>/dev/null && pwd)"
# shellcheck source=../lib/local-org.bash
source "$lib/local-org.bash" 2>/dev/null || ask_roughly "$cmd" "lib/local-org.bash is missing, so the target org cannot be checked."
local_org_load
known="${LOCAL_ORG_ALIAS_MAP//$'\t'/$'\n'}"$'\n'"${CLAUDE_PLUGIN_OPTION_SHARED_READ_ORGS:-staging,preprod}"; known=${known//,/$'\n'}; known=${known// /}
facts=$(GUARD_CWD="${cwd:-$PWD}" GUARD_ORGS="$known" perl "$lib/shell-writes.pl" <<<"$cmd" 2>/dev/null) && [[ "$facts" == *ok ]] \
  || ask_roughly "$cmd" "this command could not be parsed, so the target org cannot be checked."

seen=$'\n'
judge() {  # $1 = org, $2 = what named it; each org is checked once
  [[ -z "$1" || "$seen" == *$'\n'"$1"$'\n'* ]] && return
  seen+="$1"$'\n'
  [[ "$1" == *'$'* || "$1" == *'`'* || "$1" == *'{}'* ]] && ask "the org in $2 comes from a variable or substitution ('$1'), so it cannot be checked. Confirm it is a local scratch org."
  org_is_local "$1" || ask "this writes to Salesforce and names '$1' ($2), which is not a local scratch org. Shared orgs (staging, preprod, partner sandboxes, prod) are read-only unless you confirm."
}
staging=""; reason=""
while IFS=$'\x1f' read -r type value label; do
  case "$type" in
    T) judge "$value" "$label" ;;
    M) judge "$(mlocal_effective_org "$value")" "the org mlocal will use" ;;
    O) judge "$(default_local_org)" "the local_org option" ;;
    L) [[ "$value" == "$(default_local_org)" || -n "$(org_username "$value")" ]] && org_is_local "$value" \
         && ask "this login points '$value', the alias of a local scratch org, at another org. Use a different alias, or confirm." ;;
    S) staging=1 ;;
    A) [[ -z "$reason" ]] && reason=$value ;;
  esac
done <<<"$facts"
[[ -n "$staging" ]] && ask "this reaches the shared Manabie staging backend: it re-points staging rows at your org or creates records there, and other developers use the same rows. Confirm you want to do that now."
[[ -n "$reason" ]] && ask "$reason"
exit 0
