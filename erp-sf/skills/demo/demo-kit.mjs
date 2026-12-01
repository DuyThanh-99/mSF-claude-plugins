// Demo kit for erp-sf:demo. Generated demo scripts import it through DEMO_KIT (set by bin/sf-demo):
//
//   const kit = await import(process.env.DEMO_KIT);
//   const d = await kit.openOrg({ path: "/lightning/o/MANAERP__Order__c/list" });
//   await d.chapter("AC-1 Open the order");
//   await d.caption("The user opens an order");
//   await d.click(d.page.getByRole("button", { name: "Single Period Change" }));
//   await d.check(d.page.getByText("Saved"), "AC-1 toast shows Saved");   // every Then gets a check
//   await d.hold(1500);
//   await d.finish();
//
// API of the object openOrg() returns:
//   chapter(title)          full-screen title card + a chapter mark in chapters.txt (one per Scenario)
//   caption(text)           bottom caption until the next one; "" clears it (one per When/Then)
//   click(loc) / fill(loc, value)   highlight the element, then act on it
//   check(loc, label)       a Then: fails the run when the element is not visible within 20 s
//   assert(ok, label, detail)       a Then the script measured itself (positions, sizes, styles)
//   goto(path)              navigate inside the org in the same session (multi-page scenarios)
//   hold(ms), highlight(loc)        pause on a result; ring an element without acting on it
//   finish()                last line: saves demo.webm, chapters.json and checks.json
//   page                    the Playwright page, for locators
//
// Run it through sf-demo, never with node directly: sf-demo checks the org first. Run alone, the kit
// still refuses an org that is not a local scratch org unless DEMO_CONFIRM_SHARED=1.
// A failed check writes checks.json and check-failed.png and, when recording, still saves the partial
// video so sf-demo can convert it. The frontdoor login URL carries a session: never printed or saved.
import { execFileSync } from "child_process";
import { createRequire } from "module";
import fs from "fs";
import os from "os";
import path from "path";
import { fileURLToPath } from "url";

const REPO = process.env.REPO_ROOT || process.cwd();
const OUT = process.env.DEMO_OUT || process.cwd();
const ORG = process.env.DEMO_ORG || "local_manabie";
const SIZE = { width: 1440, height: 900 };
// Dry run (sf-demo --dry-run): same steps and checks, no video, no pauses.
const DRY = process.env.DEMO_DRY === "1";
const wait = (page, ms) => page.waitForTimeout(DRY ? 0 : ms);

// Same rule as the erp-sf guard and sf-demo: lib/local-org.bash.
function refuseSharedOrg() {
    if (process.env.DEMO_CONFIRM_SHARED === "1") return;
    const lib = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../lib/local-org.bash");
    try {
        execFileSync("bash", [lib, ORG], { stdio: "ignore" });
    } catch {
        throw new Error(`'${ORG}' is not a local scratch org. Run the demo with sf-demo --org ${ORG} --confirm-shared after the user approves its writes.`);
    }
}

function chromeForTesting() {
    const cache = path.join(os.homedir(), "Library/Caches/ms-playwright");
    const dirs = fs.existsSync(cache)
        ? fs.readdirSync(cache).filter((d) => /^chromium-\d+$/.test(d)).sort((a, b) => b.split("-")[1] - a.split("-")[1])
        : [];
    for (const d of dirs) {
        const exe = path.join(cache, d, "chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing");
        if (fs.existsSync(exe)) return exe;
    }
    return undefined; // let Playwright use its own browser
}

