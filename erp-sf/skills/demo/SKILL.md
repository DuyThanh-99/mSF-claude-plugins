---
name: demo
description: Record an MP4 demo of a built feature in a chosen connected org, with on-screen captions, from the spec's ACs via reviewed BDD scenarios, after the demo data is set up, verified and dry-run.
disable-model-invocation: true
argument-hint: "<feature-slug | spec path> [AC ids] [--org <alias>]"
---

# Demo

Input: `$ARGUMENTS`: the feature (`.scratch/<feature>/spec.md` or its slug), optionally the ACs to show and `--org <alias>`. Work from the erp-salesforce repo root; everything goes in `.scratch/<feature>/demo/`.

Each section's gate must hold before the next: the user approves the story (§2), the data is checked (§4), a dry run passes every check (§5); only then record (§6). A recording redone because data was missing costs more than the checks.

## 1. Org

- With `--org`, use it. Without, list connected orgs (`sf org list --json`: alias, username, connected status) and ask which one, defaulting to `${user_config.local_org}`. Before the first raw `sf data query` or `sf apex run`, load its skill ([`salesforce-checks.md`](../prd-to-feature/reference/salesforce-checks.md) § Raw sf commands).
- `sf org display -o <alias>`. Expired session: ask the user to run `sf org login web -a <alias>` (for preprod, chain the login with the run as `erp-sf:org-investigate` describes; sessions expire within minutes).
- **A shared org** (not a local scratch org: staging, preprod, a partner sandbox) is someone else's: the demo clicks through the real UI there, so every Save, Submit or Run in a scenario is a real write. Prefer records that already exist; list every write the scenarios make and every record you would create, and go ahead only after the user's yes for that org. Then pass `--confirm-shared` to every `sf-demo` call for that org (without it `sf-demo` exits 3), and expect the erp-sf guard to ask the user too. Run demos only through `sf-demo`, never `node demo.mjs`. Never change security or permission settings in a shared org; tell the user what to toggle.
- The org must have the feature: for a shared org, check its installed package version contains the change ([`org-investigate`](../org-investigate/SKILL.md) step 3, **Pin the version**). Not there yet: say so and stop.

## 2. Scenarios

1. Read the spec's AC trace table and the code it names, enough to know where each AC shows in the UI.
2. Write `.scratch/<feature>/demo/scenarios.feature` in Gherkin: one `Scenario` per AC, tagged `@AC-<n>`, in spec order (happy path; a failure path only when the AC is about that failure). `Given`: concrete data, by record name or ID in the chosen org. `When`: UI actions a viewer can follow. `Then`: what appears on screen, short and plain; each `Then` becomes a caption and a check.
3. Below the scenarios, a **data plan**: each record the scenarios need, whether it exists in the org (query it) or must be created, how (UI, anonymous Apex, `sf data`), and whether creating or using it syncs to the staging backend.
4. **Stop.** Show the file and the data plan; continue only after the user says go. They may edit the file; it is the source of truth.

## 3. Data setup

- Create only what the plan says is missing, the way [`../prd-to-feature/reference/verification.md`](../prd-to-feature/reference/verification.md) § Seeding describes, in the chosen org. When a step syncs to staging, get the user's yes, then run `mlocal sync` first (local org; the guard asks before it).
- Record every created ID in `data-setup.md` (org, object, ID, name, how created), for clean-up later.

## 4. Data verification

For every `Given`, run a query proving it holds in the chosen org: the record exists, its fields and status match, related records are linked, the user can see it. Write `data-check.md`: one row per `Given` with the query, the result and ✅ or ❌. Any ❌: fix the data and re-check; do not start the dry run with a failing row.

## 5. Script and dry run

1. Write `.scratch/<feature>/demo/demo.mjs` with [`demo-kit.mjs`](demo-kit.mjs) (API and example at its top): one `chapter` per Scenario, a `caption` per `When`/`Then`, **a `check` (or `assert`, for something the script measures) for every `Then`**, `finish()` last. Selectors and Lightning quirks: [`../verify/SKILL.md`](../verify/SKILL.md) § Driving Lightning and § Org gotchas.
2. `sf-demo .scratch/<feature>/demo/demo.mjs --org <alias> --dry-run`. It prints pass/FAIL per check; a failure leaves `check-failed.png`. Options, outputs and exit codes: the header of `bin/sf-demo`.
3. Fix and repeat until every check passes. A script problem (selector, timing): fix the script. The app does not do what the AC says: stop and report it with the screenshot; a demo only shows what really happens.
4. A dry run that saves data changes the data: re-run § 4 before recording when a scenario creates or changes records, and reset or recreate what the next run needs.

## 6. Record

1. `sf-demo .scratch/<feature>/demo/demo.mjs --org <alias>`: records, converts to `<feature>-demo.mp4` and writes `chapters.txt`. A check that fails mid-recording still converts the partial video (exit 1): fix and record again.
2. Extract a frame per chapter (`ffmpeg -ss <t+1> -i <mp4> -frames:v 1 <chapter>.png`) and look at them: captions, highlights and screens match the scenarios.

## Done

The MP4 plays, every requested `@AC` scenario is a chapter, and the report gives: the org, the MP4 path and duration, `chapters.txt` (ready for the PR or Jira), `data-check.md` results, the records created (`data-setup.md`, offer clean-up; in a shared org, list them for the user to decide), and anything the video does not show, with the reason.
