# Using erp-sf

erp-sf is the team's Claude Code plugin for the erp-salesforce repo. It adds:

- **Skills** for the work we repeat: planning epics, building features from a PRD, Main vs Ext placement, fixing CI, investigating bugs in customer orgs.
- **Guards** that ask before Claude writes to a shared org or the staging backend, or commits.
- **`mlocal`**, which finishes setting up your local scratch org.

This guide covers setup and day-to-day use. For a one-line description of every piece, see the [README](../README.md). For mlocal in depth, see [mlocal/GUIDE.md](mlocal/GUIDE.md).

## 1. Set up

### Once per machine

1. **Install the tools.** You need `jq`, `sf`, `node`, `python3` and `git`; `jq` is the one people miss (`brew install jq`). Recording demos also needs `ffmpeg` (`brew install ffmpeg`). Without `jq` the guards can't read which org a command targets, so they ask about anything that looks like an org write, a commit or a push.
2. **Install the plugin.** In Claude Code:
   ```
   /plugin marketplace add DuyThanh-99/mSF-claude-plugins
   /plugin install erp-sf@msf-claude-plugins
   ```
   Pick the **local** scope to enable it only in the erp-salesforce clone you run it from. Installing erp-sf also installs four Salesforce plugins from forcedotcom: `salesforce-development`, `experience-lwc`, `salesforce-code-quality` and `dx-org-lifecycle`.
3. **Sign in to Jira and Confluence.** Run `/mcp`, choose `atlassian`, and sign in in the browser. It uses your own Atlassian permissions. `sprint-planner`, `create-tdd` and `prd-to-feature` need it.
4. **Check the options.** Open `/plugin` > erp-sf > configure. The defaults suit most people:

   | Option | Default | Change it when |
   | --- | --- | --- |
   | `local_org` | `local_manabie` | your scratch org has another alias. Skills, `sf-demo`, `mlocal` and the read/write MCP server use it |
   | `local_org_prefixes` | `local_` | you create scratch orgs under other alias prefixes. It only matters before sf knows the alias; after that, sf's own record decides |
   | `shared_read_orgs` | `staging,preprod` | you need SOQL access to other shared orgs |
   | `tdd_folder` | `1351450670` | your team keeps TDDs in another Confluence folder |
   | `salesforce_telemetry` | `false` | you want to decide on forcedotcom's telemetry yourself |

   Start a new session after changing an option: commands in Bash get the values at session start. In `~/.manabie-local/config.env`, a filled-in `ORG_ALIAS` beats `local_org`; leave it blank to follow the option. Most of the repo's own `make` targets, `make start` among them, always use `local_manabie`; `make test-class` and `make test-method` use your default org.

5. **Set up mlocal.** Follow "Set up a new machine" in [mlocal/GUIDE.md](mlocal/GUIDE.md). You'll need the keystore and its password from the team.

### Once per erp-salesforce clone

In the clone, inside Claude Code:

```
erp-sf-init
```

This writes the team `CLAUDE.md` into the clone. If one already exists, it shows the difference and leaves it alone; `erp-sf-init --force` replaces it and keeps the old one as `CLAUDE.md.bak`.

Then build the local org once:

```
make start          # in your terminal, as usual
mlocal all          # in Claude Code, or ask Claude to "set up the local org"
```

On a fresh org, turn on Identity Provider first (Setup > Identity Provider > Enable). `mlocal verify` should end with every check passing.

## 2. How you call things

There are two kinds of skills.

**Commands you run yourself.** Type them with their arguments. Claude never starts these on its own:

| Command | Use it to |
| --- | --- |
| `/erp-sf:prd-to-feature LT-110982` | Build a feature from a Jira epic or PRD URL, from spec to PR |
| `/erp-sf:create-tdd LT-98426` | Draft the epic's Technical Design Document as a Confluence draft |
| `/erp-sf:ci-fix <Actions run URL>` | Find why a CI run failed and fix it on the branch (you can paste the log instead of a URL) |
| `/erp-sf:org-investigate LT-12345 [alias] [login URL]` | Find the root cause of a bug in a customer, preprod or staging org, read-only |
| `/erp-sf:golden-rule [--all]` | Check that nothing in Main names an Ext component |
| `/erp-sf:demo <feature> [AC ids] [--org <alias>]` | Record an MP4 demo of a built feature from its ACs, with captions and chapters |
| `/erp-sf:grill-with-docs` | Stress-test a plan and record the terms and decisions in `GLOSSARY.md` and `docs/adr/` |
| `/erp-sf:to-spec`, `/erp-sf:to-tickets` | Turn the conversation into a spec, then into tickets under `.scratch/` |
| `/erp-sf:implement <ticket>` | Build one ticket or spec test-first, reviewed and left uncommitted |
| `/erp-sf:implement-spec` | Build every ticket of a spec in parallel on one integration branch. It asks you once before creating branches, commits and merges |

**Skills Claude loads when the work matches.** You can still call them by name, for example `/erp-sf:sprint-planner`, or just ask in plain words:

| Skill | Claude uses it when you |
| --- | --- |
| `sprint-planner` | ask to plan Feature, Demo and TDD children for LT epics |
| `package-placement` | create or move metadata and need to decide Main or Ext |
| `apex-conventions` | write or change Apex (sharing, USER_MODE, test data rules) |
| `ext-move-playbook` | move a trigger, class or override from Main to Ext, or roll a move back |
| `local-org` | need the scratch org set up, synced, or fixed after a callout or cert error |
| `verify` | want a change checked in the scratch org UI, with evidence |
| `order-group-import` | work on Order Group batch import or Bulk Add Student Course |
| `pr` | ask for a PR body |
| `tdd`, `diagnosing-bugs`, `grilling` | work test-first, debug a hard bug, or stress-test a plan |
| `domain-modeling`, `writing-for-agents` | settle domain terms, or write skills and `CLAUDE.md` files |

There are also two **agents** you can ask for by name:
- **`placement-reviewer`**, for example "run the placement-reviewer agent on this branch". It reviews new and moved metadata against the placement rules and changes nothing.
- **`sf-feature-builder`**, which `prd-to-feature` uses to build one slice of an approved spec at a time.

## 3. Common workflows

### Plan a sprint from your epics

Ask "plan my LT epics", or give a key: "plan children for LT-110982".

`sprint-planner` finds the next sprint on board 69 and reads each epic's PRD. It then proposes one Feature per user story, plus a Demo task and an "Add TDD & review test cases" task, with story points. Nothing is created in Jira until you approve the preview.

### Build a feature from an epic

```
/erp-sf:prd-to-feature LT-110982
```

The skill works in phases and stops at each **gate** for your approval:

1. **Intake:** reads the epic, the PRD and recent develop commits.
2. **Spec (gate):** writes `.scratch/<feature>/spec.md` with an AC trace table, a placement table and open questions.
3. **Placement (gate):** checks every file's Main or Ext target.
4. **Build:** `sf-feature-builder` builds each slice test-first.
5. **Static checks:** Jest, Prettier, XML lint, permission-set check, golden-rule.
6. **Deploy and test:** deploys to your local org and runs the feature's Apex tests. Main must pass without Ext.
7. **Code review (gate):** you choose which findings to fix.
8. **Verify (gate):** runs each AC in the scratch org UI and saves evidence to `.scratch/<feature>/evidence/`.
9. **Handoff:** stages the feature files. It writes a PR body only if you ask. It does **not** commit; you do that, and the commit guard asks first.

Answer the open questions it raises, especially missing EN/JP wording. It won't invent JP text.

### Write the TDD

```
/erp-sf:create-tdd LT-98426
```

This reads the epic, the PRD, the test-case page and the commits for the key, then saves a **draft** page in Confluence for you to review. To use a different parent folder, pass its id as the second argument.

### Before you open a PR

| Check | How |
| --- | --- |
| Main doesn't name Ext | `/erp-sf:golden-rule` (exit 0 means clean) |
| Permission sets cover new files | `perm-check` |
| Package file counts | `file-count --compare` (put the Main and Ext numbers in the PR) |
| Placement review | "run the placement-reviewer agent on this branch" |
| PR body | "write the PR body" (the `pr` skill) |