function loginUrl(sfPath) {
    const out = execFileSync("sf", ["org", "open", "-o", ORG, "--path", sfPath, "--url-only", "--json"], {
        encoding: "utf8",
        stdio: ["ignore", "pipe", "ignore"]
    });
    const url = JSON.parse(out.replace(/\x1B\[[0-9;]*m/g, ""))?.result?.url;
    if (!url) throw new Error(`sf org open returned no URL for ${ORG}; check sf org display -o ${ORG}`);
    return url;
}

const OVERLAY_CSS = `
#__demo_caption{position:fixed;left:0;right:0;bottom:0;z-index:2147483647;pointer-events:none;
  background:rgba(17,24,39,.88);color:#fff;font:600 22px/1.35 -apple-system,Segoe UI,sans-serif;
  padding:14px 28px;text-align:center}
#__demo_card{position:fixed;inset:0;z-index:2147483647;pointer-events:none;display:flex;
  align-items:center;justify-content:center;background:rgba(17,24,39,.92);color:#fff;
  font:700 40px/1.3 -apple-system,Segoe UI,sans-serif;text-align:center;padding:0 10%}
.__demo_ring{position:fixed;z-index:2147483646;pointer-events:none;border:4px solid #f59e0b;
  border-radius:8px;box-shadow:0 0 0 6px rgba(245,158,11,.35)}`;

// Lightning keeps polling, so "networkidle" never comes: wait for the app header, then let the page settle.
async function lightningReady(page) {
    await page
        .locator("one-appnav, .slds-global-header, one-app-nav-bar")
        .first()
        .waitFor({ state: "visible", timeout: 90_000 })
        .catch(() => {});
    await page.locator(".slds-spinner_container:visible, lightning-spinner:visible").first()
        .waitFor({ state: "hidden", timeout: 15_000 }).catch(() => {});
    await page.waitForTimeout(1500);
}

// Page-side: add the overlay stylesheet once per page load.
function ensureStyle(css) {
    if (document.getElementById("__demo_css")) return;
    const s = document.createElement("style");
    s.id = "__demo_css";
    s.textContent = css;
    document.documentElement.appendChild(s);
}

export async function openOrg({ path: sfPath = "/lightning/page/home", slowMo = 250 } = {}) {
    refuseSharedOrg();
    const { chromium } = createRequire(path.join(REPO, "package.json"))("playwright");
    const browser = await chromium.launch({ headless: true, slowMo: DRY ? 0 : slowMo, executablePath: chromeForTesting() });
    const context = await browser.newContext(DRY ? { viewport: SIZE } : { viewport: SIZE, recordVideo: { dir: OUT, size: SIZE } });
    const page = await context.newPage();
    const started = Date.now();
    const chapters = [];
    const checks = [];
    let captionText = "";

    async function render() {
        await page.evaluate(ensureStyle, OVERLAY_CSS);
        await page.evaluate(
            ({ text }) => {
                let c = document.getElementById("__demo_caption");
                if (!text) return c?.remove();
                if (!c) {
                    c = document.createElement("div");
                    c.id = "__demo_caption";
                    document.documentElement.appendChild(c);
                }
                c.textContent = text;
            },
            { text: captionText }
        );
    }
    page.on("load", () => render().catch(() => {}));

    await page.goto(loginUrl(sfPath), { waitUntil: "domcontentloaded" });
    await lightningReady(page);
    const readyAt = (Date.now() - started) / 1000; // sf-demo trims the video to start here

    const d = {
        page,
        context,
        /** Full-screen title card, and a chapter mark for chapters.txt. */
        async chapter(title, ms = 2000) {
            chapters.push({ t: (Date.now() - started) / 1000, title });
            await page.evaluate(ensureStyle, OVERLAY_CSS);
            await page.evaluate(
                (title) => {
                    const card = document.createElement("div");
                    card.id = "__demo_card";
                    card.textContent = title;
                    document.documentElement.appendChild(card);
                },
                title
            );
            await wait(page, ms);
            await page.evaluate(() => document.getElementById("__demo_card")?.remove());
        },
        /** Bottom caption that stays until the next caption ("" clears it). */
        async caption(text, ms = 1200) {
            captionText = text;
            await render();
            await wait(page, ms);
        },
        /** Ring the element for a moment without acting on it (click and fill call this first). */
        async highlight(locator, ms = 700) {
            await locator.scrollIntoViewIfNeeded();
            const box = await locator.boundingBox();
            if (!box) return;
            await page.evaluate((b) => {
                const r = document.createElement("div");
                r.className = "__demo_ring";
                Object.assign(r.style, { left: `${b.x - 6}px`, top: `${b.y - 6}px`, width: `${b.width + 12}px`, height: `${b.height + 12}px` });
                document.documentElement.appendChild(r);
            }, box);
            await wait(page, ms);
            await page.evaluate(() => document.querySelectorAll(".__demo_ring").forEach((r) => r.remove()));
        },
        /** Assert a visible outcome (use one per Then). Fails the run when it does not appear. */
        async check(locator, label, timeout = 20_000) {
            try {
                await locator.first().waitFor({ state: "visible", timeout });
                checks.push({ label, ok: true });
                if (!DRY) await d.highlight(locator.first(), 900);
            } catch (e) {
                await fail(label, "not visible");
            }
        },
        /** Assert a condition the script measured (positions, sizes, computed styles). Fails the run when false. */
        async assert(ok, label, detail = "") {
            if (ok) return void checks.push({ label, ok: true, detail });
            await fail(label, detail);
        },
        async click(locator) {
            await d.highlight(locator);
            await locator.click();
        },
        async fill(locator, value) {
            await d.highlight(locator);
            await locator.fill(value);
        },
        /** Navigate inside the org (same session). */
        async goto(sfPath) {
            const base = new URL(page.url()).origin;
            await page.goto(base + sfPath, { waitUntil: "domcontentloaded" });
            await lightningReady(page);
        },
        async hold(ms = 1500) {
            await wait(page, ms);
        },
        /** Close and keep the recording as demo.webm; writes chapters.json. */
        async finish() {
            const video = await close();
            return DRY ? { checks } : { video, chapters };
        }
    };

    /** Close the browser; save checks.json and, when recording, demo.webm and chapters.json. */
    async function close() {
        const video = page.video();
        await context.close();
        await browser.close();
        fs.writeFileSync(path.join(OUT, "checks.json"), JSON.stringify(checks, null, 2));
        if (DRY || !video) return undefined;
        const dest = path.join(OUT, "demo.webm");
        fs.renameSync(await video.path(), dest);
        fs.writeFileSync(path.join(OUT, "chapters.json"), JSON.stringify({ start: Math.max(0, readyAt - 0.5), chapters }, null, 2));
        return dest;
    }

    /** A failed Then: screenshot, keep what was recorded so far, stop the run. */
    async function fail(label, detail = "") {
        checks.push({ label, ok: false, detail });
        await page.screenshot({ path: path.join(OUT, "check-failed.png") }).catch(() => {});
        await close().catch(() => {});
        throw new Error(`DEMO CHECK FAILED: ${label}${detail ? ` (${detail})` : ""}`);
    }
    return d;
}
