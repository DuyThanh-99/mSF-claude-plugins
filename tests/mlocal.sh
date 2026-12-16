#!/usr/bin/env bash
# mlocal's org choice, error reporting and step order, and org-queries.sh, with a stub sf.   tests/mlocal.sh
set -u
source "$(dirname "$0")/lib.sh"
ML="$PLUGIN/mlocal/mlocal"
REPO="$T/repo"; BIN="$T/bin"; export ST="$T/state"   # ST/<name> files steer the stub
mkdir -p "$REPO/scripts/data/data" "$REPO/node_modules/playwright" "$BIN" "$ST"
cd "$REPO" || exit 1
git init -q .; echo '{}' > sfdx-project.json; echo '{}' > package.json
# a browser where every selector exists; closing the window or clicking imports the certificate when $ST/imports is there
cat > node_modules/playwright/index.js <<'JS'
const fs = require("fs"), st = (f) => `${process.env.ST}/${f}`;
const act = (what) => async () => { fs.appendFileSync(st("browser.log"), what + "\n"); if (fs.existsSync(st("imports"))) fs.writeFileSync(st("imported"), ""); };
const field = { first: () => field, count: async () => 1, click: act("click"), setInputFiles: act("file"), fill: act("fill") };
const nop = async () => {};
const page = { goto: nop, waitForURL: nop, waitForLoadState: nop, waitForTimeout: nop, screenshot: nop, waitForEvent: act("closed"), frames: () => [{ locator: () => field }] };
module.exports = { chromium: { launch: async () => ({ newContext: async () => ({ newPage: async () => page }), close: nop }) } };
JS
printf '#!/bin/bash\necho "${1:-(none)}" >> "$ST/orgs"\n' > scripts/assign_permission_set_group_to_systemadmin.bash; chmod +x scripts/*.bash
echo '{"records":[{"attributes":{"type":"MANAERP__Subject__c","referenceId":"SubRef1"},"MANAERP__Partner_Internal_Id__c":"s1"},{"attributes":{"type":"MANAERP__Subject__c","referenceId":"SubRef2"},"MANAERP__Partner_Internal_Id__c":"s2"}]}' > scripts/data/data/1-MANAERP__Subject__c.json
src=outside-packages/connections/main/default; mkdir -p "$src/externalCredentials" "$src/namedCredentials"
echo 'SelfSignedCert_05Feb2024_061735 https://staging-manabie.my.salesforce.com {!$Organization.Id} {!$User.MANAERP__Manabie_Id__c}' > "$src/externalCredentials/SF_Manabie_JWT.externalCredential-meta.xml"
echo 'https://admin.staging.manabie.io1' > "$src/namedCredentials/SF_Admin_Manabie_JWT.namedCredential-meta.xml"
echo 'https://web-api.staging-green.manabie.io1' > "$src/namedCredentials/SF_WebAPI_Manabie_JWT.namedCredential-meta.xml"
printf 'sync-local-data:\n\t@echo "synced $$SF_TARGET_ORG" | tee -a "$$ST/make.log"; echo "$$PATH" > "$$ST/make.path"; if [ -f "$$ST/make-says" ]; then cat "$$ST/make-says"; fi; if [ -f "$$ST/make-fails" ]; then cat "$$ST/make-fails"; exit 1; fi\ndelete-scratch start:\n\t@echo $@ >> "$$ST/make.log"\n' > Makefile
echo x > "$T/key.jks"
printf '#!/bin/bash\nexit 0\n' > "$BIN/sleep"; chmod +x "$BIN/sleep"   # the student step polls for a minute

cat > "$BIN/sf" <<'SF'
#!/bin/bash
echo "sf $*" >> "$ST/sf.log"
org=""; file=""; q=""; prev=""
for a in "$@"; do case "$prev" in -o|--target-org) org=$a ;; -f) file=$a ;; -q|--query) q=$a ;; esac; prev=$a; done
echo "${org:-(none)}" >> "$ST/orgs"   # a call without an org would go to the default one
expired() { echo '{"status":1,"name":"INVALID_SESSION_ID","message":"Session expired or invalid"}'; exit 1; }
rows() { echo "{\"status\":0,\"result\":{\"totalSize\":$1,\"records\":[${2:-}]}}"; }
case "$1 $2" in "data query"|"apex run"|"sobject describe"|"api request"|"org open") [ -f "$ST/expired" ] && expired ;; esac
apex_ok() { jq -n --arg l "$1" '{status:0,result:{success:true,compiled:true,logs:$l}}'; }
line() { echo "18:16:29.57 (1)|USER_DEBUG|[1]|DEBUG|MLOCAL&#124;$(echo "$1" | sed 's/|/\&#124;/g')"; }
case "$1 $2" in
  "org display") [ -f "$ST/no-org" ] && expired; echo '{"status":0,"result":{}}' ;;
  "sobject describe") echo '{"status":0,"result":{"fields":[{"name":"MANAERP__Partner_Internal_Id__c","type":"string","createable":true}]}}' ;;
  "api request") for a in "$@"; do case "$a" in @*) body=${a#@} ;; esac; done
    if [ -f "$ST/reject" ]; then jq '[.records[]|{success:false,errors:[{message:"bad row"}]}]' "$body"; else jq '[.records[]|{success:true,id:"new"}]' "$body"; fi ;;
  "org open") echo '{"status":0,"result":{"url":"https://x.my.salesforce.com/secur/frontdoor.jsp?sid=SECRET"}}' ;;
  "project deploy") mkdir -p "$ST/deployed"; cp -R force-app/. "$ST/deployed/"; echo '{"status":0,"result":{"status":"Succeeded"}}' ;;
  "data query")
    case "$q" in
      *"FirstName='ML'"*) if [ -f "$ST/query-fails" ]; then echo '{"status":1,"message":"boom"}'; exit 1; fi
        if [ -f "$ST/synced" ]; then echo '{"status":0,"result":{"totalSize":1,"records":[{"MANAERP__Contact__c":"003OLD"}]}}'
        else echo '{"status":0,"result":{"totalSize":0,"records":[]}}'; fi ;;
      *"FROM Certificate"*) if [ -f "$ST/no-cert" ] && [ ! -f "$ST/imported" ]; then rows 0; else rows 1 '{"Id":"0P1","DeveloperName":"cert"}'; fi ;;
      *"PermissionSetAssignment WHERE PermissionSet.Name"*) if [ -f "$ST/unassigned" ]; then rows 0; else rows 1; fi ;;
      *"Current_Academic_Year__c=true") if [ -f "$ST/no-year" ]; then rows 0; else rows 1; fi ;;
      *"MANAERP__Contact__c='003NEW'"*) [ -f "$ST/log-fails" ] && expired; echo '{"status":0,"result":{"totalSize":1,"records":[{"MANAERP__Status__c":"Success"}]}}' ;;
      *"Partner_Internal_Id__c='Nowhere'"*) echo '{"status":0,"result":{"totalSize":0,"records":[]}}' ;;
      *) echo '{"status":0,"result":{"totalSize":1,"records":[{"Id":"005A"}]}}' ;;
    esac ;;
  "apex run")
    b=$(basename "$file" .apex); cp "$file" "$ST/last-$b.apex" 2>/dev/null
    case "$b" in mlocal-offerings*) b=offerings ;; esac
    if [ -f "$ST/compile-$b" ]; then echo '{"name":"executeCompileFailure","status":1,"message":"Compilation failed at Ln 1, Col 9 with the error:\n\nUnexpected token","data":{"logs":""}}'; exit 1; fi
    if [ -f "$ST/throws-$b" ]; then jq -n --arg l "$(line 'fix|first-half')" '{name:"executeRuntimeFailure",status:1,message:"Execution failed at this code:\n\nSystem.MathException: Divide by 0",data:{logs:$l}}'; exit 1; fi
    case "$b" in
      50-fixups.run) if [ -f "$ST/fix-error" ]; then apex_ok "$(line 'fix-error|billing|bad')"; else apex_ok "$(line 'fix|products|updated=1')"; fi ;;
      60-student.run) if [ -f "$ST/student-error" ]; then apex_ok "$(line 'error|Required fields are missing: [LastName]')"; else apex_ok "$(line 'student|003NEW')"; fi ;;
      70-sync) if [ -f "$ST/missing-ids" ]; then apex_ok "$(line 'known|MASTER_DATA_LOCATION|0/1|missing=(Mars)')"; else apex_ok "$(line 'known|MASTER_DATA_LOCATION|1/1|missing=()')"; fi ;;
      offerings) off=$(sed -nE 's/.*OFFSET ([0-9]+).*/\1/p' "$file"); n=$(( $(cat "$ST/offerings" 2>/dev/null || echo 3) - off )); [ $n -gt 5 ] && n=5; [ $n -lt 0 ] && n=0
        l=$(line "offerings|seen=$n|ok=$n|fail=0"); [ -f "$ST/offering-fails" ] && l="$(line 'offering-fail|P1|no such year')"$'\n'"$l"; apex_ok "$l" ;;
      90-probe) if [ -f "$ST/probe-401" ]; then apex_ok "$(line 'probe|401|')"; exit 0; fi; apex_ok "$(line 'probe|400|{"code":"missing_student_id"}')" ;;
      *) apex_ok "" ;;
    esac ;;
  *) echo '{"status":0,"result":{}}' ;;
