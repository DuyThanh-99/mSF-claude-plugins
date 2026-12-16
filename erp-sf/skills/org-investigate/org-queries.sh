#!/usr/bin/env bash
# Read-only evidence collection from a shared or customer Salesforce org.
#   org-queries.sh <alias> <queries-file> <out-dir> [login-url]
# Logs in first when <alias> is not connected (opens the browser; the user signs in), then runs every
# query in the same process, because some orgs (preprod) expire CLI sessions within minutes.
# queries-file lines:  <name> | soql | SELECT ...
#                      <name> | tooling | SELECT ...
#                      <name> | installed
#                      <name> | describe | <SObject API name>
# Anything else is refused: this script never writes to the org.
set -uo pipefail
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:$PATH"
# shellcheck source=../../lib/env.bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../lib" && pwd)/env.bash"
ensure_program sf || { echo "sf (Salesforce CLI) not found." >&2; exit 2; }

alias_="${1:?alias}"; qfile="${2:?queries file}"; out="${3:?out dir}"; url="${4:-}"
mkdir -p "$out"
if ! sf org display -o "$alias_" --json >/dev/null 2>&1; then
  [ -n "$url" ] || { echo "Org '$alias_' is not connected; pass its login URL as the 4th argument." >&2; exit 2; }
  echo "Signing in to $alias_ at $url: finish the login in the browser." >&2
  sf org login web -a "$alias_" -r "$url" >/dev/null || { echo "Login failed." >&2; exit 2; }
fi

trim() { sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<<"$1"; }   # not xargs, which stops at an apostrophe
fail=0
while IFS='|' read -r name kind body || [ -n "$name$kind$body" ]; do   # read fails on a last line without a newline
  name=$(trim "$name"); kind=$(trim "$kind"); body=$(trim "$body")
  [[ -z "$name$kind$body" || "$name" == \#* ]] && continue
  [ -n "$name" ] || { echo "refused (no name): $kind | $body" >&2; fail=1; continue; }
  f="$out/$name.json"; err="$out/$name.err"   # separate: sf prints update warnings to stderr, and the JSON is evidence
  case "$kind" in
    soql|tooling)
      if ! [[ "$body" =~ ^[[:space:]]*[Ss][Ee][Ll][Ee][Cc][Tt][[:space:]] ]]; then echo "refused (not a SELECT): $name" >&2; fail=1; continue; fi
      flag=(); [ "$kind" = tooling ] && flag=(--use-tooling-api)
      sf data query -o "$alias_" ${flag[@]+"${flag[@]}"} --json -q "$body" > "$f" 2> "$err" ;;
    installed) sf package installed list -o "$alias_" --json > "$f" 2> "$err" ;;
    describe)  sf sobject describe -o "$alias_" -s "$body" --json > "$f" 2> "$err" ;;
    *) echo "refused (unknown kind '$kind'): $name" >&2; fail=1; continue ;;
  esac
  st=$(jq -r '.status // 1' "$f" 2>/dev/null); n=$(jq -r '.result.totalSize // (.result|length) // ""' "$f" 2>/dev/null)
  if [ "$st" = 0 ]; then echo "ok    $name ${n:+($n)}"; rm -f "$err"
  else
    msg=$(jq -r '.message // empty' "$f" 2>/dev/null | head -c 200); [ -n "$msg" ] || msg=$(head -c 200 "$err" | tr '\n' ' ')
    echo "FAIL  $name: $msg"; fail=1
  fi
done < "$qfile"
exit $fail
