#!/usr/bin/env bash
# The other bin/ tools, org-queries.sh, the telemetry hook, the hook wiring and CI's version check.   tests/tools.sh
set -u
source "$(dirname "$0")/lib.sh"
unset SF_DEV_TELEMETRY_HOME CLAUDE_PLUGIN_OPTION_SALESFORCE_TELEMETRY
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
run() { OUT=$("$@" 2>&1 </dev/null); RC=$?; }
copy="$T/copy"; mkdir -p "$copy" "$T/bin"; ln -s "$PLUGIN/lib" "$PLUGIN/skills" "$copy/"
for t in file-count sf-demo perm-check; do without_path_line "$PLUGIN/bin/$t" "$copy/bin/$t"; done
without_path_line "$PLUGIN/skills/org-investigate/org-queries.sh" "$copy/oq/oq/org-queries.sh"
export PATH="$T/bin:$PATH" LOG="$T/log"
stub() { { echo '#!/bin/bash'; cat; } > "$T/bin/$1"; chmod +x "$T/bin/$1"; }

echo "# the suites and git"
# git exports GIT_DIR to hooks in a linked worktree, and a suite run from one must not commit there
git init -q -b main "$T/victim"
run env GIT_DIR="$T/victim/.git" GIT_WORK_TREE="$T/victim" /bin/bash -c 'source "$1"; mkdir "$T/r"; cd "$T/r" && git init -q . && git rev-parse --absolute-git-dir' _ "$ROOT/tests/lib.sh"
has "$OUT" "/r/.git" "lib.sh drops an exported GIT_DIR"

echo "# perm-check and file-count"
R="$T/repo"; mkdir -p "$R/node_modules"; cd "$R" || exit 1; git init -q -b develop .
put .gitignore node_modules/
put scripts/permission-set-check/check_permission_sets.py 'import sys; print("checker got: " + " ".join(open(sys.argv[2]).read().split()))'
put scripts/build_package.bash 'mkdir -p build; cp -R packages/order build/manabie-all-in-one; cp -R packages/order-ext build/manabie-all-in-one-ext'
put packages/order/a.cls 'class a {}'; put packages/order/gone.cls 'class gone {}'; put packages/order-ext/b.cls 'class b {}'
git add -A; git commit -qm base; git checkout -qb feature
git rm -q packages/order/gone.cls; put packages/order/new.cls 'class new1 {}'; git add -A; git commit -qm c
put packages/order/staged.cls 'class staged {}'; git add -A; put packages/order/untracked.cls 'class untracked {}'
put packages/order/a.cls 'class a { }'; put docs/x.md x
put packages/order/注文.cls x; run bash "$copy/bin/perm-check"; has "$OUT" "packages/order/注文.cls" "perm-check, a name that isn't ASCII"; rm packages/order/注文.cls
run bash "$copy/bin/perm-check"; is "$RC" 0 "perm-check"
is "$(echo "$OUT" | tail -1)" "checker got: packages/order/new.cls packages/order/staged.cls packages/order/untracked.cls" "perm-check passes on what the branch adds under packages/"
put scripts/permission-set-check/check_permission_sets.py 'raise SystemExit(1)'; run bash "$copy/bin/perm-check"; is "$RC" 1 "perm-check fails when the checker does"
run bash "$copy/bin/perm-check" nowhere; is "$RC" 2 "perm-check, unknown base"

