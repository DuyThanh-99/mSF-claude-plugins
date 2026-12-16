# shellcheck shell=bash disable=SC2034
# Shared by the test suites. Every suite gets a throwaway HOME and ML_HOME, and never contacts an org.
# Runs under macOS /bin/bash 3.2.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PLUGIN="$ROOT/erp-sf"
T=$(mktemp -d "${TMPDIR:-/tmp}/erp-sf-test.XXXXXX"); T=$(cd "$T" && pwd -P)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" ML_HOME="$T/ml"
# git exports these to hooks in a linked worktree; with them a suite's own "git init" and commits hit the real repo
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX
export GIT_CONFIG_GLOBAL=/dev/null
unset SF_TARGET_ORG SFDX_DEFAULTUSERNAME ORG_ALIAS REPO_ROOT ERP_SF_LOCAL_ORG ERP_SF_LOCAL_ORG_PREFIXES \
  CLAUDE_PLUGIN_OPTION_LOCAL_ORG CLAUDE_PLUGIN_OPTION_LOCAL_ORG_PREFIXES CLAUDE_PLUGIN_OPTION_SHARED_READ_ORGS
mkdir -p "$HOME/.sfdx" "$HOME/.sf" "$ML_HOME"

PASS=0; FAILS=0
pass() { PASS=$((PASS + 1)); }
flunk() { FAILS=$((FAILS + 1)); printf 'FAIL  %s\n' "$*"; }
is() { if [ "$1" = "$2" ]; then pass; else flunk "$3: expected '$2', got '$1'"; fi; }
has() { case "$1" in *"$2"*) pass ;; *) flunk "$3: expected to find '$2' in: $(printf '%s' "$1" | head -c 600)" ;; esac; }
hasnt() { case "$1" in *"$2"*) flunk "$3: did not expect '$2'" ;; *) pass ;; esac; }
summary() { echo "$(basename "$0"): $PASS passed, $FAILS failed"; [ "$FAILS" -eq 0 ]; }

# Several tools put /usr/local/bin and Homebrew first on PATH, which would bring the real sf or npx back ahead of
# a stub. Run a copy without that line, next to a link to lib/.
without_path_line() {  # script copy
  mkdir -p "$(dirname "$2")"; grep -v '^export PATH=' "$1" > "$2"; chmod +x "$2"
  ! grep -E 'PATH=.*(/usr/local|/opt/homebrew)' "$2" || { echo "$2 would still find the real sf" >&2; exit 1; }
}

# alias -> username, and what sf records about the org
org() {  # alias username isScratch
  local f="$HOME/.sfdx/alias.json"
  [ -f "$f" ] || echo '{"orgs":{}}' > "$f"
  jq --arg a "$1" --arg u "$2" '.orgs[$a] = $u' "$f" > "$f.new" && mv "$f.new" "$f"
  printf '{"username":"%s","isScratch":%s}\n' "$2" "$3" > "$HOME/.sfdx/$2.json"
}
default_org_is() { if [ -n "$1" ]; then printf '{"target-org":"%s"}\n' "$1" > "$HOME/.sf/config.json"; else rm -f "$HOME/.sf/config.json"; fi; }
config_org_is() { printf 'ORG_ALIAS=%s\n' "$1" > "$ML_HOME/config.env"; }
org local_manabie test-abc@example.com true
org local_custom me@custom.scratch true      # scratch org with its own username
org my_scratch me2@custom.scratch true
org local_uat admin@partner.com.uat false    # local-looking alias of a sandbox
org staging admin@corp.example.org false
org preprod admin@corp.example.org.preprod false
