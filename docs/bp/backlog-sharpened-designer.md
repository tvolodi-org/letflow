# Backlog items of the area designer, sharpened (T-3929)

Docs only. Read on origin/main at 161d00f3f (3 Dec 2026). Input: `docs/backlog-candidates-designer.md` (T-3746) is **not on main**; the item rows came with the task text. Design rule D-251/D-252: the core follows the books, tenant customization is the preferred way. Sources not opened in this session are marked UNVERIFIED (no clause numbers are invented).

Main is red on `check_catalog.py` for an unrelated reason (uncovered `stock_receive_inspect/*` steps in `priv/modules/stock/pack.json`); a writer must not spend a round on it.

---

## NOTE FOR T-3786 — BP-DESIGNER-20-W: scheduled jobs screen

**(1) Practice and sources.** Operations scheduling with an on/off switch and a visible next run is the pattern of the usual job schedulers: Quartz trigger/pause (UNVERIFIED), and the "Release It!" advice to give every timed job a kill switch (Nygard, 2nd ed., UNVERIFIED). Admin-screen rules: WCAG 2.2 level AA for forms, ISO 9241-110 dialogue principles (clause numbers UNVERIFIED).

**(2) Core vs tenant.** Core: the screen over the existing routes, one row per job: title, definition, interval, anchor, next run, on/off. Tenant customization: what the job starts (a published process definition and its variables), the scope node, the interval. The route family only knows an interval in **minutes** from a UTC anchor (`lib/letflow/scheduled_jobs/schedule.ex:5-6`), no calendar rule, so the value text "monthly maintenance generation" cannot be set exactly (a month is not a fixed number of minutes). Stated plainly: that is a gap of the core, not of the screen. Options: (a) customization point, none; the tenant sets 43200 min and accepts drift; (b) a module setting, no; (c) a core change, a calendar rule in `schedule.ex`. Flag for the owner; the screen item does not wait for it.

**(3) Place in the code.**
- Routes: `lib/letflow/routers/scheduled_jobs.ex` — list `:57`, `GET /:id` `:62`, POST `:66` (create), then PATCH `:75`, enable `:89`, disable `:100` (the lines the map entry BP-DESIGNER-20 cites). Permission `ScheduledJobsManage`; `web/src/` has **no** client and no permission constant for it (grep: only `web/src/dev/harness/navRoleAccess.ts:11`). New API file `web/src/api/scheduledJobs.ts`, page `web/src/pages/scheduledJobs/`, route in `web/src/router.tsx` (pattern `router.tsx:212`), nav entry in `AppShell.tsx:71` and the labels in `navMessages.ts` (en :33, ru :96, kk :159 are the DLQ lines to copy).
- **Flag off = a plain 404 for every caller** (`scheduled_jobs.ex:54`, `config/config.exs:187`), the same answer as "no permission". The row says the screen "shows off while the flag is off": it cannot tell off from absent. Either the screen shows one neutral "not available" state for 404 on the list, or a core change adds a flag read (not in this row).
- Create/enable need an OIDC credential (403 `api_token_not_allowed`), `InstancesStart` and a valid scope node (422 `invalid_scope_node`); edits are not re-checked (`scheduled_jobs.ex:30-40`). The screen must show these refusals.

**Acceptance.** (a) With the flag on, an administrator lists, creates, edits, enables, disables a job on the screen, and the list shows `next_run_at`. (b) With the flag off the screen shows the neutral unavailable state, not a crash. (c) A 403 or 422 from create shows the server's reason and stores nothing. (d) en/ru/kk keys exist (catalog completeness test; a kk value equal to ru needs an allowlist reason). (e) Nav count pins move: `navRoleWalk.test.tsx:72` (`admin: 48`, +1), label pins, `navGuardParity` for detail/new routes.

**Pitfalls.** No new route in the backend, so the route-scope table and G11 inventory do not move. Shots matrix (1440/390, light/dark, en/ru/kk) is required. A page with `useQuery` imports `QueryStateBoundary`; fields use `width` s/m/l.

**Verdict: NEEDS A CHANGE OF THE ROW.** "Shows off while the flag is off" is not implementable as written (404 = absent); and the monthly example is not expressible (minutes only). Size ~700 is fair.

---

## NOTE FOR T-3787 — BP-DESIGNER-19-W: integration mappings screen

**(1) Practice and sources.** Field mapping between systems is the canonical-data-model / message-translator pattern: Hohpe & Woolf, *Enterprise Integration Patterns* (2003), "Message Translator", "Canonical Data Model" (UNVERIFIED page numbers); ISO/IEC 19510 and schema-mapping standards are NOT cited (not verified relevant).

**(2) Core vs tenant.** Core: the screen over the five routes. Tenant customization: the mapping content (name, direction, up to 100 rules `from`/`to`), which is already data (`lib/letflow/integration_mappings.ex:48`, `@max_rules 100`). No deviation from the rule.

**(3) Place in the code.** Router `lib/letflow/routers/integration_mappings.ex`: POST `:5`, GET list `:12`, GET `/:id` `:17`, PUT `/:id` `:24` (replaces name, direction **and the whole rules list**), DELETE `:36` (204, or a fixed 409 while a webhook subscription links it). Permission `IntegrationMappingsManage`, TENANT_ADMIN and PLATFORM_ADMIN only. `web/src` has no client for it. New `web/src/api/integrationMappings.ts`, `web/src/pages/mappings/`, route + nav + catalogs as in T-3786.

**Acceptance.** (a) List ordered by name, create, read, edit, delete on the screen. (b) Edit sends back **every** loaded rule (PUT replaces the document). (c) Delete 409 shows the "still used by a webhook subscription" reason and keeps the row. (d) A 422 on rules shows the server's field reason; nothing is stored. (e) en/ru/kk keys and the nav count pin.

