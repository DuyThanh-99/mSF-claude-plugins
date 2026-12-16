#!/usr/bin/env bash
# PreToolUse(Bash): commits, amends and pushes are the user's to trigger, so ask first.
# Matches git by any path (/usr/bin/git), quoted or from $(which git), after any global options (-C dir,
# -c k=v, --no-pager, --git-dir=x, --work-tree x), with values quoted, unquoted or from $(...), and inside
# bash -c "..." / sh -c '...', plus git subtree push and git lfs push. Merges and gh are out of scope.
# It matches text, so a command that only mentions "git push" asks too. Cases: tests/guards.sh.
set -u
export PATH="/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

input=$(cat)
if ! command -v jq >/dev/null 2>&1 || ! cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null); then
  cmd=${input//\\\"/\"}; cmd=${cmd//\\n/$'\n'}   # no jq, or input it can't read: match on the raw JSON text, which errs toward asking
fi
[[ "$cmd" == *commit* || "$cmd" == *push* ]] || exit 0
[[ "$cmd" == *\\$'\n'* ]] && cmd=${cmd//\\$'\n'/ }   # line continuations

dq='"[^"]*"'; sq="'[^']*'"; sub='\$\([^)]*\)'
val="(${dq}|${sq}|${sub}|\\\\.|[^[:space:];&|\"'\\])+"          # one shell word, quoted parts and "\ " included
opt="[[:space:]]+((-C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env)[[:space:]]+${val}|-${val})"
end="([][[:space:];&|)(<>\"'\`,]|\$)"
re="(^|[;&|(\`\"'[:space:]\\])([^[:space:];&|()\`\"']*/)?git[\"')]?(${opt})*[[:space:]]+[\"']?((subtree|lfs)[[:space:]]+)?(commit|push)${end}"
list="[\"']git[\"'][[:space:]]*,.*[\"'](commit|push)[\"']"                       # ["git", "push"] in Python or Node
var='=["'"'"']?([^[:space:]]*/)?git["'"'"']?([[:space:];&|]|$).*\$\{?[A-Za-z_]+\}?[[:space:]]+(commit|push)([[:space:];&|]|$)'   # G=git; $G push
if [[ "$cmd" =~ $re || "$cmd" =~ $list || "$cmd" =~ $var ]]; then
  [[ "${BASH_REMATCH[0]}" =~ (commit|push)[^a-z]*$ ]]
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"erp-sf guard: git %s runs only when you asked for it in this conversation. Approve only if you did."}}\n' "${BASH_REMATCH[1]:-commit or push}"
fi
exit 0
