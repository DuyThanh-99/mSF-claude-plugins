# mlocal - personal local-org bootstrap (code in the erp-sf plugin; config in ~/.manabie-local)

After `make delete-scratch && make start`:

    mlocal all          # permissions, cert, credentials, sample-data gap fill, fixups, sync, synced student, verify
    mlocal verify       # status checks only

Steps can be run alone: perm | cert | creds | data [--dry-run] | fix | sync [--map-only] | student [LocId] | verify

Before every action that hits the Manabie staging backend (Save as Draft, submit...): `mlocal sync`.

One-time: put the keystore password in config.env (JKS_PASSWORD). If the cert import UI changes, `mlocal cert --manual`.
Fresh scratch org: enable Identity Provider first (Setup > Identity Provider > Enable), otherwise the keystore import ends on "Data Not Available" and the cert step fails.

Academic year: staging tenant 100016 has no academic year `dev_2026`, so with sample data that uses it every product offering push fails ("Academic year id ... not be founded in Manabie master data"). `40-data.py` loads that year under the partner id in `ACADEMIC_YEAR_PARTNER_ID` (config.env; blank = the shared row `2026 Local Only`). It replaces only `dev_2026`, which erp-salesforce's develop does not have: there the years keep their own partner ids (`dev_2025`, ...), the variable does nothing, and `mlocal data` warns when it is set. On an org loaded before that, `preventChangePartnerInternalID` blocks the edit: deactivate the rule, update the field, reactivate. `make sync-local-data` then re-points that staging row at this org (last writer wins).
Generated Apex and screenshots: ~/.manabie-local/logs. Nothing here touches the repo working tree.
