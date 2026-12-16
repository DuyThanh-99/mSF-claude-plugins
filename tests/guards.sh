#!/usr/bin/env bash
# What the two PreToolUse guards ask about and what they let through. The hooks only read the command
# text, so nothing here runs a command.   tests/guards.sh
set -u
source "$(dirname "$0")/lib.sh"
CWD="$T/work"; mkdir -p "$CWD"

guard() {  # hook command -> prints the reason when it asks, nothing when it allows; killed after 10 s like the real hook
  local out rc   # a crash, a timeout or output that isn't JSON lets the command through in Claude Code, so none may look like "allowed"
  out=$(jq -n --arg c "$2" --arg d "$CWD" '{tool_input:{command:$c},cwd:$d}' | perl -e 'alarm 10; exec @ARGV' "$PLUGIN/hooks/$1" 2>&1); rc=$?
  [ "$rc" -eq 0 ] || { echo "BROKEN: exit $rc: $out" | tee -a "$T/broken"; return; }
  [ -z "$out" ] && return
  jq -er 'select(.hookSpecificOutput.permissionDecision == "ask") | .hookSpecificOutput.permissionDecisionReason' <<<"$out" 2>/dev/null \
    || echo "BROKEN: not an ask: $out" | tee -a "$T/broken"
}
asks()   { local r; r=$(guard guard-shared-org.sh "$1"); if [ -z "$r" ] || [ "${r#BROKEN}" != "$r" ]; then flunk "should ask [default=$D]: ${1:0:200}"; elif [ -n "${2:-}" ]; then has "$r" "$2" "$1"; else pass; fi; }
allows() { local r; r=$(guard guard-shared-org.sh "$1"); if [ -n "$r" ]; then flunk "should allow [default=$D]: ${1:0:200} -> $r"; else pass; fi; }
use() { D=$1; default_org_is "$1"; }

config_org_is local_manabie

echo "# default org: local"; use local_manabie
asks   'sf project deploy start -o staging --source-dir x' "'staging'"
asks   'sf data create record -o preprod --sobject X__c --values "Name=smoke"' "'preprod'"
asks   'sf project deploy start --target-org=staging -d x' "'staging'"
asks   'sf project deploy start -o "staging" -d x' "'staging'"
asks   'sf project:deploy:start -o staging -d x'
asks   'sfdx force:source:deploy -u staging -p x'
asks   '"/usr/local/bin/sf" project deploy start -o staging -d x'
asks   "'/usr/local/bin/sfdx' force:source:deploy -u staging"
asks   'npx sf project deploy start -o staging -d x'
asks   'bash -c "sf project deploy start -o staging -d x"'
asks   'sf project deploy start -o "$ORG" -d x' 'variable'
asks   'for o in staging preprod; do sf project deploy start -o $o -d x; done' 'variable'
asks   'SF_TARGET_ORG=staging sf project deploy start -d x'
asks   'sf package version create -p X -x' 'Dev Hub'
asks   'sf apex run -o staging -f x.apex'
asks   'sf apex run test -o staging -n X'
asks   'sf api request rest /x --method POST -o staging'
asks   'sf config set target-org staging'
asks   'sf alias set local_manabie=admin@corp.example.org'
asks   'scripts/assign.bash staging' "'staging'"
asks   'bash scripts/assign.bash staging' "'staging'"
asks   'make deploy ORG=staging' "'staging'"
asks   'sf-demo x.mjs --org staging --dry-run' "'staging'"
asks   'DEMO_ORG=staging node x/demo/demo.mjs' "'staging'"
allows 'sf project deploy start -o local_manabie -d x'
allows 'sf project deploy start -d x'
allows 'sf data query -o staging -q "SELECT Id FROM Organization"'
allows 'sf org display -o staging --json'
allows 'sf project retrieve start -o staging -m ApexClass:X'
allows 'sf api request rest /x -o staging'
allows 'scripts/assign.bash local_manabie'
allows 'make deploy ORG=local_manabie'
allows 'sf-demo x.mjs --dry-run'
allows 'git status'
allows 'ls -la'

echo "# attached short flags and line continuations"
asks   'sf project deploy start -ostaging --source-dir x' "'staging'"
asks   'sf api request rest /x -XPOST -o staging' "'staging'"
asks   $'sf project deploy \\\n  start -o staging -d x' "'staging'"
asks   $'sf project deploy start \\\n  -o staging -d x' "'staging'"

echo "# flags of other programs are not target orgs"
allows "sf project deploy start -o local_manabie --json | grep -o '\"outcome\":[^,]*'"
allows 'sf apex run -o local_manabie -f x.apex | grep -o MLOCAL'
allows 'sf project deploy start -o local_manabie -d x && curl -s https://x -o out.json'
allows 'sf project deploy start -o local_manabie -d x 2>&1 | sort -u -o out.txt'

echo "# org repo scripts run with node or python"
asks   'node scripts/flexipage-assignment-update/revert-action-overrides-from-csv.mjs --org staging --rename-csv a.csv --dry-run' "'staging'"
asks   $'node scripts/flexipage-assignment-update/revert-action-overrides-from-csv.mjs \\\n    --org staging --rename-csv a.csv' "'staging'"
asks   'python3 scripts/data/load.py --target-org staging' "'staging'"
asks   './scripts/x.mjs staging' "'staging'"
allows 'node scripts/flexipage-assignment-update/revert-action-overrides-from-csv.mjs --org local_manabie --rename-csv a.csv'
allows 'node scripts/flexipage-assignment-update/check-no-main-lightning-component-overrides.mjs'
allows '/usr/bin/python3 scripts/permission-set-check/validate_access_xml.py'

echo "# verbs that were missing"
asks   'sf agent publish authoring-bundle -n X -o staging' "'staging'"
asks   'sf agent activate -n X -o staging'
asks   'sf agent deactivate -n X -o staging'
asks   'sf apex tail log -o staging' "'staging'"
asks   'sf org generate password -o staging'
asks   'sf org create user -o staging'
asks   'sf data resume -o staging -i 1'
asks   'sf project deploy cancel -o staging'
allows 'sf apex tail log -o staging --skip-trace-flag'
allows 'sf apex tail log -o local_manabie'
allows 'sf agent preview -n X -o staging'

