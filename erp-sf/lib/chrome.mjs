// The browser the headless scripts use (demo kit, mlocal cert, erp-sf:verify). The repo's Playwright often
// expects a revision that isn't downloaded, so take the newest Chrome for Testing in Playwright's cache.
//   import { chromeForTesting } from ".../lib/chrome.mjs";  chromium.launch({ executablePath: chromeForTesting() })
//   node lib/chrome.mjs    prints the path
// Returns undefined when there is none: Playwright then uses its own default browser.
import fs from "fs";
import os from "os";
import path from "path";
import { fileURLToPath } from "url";

const ls = (d) => { try { return fs.readdirSync(d); } catch { return []; } };
const APPS = ["Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing", "Chromium.app/Contents/MacOS/Chromium", "chrome"];

export function chromeForTesting() {
    const caches = [process.env.PLAYWRIGHT_BROWSERS_PATH, path.join(os.homedir(), "Library/Caches/ms-playwright"), path.join(os.homedir(), ".cache/ms-playwright")];
    for (const cache of caches.filter(Boolean)) {
        const builds = ls(cache).filter((d) => /^chromium-\d+$/.test(d)).sort((a, b) => b.split("-")[1] - a.split("-")[1]);
        for (const build of builds) {
            for (const arch of ls(path.join(cache, build))) {
                const exe = APPS.map((a) => path.join(cache, build, arch, a)).find((f) => fs.existsSync(f));
                if (exe) return exe;
            }
        }
    }
    return undefined;
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) console.log(chromeForTesting() ?? "");