**Pitfalls.** Reasons of 422 come from `validate_definition/1`; read them before writing texts (not "paraphrased" labels). 403 for a missing permission is identical for an existing and an absent id (INV-5): the screen must not show "not found" vs "forbidden" differently. No backend change, so no route pin moves.

**Verdict: READY.**

---

## NOTE FOR T-3763 — BP-DESIGNER-SC-A: scenarios 07, 08, 09

**(1) Practice.** UAT scripted in business language, expectation from the requirement (project rule; no external standard needed; ISO/IEC/IEEE 29119-3 test documentation, UNVERIFIED).

**(2) Core vs tenant.** Not applicable (tests).

**(3) Place.** The three files **already exist on main**: `test/uat/processes/BP-DESIGNER-07-record-attachments.json` (5 steps), `-08-records-import-export.json` (3), `-09-saved-list-view.json` (9), merged as #5379 (`c46eed5b0`). `docs/bp/designer.json:648,712,778` already name them in `scenario`.

**Acceptance (if anything is still wanted).** Only a re-check that the three walk green on QA (a dry run), and that `bp_entry` ids resolve.

**Verdict: NEEDS A CHANGE OF THE ROW — delivered; the task has nothing to build.** Close it with the merge evidence, do not requeue.

---

## NOTE FOR T-3764 — BP-DESIGNER-SC-B: scenarios 10, 11, 15

**(1) Practice.** As T-3763.

**(3) Place.** Files already on main: `BP-DESIGNER-10-entity-type-hooks.json` (5 steps), `-11-record-triggers.json` (4), `-15-instance-files.json` (5); merged as #5375 (`e4142096f`); map entries `designer.json:849,907,1292` point at them.

**Verdict: NEEDS A CHANGE OF THE ROW — delivered (#5375).** Nothing to build.

---

## NOTE FOR T-3815 — BP-DESIGNER-SC-C: scenarios 04, 05, 29/30/32

**(1) Practice.** Security tests follow OWASP ASVS file-upload and SSRF requirements (ASVS 4.0, V12 files, V5 validation; chapter numbers UNVERIFIED); INV-3 and INV-9 of the product are the local source.

**(2) Core vs tenant.** Not applicable (tests).

**(3) Place.** Already on main (#5400, `4af9d2a40`): `BP-DESIGNER-04-promotion-review.json` (8 steps), `-05-solution-pack.json` (6). The security rows 29/30/32 are carried by `SEC-DESIGNER-08.json` (map `designer.json:2079`, BP-29), `SEC-DESIGNER-09.json` (`:2131`, BP-30) and `SEC-DESIGNER-07.json` (`:2208`, module-owned types). **BP-DESIGNER-32 (sandbox and kill switch) is not walked**: `designer.json:2213-2246` says `scenario: null`, "planned: a kill-switch step would stop other sessions' scripts on the shared QA tenant; run on a private tenant only". The multipart `upload` step kind exists now (`scripts/uat/README.md:222`), so the row's "planned" note on `scripts/uat` is stale.

**Acceptance for the remainder.** Only BP-DESIGNER-32 on a private tenant (needs a disposable tenant; check `dry_run.tenant` against `test/fixtures/uat/scenarios` first), kill switch switched back at cleanup, refusal rule named with the actor's grant.

**Verdict: NEEDS A CHANGE OF THE ROW — 04, 05, 29, 30 delivered; the only open piece is 32 and it needs a disposable tenant, so it cannot be a light slice on the shared QA tenant.** Re-scope to "BP-DESIGNER-32 on a private tenant" or park.

---

## NOTE FOR T-3828 — BP-DESIGNER-36-R: split `DefinitionEditorPage.tsx`

**(1) Practice.** Behaviour-preserving refactoring: Fowler, *Refactoring*, 2nd ed., "Extract Function/Extract Class" and "Split Phase" (chapter 6 and 6.x numbering UNVERIFIED); Feathers, *Working Effectively with Legacy Code* (characterization tests first).

**(2) Core vs tenant.** Not applicable.

**(3) Place.** `web/src/pages/definitions/DefinitionEditorPage.tsx` is 1322 lines (`wc -l`); one component `export default function DefinitionEditorPage` from `:90`, render at `:790`, with ~40 `useState` (`:103-199`) and a second state block at `:693`. **There are no tabs**: the page has a view switch (`DefinitionViewSwitch`, `:54`, `:176-177`: editor/diagram) plus modals (promote `:114`, release check `:158`, raw JSON `:111`). The row's "tab components" does not match the code; the split is by concern (header/save bar, promote modal, release-check panel, view switch body), with state kept in the parent or moved to hooks under `web/src/hooks/`. Test files: 8 `DefinitionEditorPage.*.test.tsx` in `web/src/pages/definitions/__tests__/` (1735 lines), not 9; keep them unchanged as the characterization tests, run each by name.

**Acceptance.** (a) No visible change: the 8 test files pass unedited. (b) `DefinitionEditorPage.tsx` below the repo's size limit (state the number from `web/tests/guards` before starting; not found in this read, UNVERIFIED). (c) A query in a page component goes to a hook (guard missing-query-state-boundary). (d) Screen shots before/after per state (matrix) are the only evidence for "no change" at the pixel level; the md5 pairs must be equal.

**Pitfalls.** Prop-drilling of the 40 states invites a behaviour change; extract one concern per commit. Do not edit `components.css`. Eslint deny entries and e2e testids (`web/tests/e2e`) must be grepped before renaming.

**Verdict: NEEDS A CHANGE OF THE ROW** — "tab components" and "9 test files" are wrong (view switch and modals; 8 files); the size limit it is meant to meet is not named.
