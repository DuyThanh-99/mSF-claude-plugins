# mlocal guide

`mlocal` finishes the setup of your local scratch org after `make start`.
Its code ships in the erp-sf plugin (`erp-sf/mlocal/`), so inside Claude Code `mlocal` is on the Bash PATH while the plugin is enabled. This machine's settings and secrets stay outside git in `~/.manabie-local/config.env`, with generated Apex and screenshots in `~/.manabie-local/logs/`. For a terminal, symlink it: `ln -sfn <plugin>/erp-sf/mlocal/mlocal ~/.local/bin/mlocal`.

## Which org it uses

The first of these that is set:

1. `ORG_ALIAS=<alias>` in front of the command, for one run
2. `ORG_ALIAS` in `~/.manabie-local/config.env`
3. the plugin option `local_org` (inside Claude Code), otherwise `local_manabie`

Leave `ORG_ALIAS` blank in `config.env` to follow the option; `mlocal` warns when the two differ. It refuses an org that isn't a local scratch org, whatever its alias says. `mlocal reset` only works on `local_manabie`, because the repo's `make` targets do.

## What it fixes

`make start` builds a working org, but the org can't make real staging callouts or run realistic tests:

| Gap after `make start` | What mlocal does |
| --- | --- |
| No signing certificate, wrong `iss`/org id/`manabie_id`, named credentials point at old hosts | Imports the keystore, redeploys the external and named credentials |
| Admin user can't see the Manabie apps | Assigns the School Admin permission set group |
| Sample data fails on collisions and has gaps | Gap-fill loader: creates only what's missing |
| Current academic year, product links, billing dates are stale | Fixups |
| Staging back-office mapping is stale | `make sync-local-data` plus pushing billing master and product offerings |
| No student that syncs to staging | Creates one and waits for the sync log |

## Set up a new machine

1. Install the plugin (`/plugin marketplace add DuyThanh-99/mSF-claude-plugins`, `/plugin install erp-sf@msf-claude-plugins`), or clone the plugin repo.
2. Copy the keystore `.jks` from the old machine (or the team) to a private folder.
3. `mkdir -p ~/.manabie-local && cp <plugin>/erp-sf/mlocal/config.env.example ~/.manabie-local/config.env && chmod 600 ~/.manabie-local/config.env`, then copy the values over from the old machine's `config.env`, point `JKS_PATH` at the keystore, and fill in your own staging rows (see "Your own staging rows"). Leave `REPO_ROOT` blank to use the repo you run from.
4. In the repo: `npm install` (the cert step uses its Playwright), `make start`, enable Identity Provider, then `mlocal all`.

Prerequisites: `sf`, `jq`, `node`, `python3`, `git`. Without `config.env`, `mlocal` stops and prints step 3.

## One-time setup

1. Check `~/.manabie-local/config.env` (chmod 600, never commit):
   - `JKS_PATH`: path to the staging keystore (`.jks`)
   - `JKS_PASSWORD`: the keystore password (required for the cert step)
   - `CERT_NAME`, `JWT_ISS`, `JWT_ORG_ID`, `JWT_MANABIE_ID`, `ADMIN_URL`, `WEBAPI_URL`, `STUDENT_GRADE_PID`: from your other machine or the team
   - `ACADEMIC_YEAR_PARTNER_ID`, `STUDENT_LOCATION_PID`: see "Your own staging rows"
2. Playwright and Chrome for Testing come from the repo's `node_modules`. Run `npm install` in the repo if the cert step can't find them.
3. Check that `mlocal help` works. If not, make sure `~/.local/bin` is on your PATH.

## Your own staging rows

`mlocal sync` finds the staging academic years and locations that have the same partner ids as yours, and points them at your org. Two developers using the same row keep taking it from each other, and the loser's callouts fail until the next sync. So use rows nobody else uses:

- `ACADEMIC_YEAR_PARTNER_ID`: the staging academic year that the sample year `dev_2026` is loaded as. It replaces nothing else. erp-salesforce's develop has no `dev_2026` in its sample data, so there the variable does nothing, `mlocal data` warns when it is set, and the sync points the staging rows of the sample years (`dev_2025`, ...) at your org, like everyone else's.
- `STUDENT_LOCATION_PID`: the Center where `mlocal student` creates students, and where product locations go. It must exist in staging **and** in your org with this partner id. The repo's sample data doesn't create it, so add the Account yourself in a fresh org.

Left blank, they fall back to the shared rows `2026 Local Only` (when the sample data has `dev_2026`) and `TLocation2026Local1`, with a warning. Put a value with spaces in quotes. New staging rows are master data: ask the team before adding any.

## Create a fresh org

Run from the repo root, on the branch you want to test (check it out first, so its metadata is deployed):

```bash
make delete-scratch && make start     # or: mlocal reset (asks you to type "yes")
mlocal all
```

Before the cert step on a **fresh** org, enable Identity Provider once: Setup > Identity Provider > Enable.
Otherwise the keystore import ends on "Data Not Available" and the cert step fails.

If `make start` fails halfway, fix the cause and re-run `make start` (it continues on the existing org), then `mlocal all`.

## Commands