esac
SF
chmod +x "$BIN/sf"
export PATH="$BIN:$PATH"

base() { cat > "$ML_HOME/config.env" <<C
ORG_ALIAS=${1-local_manabie}
REPO_ROOT=
JKS_PATH="$T/key.jks"
JKS_PASSWORD=secret
CERT_NAME=cert
JWT_ISS=iss
JWT_ORG_ID=org
JWT_MANABIE_ID=mid
ADMIN_URL=https://a
WEBAPI_URL=https://w
STUDENT_GRADE_PID=18
ACADEMIC_YEAR_PARTNER_ID=${YEAR-mine}
STUDENT_LOCATION_PID=${LOC-MyCenter}
C
}
reset() { rm -rf "$ST"; mkdir -p "$ST"; base; }
cfg() { printf '%s\n' "$1" >> "$ML_HOME/config.env"; }   # the last value of a setting wins
STEPS="$PLUGIN/mlocal/steps"
run() { OUT=$("$@" 2>&1 </dev/null); RC=$?; }
orgs() { sort -u "$ST/orgs" 2>/dev/null | tr '\n' ' '; }   # every org sf or a repo script was given
untouched() { [ ! -e "$ST/sf.log" ] && [ ! -e "$ST/make.log" ] && [ ! -e "$ST/orgs" ]; }

