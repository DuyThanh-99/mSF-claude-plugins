// Imports the staging signing keystore into the scratch org via Setup > Certificate and Key Management.
// There is no API/metadata path for keystore import, so this drives the UI headlessly.
// usage: node 20-cert.mjs [--probe] [--manual]
import { createRequire } from 'module';
import { execFileSync } from 'child_process';
import { readFileSync, existsSync, mkdirSync } from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';
import { chromeForTesting } from '../../lib/chrome.mjs';

const home = process.env.ML_HOME || path.join(os.homedir(), '.manabie-local');
const unknown = process.argv.slice(2).find((a) => !['--probe', '--manual'].includes(a));
if (unknown) { console.error(`  FAIL unknown argument ${unknown}; usage: mlocal cert [--probe | --manual]`); process.exit(2); }
// mlocal exports config.env (sourced by bash, so quotes and $VARs are already resolved) plus the
// defaults from common.bash; the file is parsed here only when this step runs on its own.
const KEYS = ['REPO_ROOT', 'JKS_PATH', 'JKS_PASSWORD', 'CERT_NAME'];
const fileCfg = existsSync(path.join(home, 'config.env')) ? Object.fromEntries(readFileSync(path.join(home, 'config.env'), 'utf8').split('\n')
  .map((l) => l.replace(/^export\s+/, '')).filter((l) => /^[A-Z_]+=/.test(l)).map((l) => {
    const i = l.indexOf('=');
    let v = l.slice(i + 1).trim();
    const q = v.match(/^(["'])(.*)\1(\s+#.*)?$/);
    v = q ? q[2] : v.replace(/\s+#.*$/, '').trim();
    return [l.slice(0, i), v];
  })) : {};
const cfg = Object.fromEntries(KEYS.map((k) => [k, process.env[k] ?? fileCfg[k] ?? '']));
// the org rule and the choice of org live in lib/local-org.bash
const localOrg = (arg) => execFileSync('bash', [fileURLToPath(new URL('../../lib/local-org.bash', import.meta.url)), arg], { encoding: 'utf8' }).trim();
cfg.ORG_ALIAS = localOrg('--mlocal-org');
try { localOrg(cfg.ORG_ALIAS); } catch { console.error(`  FAIL ${cfg.ORG_ALIAS} is not a local scratch org; mlocal only works on those`); process.exit(2); }
if (!cfg.REPO_ROOT) { console.error('  FAIL REPO_ROOT is not set (run through mlocal, or set it in config.env)'); process.exit(2); }
const probe = process.argv.includes('--probe');
const manual = process.argv.includes('--manual');
const require = createRequire(path.join(cfg.REPO_ROOT, 'package.json'));
const { chromium } = require('playwright');
mkdirSync(path.join(home, 'logs'), { recursive: true });
const shot = async (page, name) => page.screenshot({ path: path.join(home, 'logs', `cert-${name}.png`), fullPage: true }).catch(() => {});

const sf = (...args) => {
  try { return JSON.parse(execFileSync('sf', [...args, '-o', cfg.ORG_ALIAS, '--json'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })); } catch (e) {
    let why = e.message.split('\n')[0];
    try { why = JSON.parse(e.stdout).message || why; } catch { /* sf printed no JSON */ }
    console.error(`  FAIL sf ${args[0]} ${args[1]} on ${cfg.ORG_ALIAS}: ${why}`); process.exit(1);
  }
};
// already imported? (Tooling API, no UI needed)
const q = sf('data', 'query', '--use-tooling-api', '-q', `SELECT Id FROM Certificate WHERE DeveloperName='${cfg.CERT_NAME}'`);
if (q.result.totalSize > 0 && !probe) { console.log(`  ok  certificate ${cfg.CERT_NAME} already present`); process.exit(0); }
if (!probe && !manual && !cfg.JKS_PASSWORD) { console.error('  FAIL JKS_PASSWORD is empty in config.env (or run: mlocal cert --manual)'); process.exit(2); }
if (!manual && !existsSync(cfg.JKS_PATH)) { console.error(`  FAIL keystore not found: ${cfg.JKS_PATH}`); process.exit(2); }

const open = sf('org', 'open', '--path', '/lightning/setup/CertificatesAndKeysManagement/home', '--url-only');
let browser;
try {
  browser = await chromium.launch({ headless: !manual, executablePath: chromeForTesting() });
} catch (e) {
  console.error(`  FAIL could not start Chromium: ${e.message.split('\n')[0]}`);
  console.error(`  Install the browser once: (cd "${cfg.REPO_ROOT}" && npx playwright install chromium), then rerun mlocal cert`);
  process.exit(1);
}
const page = await (await browser.newContext({ viewport: { width: 1400, height: 1000 } })).newPage();
ui: try {
  await page.goto(open.result.url, { waitUntil: 'commit' }).catch(() => {}); // login redirect chain interrupts goto
  await page.waitForURL(/salesforce-setup\.com|lightning\.force\.com\/lightning\/setup/, { timeout: 90000 }).catch(() => {});
  await page.waitForLoadState('load').catch(() => {}); await page.waitForTimeout(4000);
  if (manual) { console.log('  Import the keystore in the opened window, then close it.'); await page.waitForEvent('close', { timeout: 0 }); break ui; }
  // Setup pages render inside iframes; find the frame that holds a selector
  const inFrames = async (sel, ms = 60000) => {
    const end = Date.now() + ms;
    while (Date.now() < end) {
      for (const fr of page.frames()) { const l = fr.locator(sel).first(); if (await l.count().catch(() => 0)) return l; }
      await page.waitForTimeout(700);
    }
    throw new Error(`selector not found in any frame: ${sel}`);
  };
  await (await inFrames('input[value="Import from Keystore"], button:has-text("Import from Keystore")')).click();
  await page.waitForTimeout(3000); await shot(page, '1-import-page');
  await (await inFrames('input[type=file]')).setInputFiles(cfg.JKS_PATH);
  await (await inFrames('input[type=password]')).fill(probe ? 'probe-wrong-password' : cfg.JKS_PASSWORD);
  await shot(page, '2-filled');
  await (await inFrames('input[value="Save"], input[type=submit], button[type=submit]')).click();
  await page.waitForTimeout(5000); await shot(page, '3-after-save');
  if (probe) { console.log('  probe done; see ~/.manabie-local/logs/cert-*.png'); process.exit(0); }
  // the keystore can hold several aliases; accept the one named like CERT_NAME, otherwise the first
  const save = await inFrames('input[value="Save"], input[value="Import"], button:has-text("Save")', 8000).catch(() => null);
  if (save) { await save.click(); await page.waitForTimeout(5000); }
  await shot(page, '4-done');
} catch (e) {
  await shot(page, 'error'); console.error('  FAIL cert import: ' + e.message + ' (screenshot in ~/.manabie-local/logs)'); process.exit(1);
} finally { await browser.close(); }
const after = sf('data', 'query', '--use-tooling-api', '-q', 'SELECT DeveloperName FROM Certificate').result.records.map((r) => r.DeveloperName);
if (!after.includes(cfg.CERT_NAME)) { console.error(`  FAIL ${cfg.CERT_NAME} not present after import; certificates: ${after.join(', ')} (rename in Setup if the keystore alias differs)`); process.exit(1); }
console.log(`  ok  certificate ${cfg.CERT_NAME} imported`);
