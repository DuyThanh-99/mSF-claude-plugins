#!/usr/bin/env bash
# Creates a student that syncs to staging (unique username, Main Location, grade) and waits for the sync log.
# usage: 60-student.bash [--if-missing] [LocationPartnerId]
#   --if-missing: do nothing when a student made by this step has already synced (mlocal all uses it)
set -uo pipefail
source "${ML_CODE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/lib/common.bash"
if_missing=""; [ "${1:-}" = "--if-missing" ] && { if_missing=1; shift; }
case "${1:-}" in -*) bad=1 ;; *) bad="" ;; esac
[ -z "$bad" ] && [ $# -le 1 ] || { echo "usage: mlocal student [LocationPartnerId]   (one id, in quotes when it has a space; got: $*)" >&2; exit 2; }
require_local_org
if [ -n "$if_missing" ]; then
  q=$(sfq "SELECT MANAERP__Contact__c FROM MANAERP__Contact_Sync_To_Manabie_Log__c WHERE MANAERP__Status__c='Success' AND MANAERP__Contact__r.FirstName='ML' AND MANAERP__Contact__r.MANAERP__Username__c LIKE 'ml%' ORDER BY CreatedDate DESC LIMIT 1")
  [ "$(jq -r '.status' <<<"$q")" = 0 ] || die "could not check for an existing synced student: $(sf_error "$q")"
  id=$(jq -r '.result.records[0].MANAERP__Contact__c // ""' <<<"$q")
  [ -n "$id" ] && { log "Student: create + sync"; ok "already have a synced student: $id (mlocal student makes another)"; exit 0; }
fi
LOC="${1:-$(student_location)}"
log "Student: create + sync (location $LOC)"
n=$(sfq_count "SELECT Id FROM Account WHERE MANAERP__Partner_Internal_Id__c='$(soql_quote "$LOC")'") || exit 1
[ "$n" -ge 1 ] \
  || die "this org has no location with partner id '$LOC'. Create it (Account, type Center), or use one it has that staging knows too"
TS=$(date +%s)
fill_apex "$ML_CODE/steps/60-student.apex" "$ML_HOME/logs/60-student.run.apex" __TS__ "$TS" __GRADE__ "$STUDENT_GRADE_PID" __LOC__ "$LOC"
res=$(apex_report "$ML_HOME/logs/60-student.run.apex")
id=$(sed -n 's/^student|//p' <<<"$res"); why=$(sed -n 's/^error|//p' <<<"$res")
[ -n "$id" ] || die "student not created${why:+: $why}"
for i in $(seq 1 20); do
  q=$(sfq "SELECT MANAERP__Status__c, MANAERP__Error_Message__c FROM MANAERP__Contact_Sync_To_Manabie_Log__c WHERE MANAERP__Contact__c='$id' ORDER BY CreatedDate DESC LIMIT 1")
  if [ "$(jq -r '.status' <<<"${q:-null}" 2>/dev/null)" = 0 ]; then s=$(jq -r '.result.records[0].MANAERP__Status__c // "pending"' <<<"$q")
  else s="could not read it: $(sf_error "$q")"; fi   # keep polling: the student exists, and this may pass
  [ "$s" = "Success" ] && { ok "synced: $id"; break; }
  sleep 3
done
[ "$s" = "Success" ] || die "student $id not synced (latest log: $s) - see Contact_Sync_To_Manabie_Log__c"
url=$(sf org open -o "$ORG_ALIAS" -r --url-only --json 2>/dev/null | jq -r '.result.url' | sed 's#/secur/.*##')
echo "Student: $url/lightning/r/Contact/$id/view"