echo "# which org"
reset; run "$ML" fix;                                    is "$RC|$(orgs)" "0|local_manabie " "config.env org"
reset; run env ORG_ALIAS=local_custom "$ML" fix;         is "$RC|$(orgs)" "0|local_custom " "ORG_ALIAS= in front wins over config.env"
reset; base ""; run env ERP_SF_LOCAL_ORG=my_scratch "$ML" fix; is "$RC|$(orgs)" "0|my_scratch " "blank config.env follows the option"; hasnt "$OUT" "plugin option local_org" "no mismatch, no warning"
reset; run env ERP_SF_LOCAL_ORG=my_scratch "$ML" fix;    is "$(orgs)" "local_manabie " "config.env wins over the option"; has "$OUT" "the plugin option local_org is my_scratch" "warns when they differ"
for o in staging local_uat; do
  reset; run env ORG_ALIAS=$o "$ML" fix;                 is "$RC|$(orgs)" "1|" "$o: refused before any sf call"; has "$OUT" "not a local scratch org" "$o: says why"
  for f in "$STEPS"/*.bash; do
    reset; run env ORG_ALIAS=$o bash "$f"; is "$RC" 1 "$o: ${f##*/} run directly refuses"; has "$OUT" "not a local scratch org" "$o: ${f##*/} says why"
    untouched && pass || flunk "$o: ${f##*/} refuses before it calls anything"
  done
  reset; run env ORG_ALIAS=$o python3 "$PLUGIN/mlocal/steps/40-data.py" --apply; is "$RC|$(orgs)" "1|" "$o: 40-data.py refuses"
  reset; run env ORG_ALIAS=$o REPO_ROOT="$REPO" node "$PLUGIN/mlocal/steps/20-cert.mjs"; is "$RC|$(orgs)" "2|" "$o: 20-cert.mjs refuses"
done
reset; run env ORG_ALIAS=local_custom "$ML" reset;       is "$RC" 1 "reset only knows local_manabie"; has "$OUT" "only know local_manabie" "reset says why"
reset; run env ORG_ALIAS=staging "$ML" help;             is "$RC" 0 "help works for any org"
for l in '  ORG_ALIAS=local_custom' 'ORG_ALIAS=local_custom; X=1'; do reset; base ""; cfg "$l"; run "$ML" fix; is "$RC|$(orgs)" "0|local_custom " "config.env: $l"; done
# bash reads config.env, and the guard reads its text: when they would see different orgs, stop
for l in 'X=local_custom; ORG_ALIAS=$X' 'ORG_ALIAS=${MYORG:-local_custom}' 'ORG_ALIAS="local_""custom"'; do
  reset; base ""; cfg "$l"; run "$ML" fix; is "$RC|$(orgs)" "1|" "config.env: $l"; has "$OUT" "on a line of its own" "config.env says how to write it: $l"
  run env ORG_ALIAS=local_manabie "$ML" fix; is "$RC" 0 "ORG_ALIAS= in front still works: $l"
done
reset; cfg 'export ORG_ALIAS=local_custom'
run "$ML" fix;                                           is "$RC|$(orgs)" "0|local_custom " "config.env with export"
rm -f "$ST/orgs"; run python3 "$STEPS/40-data.py";       is "$RC|$(orgs)" "0|local_custom " "40-data.py run directly uses mlocal's org"
rm -f "$ST/orgs"; run env REPO_ROOT="$REPO" node "$STEPS/20-cert.mjs"; is "$RC|$(orgs)" "0|local_custom " "20-cert.mjs run directly uses mlocal's org"

echo "# arguments"
for f in "$STEPS"/*.bash "$STEPS/40-data.py" "$STEPS/20-cert.mjs"; do
  case "$f" in *.bash) set -- bash "$f" ;; *.mjs) set -- env REPO_ROOT="$REPO" node "$f" ;; *) set -- python3 "$f" --apply ;; esac
  reset; run "$@" --dry-run; [ "$RC" != 0 ] && untouched && pass || flunk "${f##*/} --dry-run is refused before it does anything (rc=$RC): $OUT"