| Command | What it does |
| --- | --- |
| `mlocal all` | Runs every step in order. Safe to re-run: it creates a student only when none has synced yet. Exits non-zero and names the steps that failed |
| `mlocal perm` | Assigns the School Admin group, and `Product_Request_Access` if it exists |
| `mlocal cert` | Imports the keystore as `new_staging_2027`. Skips if it exists. `--manual` opens the page, waits until you close it, then checks that the certificate is there; it doesn't need `JKS_PATH`. `--probe` only checks the UI selectors |
| `mlocal creds` | Stops when a value it needs is blank in `config.env`. Deploys external credential `SF_Manabie_JWT` and both named credentials from a temp project. Grants the principal through permission set `Local_Manabie_JWT_Access` |
| `mlocal data [--dry-run]` | Loads `scripts/data/data/*.json`, matching by natural key. `--dry-run` prints the plan without writing |
| `mlocal fix` | Sets one current academic year, links products, sets Product Grade rows, shifts billing dates to cover today, enables the student sync switch |
| `mlocal sync [--map-only]` | Runs `make sync-local-data`, pushes billing master and product offerings, checks staging knows your locations, grades and years. `--map-only` stops after the mapping: no pushes, and no check of what staging knows. Exit 1: the mapping failed, or staging refused one of its updates; exit 2: staging has your ids but a push failed |
| `mlocal student [LocationPartnerId]` | Creates a **new** student every time, with a unique username and Main Location, requests the sync, polls the log |
| `mlocal verify` (or `status`) | Checks the callout auth (expects `400 invalid_request_missing_student_id`), data counts and the synced student |
| `mlocal reset` | `make delete-scratch && make start && mlocal all`, after confirmation |

`mlocal all --dry-run` runs only the data plan and the checks. It fails when the data plan does; failed checks are normal before the first `mlocal all`. An unknown step or argument is refused before anything runs.

`mlocal all` order: perm, cert, creds, data, fix, sync, student, verify. It stops when perm, cert or creds fail, and skips the student when the staging mapping fails.

`all`, `sync`, `student` and `reset` write to the shared staging backend, so in Claude Code the erp-sf guard asks before each one.

## Daily use

- **Before every action that reaches the staging backend** (Save as Draft, submit, clone-link Run): run `mlocal sync`.
  Other developers share the staging mapping and can overwrite yours (last writer wins).
- After deploying new metadata, an outside or Ext permission set is not in the School Admin group. Assign it to the admin user yourself.
- To test a different location, run `mlocal student <LocationPartnerId>`. Known staging locations: `TLocation2026Local1`, `TLocation2026Local2`, `org`.
- Re-run `mlocal all` any time.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `org ... not found or not usable: <reason>` | No org yet: run `make start` first. Otherwise fix the reason sf gives |
| `query on ...: Session expired ...` | sf can't sign in to the org. Check `sf org list`; for a deleted or expired scratch org, `make start` creates a new one |
| `... is not a local scratch org` | The alias points at a sandbox or an org sf no longer knows as scratch. See "Which org it uses" |
| `no location with partner id '...'` | See "Your own staging rows" |
| `FAIL 50-fixups.run.apex: Compilation failed ...` or `Execution failed ...` | The Apex error itself. The generated file is in `~/.manabie-local/logs/` |
| `sync-local-data: staging refused the id updates above` | The repo's scripts print this error and still exit 0. The line shows staging's reply; for a refused login check the secret in the repo's `.env.local` |
| `sync-local-data failed`, `No module named 'requests'` | Neither `python3` on your PATH nor `/usr/bin/python3` has it: `/usr/bin/python3 -m pip install --user requests` |
| Cert step fails | Check `JKS_PASSWORD`. On a fresh org enable Identity Provider. Look at the screenshot in `~/.manabie-local/logs/`. Fall back to `mlocal cert --manual` |
| Data table shows `failed N: ...` | Read the note column. `mlocal data --dry-run` shows the plan again |
| `Academic year id ... not found` on offering push | Staging doesn't have a year your org uses (`mlocal sync` lists it after `missing=`). The sample year `dev_2026` is loaded as the staging row in `ACADEMIC_YEAR_PARTNER_ID`. On an older org, deactivate rule `preventChangePartnerInternalID`, update the field, reactivate, then `mlocal sync` |
| Student sync log says `Fail` | Run `mlocal sync`, then `mlocal student` again. The username must be unique |
| `sf_course_offering_pk` duplicate-key error in sync | Known. It's reported as a warning |
| `verify` doesn't return the expected 400 | The certificate or credentials are wrong. Run `mlocal cert` then `mlocal creds` |

## Files

```
erp-sf/mlocal/                (plugin, in git)
  mlocal                      entry script
  config.env.example          template for a new machine
  lib/common.bash             shared helpers
  steps/                      10-permissions, 20-cert.mjs, 30-credentials, 40-data.py,
                              50-fixups, 60-student, 70-sync (+71-offerings), 90-verify
  README.md, GUIDE.md

~/.manabie-local/             (per machine, never in git)
  config.env                  your settings and the JKS password (chmod 600)
  logs/                       the generated Apex files and cert screenshots
```

## Safety

- Nothing here changes the repo working tree.
- Writes go to the scratch org, and to staging when `sync` or a student sync runs: `make sync-local-data` updates the shared id mapping directly, the rest goes through the app's own callouts.
- Do not commit `config.env` or the keystore.
