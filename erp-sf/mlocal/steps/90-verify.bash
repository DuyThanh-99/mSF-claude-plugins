#!/usr/bin/env bash
set -uo pipefail
source "${ML_CODE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/lib/common.bash"
no_args "$@"
require_local_org
log "Verify"
fails=0
chk() { if [ "$2" = "1" ]; then ok "$1"; else printf '\033[1;31m  FAIL\033[0m %s\n' "$1"; fails=$((fails+1)); fi; }
rows() {  # label, test operator, number, query
  local n r=0
  n=$(sfq_count "$4") || { chk "$1: could not check" 0; return; }
  test "$n" "$2" "$3" && r=1
  chk "$1" $r
}
p=$(apex_report "$ML_CODE/steps/90-probe.apex")
echo "$p" | grep -q "probe|400|.*missing_student_id" && r=1 || r=0; chk "authenticated callout (JWT) -> 400 missing_student_id" $r
rows "exactly one current academic year" = 1 "SELECT Id FROM MANAERP__Academic_Year__c WHERE MANAERP__Current_Academic_Year__c=true"
rows "products on current AY, still available" -ge 1 "SELECT Id FROM MANAERP__Product__c WHERE MANAERP__Available_Until__c >= TODAY AND MANAERP__Academic_Year__r.MANAERP__Current_Academic_Year__c=true"
rows "billing period covers today" -ge 1 "SELECT Id FROM MANAERP__Billing_Period__c WHERE MANAERP__Start_Date__c <= TODAY AND MANAERP__End_Date__c >= TODAY"
rows "product locations at a Center" -ge 1 "SELECT Id FROM MANAERP__Product_Location__c WHERE MANAERP__Account__r.MANAERP__Location_Type__c='Center'"
rows "grade $STUDENT_GRADE_PID exists" -ge 1 "SELECT Id FROM MANAERP__Grade__c WHERE MANAERP__Partner_Internal_Id__c='$(soql_quote "$STUDENT_GRADE_PID")'"
rows "test student exists (run: mlocal student)" -ge 1 "SELECT Id FROM Contact WHERE MANAERP__Main_Location__c != null"
rows "a student synced successfully" -ge 1 "SELECT Id FROM MANAERP__Contact_Sync_To_Manabie_Log__c WHERE MANAERP__Status__c='Success'"
exit $fails
