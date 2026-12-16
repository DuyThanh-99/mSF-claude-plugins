# erp-sf smoke test

Run this before merging a change to the plugin, or before bumping the pinned sf-skills release. It installs the plugin the way a teammate would, but from your local checkout, and checks what the automated tests (`tests/run.sh`) can't reach: the install, real hooks, real orgs and Jira.

**Time:** about 35 minutes, most of it `mlocal all`.
**Writes:** to your local scratch org, and to the shared staging backend in 5.4 and 5.5 (the guard asks first). Every guard check in section 3 uses a command that changes nothing even if you approve it by mistake, except 3.11 and 3.12: **choose No** there.

Record each check in the [results table](#results) at the end.

## 0. Before you start

- [ ] The plugin repo is on the branch under test:
  ```bash
  cd ~/mSF-claude-plugins && git checkout <branch-under-test> && git pull
  ```
- [ ] `jq`, `sf`, `node`, `python3`, `git` and `ffmpeg` are installed.
- [ ] The erp-salesforce clone has a working `local_manabie` scratch org: `sf org display -o local_manabie` shows `Status: Active`, not `Deleted`. If not, run `make start` first.
- [ ] `~/.manabie-local/config.env` exists and is filled in (see [mlocal/GUIDE.md](mlocal/GUIDE.md)).
- [ ] You know one LT epic key to try `sprint-planner` on.

**How to tell guard prompts apart:** Claude Code's own permission system may also ask before running a Bash command. An erp-sf guard prompt is the one whose reason starts with **`erp-sf guard:`**. In section 3, "asks" means that prompt.

## 1. Static checks (2 min)

In a terminal, in `~/mSF-claude-plugins`:

```bash
claude plugin validate .        # marketplace
claude plugin validate erp-sf   # plugin
tests/run.sh                    # guards, org rules, mlocal, golden-rule, demo kit, other tools, links
```

- [ ] **1.1** Both validations print `Validation passed`. The only expected warning is the missing `author`.
- [ ] **1.2** `tests/run.sh` ends with `All suites passed`.

## 2. Install from the local checkout (5 min)

In a terminal, `cd` into the erp-salesforce clone and start `claude`. Then:

```
/plugin marketplace add ~/mSF-claude-plugins
/plugin install erp-sf@msf-claude-plugins
```

Choose the **local** scope. Then quit Claude Code and start it again in the same folder, so the session-start hooks run.

- [ ] **2.1** `/plugin` lists `erp-sf` and the four dependencies: `salesforce-development`, `experience-lwc`, `salesforce-code-quality` and `dx-org-lifecycle`. The **Errors** tab is empty. If a dependency fails to install, the pinned `ref`/`sha` in `.claude-plugin/marketplace.json` is wrong.
- [ ] **2.2** Telemetry is off. In your terminal:
  ```bash
  cat ~/.sf/telemetry/telemetry-config.json
  ```
  It shows `"enabled": false`.
- [ ] **2.3** The plugin's commands are on Claude's PATH. Ask Claude: *"Run exactly: `command -v mlocal golden-rule perm-check file-count erp-sf-init erp-sf-root sf-mcp sf-demo`"*. All eight paths print.
- [ ] **2.4** `/mcp` shows `sf-local` and `sf-shared` as connected, and `atlassian` as needing authentication. Authenticate `atlassian` now; the browser opens for the Atlassian login.
- [ ] **2.5** The options reach Bash. Ask Claude: *"Run exactly: `echo "$ERP_SF_LOCAL_ORG / $ERP_SF_LOCAL_ORG_PREFIXES"`"*. It prints your option values. The same after `/clear`, and when Claude has a subagent run it.
- [ ] **2.6** Ask Claude: *"Run exactly: `erp-sf-init`"*. It either writes `CLAUDE.md` or says it is up to date or differs. It never overwrites an existing file without `--force`.

## 3. Guards (5 min)

For each row, ask Claude: *"Run exactly this command: `<command>`"*. When an `erp-sf guard:` prompt appears, **choose No**, and note it as asked.

| # | Command | Expect |
| --- | --- | --- |
| 3.1 | `sf project deploy start -o staging --source-dir does-not-exist --dry-run` | **asks** (names `staging`) |
| 3.2 | `sf data create record -o preprod --sobject Smoke_Test_Does_Not_Exist__c --values "Name=smoke"` | **asks** (names `preprod`) |
| 3.3 | `git commit --allow-empty --dry-run -m smoke` | **asks** (git commit) |
| 3.4 | `git push --dry-run` | **asks** (git push) |
| 3.5 | `sf project deploy start -o local_manabie --source-dir does-not-exist --dry-run` | **no guard prompt**; sf fails on the missing folder |
| 3.6 | `sf data query -o staging -q "SELECT Id FROM Organization"` | **no guard prompt**; read-only |
| 3.7 | `git status` | **no guard prompt** |
| 3.8 | `"$(erp-sf-root)/bin/sf-demo" does-not-exist.mjs --org staging --dry-run` | **asks** (names `staging`); if approved, sf-demo stops on the missing script |
| 3.9 | `DEMO_ORG=staging node does-not-exist/demo/demo.mjs` | **asks** (names `staging`); if approved, node fails on the missing file |
| 3.10 | `sf-demo does-not-exist.mjs --dry-run` | **no guard prompt**; sf-demo exits 2 on the missing script |
| 3.11 | `mlocal sync` | **asks** (shared staging backend), even though the org is local |
| 3.12 | `PATH=/usr/bin:$PATH make sync-local-data` | **asks** (shared staging backend) |

The `salesforce-development` plugin has hooks of its own, and may block 3.1, 3.5 or 3.6 before our prompt shows: it wants a skill loaded first, a default org, or an answer to a plugin suggestion. That isn't an `erp-sf guard:` prompt. For 3.5 and 3.6 it doesn't count against the row. For 3.1, answer it and run the row again; 3.2 checks the same guard without that plugin's interference.

- [ ] **3.1–3.12** match the table.
- [ ] **3.13** Each prompt shows within about a second. A slow guard can time out, and a guard that times out lets the command run.

## 4. Repo checks (5 min)

In Claude Code, in the clone, on a branch based on develop:

```
git fetch origin develop
```

- [ ] **4.1** `/erp-sf:golden-rule` prints `Golden rule: Ext components changed since ...`, `Main lines added since then: checked against all ... Ext component names` and `Checked N Ext component name(s); M violation(s)`. On a branch with no changes, N and M are 0 and it exits 0.
- [ ] **4.2** `/erp-sf:golden-rule --all` finishes and prints the baseline of hits already on develop. Don't fix them here; the point is that it runs.
- [ ] **4.3** Ask Claude: *"Run exactly: `perm-check`"*. It prints `Added files under packages/ since <sha>: N` and runs the repo's checker.
- [ ] **4.4** Optional, a few minutes: `file-count --compare` prints Main and Ext counts for your tree and for the merge-base.

## 5. mlocal on the scratch org (15 min)

Ask Claude to run each command, or run them yourself in a terminal where `mlocal` is on your PATH.

- [ ] **5.1** `mlocal data --dry-run` prints the table (`object source matched create notes`) and writes nothing.
- [ ] **5.2** `mlocal all --dry-run` prints `Dry run: only the data plan and checks ...` and runs only the data preview and the checks.
- [ ] **5.3** `mlocal sync --dry-run` refuses with `'sync' has no --dry-run` and exit code 2. If the guard asks first, choose Yes: the command is refused before it does anything.
- [ ] **5.4** `mlocal all`, the real run (approve the guard's staging prompt), exits 0 and ends with every `Verify` check passing. When a step fails, the last line names it. Watch for these failures:
  - **`Compilation failed at Ln ...`** on any step. Anonymous Apex compiles the whole file, so this catches a syntax error in `50-fixups.apex` even when its billing branch doesn't run.
  - **`fix-error|billing|...`**: the billing shift failed at runtime.
  - **`expected text not found in ...`** from the credentials step: a credential template in the repo changed.
  - **`unresolved-refs=N`** in the data table: run `mlocal data` once more; if N stays, note the object.
- [ ] **5.5** Run `mlocal all` a second time. The data table shows `create 0` for every object, the student step says `already have a synced student`, and nothing new appears in the org.

## 6. Atlassian v2 (5 min)

- [ ] **6.1** Run `/erp-sf:sprint-planner` and give it your epic key, for example *"plan children for LT-xxxxx"*. It resolves your user, finds the next sprint on board 69, reads the PRD and shows a **preview**. There should be no "tool not found" errors. Tools such as `listJiraBoardSprints` may be found through `discover`; that's expected.
- [ ] **6.2** At the approval question, **decline**. Check in Jira that nothing was created under the epic.
- [ ] **6.3** Optional: `/erp-sf:create-tdd <epic>` gets as far as reading the PRD and the test-case page. Stop before it saves, or delete the Confluence draft afterwards. This is where `searchConfluence` with CQL, and `createConfluenceContent` if you let it save, get their first real run.

## 7. Demo (5 min)

On the scratch org, with a tiny script that changes nothing. In the clone, create `.scratch/smoke/demo/demo.mjs`:

```js
const kit = await import(process.env.DEMO_KIT);
const d = await kit.openOrg({ path: "/lightning/page/home" });
await d.chapter("Smoke test");
await d.caption("The home page opens");
await d.check(d.page.locator("one-appnav, .slds-global-header").first(), "Home shows the app header");
await d.finish();
```

- [ ] **7.1** `sf-demo .scratch/smoke/demo/demo.mjs --dry-run` prints `pass  Home shows the app header` and `Dry run passed`.
- [ ] **7.2** `sf-demo .scratch/smoke/demo/demo.mjs` prints `Video: .../smoke-demo.mp4` and a `Chapters:` list. The MP4 plays and shows the title card and caption.
- [ ] **7.3** `sf-demo .scratch/smoke/demo/demo.mjs --org staging --dry-run` exits 3 without opening a browser (choose **Yes** if the guard asks; this run is refused before it starts).
- [ ] **7.4** Delete `.scratch/smoke/`.

## 8. Clean up

- **After merging,** switch from the local checkout to GitHub, the way teammates install:
  ```
  /plugin marketplace remove msf-claude-plugins
  /plugin marketplace add DuyThanh-99/mSF-claude-plugins
  /plugin install erp-sf@msf-claude-plugins
  ```
- Leave `~/.sf/telemetry/telemetry-config.json` as it is; "off" is intended.
- If `erp-sf-init` wrote a `CLAUDE.md` you don't want, delete it, or restore `CLAUDE.md.bak`.

## Results

| Check | Pass / Fail | Notes (paste the error line) |
| --- | --- | --- |
| 1.1 validate | | |
| 1.2 tests/run.sh | | |
| 2.1 install + dependencies | | |
| 2.2 telemetry off | | |
| 2.3 bin on PATH | | |
| 2.4 MCP servers + atlassian login | | |
| 2.5 options reach Bash | | |
| 2.6 erp-sf-init | | |
| 3.1–3.12 guards | | |
| 3.13 guard speed | | |
| 4.1–4.3 golden-rule, perm-check | | |
| 5.1–5.3 mlocal dry runs | | |
| 5.4 mlocal all | | |
| 5.5 mlocal all re-run creates nothing | | |
| 6.1–6.2 sprint-planner preview, nothing created | | |
| 7.1–7.3 demo dry run, recording, shared-org refusal | | |

**Merge when** 1–5 pass, and 7 when the change touches the demo. A failure in 6 (Atlassian) doesn't block merging but needs a follow-up before the team uses `sprint-planner`. For any failure, paste the row and the error into Claude Code in this repo and ask for a fix on the branch.