echo "# logins"
asks   'sf org login web -a local_manabie -r https://x.sandbox.my.salesforce.com'
asks   'sf org login web -a partner_uat -s -r https://x.sandbox.my.salesforce.com'
asks   'sf org login web --alias partner_uat --set-default'
allows 'sf org login web -a partner_uat -r https://x.sandbox.my.salesforce.com'
allows 'sf org login web -a staging'

echo "# an org is local by what it is, not by its alias"
asks   'sf project deploy start -o local_uat -d x' "'local_uat'"
allows 'sf project deploy start -o local_custom -d x'
allows 'sf project deploy start -o my_scratch -d x'
allows 'sf project deploy start -o local_brand_new -d x'

echo "# the default org follows cd"
mkdir -p "$T/shared/.sf" "$T/local/.sf"; echo '{"target-org":"staging"}' > "$T/shared/.sf/config.json"; echo '{"target-org":"local_manabie"}' > "$T/local/.sf/config.json"
asks   "cd $T/shared && sf project deploy start -d x" "'staging'"
asks   'cd ../shared && sf project deploy start -d x' "'staging'"
asks   'cd "../shared" && make push' "'staging'"
asks   "cd \"\$DIR\" && sf project deploy start -d x"
allows "cd $T/local && sf project deploy start -d x"
allows "cd $T/shared && sf project deploy start -o local_manabie -d x"
allows "cd $T/shared && sf data query -q 'SELECT Id FROM User'"

echo "# quoting, subshells, heredocs, nesting"
asks   "sf data update record -s X__c -v \"Name='a;b'\" -o staging" "'staging'"
asks   'sf data update record -s X__c -v "Name=a && b | c" -o staging' "'staging'"
asks   'echo "sf project deploy start -o staging" | bash' "'staging'"
asks   'x=$(sf project deploy start -o staging -d x)' "'staging'"
asks   'grep x $(sf project deploy start -o staging -d x)' "'staging'"
asks   'sf project deploy start 2>&1 -o staging | tee log' "'staging'"
asks   'sf project deploy start -d x &> log -o staging' "'staging'"
asks   'if true; then sf project deploy start -o staging -d x; fi' "'staging'"
asks   'ls | xargs -I{} sf project deploy start -o staging -d {}' "'staging'"
asks   'VAR="a b" sf project deploy start -o staging -d x' "'staging'"
asks   $'cat > n.md <<EOF\ndon\'t\nEOF\nsf project deploy start -o staging -d x' "'staging'"
asks   $'# don\'t stop\nsf project deploy start -o staging -d x' "'staging'"
asks   $'bash <<EOF\nsf project deploy start -o staging -d x\nEOF' "'staging'"
asks   'bash -lc "cd ../shared && sf project deploy start -d x"' "'staging'"
asks   "sh -c 'sf project deploy start -o staging; grep -o x y'" "'staging'"
asks   'eval "sf project deploy start -o staging"' "'staging'"
asks   'export ORG=staging; make deploy' "'staging'"
asks   'export ORG_ALIAS=staging && mlocal data' "'staging'"
asks   'git status && bash scripts/x.bash staging' "'staging'"
asks   'sf project deploy start -o local_manabie -d x && sf project deploy start -o staging -d x' "'staging'"
asks   "sf project deploy start -o 'staging' -d x" "'staging'"
allows 'cd "$(git rev-parse --show-toplevel)" && make push'
allows 'sf project deploy start -o local_manabie -d x && sf data query -o staging -q "SELECT Id FROM User"'
allows 'sf data query -o staging -q "SELECT Id FROM A" --json | jq -r .result > out.json'

echo "# default org: shared"; use staging
asks   "(cd $T/local && ls); sf project deploy start -d x" "'staging'"
asks   "cd $T/local && ls; cd $T/shared && sf project deploy start -d x" "'staging'"
allows 'git commit -m "document scripts/x.bash and sf project deploy start"'
asks   'sf project deploy start -d x' "'staging'"
asks   'TARGET_ORG=local_x sf project deploy start -d x' "'staging'"
asks   'ORG=local_manabie sf project deploy start -d x' "'staging'"
asks   'make push' "'staging'"
asks   "cd $T/nowhere; sf project deploy start -d x"
allows "cd $T/local && sf project deploy start -d x"
allows $'sf project deploy start \\\n  --source-dir x \\\n  -o local_manabie'
allows $'sf apex run test -o local_manabie --class-names MANAERP.A --class-names MANAERP.B \\\n  --code-coverage --result-format json --wait 60 > out.json'
allows 'sf project deploy start -o local_manabie --source-dir force-app --ignore-conflicts --wait 45 --json > ../deploy.json'
allows 'cat scripts/start.bash'
allows 'bash -n scripts/start.bash'
allows 'rg "sf project deploy start" docs'
allows 'grep -rn "sf data delete" scripts/x.sh'
allows 'git diff -- scripts/start.bash'
allows 'sed -n 1,40p scripts/start.bash'
asks   'bash scripts/start.bash' "'staging'"
asks   './scripts/start.bash'
asks   'FOO=1 scripts/start.bash'
asks   'cd /tmp && bash /repo/scripts/start.bash'

echo "# no default org"; use ""
asks   'sf project deploy start -d x' 'no target org'
allows 'sf project deploy start -o local_manabie -d x'

echo "# mlocal: the org it will really use"; use local_manabie
config_org_is staging
asks   'mlocal data' "'staging'"
asks   'mlocal data -o local_manabie' "'staging'"
asks   'TARGET_ORG=local_manabie mlocal data' "'staging'"
asks   '"/x/mlocal" fix' "'staging'"
allows 'ORG_ALIAS=local_manabie mlocal data'
allows 'mlocal data --dry-run'
allows 'mlocal verify'
config_org_is local_manabie
allows 'mlocal data'
allows 'mlocal fix'
asks   'ORG_ALIAS=staging mlocal data' "'staging'"
asks   'ORG_ALIAS=staging python3 /p/mlocal/steps/40-data.py --apply' "'staging'"
asks   'ORG_ALIAS=staging bash /p/mlocal/steps/50-fixups.bash' "'staging'"
allows 'python3 /p/mlocal/steps/40-data.py --apply'
allows 'cat /p/mlocal/steps/40-data.py'
: > "$ML_HOME/config.env"
allows 'mlocal data'
ERP_SF_LOCAL_ORG=staging; export ERP_SF_LOCAL_ORG
asks   'mlocal data' "'staging'"
asks   'sf-demo x.mjs' "'staging'"
unset ERP_SF_LOCAL_ORG