`golden-rule` and `perm-check` compare against `develop`. Run `git fetch origin develop` first, or they stop with exit 2.

### CI failed

```
/erp-sf:ci-fix https://github.com/.../actions/runs/123
```

It reads the failing job and checks it against known false positives in `reference/ci-gotchas.md`. Then it decides whether your branch caused the failure, reproduces it, and fixes it without committing. When a run teaches a new one, it prints a `ci-gotchas.md` row for a PR to the plugin repo (in a checkout of that repo it adds the row itself).

### A bug in a customer, preprod or staging org

```
/erp-sf:org-investigate LT-12345 partner_uat https://partner--uat.sandbox.my.salesforce.com
```

This is read-only. It matches the org's installed package version to a git tag, so it reads the code that is actually running there, then collects evidence and writes a report. If the org isn't connected yet, it asks you to sign in. Preprod sessions expire quickly, so it runs its queries while you sign in.

### Move a component from Main to Ext

Ask "move `<Trigger/Class/Override>` to Ext" (or "roll back the Ext move of ..."). `ext-move-playbook` covers the steps, the grants and the golden-rule check for each kind of component.

### Record a demo of a feature

```
/erp-sf:demo order-change AC-1 AC-3
```

Give it the feature slug (its `.scratch/<feature>/spec.md`) or the spec path, optionally the ACs to show, and `--org <alias>`; without `--org` it asks which connected org, defaulting to your local org. Everything goes in `.scratch/<feature>/demo/`. It stops for you at each gate:

1. **Scenarios (you approve):** `scenarios.feature` in Gherkin, one scenario per AC, plus a data plan saying which records exist and which must be created. Edit the file if you like; it's the source of truth.
2. **Data:** creates only what's missing (IDs go in `data-setup.md`) and proves every `Given` with a query (`data-check.md`).
3. **Dry run:** `sf-demo .scratch/<feature>/demo/demo.mjs --dry-run` runs every step with a check per `Then`, without recording. It prints pass/FAIL per check and leaves `check-failed.png` on a failure.
4. **Record:** `sf-demo .scratch/<feature>/demo/demo.mjs` gives `<feature>-demo.mp4` and `chapters.txt`, ready for the PR or Jira.

**In a shared org** (staging, preprod, a partner sandbox) every Save or Submit in the demo is a real write. The skill lists the writes and asks you first, `sf-demo` needs `--confirm-shared`, and the guard asks again. Clean up afterwards from `data-setup.md`.

### Keep the local org working

