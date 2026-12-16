#!/usr/bin/env bash
# demo-kit.mjs with a stub Playwright and a stub sf: every way a run can fail keeps its artifacts.   tests/demo-kit.sh
set -u
source "$(dirname "$0")/lib.sh"
REPO="$T/repo"; mkdir -p "$REPO/node_modules/playwright" "$T/bin"; echo '{}' > "$REPO/package.json"
cat > "$T/bin/sf" <<'SF'
#!/bin/bash
echo "$*" >> "$SF_LOG"; echo '{"status":0,"result":{"url":"https://x.my.salesforce.com/secur/frontdoor.jsp?sid=SECRET"}}'
SF
chmod +x "$T/bin/sf"; export PATH="$T/bin:$PATH" SF_LOG="$T/sf.log" GOTO_LOG="$T/goto.log"
cat > "$REPO/node_modules/playwright/index.js" <<'JS'
const fs = require("fs"), path = require("path");
const loc = (name) => ({ first() { return this; }, toString: () => `locator(${name})`,
  async waitFor() { if (name === "missing") throw new Error("timeout"); },
  async scrollIntoViewIfNeeded() { if (name === "detached") throw new Error("element detached"); },
  async boundingBox() { return null; },
  async click() { if (name === "stuck") throw new Error("click timeout"); }, async fill() {} });
exports.chromium = { async launch() { return { async close() {}, async newContext(o) {
  const file = o.recordVideo && path.join(o.recordVideo.dir, "raw.webm");
  let drop; const pending = new Promise((_, no) => { drop = () => no(new Error("page.waitForResponse: Target page, context or browser has been closed")); });
  pending.catch(() => {});
  return { async close() { drop(); await new Promise((r) => setTimeout(r, 100)); if (file) fs.writeFileSync(file, "video"); }, async newPage() { return {
    on() {}, locator: () => loc("header"), loc, waitForResponse: () => pending.then(), url: () => "https://x.lightning.force.com/a",
    async goto(u) { fs.appendFileSync(process.env.GOTO_LOG, u + "\n"); if (process.env.OPEN_FAILS) throw new Error("net::ERR at " + u); },
    async evaluate() {}, async waitForTimeout() {}, video: () => file ? { path: async () => file } : null,
    async screenshot({ path: p }) { fs.writeFileSync(p, "png"); } }; } }; } }; } };
JS
demo() {  # script body; sets OUT RC and D (the output folder)
  D="$T/out.$RANDOM"; mkdir -p "$D"; : > "$SF_LOG"
  printf 'const kit = await import(process.env.DEMO_KIT);\nconst d = await kit.openOrg();\nconst L = d.page.loc;\n%s\n' "$1" > "$D/demo.mjs"
  OUT=$(cd "$REPO" && DEMO_KIT="$PLUGIN/skills/demo/demo-kit.mjs" REPO_ROOT="$REPO" DEMO_OUT="$D" node "$D/demo.mjs" 2>&1); RC=$?
}
files() { (cd "$D" && echo *.*); }
checks() { jq -c '[.[]|[.label,.ok]]' "$D/checks.json"; }

demo 'await d.chapter("AC-1"); await d.click(L("ok")); await d.check(L("ok"), "saved"); await d.finish();'
is "$RC|$(checks)" '0|[["saved",true]]' "a passing demo: $OUT"; is "$(files)" "chapters.json checks.json demo.mjs demo.webm" "its files"
has "$(cat "$SF_LOG")" "-o local_manabie" "default org"
kept="chapters.json check-failed.png checks.json demo.mjs demo.webm"
demo 'await d.check(L("missing"), "AC-1 toast");'
is "$RC|$(checks)" '1|[["AC-1 toast",false]]' "a failed check"; is "$(files)" "$kept" "failed check keeps the recording"
demo 'await d.click(L("stuck"));'
is "$RC|$(checks)" '1|[["click locator(stuck)",false]]' "a click that times out"; is "$(files)" "$kept" "timeout keeps the recording"; has "$OUT" "click timeout" "shows the cause"
demo 'await d.check(L("detached"), "AC-2");'
is "$(checks)" '[["AC-2",true],["highlight locator(detached)",false]]' "highlight failing inside a check is recorded once"
demo 'throw new TypeError("typo in the script");'
is "$RC|$(checks)" '1|[["Script error",false]]' "an error in the script"; is "$(files)" "$kept" "script error keeps the recording"
OPEN_FAILS=1 demo 'await d.finish();'
is "$RC" 1 "the org doesn't open"; is "$(files)" "$kept" "failed open keeps the recording"; hasnt "$OUT$(cat "$D/checks.json")" SECRET "no session in the output"
DEMO_ORG=staging demo 'await d.finish();'
is "$RC|$(cat "$SF_LOG")" "1|" "shared org refused before sf runs"; has "$OUT" "not a local scratch org" "says why"
DEMO_ORG=staging DEMO_CONFIRM_SHARED=0 demo 'await d.finish();'
is "$RC|$(cat "$SF_LOG")" "1|" "sf-demo sends 0 without --confirm-shared: refused too"
DEMO_ORG=staging DEMO_CONFIRM_SHARED=1 demo 'await d.finish();'
is "$RC" 0 "a confirmed shared org: $OUT"; has "$(cat "$SF_LOG")" "-o staging" "opens that org"
demo 'await d.assert(true, "AC-3 aligned"); await d.assert(2 > 3, "AC-4 order", "top 2, bottom 3"); await d.finish();'
is "$RC|$(checks)" '1|[["AC-3 aligned",true],["AC-4 order",false]]' "a failed measurement"; has "$OUT" "top 2, bottom 3" "with its detail"; is "$(files)" "$kept" "failed measurement keeps the recording"
demo 'await d.goto("/lightning/o/Contact/list"); await d.finish();'
is "$RC|$(tail -1 "$GOTO_LOG")" "0|https://x.lightning.force.com/lightning/o/Contact/list" "goto stays in the org"
demo 'Promise.reject("lost session"); await new Promise((r) => setTimeout(r, 1000)); await d.finish();'
is "$RC|$(jq -c '[.[]|[.label,.detail]]' "$D/checks.json")" '1|[["Script error","lost session"]]' "a promise nobody awaits"; is "$(files)" "$kept" "it keeps the recording"
# closing the browser rejects every wait that is still pending, while the files are being saved
demo 'const r = d.page.waitForResponse("x"); await d.click(L("stuck")); await r; await d.finish();'
is "$RC|$(checks)" '1|[["click locator(stuck)",false]]' "a failing click with a wait pending"; is "$(files)" "$kept" "it keeps the recording"; has "$OUT" "click timeout" "and shows the cause"
demo 'd.page.waitForResponse("x"); await d.check(L("ok"), "saved"); await d.finish();'
is "$RC|$(checks)" '0|[["saved",true]]' "a passing demo with a wait it never awaits: $OUT"; is "$(files)" "chapters.json checks.json demo.mjs demo.webm" "its files"
demo 'await d.finish(); await d.page.waitForResponse("x");'; is "$RC" 1 "using the page after finish fails"
demo 'await d.finish(); throw new Error("late typo");'; is "$RC" 1 "an error after finish fails"; has "$OUT" "late typo" "and is shown"
DEMO_DRY=1 demo 'await d.check(L("ok"), "saved"); await d.finish();'
is "$RC|$(files)" "0|checks.json demo.mjs" "dry run records nothing"
ERP_SF_LOCAL_ORG=my_scratch demo 'await d.finish();'; has "$(cat "$SF_LOG")" "-o my_scratch" "follows local_org"
summary
