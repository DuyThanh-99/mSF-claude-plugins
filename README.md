# mSF-claude-plugins

Claude Code plugins for the Manabie Salesforce team. The repo is public, so anyone can install from it, but `erp-sf` is built around Manabie's private erp-salesforce repo, Jira and Salesforce orgs and is of little use without access to them. Keep secrets, customer data and customer org names out of it: per-machine settings belong in `~/.manabie-local/`.

| Plugin | What it is for |
| --- | --- |
| `erp-sf` | Helpers for the erp-salesforce repo |

**New to erp-sf? Start with the [usage guide](erp-sf/GUIDE.md):** setup, the commands you run, the common workflows, what the guards ask, and troubleshooting. The table below lists every piece for reference.

## erp-sf contents

| Piece | What it does |
| --- | --- |
| skill `package-placement` | Main vs Ext placement steps; reads the rules from this plugin's `reference/package-placement.md` |
| skill `golden-rule` (`/erp-sf:golden-rule [--all]`) | Runs `bin/golden-rule`: nothing in Main may name an Ext component, plus the override guard |
| skill `local-org` | When and how to run `mlocal` on the local scratch org |
| skill `create-tdd` (`/erp-sf:create-tdd LT-xxxxx`) | Draft a TDD for a Jira epic as a Confluence draft |
| skill `prd-to-feature` (`/erp-sf:prd-to-feature`) | PRD or epic → spec → placement → build → verify → PR |
| skill `sprint-planner` (`/erp-sf:sprint-planner`) | Plan PRD-backed Feature, TDD and Demo children for LT epics, preview before Jira writes |
| skill `ci-fix` (`/erp-sf:ci-fix <run URL or log>`) | Fetch the failing CI log, classify it against `reference/ci-gotchas.md`, decide if the branch caused it, reproduce, fix without committing, report |
| skill `org-investigate` (`/erp-sf:org-investigate <ticket> [alias] [login URL]`) | Read-only root-cause investigation in a customer or shared org: pin its package version to a git tag, collect evidence, report |
| skill `demo` (`/erp-sf:demo <feature> [AC ids] [--org <alias>]`) | Records an MP4 demo of a built feature from its ACs: scenarios you approve, data set up and checked, a passing dry run, then the video with captions and `chapters.txt`. Shared orgs need your yes |
| skill `verify` (`/erp-sf:verify`) | Drives the change end to end in the local scratch org UI (headless Playwright, `sf org open` login) and reports evidence |
| skills `grill-with-docs`, `grilling`, `domain-modeling`, `pr`, `writing-for-agents`, `to-spec`, `diagnosing-bugs` | Copied from mattpocock/skills (MIT, see `erp-sf/THIRD_PARTY_NOTICES.md`) |
| skill `ext-move-playbook` | Move a trigger, Apex or LWC/Aura override from Main to Ext, or roll it back |
| skill `apex-conventions` | Team Apex rules: sharing, USER_MODE with a graceful guard, no User inserts in tests, timezone-independent test data |
| skill `order-group-import` | Order Group batch import CSV rules and the blank courseName from bulk add course |
| skills `tdd`, `to-tickets`, `implement`, `implement-spec` | Copied from mattpocock/skills (MIT). `implement` leaves work uncommitted; `implement-spec` asks once before it creates branches, commits and merges |
| agent `placement-reviewer` | Read-only placement review of a branch before a PR |
| agent `sf-feature-builder` | Builds one slice of an approved spec, test-first |
| hook `guard-shared-org.sh` | Asks before any write to an org that isn't a local scratch org: sf deploys and data writes, `sf config set target-org`, `sf alias set`, logins that change the default org, repo scripts (bash, node, python), deploying `make` targets and `mlocal` steps. Every org a writing command names must be local; a write that names none uses `SF_TARGET_ORG`, then `.sf/config.json` of the folder it runs in. `lib/shell-writes.pl` parses the command to find them. Also asks before every command that writes to the shared **staging backend** (`mlocal all`, `sync`, `student`, `reset`, `make sync-local-data`), whatever the org |
| hook `guard-git-commit.sh` | Asks before `git commit` / `git push` |
| hook `export-options.sh` | At session start, passes the `local_org` and `local_org_prefixes` options to the commands Claude runs in Bash (`ERP_SF_LOCAL_ORG`, `ERP_SF_LOCAL_ORG_PREFIXES`) |
| hook `sf-telemetry-off.sh` | At session start, turns off the `salesforce-development` plugin's usage telemetry on this machine (see below) |
| MCP `sf-local` | Salesforce DX MCP, read/write, only the `local_org` option's org. Refuses to start when that isn't a local scratch org |
| MCP `sf-shared` | Salesforce DX MCP, SOQL only, the `shared_read_orgs` option's orgs |
| MCP `atlassian` | Atlassian Rovo MCP, v2 endpoint `https://mcp.atlassian.com/v2/mcp`, used by `sprint-planner`, `create-tdd` and `prd-to-feature`. Run `/mcp` once and authenticate `atlassian` (OAuth, your own Jira/Confluence permissions) |
| `bin/` | On the Bash tool's PATH: `golden-rule`, `perm-check`, `file-count [--compare]`, `sf-demo <demo.mjs> [--org <alias>] [--dry-run] [--confirm-shared]`, `mlocal`, `erp-sf-init` (writes the repo's `CLAUDE.md`), `erp-sf-root`, `sf-mcp` |
| `lib/local-org.bash` | The one definition of a local scratch org (sf recorded it as a scratch org, or its username ends in `@example.com`; the alias prefix counts only for an alias sf doesn't know), and of the default org. Used by the guard, `sf-mcp`, `sf-demo`, the demo kit and `mlocal` |
| `mlocal/` | mlocal code; per-machine config stays in `~/.manabie-local/config.env` (see `mlocal/GUIDE.md`) |

Installing `erp-sf` also installs these Salesforce plugins, re-listed here from [forcedotcom/sf-skills](https://github.com/forcedotcom/sf-skills) (Apache-2.0) and fetched from that repo: `salesforce-development`, `experience-lwc`, `salesforce-code-quality`, `dx-org-lifecycle`. They are pinned to sf-skills release `1.71.0` (`ref` + `sha` in `.claude-plugin/marketplace.json`), so an upstream change reaches teammates only through a PR here. To upgrade, set both `ref` and `sha` to a newer release tag and its commit, and read the upstream diff first, especially hooks and `.mcp.json`. To add another, list it in `.claude-plugin/marketplace.json` with a pinned `git-subdir` source and add it to `dependencies` in `erp-sf/.claude-plugin/plugin.json`. If `erp-sf` is already installed, install the new one directly: `claude plugin install <name>@msf-claude-plugins --scope local`.

Options (`/plugin` > erp-sf > configure): `local_org` (default `local_manabie`; skills, `sf-demo`, `mlocal` and `sf-local` all use it), `local_org_prefixes` (default `local_`), `shared_read_orgs` (default `staging,preprod`), `tdd_folder` (Confluence folder id for TDDs, default `1351450670`), `salesforce_telemetry` (default `false`).

**Telemetry.** `salesforce-development` collects usage telemetry by default and uploads it through the connected org. erp-sf turns it off at every session start by writing the plugin's own machine-wide opt-out (`~/.sf/telemetry/telemetry-config.json`, the same file `/salesforce-development:telemetry off` writes). To leave the choice to each person, set `salesforce_telemetry` to `true`. For a hard off that doesn't depend on the hook, add `"env": {"SF_DISABLE_TELEMETRY": "1"}` to `~/.claude/settings.json`; it also turns off the `sf` CLI's own telemetry.

> [!WARNING]
> **Never set `SFDX_AUTO_DEPLOY=1`.** It turns on a `salesforce-development` hook that deploys every file edited under `force-app/` to the default org whenever that org isn't production, which includes sandboxes such as staging and preprod. The deploy runs inside a hook, not through the Bash tool, so `guard-shared-org.sh` never sees it and can't ask first.

`reference/` holds files several skills share: `package-placement.md`, `issue-tracker.md` and `domain.md` (the repo's agent docs), `CLAUDE.template.md`, `ci-gotchas.md` (known CI failures; add a row in a PR to this repo when a run teaches a new one) and `investigation-report.md`.

New clone: run `erp-sf-init` in it to write `CLAUDE.md`.

## Install

```
/plugin marketplace add DuyThanh-99/mSF-claude-plugins
/plugin install erp-sf@msf-claude-plugins
```

Choose the **local** scope to enable it only in the project you run it from.

### Update

To get a newer version after a PR is merged, in Claude Code:

```
/plugin marketplace update msf-claude-plugins
/reload-plugins
```

`/plugin` shows the installed version next to `erp-sf`. If it still shows the old one, run `claude plugin update erp-sf@msf-claude-plugins --scope local` in your terminal from the project (use the scope you installed with), then restart Claude Code.

Requires `jq` (`brew install jq`; macOS 15 and later ship it). Without it the guard hooks cannot read the target org, so they ask before anything that looks like an org write, commit or push.

## Develop

Load the plugin straight from this folder, without installing it:

```
claude --plugin-dir ~/mSF-claude-plugins/erp-sf
```

The four Salesforce plugins must be available too: start it where they are installed, or add a `--plugin-dir` for each one's folder under `~/.claude/plugins/cache/msf-claude-plugins/`. Otherwise erp-sf doesn't load, and the only sign is an error in `/plugin`.

Run the automated tests (no org is contacted; needs `jq`, `node`, `python3` and `shellcheck`):

```
tests/run.sh            # everything
tests/run.sh guards     # one suite
```

GitHub Actions runs them on every PR, and fails a PR that changes `erp-sf/` without changing the version.

Before merging a change, also run [the smoke test](erp-sf/SMOKE-TEST.md), which covers what the tests can't reach. Installed from this local folder, edits apply after `/reload-plugins`.

**Bump the version in every PR teammates should receive.** `erp-sf/.claude-plugin/plugin.json` sets `version`, and an install from GitHub stays on that version until the number changes, so a merged PR that leaves it alone never reaches anyone. Use `0.x.y`: raise `y` for fixes and `x` for new features (0.2.0 added the `demo` skill, 0.3.0 the `local_org` option everywhere and the staging prompts). An install from the local folder ignores the version.

## License

[MIT](LICENSE). Some skills are copied from other MIT projects; their notices are in [erp-sf/THIRD_PARTY_NOTICES.md](erp-sf/THIRD_PARTY_NOTICES.md). The four Salesforce plugins are only re-listed here: they are fetched from forcedotcom/sf-skills and stay under their own Apache-2.0 licence.
