#!/usr/bin/env bash
# Which orgs count as local, which org the tools use by default, and how the options reach Bash.   tests/local-org.sh
set -u
source "$(dirname "$0")/lib.sh"
LIB="$PLUGIN/lib/local-org.bash"
local_org() { if "$@" /bin/bash "$LIB" "$O"; then pass; else flunk "should be local: $O ($*)"; fi; }
shared()    { if "$@" /bin/bash "$LIB" "$O"; then flunk "should not be local: $O ($*)"; else pass; fi; }
for O in local_manabie local_custom my_scratch test-abc@example.com me@custom.scratch local_not_created_yet; do local_org env; done
for O in local_uat admin@partner.com.uat staging preprod admin@corp.example.org nobody@elsewhere.com unknown_alias ""; do shared env; done

# Without jq the aliases are still looked up: else every one looks unknown, and local_uat passes on its prefix
NOJQ="$T/nojq"; mkdir -p "$NOJQ"
for c in bash tr sed grep; do ln -s "$(command -v $c)" "$NOJQ/$c"; done
for f in pretty compact; do
  [ $f = pretty ] || { jq -c . "$HOME/.sfdx/alias.json" > "$T/alias" && cp "$T/alias" "$HOME/.sfdx/alias.json"; }
  for O in local_manabie local_custom my_scratch local_not_created_yet; do local_org env PATH="$NOJQ"; done
  for O in local_uat staging unknown_alias; do shared env PATH="$NOJQ"; done
done

# prefixes only speak for aliases sf doesn't know
O=dev_x;     local_org env ERP_SF_LOCAL_ORG_PREFIXES="local_, dev_"; local_org env CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES=dev_
O=local_x;   shared env ERP_SF_LOCAL_ORG_PREFIXES=dev_
O=staging;   shared env ERP_SF_LOCAL_ORG_PREFIXES=sta

def() { env "$@" /bin/bash "$LIB" --default; }
is "$(def A=1)" local_manabie "no option"
is "$(def CLAUDE_PLUGIN_OPTION_LOCAL_ORG=hook_org)" hook_org "option in a hook"
is "$(def ERP_SF_LOCAL_ORG=bash_org CLAUDE_PLUGIN_OPTION_LOCAL_ORG=hook_org)" bash_org "option in Bash"

eff() { /bin/bash -c 'source "$1"; mlocal_effective_org "$2"' _ "$LIB" "${1:-}"; }
rm -f "$ML_HOME/config.env"
is "$(eff)" local_manabie "mlocal, no config.env"
is "$(ERP_SF_LOCAL_ORG=opt eff)" opt "mlocal follows the option"
printf 'ORG_ALIAS=   # blank\n' > "$ML_HOME/config.env"; is "$(ERP_SF_LOCAL_ORG=opt eff)" opt "blank in config.env"
printf 'ORG_ALIAS="cfg" # mine\n' > "$ML_HOME/config.env"; is "$(ERP_SF_LOCAL_ORG=opt eff)" cfg "config.env wins over the option"
is "$(ERP_SF_LOCAL_ORG=opt eff given)" given "ORG_ALIAS= on the command wins"

# export-options.sh: hook -> $CLAUDE_ENV_FILE -> Bash
env_file="$T/env"; : > "$env_file"
echo '{}' | CLAUDE_ENV_FILE="$env_file" CLAUDE_PLUGIN_OPTION_LOCAL_ORG="it's \$(touch $T/pwned)" CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES="a_, b_" "$PLUGIN/hooks/export-options.sh"
is "$?" 0 "export-options exit"
# shellcheck disable=SC1090
is "$(source "$env_file"; echo "$ERP_SF_LOCAL_ORG|$ERP_SF_LOCAL_ORG_PREFIXES")" "it's \$(touch $T/pwned)|a_, b_" "options survive quoting"
[ -e "$T/pwned" ] && flunk "an option value was executed" || pass
echo '{}' | env -u CLAUDE_ENV_FILE "$PLUGIN/hooks/export-options.sh"; is "$?" 0 "export-options without an env file"

# sf-mcp refuses full toolsets on anything but local orgs
mkdir -p "$T/mcp" "$T/bin"; ln -s "$PLUGIN/lib" "$T/mcp/lib"; without_path_line "$PLUGIN/bin/sf-mcp" "$T/mcp/bin/sf-mcp"
printf '#!/bin/bash\necho "started $*"\n' > "$T/bin/npx"; chmod +x "$T/bin/npx"
mcp() { OUT=$(PATH="$T/bin:$PATH" /bin/bash "$T/mcp/bin/sf-mcp" "$@" 2>&1 </dev/null); RC=$?; }
refuses() { local o=$1; shift; mcp "$@"; is "$RC" 1 "sf-mcp $*"; has "$OUT" "'$o' is not a local scratch org" "sf-mcp $*"; hasnt "$OUT" started "sf-mcp $*"; }
starts() { mcp "$@"; is "$RC" 0 "sf-mcp $*"; has "$OUT" "started -y @salesforce/mcp@" "sf-mcp $*"; has "$OUT" " $*" "sf-mcp passes on its arguments"; }
refuses staging --orgs staging --toolsets orgs,data
refuses staging --orgs=staging --toolsets=all
refuses staging --orgs staging
refuses local_uat --orgs local_manabie,local_uat --toolsets all
starts --orgs local_manabie --toolsets orgs,data
starts --orgs staging,preprod --toolsets data
starts --orgs=staging --toolsets=data
mcp --toolsets all; is "$RC" 1 "sf-mcp without an org"
summary