echo "# staging backend: ask whatever the org"; config_org_is local_manabie
asks   'mlocal sync' 'staging backend'
asks   'mlocal sync --map-only' 'staging backend'
asks   'mlocal student' 'staging backend'
asks   'mlocal all' 'staging backend'
asks   'mlocal reset' 'staging backend'
asks   '"$(erp-sf-root)/bin/mlocal" sync' 'staging backend'
asks   'bash /p/mlocal/steps/70-sync.bash' 'staging backend'
asks   'make sync-local-data' 'staging backend'
asks   'PATH=/usr/bin:$PATH make sync-local-data' 'staging backend'
asks   'make sync-local-data ORG=local_manabie' 'staging backend'
allows 'mlocal all --dry-run'
allows 'grep -n sync-local-data Makefile'

echo "# a step or target name may be followed by anything that ends a word"; use local_manabie; config_org_is local_manabie
for c in 'mlocal sync; echo done' 'mlocal all; mlocal verify' 'cd ~/x && mlocal sync; echo "exit $?"' 'mlocal sync|tee log' 'mlocal sync>log 2>&1' \
         '(mlocal sync)' '(cd ../local && mlocal sync)' 'if mlocal sync; then echo ok; fi' 'bash -c "mlocal sync"' "bash -c 'mlocal student'" 'x=$(mlocal sync)' \
         'echo "$(mlocal sync)"' 'for i in 1 2; do mlocal sync; done' 'mlocal "sync"' '"/x/mlocal" "all"' 'make sync-local-data; echo "exit $?"' \
         'make sync-local-data|tail' '(make sync-local-data)' 'make -C ~/x sync-local-data' 'time mlocal sync' 'nohup mlocal all &' 'sudo -u me mlocal sync' \
         'tmux new-session -d "mlocal all"' 'mlocal verify; mlocal sync; mlocal verify' '{ mlocal sync; }' '! mlocal sync' 'echo "mlocal sync" | bash' \
         'for s in perm data sync; do mlocal $s; done' 'mlocal $STEP' 'step=sync; mlocal "$step"'; do asks "$c" 'staging backend'; done
asks   'ORG_ALIAS=staging mlocal data; echo x' "'staging'"
asks   'ORG=staging make deploy; echo $?' "'staging'"
asks   'export ORG=staging; make deploy; echo $?' "'staging'"
asks   '(ORG=staging bash scripts/x.bash)' "'staging'"
asks   'bash scripts/x.bash staging; echo $?' "'staging'"
asks   'sf-demo x.mjs --org staging; echo' "'staging'"

echo "# the scripts behind make sync-local-data, and the step files, reach staging too"
for c in 'bash scripts/sync_local_data.bash' './scripts/sync_local_data.bash' 'scripts/sync_local_data.bash; echo $?' 'python3 scripts/data/update_sf_location_id_to_bo.py' \
         '.venv/bin/python3 scripts/data/update_sf_academic_year_id_to_bo.py' 'cd scripts/data && python3 update_sf_location_id_to_bo.py' \
         'for f in scripts/data/update_sf_*_id_to_bo.py; do python3 "$f"; done' 'cd erp-sf/mlocal && bash steps/70-sync.bash' \
         'bash /p/mlocal/steps/70-sync.bash --dry-run' 'bash /p/mlocal/steps/60-student.bash Center1 --dry-run' \
         'python3 scripts/data/update_sf_location_id_to_bo.py --org local_manabie'; do asks "$c" 'staging backend'; done
allows 'mlocal fix --dry-run'
asks   'mlocal sync --dry-run' 'staging backend'

echo "# sf takes its words in any order, with spaces or colons, and under old names"
for c in 'sf data record update -s X -i 1 -v A=1 -o staging' 'sf data record create -s X -v A=1 -o staging' 'sf data record delete -s X -i 1 -o staging' \
         'sf apex test run -n X -o staging' 'sf org permset assign -n X -o staging' 'sf org sandbox create -n X -o staging' 'sf project source delete -m A -o staging' \
         'sf deploy project start -d x -o staging' 'sf deploy metadata -d x -o staging' 'sf deploy metadata validate -d x -o staging' 'sf env create sandbox -n X -o staging' \
         'sf force data record create -s X -o staging' 'sf force apex execute -f x -o staging' 'sfdx force:user:permsetlicense:assign -n X -u staging' \
         'sfdx force:community:publish -n X -u staging' 'sf logic run test -o staging' 'sf flow run test -o staging' 'sf agent test run -n X -o staging' \
         'sf agent test create -n X -o staging' 'sf org create agent-user -o staging' 'sf org create shape -o staging' 'sf community create -n X -o staging' \
         'sf package bundle install -b X -o staging' 'sf api request rest --file r.json -o staging' 'sf apex trace create -o staging' 'sf org login web -o staging -s' \
         'sf org assign permset -n X -o staging' 'sf package install -p 04t -o staging' 'sf package uninstall -p 04t -o staging' 'sf project delete source -m A -o staging' \
         'sf data delete bulk -s X -f a.csv -o staging' 'sf data upsert bulk -s X -f a.csv -o staging' 'sf data import tree -p x -o staging' 'sf org delete scratch -o staging' \
         'sf org delete sandbox -o staging' 'sf org refresh sandbox -n X -o staging' 'sfdx force:data:record:create -s X -u staging' 'sfdx force:apex:execute -f x -u staging' \
         'sf api request graphql --body "mutation{x}" -o staging' 'sf api request rest /x -X PATCH -o staging' 'sf api request rest /x --method DELETE -o staging' \
         'sf texei user update -o staging' 'sf project deploy start --targetusername staging -d x' 'sf "project" deploy start -o staging' 'sf project deploy start "-o" staging'; do asks "$c"; done
for c in 'npx @salesforce/cli project deploy start -o staging' 'npx -y @salesforce/cli@latest project deploy start -o staging' '$(which sf) project deploy start -o staging' \
         'SF=sf; $SF project deploy start -o staging' 'python3 - <<EOF
