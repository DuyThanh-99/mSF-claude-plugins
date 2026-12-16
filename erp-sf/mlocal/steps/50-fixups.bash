#!/usr/bin/env bash
set -uo pipefail
source "${ML_CODE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}/lib/common.bash"
no_args "$@"
require_local_org
log "Fixups: current AY, product links, billing dates, student sync switch"
fill_apex "$ML_CODE/steps/50-fixups.apex" "$ML_HOME/logs/50-fixups.run.apex" __GRADE__ "$STUDENT_GRADE_PID" __LOC__ "$(student_location)"
res=$(apex_report "$ML_HOME/logs/50-fixups.run.apex"); rc=$?
echo "$res"
if grep -q "^fix-error" <<<"$res"; then warn "some fixups failed (see above)"; rc=1; fi
exit $rc
