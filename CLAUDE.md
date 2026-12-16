# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A public Claude Code plugin marketplace (`.claude-plugin/marketplace.json`) with one plugin of its own, `erp-sf/`, plus four forcedotcom plugins re-listed from a pinned release. There is no application here: the product is skills, agents, hooks and shell tools that run **inside a different repo**, erp-salesforce. Paths in skills and scripts such as `packages/`, `sfdx-project.json` or `scripts/build_package.bash` refer to that repo, which is private: keep secrets, customer data and customer org names out of this one.

`erp-sf/reference/CLAUDE.template.md` is the `CLAUDE.md` that `erp-sf-init` copies into erp-salesforce clones. It is not guidance for this repo.

- [README.md](README.md): every piece, the options, install and release notes
- [erp-sf/GUIDE.md](erp-sf/GUIDE.md): user guide, workflows, troubleshooting
- [erp-sf/mlocal/GUIDE.md](erp-sf/mlocal/GUIDE.md): mlocal in depth

## Commands

There is no build step. From the repo root:

```bash
tests/run.sh                     # every suite, 2 to 10 minutes; never contacts an org
tests/run.sh guards              # one suite: lint refs guards local-org mlocal golden-rule demo-kit tools data-loader

claude plugin validate .         # marketplace manifest
claude plugin validate erp-sf    # plugin: skills, agents, hooks, MCP
claude --plugin-dir ~/mSF-claude-plugins/erp-sf    # load the plugin without installing it; its 4 dependencies must be installed there

/bin/bash -n <script>            # syntax, with macOS bash 3.2
shellcheck -S warning <script>
```

`validate` should end with `Validation passed`. The missing `author` warning is expected, and so are the plugin-directory findings (icon, privacy URL), since this plugin isn't submitted there. `tests/run.sh lint` runs the syntax and shellcheck passes, minus SC2164, SC2046, SC2043 and SC2034, which a few scripts have and which are harmless. When the plugin is installed from this local folder, edits apply after `/reload-plugins`.

`tests/` sits outside `erp-sf/` so it isn't shipped. `tests/lib.sh` gives each suite a throwaway `HOME` with fixture orgs; `mlocal.sh`, `demo-kit.sh` and `tools.sh` put a stub `sf` on the PATH. Several tools put `/usr/local/bin` first, which brings the real `sf` back, so run those through `without_path_line`. Never run the real `sf` with a throwaway `HOME`: it opens macOS keychain prompts. `refs` checks the docs against the code, `tests/salesforce-skills.txt` included. `.github/workflows/check.yml` runs all of it on macOS, and fails a PR that changes `erp-sf/` without raising the version. It doesn't run `claude plugin validate`: do that by hand.

Add every guard change to `tests/guards.sh` first. To try one command by hand, pipe hook input to the script. It never runs the command:

```bash
jq -n --arg c 'sf project deploy start -o staging --source-dir x' '{tool_input:{command:$c},cwd:"/tmp"}' \
  | erp-sf/hooks/guard-shared-org.sh
```

JSON with `"permissionDecision":"ask"` means it prompts; no output means it lets the command through. The exit code is 0 either way. Name the org with `-o`, unless you are testing the default-org fallback, which depends on this machine's `sf` config.

Before merging, work through [erp-sf/SMOKE-TEST.md](erp-sf/SMOKE-TEST.md). It covers what the tests can't (the install, real hooks, orgs, Jira), takes about 35 minutes and needs an erp-salesforce clone with a `local_manabie` scratch org. Merge when sections 1–5 pass, and 7 if the change touches the demo; a failure in 6 (Atlassian) needs a follow-up but doesn't block.

## Releasing

- **Bump `version` in `erp-sf/.claude-plugin/plugin.json`** in every PR teammates should receive. GitHub installs stay on the old version until it changes. `0.x.y`: `x` for features, `y` for fixes.
- **Upgrading the forcedotcom plugins:** change `ref` and `sha` together, for all four entries in `marketplace.json`, and refresh `tests/salesforce-skills.txt`. Read the upstream diff first, especially hooks and `.mcp.json`, and recheck the opt-out file format that `hooks/sf-telemetry-off.sh` writes.
- **Adding a dependency:** add a pinned `git-subdir` entry in `marketplace.json` and its name under `dependencies` in `plugin.json`.

## Architecture

Paths below are relative to `erp-sf/`.

### Shared-org safety

The main invariant: nothing writes to a non-local Salesforce org, or to the shared staging backend, without the user's approval.