| When | Run |
| --- | --- |
| New or reset scratch org | `make start`, enable Identity Provider, then `mlocal all` |
| Right before Save as Draft, submit or a clone-link Run against staging | `mlocal sync` (staging's mapping is shared and the last writer wins; the guard asks first) |
| Callout or certificate errors | `mlocal verify`, then `mlocal cert` and `mlocal creds` |
| Preview what the data step would create | `mlocal data --dry-run` |

## 4. When the guards ask

When a guard asks first, Claude Code shows a confirmation with the reason. Approve it only if you meant that action.

| You'll be asked when | Approve if |
| --- | --- |
| A command writes to an org that isn't local, through `-o`, `ORG=`, a script argument, `sf config set target-org` or `sf alias set` | you meant to change that shared org. Shared orgs are read-only by default |
| A write names no org and your default org isn't local | the same; or rerun it with `-o <your local org>` |
| A command writes to the **staging backend**: `mlocal all`, `sync`, `student`, `reset` or `make sync-local-data`, on any org | you want staging's mapping to point at your org now. It is shared, so other developers' orgs lose those rows until they sync again |
| `sf org login` would change your default org or reuse a local alias | you meant to |
| The target org comes from a variable the guard can't work out (`-o $ORG`) | you know where the variable points |
| The guard says the command "could not be parsed" or "nests too deeply" | you read the command yourself and it writes to no shared org |
| `sf-demo` or a demo script on an org that isn't local | you approved the writes the demo makes in that org (the `demo` skill lists them) |
| `sf package version create`, or `make build` and `make upgrade` with `p=` | you meant to build a package on the shared Dev Hub |
| `git commit` or `git push` | you asked for it in this conversation |

The guard reads the command's text, including commands inside quotes, `$(…)`, `bash -c`, heredocs and scripts written in the same command. It doesn't open a script file that already exists, apart from recognising the repo's `scripts/` and mlocal's steps, and it doesn't follow plain `curl` calls to Salesforce. Treat it as a safety net, not a sandbox.

The guards don't see hooks from other plugins. **Never set `SFDX_AUTO_DEPLOY=1`.** It makes the `salesforce-development` plugin deploy every edited file to your default org, sandboxes included, without asking.

Our guards let commands that only read (`sf data query`, `sf org display`, `sf project retrieve`) through. The `salesforce-development` plugin has its own rule: it blocks raw `sf data query`, `sf project retrieve`, `sf apex run test` and a hand-written `package.xml` until Claude has loaded the matching Salesforce skill in that session (`sf apex run` only gets a warning). Claude then loads the skill and retries. To get a hint instead of a block, set that plugin's `skills_first` option to `advisory`.

The commit guard covers `git commit` and `git push`. It doesn't cover `git merge` or `gh pr create`; `implement-spec` asks before it uses those.

## 5. Troubleshooting

| Symptom | Fix |
| --- | --- |
| Jira or Confluence tools missing, or `sprint-planner` stops at preflight | `/mcp` > `atlassian` > sign in again |
| The guard asks on every org write and the reason mentions `jq` | `brew install jq` |
| `golden-rule` or `perm-check` exits 2: "Cannot find develop" | `git fetch origin develop` |
| `mlocal`: "REPO_ROOT ... is not the erp-salesforce repo" | run it inside the clone, or set `REPO_ROOT` in `~/.manabie-local/config.env` |
| `mlocal`: "no config.env on this machine" | "Set up a new machine" in [mlocal/GUIDE.md](mlocal/GUIDE.md) |
| `mlocal cert`: "could not start Chromium" | in the repo: `npx playwright install chromium` |
| `mlocal` or `sf-local`: "is not a local scratch org" | the alias points at a sandbox or a deleted org. Check `sf org list --all`, then fix `local_org` or `ORG_ALIAS` in `config.env` |
| `mlocal` uses another org than `local_org` | `ORG_ALIAS` in `~/.manabie-local/config.env` beats the option; leave it blank |
| `mlocal student`: "no location with partner id" | set `STUDENT_LOCATION_PID` in `config.env` to a Center that both your org and staging have |
| `sf data query` is blocked and the message names a Salesforce skill | not our guard: see the end of section 4 |
| `sf-demo` exits 3: "not a local scratch org" | a shared org needs your approval of its writes, then `--confirm-shared` |
| `sf-demo`: "ffmpeg not found" or "No playwright" | `brew install ffmpeg`; `npm install` in the repo |
| `sf-demo` dry run: `FAIL  AC-n ...` | open `check-failed.png`. A selector or timing problem: fix `demo.mjs`. The app doesn't do what the AC says: that's a bug to report, not a demo to fix |
| `mlocal data` reports `unresolved-refs` | run `mlocal data` again; if the count stays, the sample data points at an object mlocal skips (`SKIP_TYPES` in `mlocal/steps/40-data.py`) |
| `mlocal`: "query on ...: Session expired ..." | sf can't sign in to the org: check `sf org list`. An expired scratch org needs `make start` |
| `mlocal sync`: "staging refused the id updates above" | the line above it has staging's reply; for a refused login, check the secret in the repo's `.env.local` |
| `mlocal sync` warns "staging does not know some ids" | the ids listed after `missing=` aren't in staging yet; ask before inserting anything there |
| `CLAUDE.md` differs from the template | `erp-sf-init` shows the diff; `--force` replaces it (the old file is kept as `.bak`) |

## 6. Updates

Get the latest plugin with `/plugin marketplace update msf-claude-plugins`, then `/reload-plugins`. If `/plugin` still shows the old version next to `erp-sf`, run `claude plugin update erp-sf@msf-claude-plugins` in your terminal and restart Claude Code. See the README's Update section.

The four forcedotcom plugins are pinned to one sf-skills release. They change only when someone bumps the pin in a PR to this repo (see the README).
