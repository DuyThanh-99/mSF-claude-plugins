# shellcheck shell=bash
ML_HOME="${ML_HOME:-$HOME/.manabie-local}"
ML_CODE="${ML_CODE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export ML_HOME ML_CODE
source "$ML_CODE/../lib/local-org.bash"
source "$ML_CODE/../lib/env.bash"
_given_org="${ORG_ALIAS:-}"   # ORG_ALIAS=... in front of the command; config.env must not overwrite it
# shellcheck disable=SC1091
set -a   # export every config value, so node/python steps see what bash sees
source "$ML_HOME/config.env"
set +a
_sourced_org="${ORG_ALIAS:-}"
ORG_ALIAS=$(mlocal_effective_org "$_given_org")
# The guard reads config.env as text, bash runs it. Stop when that gives two different orgs.
if [ -z "$_given_org" ] && [ -n "$_sourced_org" ] && [ "$_sourced_org" != "$ORG_ALIAS" ]; then
  echo "mlocal: ORG_ALIAS in $ML_HOME/config.env can't be read ('$_sourced_org' or '$ORG_ALIAS'?). Write ORG_ALIAS=<alias> on a line of its own." >&2
  exit 1
fi
REPO_ROOT="${REPO_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || true)}"   # require_repo reports an empty one
export ORG_ALIAS REPO_ROOT
mkdir -p "$ML_HOME/logs"
export SF_DISABLE_TELEMETRY=true
log()  { printf '\033[1;34m[mlocal]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ok\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m  warn\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m  FAIL\033[0m %s\n' "$*" >&2; exit 1; }
# mlocal and every step call this before they touch the org.
require_local_org() {
  org_is_local "$ORG_ALIAS" || die "$ORG_ALIAS is not a local scratch org; mlocal only works on those"
}
require_repo() {
  [ -n "$REPO_ROOT" ] && [ -f "$REPO_ROOT/sfdx-project.json" ] \
    || die "REPO_ROOT '${REPO_ROOT}' is not the erp-salesforce repo; run from inside it or set REPO_ROOT in config.env"
}
# A step that ignored an argument would write although the caller asked for something else (--dry-run, a typo).
no_args() { [ $# = 0 ] || { echo "mlocal: unexpected argument '$1'; this step takes none" >&2; exit 2; }; }
# Replace literal text in a file in place (same on macOS and Linux; no sed -i '' / -i differences).
# Both sides are literal, so values with # & / \ are safe. 4th arg "all" replaces every match.
# Warns when the text is not in the file (the repo file changed), instead of silently doing nothing.
replace_literal() {
  local f=$1
  OLD=$2 NEW=$3 ALL=${4:-} perl -0pi -e '$c = $ENV{ALL} ? s/\Q$ENV{OLD}\E/$ENV{NEW}/g : s/\Q$ENV{OLD}\E/$ENV{NEW}/; END { exit($c ? 0 : 3) }' "$f" \
    || warn "expected text not found in ${f##*/}: $2"
}
# A value as it goes between the quotes of a SOQL or Apex string.
soql_quote() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e "s/'/\\\\'/g"; }
# fill_apex <template> <output> <placeholder> <value> ...: the values become string contents, whatever they contain
fill_apex() {
  local out=$2
  cp "$1" "$out" || die "could not write $out"
  shift 2
  while [ $# -gt 0 ]; do replace_literal "$out" "$1" "$(soql_quote "$2")" all; shift 2; done
}
# The message in an sf --json answer that reports an error.
sf_error() { { jq -r '.message // "no answer from sf"' <<<"${1:-null}" 2>/dev/null || echo "no answer from sf"; } | tr -s '\n' ' '; }
sfq()  { sf data query -o "$ORG_ALIAS" --json -q "$1" 2>/dev/null; }
sfq_tooling() { sf data query -o "$ORG_ALIAS" --use-tooling-api --json -q "$1" 2>/dev/null; }
# Print the row count of an answer. A failed query (expired session, ...) is not 0 rows: say why and return 1.
# Callers must stop then: n=$(sfq_count "...") || exit 1
row_count() {
  [ "$(jq -r '.status' <<<"${1:-null}" 2>/dev/null)" = 0 ] && { jq -r '.result.totalSize // 0' <<<"$1"; return; }
  printf '\033[1;31m  FAIL\033[0m query on %s: %s\n' "$ORG_ALIAS" "$(sf_error "$1")" >&2
  return 1
}
sfq_count() { row_count "$(sfq "$1")"; }
sfq_tooling_count() { row_count "$(sfq_tooling "$1")"; }
# Run an apex file and print its MLOCAL debug lines, decoded. When the Apex doesn't compile or throws,
# print the error on stderr and return 1 (the lines logged before the exception are still printed).
apex_report() {
  local out
  out=$(sf apex run -o "$ORG_ALIAS" -f "$1" --json 2>/dev/null)
  jq -r '(.result // .data // {}).logs // ""' <<<"$out" 2>/dev/null \
    | grep "USER_DEBUG.*MLOCAL" | sed -e 's/^.*USER_DEBUG|\[[0-9]*\]|DEBUG|//' -e 's/&#124;/|/g' -e 's/^MLOCAL|//'
  [ "$(jq -r '.status' <<<"$out" 2>/dev/null)" = 0 ] && return 0
  printf '\033[1;31m  FAIL\033[0m %s: %s\n' "${1##*/}" "$(sf_error "$out")" >&2
  return 1
}
# The location test students are created in: STUDENT_LOCATION_PID, else a row every developer shares.
student_location() {
  [ -n "${STUDENT_LOCATION_PID:-}" ] && { echo "$STUDENT_LOCATION_PID"; return; }
  warn "STUDENT_LOCATION_PID is not set: using TLocation2026Local1, which other developers' syncs also point at their orgs" >&2
  echo TLocation2026Local1
}