done
reset; run bash "$STEPS/60-student.bash" MyCenter --dry-run; [ "$RC" != 0 ] && untouched && pass || flunk "60-student.bash <location> --dry-run is refused"
reset; run bash "$STEPS/60-student.bash" center a1;      [ "$RC" != 0 ] && untouched && pass || flunk "two locations are refused: an unquoted name with a space"
reset; run bash "$STEPS/70-sync.bash" --dry-run;         is "$RC" 1 "70-sync.bash: never 2 for a bad argument, that means the ids are mapped"
reset; run python3 "$STEPS/40-data.py" --dry-run;        is "$RC" 0 "40-data.py --dry-run is its default"; hasnt "$(cat "$ST/sf.log")" "api request" "and writes nothing"
for c in sync student perm cert creds verify reset; do
  reset; run "$ML" $c --dry-run;                         is "$RC" 2 "mlocal $c has no --dry-run"; untouched && pass || flunk "mlocal $c --dry-run does nothing"
done
for c in "all --dryrun" "data --dryrun" "fix x" "perm x" "creds x" "verify x" "reset x" "sync --maponly" "student --help" "cert --nope"; do
  # shellcheck disable=SC2086
  reset; run "$ML" $c;                                   [ "$RC" != 0 ] && untouched && pass || flunk "mlocal $c is refused before it does anything (rc=$RC)"
