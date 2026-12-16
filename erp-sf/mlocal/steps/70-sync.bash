#!/usr/bin/env bash
# Maps this org's ids onto staging (repo's sync-local-data), then pushes billing master + product offerings.
# Run right before any action that hits the Manabie backend.
# usage: 70-sync.bash [--map-only]
# exit: 0 all done; 1 the id mapping failed or was not started; 2 staging has our ids, but a push failed
set -uo pipefail
source "${ML_CODE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/lib/common.bash"
case "$#:${1:-}" in 0:|1:--map-only) ;; *) die "usage: mlocal sync [--map-only]   (got: $*)" ;; esac
require_local_org
require_repo
log "Sync: make sync-local-data"
# The repo scripts need python3 with requests; Homebrew's, first on PATH, usually has none and macOS's does.
p=$PATH; python3 -c 'import requests' >/dev/null 2>&1 || p="/usr/bin:$PATH"
# They query the default org, so make that this run's org.
out=$(cd "$REPO_ROOT" && PATH="$p" SF_TARGET_ORG="$ORG_ALIAS" make sync-local-data 2>&1); rc=$?
echo "$out" | tail -4
# The repo scripts print "Failed to execute SQL: <status>" and the reply, then exit 0, so make's status is not enough.
# One line per failure: that line and the reply, up to the next result.
rejected=$(LC_ALL=C awk '/Failed to execute SQL/ { if (b) print b; b = $0; next }
  /SQL executed successfully|sync completed!/ { if (b) print b; b = "" }
  b { b = b " " $0 } END { if (b) print b }' <<<"$out")
other=$(grep -v sf_course_offering_pk <<<"$rejected")
if [ -n "$other" ]; then cut -c1-500 <<<"$other"; die "sync-local-data: staging refused the id updates above"; fi
case "$out" in
  *sf_course_offering_pk*) warn "course offering step hit known duplicate key (ignored)" ;;
  *) [ $rc = 0 ] || die "sync-local-data failed" ;;
esac
if [ "${1:-}" = "--map-only" ]; then exit 0; fi
log "Sync: staging knows our ids? push billing + product offerings"
rc=0
res=$(apex_report "$ML_CODE/steps/70-sync.apex") || rc=2
tmpb=$(mktemp "${TMPDIR:-/tmp}/mlocal-offerings.XXXXXX"); batch="$tmpb.apex"   # GNU mktemp -t needs XXXXXX
off=0; while :; do   # batches of 5; a short one is the last
  sed "s/__OFFSET__/$off/" "$ML_CODE/steps/71-offerings.apex" > "$batch"
  r=$(apex_report "$batch") || rc=2
  res="$res"$'\n'"$r"
  grep -q "seen=5|" <<<"$r" || break
  off=$((off + 5))
done
rm -f "$batch" "$tmpb"
echo "$res"
if grep -q "^offering-" <<<"$res"; then warn "some offerings failed (see above)"; rc=2; fi
[ -z "$(grep -E "^known" <<<"$res" | grep -vF 'missing=()')" ] || warn "staging does not know some ids (missing=...)"
exit $rc
