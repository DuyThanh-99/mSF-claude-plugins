# shellcheck shell=bash
# Setup shared by the bin/ tools, mlocal and org-queries.sh. Source it; runs under macOS /bin/bash 3.2.

# Make a program installed through nvm available: those installs are not on a non-login PATH.
# ensure_program node   -> exit 0 when it can be run afterwards
ensure_program() {
  local b
  command -v "$1" >/dev/null 2>&1 && return 0
  # shellcheck disable=SC2012
  b=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)
  [[ -n "$b" ]] && export PATH="$b:$PATH"
  command -v "$1" >/dev/null 2>&1
}

# cd to the root of the repo you are in, when it has the given path (a file or folder only erp-salesforce has).
enter_repo() {  # $1 = path that must exist there
  local root
  root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "Run inside erp-salesforce." >&2; return 2; }
  cd "$root" || return 2
  [[ -e "$1" ]] || { echo "No $1 in $root; is this erp-salesforce?" >&2; return 2; }
}

# The commit this branch left develop at.
develop_base() {
  git merge-base HEAD origin/develop 2>/dev/null || git merge-base HEAD develop 2>/dev/null \
    || { echo "Cannot find develop to diff against: git fetch origin develop." >&2; return 2; }
}