- `lib/local-org.bash` is the only definition of a "local scratch org" and of the default org. Bash callers source it; `demo-kit.mjs`, `20-cert.mjs` and `40-data.py` run it as a script. Change the rule there, never in a caller. An org sf knows is local only if sf recorded `isScratch` or its username ends in `@example.com`; the alias prefix decides only for an alias sf doesn't know.
- `lib/shell-writes.pl` (core Perl, no modules to install) parses the command: quotes, `$(…)`, subshells, loops, variables, heredocs, `bash -c`, wrappers such as `xargs` and `env`. It prints one fact per target org, org-less write or staging write, then `ok`. `hooks/guard-shared-org.sh` runs it, decides with `lib/local-org.bash` whether each org is local, and writes the message. Text in Python and JavaScript is split into strings and lists (`run_program_text`). Orgs count only when a writing command names them, per program: `sf` flags and `SF_*` variables, `ORG=` and arguments for `make` and scripts, and for `mlocal` the org it will really use (`mlocal_effective_org`). A write that names no org uses the default org of the folder it runs in.
- **A new `mlocal` step or `bin/` tool that writes to an org is unguarded until you add it** in two places: the tables in `shell-writes.pl` (`%KIND` for `sf` commands, or the `mlocal`, `make` and `demo` subs), and the `hint` and `rough` patterns in `guard-shared-org.sh`. `hint` is the quick exit for commands that can't matter; `rough` decides when the parser can't run, and leans towards asking.
- Commands that write to the staging backend (`mlocal all|sync|student|reset`, `make sync-local-data`) always ask, whatever the org.
- A hook that times out (10 s) lets the command through, so the guard must stay fast on large commands: do text work in the Perl parser, not in bash (`${x#*…}` on a long string is quadratic in bash 3.2). The parser gives up after 6 s and the guard then asks. `tests/guards.sh` has timing cases, and fails a guard that crashes, times out or prints anything but JSON.
- Without `jq`, or when the parser fails, the guards match the raw text and lean towards asking.
- The guards only see the Bash tool. `SFDX_AUTO_DEPLOY=1` makes a `salesforce-development` hook deploy edited files to the default org without passing through them, so never set or recommend it.
- MCP servers have their own limits in `.mcp.json`: `sf-local` is read/write on the `local_org` option's org (`bin/sf-mcp` refuses to start it on an org that isn't local), and `sf-shared` has only the `data` toolset on the `shared_read_orgs` orgs.

### Plugin options

Options are declared under `userConfig` in `plugin.json`. How each part gets them:

| Reader | Form |
| --- | --- |
| Hooks | `CLAUDE_PLUGIN_OPTION_<NAME>` |
| Commands Claude runs in Bash (`bin/`, `mlocal`, `lib/`) | `ERP_SF_LOCAL_ORG` and `ERP_SF_LOCAL_ORG_PREFIXES`, exported at session start by `hooks/export-options.sh` |
| `.mcp.json`, skill and agent bodies | `${user_config.<name>}` |
| `reference/` files | nothing is substituted: use a placeholder such as `<local org>` that the calling skill defines |

The scripts repeat the defaults as fallbacks, so change a default in both places.

### Skills, agents and shared references

- `reference/` holds files that several skills use. Skills link to them by relative path (`../../reference/...`), and sometimes to files in other skills. Agents find them by running `erp-sf-root`, which prints the plugin folder. Before moving or renaming a file, grep for its name.
- `reference/package-placement.md` is the source of truth for Main vs Ext placement. `bin/golden-rule` enforces its core rule, nothing in Main may name an Ext component, for both the Ext names and the Main lines a branch adds. Skills call it and `perm-check` instead of describing a grep.
- `disable-model-invocation: true` makes a skill a command only the user can start. Skills without it load when their `description` matches the work, so the description needs the trigger conditions.
- Refer to skills by their namespaced name, `erp-sf:<skill>`, and to Salesforce ones with their plugin prefix.
- `salesforce-development` blocks raw `sf data query`, `sf apex run test`, `sf project retrieve` and a hand-written `package.xml` until the owning skill is loaded, and warns on `sf apex run`. A skill that uses them says so (`salesforce-checks.md` § Raw sf commands).
- Skills copied from other repos are listed in `THIRD_PARTY_NOTICES.md`. Update it when you copy or remove one.

### Scripts

- `bin/` is on the Bash tool's PATH while the plugin is enabled. Scripts find the plugin folder from `BASH_SOURCE` and the erp-salesforce clone from `git rev-parse --show-toplevel`.
- Scripts must run under macOS `/bin/bash` 3.2 (no associative arrays, no `mapfile`). `lib/env.bash` has the shared setup: programs from nvm installs (not on a non-login PATH), entering the repo, the develop merge-base. `lib/chrome.mjs` finds the browser for every headless script.

### mlocal

`mlocal/mlocal` sends each subcommand to a numbered script in `mlocal/steps/`. Code ships in the plugin, while settings, secrets and logs stay in `~/.manabie-local/`.

- Steps source `lib/common.bash`, which picks the org and exports everything in `config.env`, then call `require_local_org`. Add new settings to `config.env.example`.
- Run Apex through `apex_report`: it prints compile and runtime errors and returns non-zero. Steps must pass that status on, because `mlocal all` reports the failed steps from it.
- Every step must be safe to re-run, except `student`, which always creates one (`--if-missing`, which `all` uses, doesn't). `--dry-run` works only for `data`, `fix` and `all`; other steps refuse it.
- Some `.apex` files are templates: the matching bash step puts the values in with `fill_apex`, which escapes them for Apex and SOQL strings.
- Anonymous Apex compiles as a whole file, so one syntax error stops every branch in it.

## Keep in sync

When you add, rename or change a skill, agent, hook or `bin/` tool, update its row in the `README.md` table, `erp-sf/GUIDE.md` if users call it, and `erp-sf/SMOKE-TEST.md` if it checks that behaviour (2.3 lists every `bin/` command). `tests/run.sh refs` catches most misses.