done
reset; run "$ML" synk;                                   is "$RC" 2 "unknown step"; has "$OUT" "unknown step 'synk'" "names the unknown step"; has "$OUT" "mlocal <step>" "and prints the usage"
reset; run "$ML";                                        is "$RC" 0 "no step prints the usage"

echo "# reset"
reset; cfg "REPO_ROOT=\"$REPO\""
OUT=$(cd "$PLUGIN/mlocal" && echo yes | ./mlocal reset 2>&1); RC=$?
is "$RC|$(head -2 "$ST/make.log" | tr '\n' ' ')" "0|delete-scratch start " "reset through a relative path"; has "$OUT" "Verify" "reset runs all at the end"

echo "# a failed query is not 0 rows"
for c in perm creds student verify cert "data --dry-run" "student --if-missing"; do
  # shellcheck disable=SC2086
  reset; touch "$ST/expired"; run "$ML" $c;              [ "$RC" != 0 ] && pass || flunk "mlocal $c fails when the session expired"
  has "$OUT" "Session expired or invalid" "mlocal $c says the session expired"; hasnt "$OUT" "Traceback" "mlocal $c: no stack trace"; hasnt "$OUT" "node:internal" "mlocal $c: no node stack trace"
  hasnt "$OUT" "has no location" "mlocal $c: does not blame the location"; hasnt "$OUT" "missing - run" "mlocal $c: does not blame the certificate"
done
reset; touch "$ST/log-fails"; run "$ML" student;         is "$RC" 1 "session expires while waiting for the sync"; has "$OUT" "Session expired or invalid" "says so, not pending"
reset; touch "$ST/no-org"; run "$ML" all;                is "$RC" 1 "all without a usable org"; has "$OUT" "Session expired or invalid" "all shows why sf can't use the org"
mkdir -p "$T/norepo"
for f in 10-permissions 30-credentials 70-sync; do
  reset; OUT=$(cd "$T/norepo" && bash "$STEPS/$f.bash" 2>&1); RC=$?
  is "$RC" 1 "$f outside a repo"; has "$OUT" "is not the erp-salesforce repo" "$f outside a repo says why"
done

