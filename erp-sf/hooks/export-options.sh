#!/usr/bin/env bash
# SessionStart: pass the plugin options to the commands Claude runs in Bash. Claude Code gives options to
# hooks only, so without this sf-demo, mlocal and the demo kit would fall back to the defaults while the
# guard used the configured values. Claude Code runs $CLAUDE_ENV_FILE before every Bash command.
set -u
[[ -n "${CLAUDE_ENV_FILE:-}" ]] || exit 0
{
  printf 'export ERP_SF_LOCAL_ORG=%q\n' "${CLAUDE_PLUGIN_OPTION_LOCAL_ORG:-local_manabie}"
  printf 'export ERP_SF_LOCAL_ORG_PREFIXES=%q\n' "${CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES:-local_}"
} >> "$CLAUDE_ENV_FILE"
exit 0