import subprocess
subprocess.run(["sf","data","update","record","-s","X","-o","staging"])
EOF' "node -e \"require('child_process').execFileSync('sf',['apex','run','-f','x','-o','staging'])\"" \
         'sf project deploy pipeline start -c staging -b x' 'cd scripts && ./push_changed_file.bash staging'; do asks "$c"; done
for c in 'sf package create -n x -t Managed -v hub' 'sf package version update -p 04t' 'sf package version delete -p 04t' 'sf package push-upgrade schedule -p 04t' \
         'sf package version promote -p 04t'; do asks "$c" 'Dev Hub'; done
for c in 'sf package installed list -o staging' 'sf package install report -i 0Hf -o staging' 'sf package version create list' 'sf package version create report -i 08c' \
         'sf package version create --help' 'sf data bulk results -o staging -i 750' 'sfdx force:data:soql:query -q "SELECT Id FROM User" -u staging' \
         'sf org generate password --help' 'sf project deploy report -o staging' 'sf project deploy preview -o staging' 'sf apex get test -o staging -i 707' \
         'sf project generate manifest --from-org staging' 'sf lightning generate component -n x' 'sf project delete tracking -o staging --no-prompt'; do allows "$c"; done

echo "# org names in make and script arguments"
for c in 'make deploy-inquiry o=staging' 'make deploy-inquiry o=staging mode=x && echo ok' 'make deploy-inquiry-first-time o=preprod' 'scripts/update_SF_Manabie_JWT_local.bash org=staging' \
         'make -C /x deploy o=staging' 'SF_TARGET_ORG=staging make test-class c=X' 'export SF_TARGET_ORG=staging; make test-class c=X' 'scripts/x.bash admin@corp.example.org'; do asks "$c"; done
asks   'scripts/x.bash "$ORG"' 'variable'
allows 'make deploy-inquiry o=local_manabie'

echo "# SF_TARGET_ORG is judged by its value"
asks   'SF_TARGET_ORG=staging sf project deploy start -d x' "'staging'"
asks   'export SF_TARGET_ORG=staging; sf project deploy start -d x' "'staging'"
asks   'SFDX_DEFAULTUSERNAME=staging sfdx force:source:deploy -p x' "'staging'"
asks   'SF_TARGET_ORG="$X" sf project deploy start -d x' 'variable'
allows 'SF_TARGET_ORG=local_manabie sf project deploy start -d x'
SF_TARGET_ORG=staging; export SF_TARGET_ORG
asks   'sf project deploy start -d x' "'staging'"
unset SF_TARGET_ORG

echo "# flags that come from a variable, a function or xargs"
asks   $'args=(-d x -o staging)\nsf project deploy start "${args[@]}"' "'staging'"
asks   $'FLAGS="--json -o staging"\nsf project deploy start $FLAGS -d x' "'staging'"
asks   'O="--target-org staging"; sf apex run $O -f x' "'staging'"
asks   'CMD="sf project deploy start"; $CMD -o staging -d x' "'staging'"
asks   $'deploy() { sf project deploy start "$@"; }\ndeploy -o staging -d x' "'staging'"
asks   "bash -c 'sf project deploy start \"\$@\"' _ -o staging -d x" "'staging'"
asks   'echo "-d x -o staging" | xargs sf project deploy start' "'staging'"
asks   'echo staging | xargs sf project deploy start -d x -o'
asks   'sf project deploy start --flags-dir deploy-flags -d x'
asks   'sf project deploy start $FLAGS -d x' 'variable'
allows $'args=(-d x -o local_manabie)\nsf project deploy start "${args[@]}"'
allows $'args=(-d x)\nsf project deploy start "${args[@]}"'
allows 'for f in a b; do sf apex run -f $f; done'
allows 'sf project deploy start -d "$DIR"'
allows 'curl -s https://x -o out.json && sf project deploy start -d x'
allows 'sf data query -o staging -q "SELECT Id FROM User"; sf project deploy start -d x'

echo "# commands held in a variable or written to a file first"
asks   "for c in 'ls' 'sf project deploy start -o staging -d x'; do bash -c \"\$c\"; done" "'staging'"
asks   "for c in 'sf project deploy start -o staging -d x'; do eval \"\$c\"; done" "'staging'"
asks   "for c in 'mlocal sync'; do \$c; done" 'staging backend'
asks   'c="sf project deploy start -o staging -d x"; bash -c "$c"' "'staging'"
asks   'echo "sf project deploy start -o staging -d x" > d.sh && bash d.sh' "'staging'"
asks   $'cat > run.py <<\'EOF\'\nimport subprocess\nsubprocess.run(["sf", "data", "update", "record", "-o", "staging"])\nEOF' "'staging'"
asks   "python3 -c \"import os; os.system('mlocal sync')\"" 'staging backend'
asks   "python3 -c \"import subprocess; subprocess.run(['make', 'sync-local-data'])\"" 'staging backend'
asks   'sf-demo x.mjs --org'
asks   "perl -e 'alarm 200; exec @ARGV' sf project deploy start -o staging -d x" "'staging'"
asks   "perl -e 'alarm shift; exec @ARGV' 60 bash -c 'mlocal sync'" 'staging backend'
asks   "python3 -c 'import sys, subprocess; subprocess.run(sys.argv[1:])' sf project deploy start -o staging -d x" "'staging'"
asks   "node -e 'require(\"child_process\").spawnSync(process.argv[1], process.argv.slice(2))' sf project deploy start -o staging -d x" "'staging'"
allows "perl -e 'alarm 200; exec @ARGV' sf project deploy start -o local_manabie -d x"
allows $'python3 - <<\'EOF\'\ns = s.replace("a", """\nmlocal sync pushes the ids\nmake sync-local-data\n""")\nEOF'
allows 'command -v mlocal sf make && echo ok'
allows 'R=$(readlink -f $(command -v sf) 2>/dev/null); echo $R'