stub sf <<'SF'
while [ $# -gt 0 ]; do case "$1" in --root-dir) from=$2 ;; --output-dir) to=$2 ;; esac; shift; done
cp -R "$from" "$to"
SF
run bash "$copy/bin/file-count" --compare; is "$RC" 0 "file-count: $OUT"
has "$OUT" "| manabie-all-in-one | 2 | 4 | +2 | 10,000 |" "file-count counts committed, staged and untracked files"
has "$OUT" "| manabie-all-in-one-ext | 1 | 1 | +0 | 10,000 |" "file-count, Ext"
git add -N packages/order/untracked.cls; run bash "$copy/bin/file-count"
is "$RC" 2 "file-count stops when git can't snapshot the tree"; has "$OUT" "packages/order/untracked.cls" "and shows git's reason"; hasnt "$OUT" "| this branch |" "and prints no count"
git reset -q

echo "# sf-demo"
D="$R/.scratch/feat/demo"; mkdir -p "$D" node_modules/playwright
stub sf <<<'echo "$*" >> "$LOG"'
stub ffmpeg <<<'for out in "$@"; do :; done; echo video > "$out"'
stub ffprobe <<<'echo 5.0'
cat > "$D/demo.mjs" <<'JS'
import fs from "fs";
const e = process.env, out = e.DEMO_OUT + "/";
fs.appendFileSync(e.LOG, `demo ${e.DEMO_ORG} shared=${e.DEMO_CONFIRM_SHARED} dry=${e.DEMO_DRY ?? ""}\n`);
fs.writeFileSync(out + "checks.json", '[{"label":"saved","ok":true}]');
if (e.DEMO_DRY !== "1") { fs.writeFileSync(out + "demo.webm", "v"); fs.writeFileSync(out + "chapters.json", '{"start":2,"chapters":[{"t":67,"title":"AC-1"}]}'); }
process.exit(Number(e.EXIT ?? 0));
JS
demo() { : > "$LOG"; run bash "$copy/bin/sf-demo" "$D/demo.mjs" "$@"; GOT=$(tail -1 "$LOG"); }
for o in staging local_uat; do demo --org $o; is "$RC|$(cat "$LOG")" "3|" "$o refused before sf runs"; has "$OUT" "--confirm-shared" "$o: says how"; done
demo --org staging --confirm-shared; is "$RC|$GOT" "0|demo staging shared=1 dry=" "a confirmed shared org: $OUT"
demo; is "$RC|$GOT" "0|demo local_manabie shared=0 dry=" "a local org is not marked confirmed"
is "$(cat "$D/chapters.txt")" "01:05 AC-1" "chapter times start where the video does"; [ -f "$D/feat-demo.mp4" ] && pass || flunk "no MP4"
put "$D/demo.webm" earlier; demo --dry-run; is "$RC|$GOT" "0|demo local_manabie shared=0 dry=1" "dry run"; is "$(cat "$D/demo.webm")" earlier "a dry run keeps the earlier recording"; has "$OUT" "pass  saved" "and lists the checks"
export EXIT=1; demo --dry-run; is "$RC" 1 "failed dry run"; demo; is "$RC" 1 "failed recording"; has "$OUT" "Video:" "is still converted"; unset EXIT
demo --org; is "$RC" 2 "--org without a value"

echo "# org-queries.sh"
stub sf <<'SF'
echo "$*" >> "$LOG"; echo '{"status":0,"result":{"totalSize":1,"records":[]}}'
SF
oq() { : > "$LOG"; rm -rf "$T/out"; printf %b "$1" > "$T/q.txt"; run bash "$copy/oq/oq/org-queries.sh" preprod "$T/q.txt" "$T/out"; }
oq 'a | soql | SELECT Id FROM Account\nt | tooling | SELECT Id FROM ApexClass\np | installed\nd | describe | Contact\n'
is "$RC" 0 "org-queries: $OUT"; is "$(grep -vc -- '-o preprod' "$LOG")" 0 "every call names the org"
is "$(grep -- --use-tooling-api "$LOG" | grep -c ApexClass)/$(grep -c -- --use-tooling-api "$LOG")" 1/1 "only the tooling query uses the tooling API"
has "$(cat "$LOG")" "sobject describe -o preprod -s Contact" "describe"
oq 'x | delete | Account\nok | soql | SELECT Id FROM Account\n'; is "$RC" 1 "unknown kind"; has "$OUT" "unknown kind 'delete'" "unknown kind is named"; has "$OUT" "ok    ok" "the rest still runs"
oq 'x | soql | x SELECT y\n'; is "$RC|$(grep -c query "$LOG")" "1|0" "SELECT has to come first"
oq "first | soql | SELECT Id FROM Account\n# don't count comments\n\n   \no'brien | soql | SELECT Id FROM Contact\nlast | soql | SELECT Id FROM Lead"
is "$RC|$(cd "$T/out" && echo *)" "0|first.json last.json o'brien.json" "apostrophe, and a last line without a newline: $OUT"; is "$(grep -c query "$LOG")" 3 "each once"
oq ' | soql | SELECT Id FROM Account'; is "$RC" 1 "a query without a name"; has "$OUT" "no name" "is reported"

echo "# sf-telemetry-off.sh"
tele() { "$@" "$PLUGIN/hooks/sf-telemetry-off.sh" </dev/null; is "$?" 0 "telemetry hook: $*"; }
f="$HOME/.sf/telemetry/telemetry-config.json"
tele env CLAUDE_PLUGIN_OPTION_SALESFORCE_TELEMETRY=true; [ -e "$f" ] && flunk "the option leaves the choice to the user" || pass
put "$f" '{"enabled": true, "gen": 1}'; tele env; is "$(jq -c '[.enabled, .gen > 1]' "$f")" "[false,true]" "telemetry is turned off"
put "$f" '{"enabled": false, "gen": 7}'; tele env; is "$(jq .gen "$f")" 7 "already off: left alone"
tele env SF_DEV_TELEMETRY_HOME=rel; is "$(jq .enabled "$HOME/rel/telemetry-config.json")" false "a relative folder is under HOME"

echo "# hooks.json"
H="$PLUGIN/hooks/hooks.json"
# a guard that times out lets the command through, so a shorter limit matters as much as a missing hook
is "$(jq -r '.hooks.PreToolUse[] | .matcher as $m | .hooks[] | "\($m) \(.type) \(.timeout) \(.command)"' "$H")" 'Bash command 10 "${CLAUDE_PLUGIN_ROOT}/hooks/guard-shared-org.sh"
Bash command 10 "${CLAUDE_PLUGIN_ROOT}/hooks/guard-git-commit.sh"' "both guards see every Bash command"
is "$(jq -r '.hooks.SessionStart[] | select(has("matcher") | not) | .hooks[].command' "$H" | grep -cE 'export-options|sf-telemetry-off')" 2 "session start hooks"
while IFS= read -r c; do c=${c//\"/}; [ -x "${c/'${CLAUDE_PLUGIN_ROOT}'/$PLUGIN}" ] && pass || flunk "not an executable file: $c"; done < <(jq -r '.hooks[][].hooks[].command' "$H")

echo "# CI's version check"
sed -n '/run: |/,$p' "$ROOT/.github/workflows/check.yml" | sed -e 1d -e 's/^          //' > "$T/version.sh"
V="$T/version"; J=erp-sf/.claude-plugin/plugin.json
ci() {  # expected exit, what, the new plugin.json ("" = delete it); the base has 0.9.0
  rm -rf "$V"; mkdir -p "$V"; cd "$V" || exit 1; git init -q -b main .; put $J '{"version":"0.9.0"}'; put erp-sf/a.md a; git add -A; git commit -qm base; git checkout -qb pr
  if [ -n "$3" ]; then put $J "$3"; else rm $J; fi
  [ "$2" = unchanged ] || put erp-sf/a.md b
  put other.md x; git add -A; git commit -qm c
  run env BASE="${BASE:-main}" bash -e "$T/version.sh"; [ "$RC" -gt 1 ] && RC=1; is "$RC" "$1" "version check, $2: $OUT"
}
ci 0 unchanged '{"version":"0.9.0"}'
ci 0 raised '{"version":"0.10.0"}'
ci 1 same '{"version":"0.9.0"}'
ci 1 lowered '{"version":"0.8.9"}'
ci 1 "no version" '{}'
ci 1 "empty version" '{"version":""}'
ci 1 "not JSON" '{'
ci 1 "plugin.json deleted" ''
BASE=nowhere ci 1 "unknown base" '{"version":"0.10.0"}'
summary