echo "# permissions, certificate, credentials, data, verify"
reset; touch "$ST/unassigned"; run "$ML" perm;           is "$RC|$(orgs)" "0|local_manabie " "perm: every call names the org"; has "$(cat "$ST/sf.log")" "org assign permset" "perm assigns the missing set"
reset; touch "$ST/no-cert"; cfg JKS_PATH=
run "$ML" cert;                                          is "$RC" 2 "cert needs the keystore"; has "$OUT" "keystore not found" "cert says so"
run "$ML" cert --manual;                                 is "$RC" 1 "manual: window closed without an import"; has "$OUT" "cert not present after import" "manual: says so"
touch "$ST/imports"; run "$ML" cert --manual;            is "$RC" 0 "manual import, without JKS_PATH"; has "$OUT" "certificate cert imported" "manual: checks the certificate"
reset; touch "$ST/no-cert" "$ST/imports"; run "$ML" cert; is "$RC|$(orgs)" "0|local_manabie " "cert import"; has "$(cat "$ST/browser.log")" "fill" "cert fills the form"
reset; touch "$ST/unassigned"; run "$ML" creds;          is "$RC|$(orgs)" "0|local_manabie " "creds: every call names the org"
is "$(cat "$ST/deployed/main/default/externalCredentials/"*)" "cert iss org mid" "external credential is filled in"
is "$(cat "$ST/deployed/main/default/namedCredentials/"*)" "https://a"$'\n'"https://w" "named credentials are filled in"
reset; cfg JWT_ISS=; cfg JWT_ORG_ID=; run "$ML" creds;   is "$RC" 1 "creds with blank values"; has "$OUT" "JWT_ISS JWT_ORG_ID" "creds names the blank ones"; untouched && pass || flunk "creds deploys nothing then"
applied() { grep -c 'api request' "$ST/sf.log"; }
reset; run "$ML" data;                                   is "$RC|$(applied)|$(orgs)" "0|1|local_manabie " "data writes"
reset; run "$ML" data --dry-run;                         is "$RC|$(applied)" "0|0" "data --dry-run writes nothing"
reset; touch "$ST/reject"; run "$ML" data;               is "$RC" 1 "a rejected record fails data"; has "$OUT" "bad row" "and says why"
reset; run "$ML" fix --dry-run;                          is "$RC" 0 "fix --dry-run"; untouched && pass || flunk "fix --dry-run does nothing"
reset; run "$ML" verify;                                 is "$RC" 0 "verify"
reset; touch "$ST/probe-401"; run "$ML" verify;          is "$RC" 1 "verify fails on a refused callout"
reset; touch "$ST/no-year"; run "$ML" verify;            is "$RC" 2 "verify: the exit code counts the failed checks"

echo "# Apex errors"
reset; touch "$ST/compile-50-fixups.run"; run "$ML" fix; is "$RC" 1 "compile error fails the step"; has "$OUT" "Unexpected token" "compile error is shown"
reset; touch "$ST/throws-50-fixups.run";  run "$ML" fix; is "$RC" 1 "exception fails the step"; has "$OUT" "Divide by 0" "exception is shown"; has "$OUT" "fix|first-half" "lines before the exception are shown"
reset; touch "$ST/fix-error";             run "$ML" fix; is "$RC" 1 "a failed fixup fails the step"
reset; run "$ML" fix; has "$(cat "$ST/last-50-fixups.run.apex")" "= 'MyCenter'" "fixups use your location"; hasnt "$(cat "$ST/last-50-fixups.run.apex")" "__LOC__" "no placeholder left"

echo "# sync"
made() { grep -c '60-student.run.apex' "$ST/sf.log"; }
reset; run "$ML" sync;                                   is "$RC" 0 "sync ok"; has "$(cat "$ST/make.log")" "synced local_manabie" "make queries this run's org, not the default"
reset; run "$ML" sync --map-only;                        is "$RC" 0 "map only"; is "$(cat "$ST"/sf.log 2>/dev/null | grep -c 'apex run')" 0 "map only pushes nothing"
reset; echo "connection refused" > "$ST/make-fails"; run "$ML" sync; is "$RC" 1 "mapping failure"
reset; echo "duplicate key sf_course_offering_pk" > "$ST/make-fails"; run "$ML" sync; is "$RC" 0 "known duplicate key is a warning"
# the repo's scripts print a rejected UPDATE and exit 0
sql_fails() { printf '❌ Failed to execute SQL: %s\n%s\n✅ %s sync completed!\n' "$1" "$2" "$3"; }
refused='{"error":"invalid x-hasura-admin-secret"}'; dup='{"statement":"UPDATE sf_course_offering"'$'\n''"message":"violates sf_course_offering_pk"}'
reset; { sql_fails 401 "$refused" Location; printf 'line\nline\nline\nline\nline\n'; } > "$ST/make-says"
run "$ML" sync;                                          is "$RC" 1 "a rejected UPDATE fails the mapping"; has "$OUT" "SQL: 401 $refused" "and is shown"
run "$ML" sync --map-only;                               is "$RC" 1 "also with --map-only"
rm -f "$ST/sf.log"; run "$ML" all;                          is "$RC|$(made)" "1|0" "and all creates no student"
reset; sql_fails 400 "$dup" "Course Offering" > "$ST/make-says"; run "$ML" sync; is "$RC" 0 "only the known duplicate key: a warning"; has "$OUT" "known duplicate key" "says so"
for m in make-says make-fails; do
  reset; { sql_fails 401 "$refused" Location; sql_fails 400 "$dup" "Course Offering"; } > "$ST/$m"; run "$ML" sync --map-only; is "$RC" 1 "the duplicate key does not hide another failure ($m)"