echo "# heredocs: text is not a command, unless something runs it"
asks   $'cat > a.md <<\'EOF\'\ngit status doesn\'t show it\nEOF\nsf project deploy start -o staging -d \'x\'' "'staging'"
asks   $'cat > notes.md <<\'EOF\'\nfile doesn\'t exist\nEOF\nsf data delete record -o staging -s Account -w \'Name=x\'' "'staging'"
asks   $'git commit -m $\'Don\\\'t x\'; sf project deploy start -o staging -d \'x\'' "'staging'"
asks   $'cat > /tmp/d.sh <<\'EOF\'\nsf project deploy start -o staging -d x\nEOF\nbash /tmp/d.sh' "'staging'"
asks   $'cat > d.sh <<\'EOF\'\nsf project deploy start -o staging -d x\nEOF' "'staging'"
asks   $'cat <<EOF | bash\nmlocal sync\nEOF' 'staging backend'
asks   $'bash <<\'EOF\'\nmlocal sync\nEOF' 'staging backend'
asks   $'cat > x.txt <<EOF\n$(mlocal sync)\nEOF' 'staging backend'
asks   $'ssh host <<EOF\nsf project deploy start -o staging\nEOF' "'staging'"
allows $'cat > plan.md <<\'EOF\'\n2. mlocal all\n3. mlocal sync --map-only \n- `sf project deploy start -d x -o staging`\nEOF'
allows $'gh pr create --title x --body "$(cat <<\'EOF\'\n## Test plan\n- mlocal all)\n- [ ] mlocal sync\nEOF\n)"'
allows $'gh pr create --title x --body "$(cat <<\'EOF\'\n- `sf project deploy start -d x -o local_manabie`: ok\nEOF\n)"'
allows $'cat > a.md <<\'EOF\'\nUse `sf apex run -f x -o local_manabie`.\nEOF'
allows $'cat > plan.md <<\'EOF\'\ncd "$DIR"\nEOF\nmake push'
allows $'cat > a.sh <<\'EOF\'\n#!/bin/bash\ncd "$(dirname "$0")"\nmake push\nEOF\nchmod +x a.sh'

echo "# naming a tool is not running it"
for c in 'gh pr create --title x --body "Run mlocal all to set up"' 'gh pr create --body "Reviewer: make start then make sync-local-data"' 'gh issue list --search "mlocal sync fails"' \
         'git -C /repo diff HEAD -- erp-sf/mlocal/steps/70-sync.bash' 'git --no-pager log -3 -- erp-sf/mlocal/steps/70-sync.bash' 'git -C /r commit -m "run mlocal sync first"' \
         "awk '/stage/{print}' erp-sf/mlocal/steps/70-sync.bash" "find erp-sf -path '*mlocal/steps/70-sync.bash'" 'code -g erp-sf/mlocal/steps/70-sync.bash:40' \
         'diff <(git show HEAD:erp-sf/mlocal/steps/70-sync.bash) erp-sf/mlocal/steps/70-sync.bash' 'echo "run mlocal sync"' 'which mlocal' 'nl scripts/sync_local_data.bash' \
         'python3 -u scripts/data/report.py' 'python3 scripts/data/report.py -o report.json' 'node scripts/gen.mjs -o out.csv' 'npx jest -u scripts/a.test.js' \
         'npx eslint scripts/a.js -o report.txt' 'python3 -m pytest scripts/tests/test_x.py -o log_cli=true' 'ruff format scripts/a.py -o x' \
         'python3 scripts/data/report.py --owner owner@corp.example.org' 'sudo -u bob node scripts/x.mjs' 'shellcheck scripts/x.bash staging' 'make -n sync-local-data' 'make help'; do allows "$c"; done

echo "# changing an alias, the default org or a login"
asks   'sf alias set local_manabie admin@corp.example.org' "'admin@corp.example.org'"
asks   'sf alias set "local_manabie=admin@corp.example.org"' "'admin@corp.example.org'"
asks   'sf alias set local_manabie staging' "'staging'"
asks   "sf config set 'target-org' staging" "'staging'"
asks   'sf config set defaultusername=staging' "'staging'"
asks   'sf config unset target-org'
for c in 'sf org login web -alocal_manabie' 'sf org login web -sa partner' 'sf auth web login -s -a x' 'sfdx auth:web:login -a local_manabie' 'sfdx auth:jwt:grant -s -a x' \
         'sfdx force:auth:web:login -s'; do asks "$c"; done
asks   'cp ../shared/.sf/config.json .sf/config.json; sf project deploy start -d x'
allows 'sf alias set partner=test-abc@example.com'
allows 'sf org login web -a local_new -r https://test.salesforce.com'
allows 'sf alias list'

echo "# the default org follows cd, with subshells"; use local_manabie
for c in '(cd packages && ls); cd ../shared && sf project deploy start -d x' 'time (cd ../shared && sf project deploy start -d x)' 'if cd ../shared; then sf project deploy start -d x; fi' \
         'out=$(cd ../shared && sf project deploy start -d x)' 'echo "$(cd ../shared && make push)"' 'for d in ../shared; do (cd $d && sf project deploy start -d x); done' \
         'env -C ../shared sf project deploy start -d x' 'make -C ../shared push' 'pushd ../shared && make push' 'builtin cd ../shared; make push'; do asks "$c"; done
for c in 'cd $(git rev-parse --show-toplevel) && make push' 'cd packages/lesson && ls && cd - && make push' 'cd "${HOME}" && make push' '(cd ../shared && ls); make push' \
         'pushd ../shared; git pull; popd; sf project deploy start -d x'; do allows "$c"; done
mkdir -p "$T/shared/sub/deep"; CWD="$T/shared/sub/deep"; asks 'make push' "'staging'"; CWD="$T/work"
use staging
for c in 'pushd ../local; git pull; popd; sf project deploy start -d x' '(ls && cd ../local && git pull) && sf project deploy start -d x' 'bash -c "cd ../local && ls"; sf project deploy start -d x' \
         'false && cd ../local; sf project deploy start -d x' $'cat > d.sh <<\'EOF\'\n#!/bin/bash\ncd ../local\nEOF\nmake push' '(cd ../local && cd . && ls); sf project deploy start -d x' \
         'cd ../local | cat; sf project deploy start -d x' 'cat scripts/start.bash | bash' 'sed s/a/b/ scripts/start.bash | bash' 'cat scripts/assign.bash | bash -s staging' \
         "sf data update record -s X -i 1 -v \"Note='see -o local_manabie'\"" 'make push; echo done' 'make push|tail' './scripts/start.bash; echo $?' '(./scripts/start.bash)' \
         'bash scripts/start.bash>log 2>&1' 'make test-class c=FooTest'; do asks "$c" "'staging'"; done
for c in 'sf org generate password --help' '(cd ../local && make push)' 'pushd ../local && make push'; do allows "$c"; done
use local_manabie
asks   'cat scripts/a.bash | ORG=staging bash' "'staging'"
asks   'cat scripts/assign.bash | bash -s staging' "'staging'"

echo "# mlocal: an exported ORG_ALIAS wins over config.env"; config_org_is staging
allows 'export ORG_ALIAS=local_manabie; mlocal data'
config_org_is local_manabie

echo "# arithmetic and unfinished text don't stop the parser"; config_org_is local_manabie; use local_manabie
allows 'echo $((1<<20)); sf project deploy start -o local_manabie -d x'
allows 'echo $((1<<20)); ls scripts/'
allows 'for ((i=1; i<<1; i++)); do sf data query -q x -o staging; done; ls scripts/'
allows $'gh pr create --body "$(cat <<\'EOF\'\n- see scripts/x.bash\nEOF)"'
allows $'cat > notes.md <<\'EOF\'\nsee scripts/x.bash'
asks   $'x=$((1<<3))\nls scripts; make sync-local-data' 'staging backend'
asks   $'((x=1<<3))\nls scripts; make sync-local-data' 'staging backend'
asks   'x=$(( $(sf data create record -s X -o staging) + 1 ))' "'staging'"
asks   'x=$((1<<3)); DEMO_ORG=staging node x/demo/demo.mjs' "'staging'"
asks   'echo $((cd a; ls) ; (sf project deploy start -o staging))' "'staging'"
asks   $'gh pr create --body "$(cat <<\'EOF\'\ntext\nEOF)"; sf project deploy start -o staging' "'staging'"