done
reset; { echo "duplicate key sf_course_offering_pk"; head -c 300000 /dev/zero | tr '\0' 'x' | fold -w 100; } > "$ST/make-fails"; run "$ML" sync --map-only; is "$RC" 0 "known duplicate key in a large output"
reset; touch "$ST/missing-ids"; run "$ML" sync;          is "$RC" 0 "ids staging lacks"; has "$OUT" "staging does not know some ids" "are a warning"
reset; touch "$ST/compile-70-sync"; run "$ML" sync;      is "$RC" 2 "push failure"; has "$OUT" "Unexpected token" "push failure is shown"
reset; touch "$ST/offering-fails"; run "$ML" sync;       is "$RC" 2 "offering failure"
reset; echo 47 > "$ST/offerings"; run "$ML" sync;        is "$(echo "$OUT" | grep -c '^offerings|')" 10 "47 offerings: every batch runs"
reset; printf '#!/bin/bash\nexit 1\n' > "$BIN/python3"; chmod +x "$BIN/python3"; run "$ML" sync; rm "$BIN/python3"
is "$(cut -d: -f1 "$ST/make.path")" /usr/bin "make gets macOS python3 when the first one lacks requests"

echo "# student"
reset; run "$ML" student;                                is "$RC" 0 "student"; has "$OUT" "synced: 003NEW" "student synced"; hasnt "$OUT" "SECRET" "no session in the output"
reset; touch "$ST/synced"; run "$ML" student;            has "$OUT" "synced: 003NEW" "mlocal student always creates one"
reset; run "$ML" student Nowhere;                        is "$RC" 1 "unknown location"; has "$OUT" "no location with partner id 'Nowhere'" "unknown location is named"
reset; LOC="" base; run "$ML" student;                   is "$RC" 0 "shared location still works"; has "$OUT" "STUDENT_LOCATION_PID is not set" "shared location warns"
grep -q "'TLocation2026Local1'" "$ST/last-60-student.run.apex" && pass || flunk "shared location is used"