echo "# commands inside Python and JavaScript"
py() { printf "python3 - <<'PY'\n%s\nPY" "$1"; }
js() { printf "node - <<'JS'\n%s\nJS" "$1"; }
asks   "$(py $'import os\nfor i in ids:\n  os.system(f"sf data delete record -s Account -i {i} -o staging")')" "'staging'"
asks   "$(js 'execSync(`sf data update record -s X -i ${id} -v "A=1" -o staging`)')" "'staging'"
asks   $'cat > del.py <<\'PY\'\nsubprocess.run(f"sf data delete record -s Account -i {r[\'Id\']} -o staging", shell=True)\nPY\npython3 del.py' "'staging'"
asks   "$(py $'subprocess.run("""\nsf project deploy start \\\n  --source-dir x \\\n  -o staging\n""", shell=True)')" "'staging'"
asks   "$(py $'subprocess.run([\n    "sf", "data", "update", "record",\n    "--sobject", "X",   # the object\n    "--target-org", "staging",\n])')" "'staging'"
asks   "$(py 'subprocess.run(["sf","data","delete","record","-i",row["Id"],"-o","staging"])')" "'staging'"
asks   "$(py 'subprocess.run(["sf","data","delete","record","-i",str(i),"-o","staging"])')" "'staging'"
asks   "$(py 'subprocess.run(["sf", "data", "delete", "record", "-i", i] + ["-o", "staging"])')" "'staging'"
asks   "$(py $'os.system("sf data delete record -s A -i " + i + " -o staging")')" "'staging'"
asks   "$(py $'os.system("sf project deploy start -d x "\n  "-o staging")')" "'staging'"
asks   "$(py $'cmd = "sf project deploy start -d x"\ncmd += " -o staging"\nos.system(cmd)')" "'staging'"
asks   "$(py $'base = "sf project deploy start"\nos.system(f"{base} -o staging")')" "'staging'"
asks   "$(py $'def sf(*a): return subprocess.run(["sf", *a])\nsf("data", "update", "record", "-o", "staging")')" "'staging'"
asks   "$(py $'ORG = "staging"\nsubprocess.run(["sf", "apex", "run", "-o", ORG, "-f", "x"])')" "'staging'"
asks   "$(py $'import sys\nsubprocess.run(["sf", "apex", "run", "-o", sys.argv[1], "-f", "x"])')" 'variable'
asks   "$(py 'os.system("cd ../shared && sf project deploy start -d x")')" "'staging'"
asks   "$(py 'subprocess.run(["bash", "-c", "mlocal sync"])')" 'staging backend'
asks   "$(js $'// don\'t stop here\nexecFileSync("sf", ["project", "deploy", "start", "-o", "staging"])')" "'staging'"
asks   "$(js $'execFileSync(\n  "sf",\n  ["apex", "run", "-f", file, "-o", "staging"],\n  { encoding: "utf8" },\n)')" "'staging'"
asks   "perl -e 'system qw(sf project deploy start -o staging)'" "'staging'"
allows "$(py $'import subprocess\nORG = "local_manabie"\nsubprocess.run(["sf", "apex", "run", "-o", ORG, "-f", "x"])')"
allows "$(py $'for i in ids:\n  os.system(f"sf data delete record -s Account -i {i} -o local_manabie")')"
allows "$(py $'edit("GUIDE.md", ("| Step | Use |", "| `mlocal sync` | check `sf org list`; `make sync-local-data` does the same |"))')"
asks   "$(py 'os.system("cd ../repo; mlocal sync")')" 'staging backend'
asks   "$(py 'os.system("echo x | mlocal/steps/70-sync.bash")')" 'staging backend'
allows "$(py $'out = subprocess.run(["sf", "data", "query", "-q", q, "-o", "staging", "--json"])\nprint(out["deploy"], "update", "-o", "x")')"
allows "$(js $'const r = JSON.parse(execSync(`sf data query -q "${q}" -o staging --json`));\nconsole.log(r.update, "create");')"
allows "$(js $'// sf project deploy start -o staging comes later\nconst a = /"/g;')"

echo "# shell options with a value, commands in variables, wrappers with a quoted command"
for c in "bash -o pipefail -c 'sf project deploy start -o staging -d x | tee log'" "echo 'sf project deploy start -o staging' | bash -eo pipefail" "bash -euo pipefail -O extglob -c 'sf project deploy start -o staging'" \
         'O="-o staging"; sf project deploy start --json $O -d x' 'F="--target-org staging"; sf apex run --json $F -f x' 'sf project deploy start --json $UNSET -d x' \
         'CMD="sf project deploy start -d x"; CMD="$CMD -o staging"; $CMD' 'CMD="sf project deploy start -d x"; CMD+=" -o staging"; $CMD' 'C="ls"; C="sf project deploy start -o staging"; $C' \
         "seq 3 | parallel -j4 'sf data create record -s X -v \"N={}\" -o staging'" "watch -n5 'sf project deploy start -o staging'" "watch 'date; sf project deploy start -o staging'" \
         'ORG=staging node scripts/x.mjs' 'export TARGET_ORG=staging; python3 scripts/data/load.py' 'o=staging p=order-form node scripts/package-command.cjs push' 'o=staging p=order-form make push' \
         'make upgrade p=order-oop o=staging' 'make test p=order-oop o=staging' "Q='mutation { x }'; sf api request graphql --body \"\$Q\" -o staging" 'sf api request graphql --body create.graphql -o staging' \
         'M=POST; sf api request rest x --method "$M" -o staging'; do asks "$c"; done
for c in "bash -euo pipefail -c 'make sync-local-data'" 'bash -euo pipefail scripts/sync_local_data.bash' "bash --rcfile x -c 'mlocal sync'" 'script -q log.txt make sync-local-data' 'unbuffer make sync-local-data' \
         'screen -dm make sync-local-data' "tmux new-session -d 'make sync-local-data'" 'M="$(erp-sf-root)/mlocal"; bash "$M/steps/70-sync.bash"' 'M=/x/mlocal/steps; bash "$M/70-sync.bash"' \
         'for t in push sync-local-data; do make $t; done' 'for s in "$s"; do mlocal "$s"; done'; do asks "$c" 'staging backend'; done
for c in 'make upgrade p=core' 'make build p=order-oop' 'make build-validate p=order-oop' 'make core-package-build-dev' 'make order-outside-package-core-upgrade'; do asks "$c" 'Dev Hub'; done
for c in 'D=$(cat x); cd $D; python3 t.py' 'W=$(cat x); cd $W; for s in mlocal guards; do tests/run.sh $s; done' 'D=$(cat x); cd $D && D=$D bash ./t.sh' 'cd "$REPO" && ./build.sh' \
         'bash -euo pipefail -c "ls scripts/"' 'make build' 'make test' 'sf org enable tracking -o staging' 'sf org disable tracking -o staging' 'O="-o local_manabie"; sf project deploy start --json $O -d x' \
         'CMD="sf project deploy start -d x"; CMD+=" -o local_manabie"; $CMD' "watch 'sf data query -q x -o staging'" "sf api request graphql --body 'query { x }' -o staging" "Q='query { x }'; sf api request graphql --body \"\$Q\" -o staging" \
         'ORG=local_manabie node scripts/x.mjs' 'bash /p/skills/org-investigate/org-queries.sh staging q.txt out' '"$(erp-sf-root)/skills/org-investigate/org-queries.sh" preprod .scratch/q.txt .scratch/out https://x.my.salesforce.com' \
         '/p/skills/org-investigate/org-queries.sh staging q.txt out'; do allows "$c"; done

echo "# without jq or perl the guards ask"
mkdir -p "$T/nojq"; for b in bash cat grep sed awk dirname tail head tr; do ln -sf "$(command -v $b)" "$T/nojq/$b"; done
nojq() { sed 's#^export PATH=.*#export PATH="'"$T/nojq"'"#' "$PLUGIN/hooks/$1" > "$T/$1"; printf '{"tool_input":{"command":"%s"}}' "$2" | /bin/bash "$T/$1"; }
has   "$(nojq guard-shared-org.sh 'sf project deploy start -o local_manabie')" '"ask"' 'no jq: deploy'
has   "$(nojq guard-shared-org.sh '\"/usr/local/bin/sf\" project deploy start -o staging')" '"ask"' 'no jq: quoted path'
is    "$(nojq guard-shared-org.sh 'ls -la')" '' 'no jq: ls'
has   "$(nojq guard-git-commit.sh 'git commit -m x')" '"ask"' 'no jq: commit'
has   "$(nojq guard-shared-org.sh 'cd x\nsf project deploy start -o staging')" '"ask"' 'no jq: second line'
has   "$(nojq guard-shared-org.sh 'mlocal sync')" '"ask"' 'no jq: mlocal'
has   "$(nojq guard-shared-org.sh 'bash scripts/start.bash')" '"ask"' 'no jq: script'
has   "$(nojq guard-shared-org.sh 'sf org login web -s -a x')" '"ask"' 'no jq: login'
has   "$(nojq guard-git-commit.sh 'git add .\ngit commit -m \"x\"')" '"ask"' 'no jq: commit on the second line'
noperl() { sed 's#^facts=.*perl .*#facts=$(false) \\#' "$PLUGIN/hooks/guard-shared-org.sh" > "$T/noperl.sh"; jq -n --arg c "$1" '{tool_input:{command:$c},cwd:"/tmp"}' | /bin/bash "$T/noperl.sh"; }
while IFS= read -r c; do
  has "$(nojq guard-shared-org.sh "$c")" '"ask"' "no jq: $c"
  has "$(noperl "$(printf '%b' "${c//\\\"/\"}")")" '"ask"' "no perl: $c"
done <<'EOF'
python3 scripts/data/load.py --org staging
node scripts/deploy_outside_scratch.cjs staging
python3 -c \"import subprocess; subprocess.run(['sf', 'data', 'update', 'record', '-o', 'staging'])\"
DEMO_ORG=staging node x/demo/demo.mjs
cd scripts && ./push_changed_file.bash staging
make test-class c=X ORG=staging
make build p=order-oop
sf \\\n  project deploy start -o staging
ML=mlocal; $ML sync
python3 /p/mlocal/steps/40-data.py --apply
ORG=staging node scripts/x.mjs
EOF
for c in 'sf org list\nmkdir create' 'python3 scripts/data/report.py' 'ls scripts/' 'make help'; do is "$(nojq guard-shared-org.sh "$c")" '' "no jq: $c"; done

echo "# input jq can't read still asks"
raw() { printf '%s' "$2" | /bin/bash "$PLUGIN/hooks/$1" 2>/dev/null; }
has   "$(raw guard-shared-org.sh '{"tool_input":{"command":"sf project deploy start -o staging \ud83d"}}')" '"ask"' 'half an emoji: deploy'
has   "$(raw guard-git-commit.sh '{"tool_input":{"command":"git push \ud83d"}}')" '"ask"' 'half an emoji: push'
is    "$(raw guard-shared-org.sh '{"tool_input":{"command":"ls \ud83d"}}')" '' 'half an emoji: ls'

echo "# a broken install asks instead of letting writes through"
cp -R "$PLUGIN/hooks" "$PLUGIN/lib" "$T/" 2>/dev/null; mkdir -p "$T/broken-plugin"; mv "$T/hooks" "$T/lib" "$T/broken-plugin/"
broken() { jq -n --arg c "$1" '{tool_input:{command:$c},cwd:"/tmp"}' | "$T/broken-plugin/hooks/guard-shared-org.sh" 2>/dev/null; }
mv "$T/broken-plugin/lib/local-org.bash" "$T/lo.bash"; has "$(broken 'sf project deploy start -o local_manabie')" '"ask"' 'local-org.bash missing'; mv "$T/lo.bash" "$T/broken-plugin/lib/local-org.bash"
echo 'die "x"' > "$T/broken-plugin/lib/shell-writes.pl"; has "$(broken 'sf project deploy start -o local_manabie')" '"ask"' 'parser fails'
is "$(broken 'ls -la')" '' 'parser fails: ls'

echo "# git commit and push"
commits() { local r; r=$(guard guard-git-commit.sh "$1"); if [ -n "$r" ]; then pass; else flunk "should ask: $1"; fi; }
quiet()   { local r; r=$(guard guard-git-commit.sh "$1"); if [ -z "$r" ]; then pass; else flunk "should allow: $1"; fi; }
commits 'git commit -m x'
commits 'git push'
commits 'git commit --amend --no-edit'
commits '/usr/bin/git -C /a/b commit -m x'
commits 'git --no-pager -c a.b=c push origin x'
commits 'git -C "$(git rev-parse --show-toplevel)" commit -m x'
commits 'git -C "$(git rev-parse --show-toplevel)" push'
commits 'git -C $(git rev-parse --show-toplevel) commit -m x'
commits 'git -c user.name="A B" commit -m x'
commits "git -c user.name='A B' commit -m x"
commits 'git -C "/a b/c" commit -m x'
commits 'git --git-dir "/a b/.git" --work-tree="/a b" push'
commits 'bash -c "git commit -m x"'
commits 'cd x && git push'
for c in 'git push>/dev/null 2>&1' 'git push>log' $'git add -A && git \\\n  commit -m "x"' $'git \\\n  -C /x \\\n  push' 'git -C ~/My\ Repo push' 'git -c user.name=A\ B commit -m x' \
         '\git commit -m x' '"git" push' 'git "push"' '"/usr/bin/git" push' '$(which git) push' 'G=git; $G push' 'git subtree push --prefix=x origin y' 'git lfs push origin x' \
         "python3 -c \"import subprocess; subprocess.run(['git','push'])\""; do commits "$c"; done
quiet   'git status'
quiet   'git log --grep commit'
quiet   'git diff --stat && echo push'
quiet   'git -C "/a b" status'
quiet   'git stash list'
quiet   'git show HEAD:commit.txt'
quiet   'git --no-pager log push'
quiet   'git log -- commit'
quiet   'git lfs ls-files'

echo "# speed: a hook that times out lets the command through"
quick() {  # name command hook; must ask, and well inside the 10 s limit. Normally under 2 s, but CI runners are slow
  local s e r; s=$(date +%s); r=$(guard "${3:-guard-shared-org.sh}" "$2"); e=$(( $(date +%s) - s ))
  case "$r" in ''|BROKEN*|*'could not be parsed'*) flunk "should ask, and by parsing it: $1 -> $r"; return ;; esac   # else a parser that hangs and gives up passes too
  if [ "$e" -gt "${GUARD_LIMIT:-8}" ]; then flunk "guard took ${e}s on: $1"; else pass; fi
}
use local_manabie
W=$'\nsf project deploy start -o staging -d x'
quick '1500 writes'          "$(for i in $(seq 1 1500); do echo "line $i sf project deploy start -o local_manabie -d x$i; echo \"a b\""; done)$W"
quick 'one 400 KB segment'   "sf project deploy start -o local_manabie -d x $(awk 'BEGIN { for (i = 0; i < 70000; i++) printf "a \047b\047 " }')$W"
quick 'one 400 KB argument'  "sf api request rest /x -X POST -o local_manabie --body '$(awk 'BEGIN { for (i = 0; i < 40000; i++) printf "{\"a\":%d}", i }')'$W"
quick '400 KB of prose'      "$(awk 'BEGIN { for (i = 0; i < 13000; i++) print "don\047t do this; or that | thing" }')$W"
quick '300 cds to missing folders'   "$(for i in $(seq 1 300); do echo "cd services/q$i; npm test"; done); sf project deploy start -d y$W"
quick '300 subshell cds'     "$(for i in $(seq 1 300); do echo "(cd packages && ls $i)"; done); make push$W"
quick '2000 mlocal lines'    "$(for i in $(seq 1 2000); do echo "mlocal data"; done)$W"
quick '3000 open brackets'   "$(awk 'BEGIN { for (i = 0; i < 3000; i++) printf "(" }')$W"
quick '3000 open quotes'     "$(awk 'BEGIN { for (i = 0; i < 3001; i++) printf "\"\044(" }')$W"
quick 'large commit message' "git commit -m '$(awk 'BEGIN { for (i = 0; i < 40000; i++) printf "word %d ", i }')'" guard-git-commit.sh
quick 'commit after a lot'   "$(for i in $(seq 1 5000); do echo "git status $i"; done); git commit -m x" guard-git-commit.sh
asks "sf project deploy start -d x $(awk 'BEGIN { for (i = 0; i < 2000; i++) printf "a \047b\047 " }') -o staging" "'staging'"
[ -s "$T/broken" ] && flunk "the guard broke at least once: $(head -c 300 "$T/broken")"
summary