reset; touch "$ST/student-error"; run "$ML" student;     is "$RC" 1 "refused insert"; has "$OUT" "student not created: Required fields are missing: [LastName]" "says why Salesforce refused it"
sent() { grep -hoE "MANAERP__Partner_Internal_Id__c ?= ?'.*'" "$ST/last-$1.run.apex" | grep -v "'18'" | sed 's/.*= *//' | tr '\n' ' '; }
for l in "O'Brien|'O\'Brien'" 'a\b|'"'a\\\\b'" "R&D|'R&D'" "North/South|'North/South'" "center a1|'center a1'"; do
  want=${l#*|}; l=${l%%|*}
  reset; run "$ML" student "$l";                         is "$RC|$(sent 60-student)" "0|$want " "student at $l"; has "$(cat "$ST/sf.log")" "Partner_Internal_Id__c=$want" "location query for $l"
  reset; LOC="\"$l\"" base; run "$ML" fix;               is "$RC|$(sent 50-fixups)" "0|$want " "fixups for $l"
done
reset; run "$ML" student; grep -Eq "ml[0-9]{10}'" "$ST/last-60-student.run.apex" && pass || flunk "the username is unique"

echo "# all"
reset; run "$ML" all;                                    is "$RC|$(made)" "0|1" "all, first run: $(echo "$OUT" | tail -3)"; is "$(orgs)" "local_manabie " "all: every call names the org"
reset; touch "$ST/synced"; run "$ML" all;                is "$RC|$(made)" "0|0" "all again creates no student"; has "$OUT" "already have a synced student: 003OLD" "says which"
reset; echo "connection refused" > "$ST/make-fails"; run "$ML" all; is "$RC|$(made)" "1|0" "failed mapping skips the student"; has "$OUT" "reported failures: sync student" "all names the failed steps"; has "$OUT" "Verify" "all still verifies"
reset; touch "$ST/offering-fails"; run "$ML" all;        is "$RC|$(made)" "1|1" "failed push still allows a student"
reset; touch "$ST/query-fails"; run "$ML" all;           is "$RC|$(made)" "1|0" "no student when the check itself fails"
reset; touch "$ST/compile-50-fixups.run"; run "$ML" all; is "$RC" 1 "all fails when fix fails"
reset; run "$ML" all --dry-run;                          is "$RC|$(made)" "0|0" "dry run"; hasnt "$(cat "$ST/sf.log")" "project deploy" "dry run deploys nothing"; is "$(applied)" 0 "dry run loads nothing"
reset; touch "$ST/no-year"; run "$ML" all --dry-run;     is "$RC" 0 "dry run: failed checks are normal on a fresh org"; has "$OUT" "expected before the first" "and it says so"
reset; touch "$ST/expired"; run "$ML" all --dry-run;     is "$RC" 1 "dry run fails when the data plan did"
reset; touch "$ST/reject"; run "$ML" all;                is "$RC" 1 "all fails when data fails"; has "$OUT" "reported failures: data" "all names data"
reset; touch "$ST/no-cert"; run "$ML" all;               is "$RC|$(made)" "1|0" "all stops when cert fails"; has "$OUT" "step cert failed" "all names cert"

echo "# org-queries.sh"
OQ="$PLUGIN/skills/org-investigate/org-queries.sh"; OQB="$T/oqbin"; mkdir -p "$OQB"
# the script puts /usr/local/bin first, so give it a copy that keeps the stub on top
mkdir -p "$T/oq/skills/org-investigate"; ln -s "$PLUGIN/lib" "$T/oq/lib"
grep -v '^export PATH=' "$OQ" > "$T/oq/skills/org-investigate/org-queries.sh"
cat > "$OQB/sf" <<'SF'
#!/bin/bash
echo " ›   Warning: @salesforce/cli update available" >&2
case "$*" in *Bad__c*) echo '{"status":1,"message":"sObject type Bad__c is not supported"}'; exit 1 ;; *Broken*) echo "ECONNRESET" >&2; exit 1 ;; *) echo '{"status":0,"result":{"totalSize":2,"records":[]}}' ;; esac
SF
chmod +x "$OQB/sf"
printf 'good | soql | SELECT Id FROM Account\nbad | soql | SELECT Id FROM Bad__c\nbroken | tooling | SELECT Id FROM Broken\nsneaky | soql | DELETE x\n' > "$T/q.txt"
run env PATH="$OQB:$PATH" bash "$T/oq/skills/org-investigate/org-queries.sh" preprod "$T/q.txt" "$T/out"
is "$RC" 1 "failures are reported"
is "$(jq -r .result.totalSize "$T/out/good.json")" 2 "evidence JSON is not mixed with warnings"
is "$(ls "$T/out" | tr '\n' ' ')" "bad.err bad.json broken.err broken.json good.json " "stderr kept only for failures"
has "$OUT" "FAIL  bad: sObject type Bad__c" "query error shown"; has "$OUT" "ECONNRESET" "cli error shown"; has "$OUT" "refused (not a SELECT): sneaky" "writes refused"
summary
