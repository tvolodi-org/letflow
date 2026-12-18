# Owner-facing forms and screens against the browser specs (December 2026)

Docs page, no build. Written 2026-12-08 on the trunk (`origin/main`), after the tenant-creation form failed for the owner
although its UAT scenario was green. Read only: `web/tests/e2e`, `web/src/dev/harness`, `web/src/router.tsx`, the module
routes, `docs/bp/*.json`, `test/uat/processes`.

## How to read the tables

- **Spec** = a Playwright file in `web/tests/e2e`. **full** = the spec fills the form through the real screen and submits it
  (the header or test names say so; I did not diff every field against the form code except where a row says so).
  **partial** = the spec opens the page or starts the process but does not submit, or submits fewer fields than the form has,
  or only drives a layout harness. **no** = no file under `web/tests/e2e` names the route or the screen (grep of the route
  string and of the screen name).
- **Where it runs.** Only three workflows run browser specs: `designer-e2e.yml` (one spec, line 40), `stock-e2e.yml`
  (`gate-b-stock`, `gate-b-stock-print`, `gate-b-assets-print` at line 107, `gate-b-relogin` at line 115) and the nightly
  signal of the same file. `ci.yml` excludes `tests/e2e` from the frontend gate (line 1330). Every other spec is a local or
  operator run: a *harness* spec uses `/__harness/<screen>` with no login and no backend; a *real stack* spec needs the
  Keycloak stack and credentials from env; a *QA login* spec (`*-qa.e2e.spec.ts`, `QA_STORAGE_STATE`) skips itself when the
  variable is empty.
- **UAT column.** The BP row and its scenario file. "API body" = the scenario posts the body by hand to the route; it does
  not drive the screen, so it cannot see what the screen sends.

## The finding that started this page: the tenant-creation form

The form is the user task `tenant_data` of `platform.register_tenant` (start entry `/start/platform.register_tenant`). Its
fields: `slug`, `name`, `hostname`, `realm_id`, `admin_email`, `tenant_type`, `language`; required `slug`, `name`
(`lib/letflow/platform_processes/definition_v4.ex`). What each side sends:

| Side | What is sent | Source |
|---|---|---|
| Web form | `POST /api/v1/tasks/:id/complete` with body `{ "output_variables": { ...touched fields } }`; the state starts as `{}`, so an untouched optional field is absent, not `""`; a field that was typed and cleared is `""` | `web/src/pages/tasks/TaskDetail.tsx` |
| Server | takes the WHOLE body as the output variables: `output_variables = conn.body_params` | `lib/letflow/routers/tasks.ex::POST /api/v1/tasks/:id/reassign` |
| UAT B1f of BP-PLATFORM-01 | flat body `{slug, name, hostname, admin_email}`; no `output_variables` wrapper, no `realm_id`, `tenant_type`, `language` | `test/uat/processes/BP-PLATFORM-01-register-tenant.json` step B1f |

So the scenario and the form send two different shapes to the same route. Whether the task context unwraps an
`output_variables` key was **not traced here** (the page is read-only and T-4272 writes the shape); it is the first thing
for T-4272 to settle. Either way the scenario cannot catch a defect in what the screen builds, and no spec submits this form:
`pilot-register-tenant-start-qa.e2e.spec.ts` opens the first task and cancels it (`task-cancel-button`).

## Tables per area

### Platform (platform tenant, PLATFORM_ADMIN)

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Tenant creation form, task `tenant_data` (`/start/platform.register_tenant`) | `pilot-register-tenant-start-qa.e2e.spec.ts` (opens, cancels) | **partial** | QA login (`QA_STORAGE_STATE`, skipped without); skips itself if the server menu has no entry (v4 seed off) | BP-PLATFORM-01 B1f: API body, 4 of 7 fields, flat. **Not the web shape** |
| Registration wizard (`/admin/onboarding/new`, `web/src/router.tsx::admin/onboarding -> RegisterTenantPage`; list page ) | `onboarding/onb-ui-02..04`, `pipelines/onboarding-wizard.pipeline` (13 fills, valid submit goes to progress) | yes (old wizard, not the start form) | real stack, env credentials; no CI job | BP-PLATFORM-05 API body |
| Tenants list and edit (`/admin/tenants`, `.../:slug/edit`) | `tenants.e2e.spec.ts` (edit display name, deactivate, reactivate) | partial (edit form, 1 field) | real stack; no CI job | BP-PLATFORM-02 API body |
| Process designer (`/definitions/:id`) | `pilot-register-tenant-page` (harness, CI), `process-designer-edit` (harness) | partial (opens, refuses a bad publish; no publish on the harness) | harness; `designer-e2e.yml` runs the first | BP-PLATFORM-25 API body |
| Approval route rules (`/admin/approval-rules`, `web/src/router.tsx::admin/official-forms -> OfficialFormTemplatesPage`) | none | **no** | — | BP-PLATFORM-39, 40 planned, no scenario |
| Print templates (`/admin/print-templates`, `web/src/router.tsx::me/problem-reports -> MyProblemReportsPage`) | none | **no** | — | BP-PLATFORM-41, 42 planned; BP-PLATFORM-38 API body |
| Problem reports inbox (`/admin/problem-reports`) | `problem-reports-inbox.e2e.spec.ts` (harness, 1 fill) | partial | harness | BP-PLATFORM-12 API body |
| Service catalogue (`/admin/services`) | `admin/services.e2e.spec.ts` (no fill) | partial | real stack | BP-PLATFORM-11 API body |
| Module rollouts, platform migrations, event retention, health | none | **no** | — | BP-PLATFORM-07, 08, 09, 10 (read-only or API body) |

### Maintenance (module `maintenance`)

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Work request form (`/admin/maintenance/requests/new`, `web/src/modules/maintenance/maintenanceRoutes.tsx::admin/maintenance`) | none (only the component test `maintenanceRequestForm.test.tsx`, jsdom) | **no** | — | BP-MAINTENANCE-01 API body; BP-MAINTENANCE-09 `partial`, no scenario |
| Request list and detail (`requests`, `requests/:id`) | none | **no** | — | BP-MAINTENANCE-03 API body |
| Work order form and detail (`orders/new`, `orders/:id`) | none (jsdom `maintenanceOrders.test.tsx`) | **no** | — | BP-MAINTENANCE-04..07 API body; BP-MAINTENANCE-10 `partial` |
| My work orders (`/maintenance/my-orders`) | none (jsdom `myMaintenanceOrders.test.tsx`) | **no** | — | BP-MAINTENANCE-06 API body |
| Equipment class and period plan (M-6), plan sweep (M-7) | **no screen on main**: the module has request and order pages only | n/a | — | BP-MAINTENANCE-24 `partial`, 26, 27 `planned`, no scenario |

### Assets (module `assets`)

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Asset card create and commission (`/admin/assets/cards`, `documents/new`) | `gate-b-assets-print.e2e.spec.ts` E1 (card, commission, issue; optional attributes added by an API enrich, see its header) | partial | real stack; **CI** (`.github/workflows/stock-e2e.yml`), or QA by `E2E_BASE_URL` | BP-ASSETS-01, 03 API body |
| Card actions: hand over, write off, change responsible (form opened from the card) | `asset-card-actions.e2e.spec.ts` (harness; opens the form with the card as line, no submit); `gate-b-assets-print` E8 prints DA-4 | partial | harness, not a CI gate | BP-ASSETS-04..06 API body |
| Opening document (`asset-opening-issue`) | `asset-opening-issue.e2e.spec.ts` (harness; check, then Issue sends the request) | partial | harness | BP-ASSETS-08 API body |
| Asset count (`/admin/assets/counts`, `web/src/modules/assets/assetsRoutes.tsx::movements -> MovementsPage`) | none | **no** | — | BP-ASSETS-11, 12 API body |
| Module settings screen (BP-ASSETS-19) | none | **no** | — | BP-ASSETS-19 `planned` scenario |

### MES

No web module: `web/src/modules` holds assets, catalog_items, codes, exam, locations, maintenance, org, procurement, stock,
so MES has **no owner-facing form at all**. `docs/bp/mes.json` rows (BP-MES-06..10) are server and install paths only; the
owner posts MES by process task and API. Nothing to list; the first MES screen needs its own spec on creation.

### WMS and stock (module `stock`)

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Receipt, issue, claim and complete in My Tasks (`/admin/stock/documents/new`) | `gate-b-stock.e2e.spec.ts` G2 | **yes** | real stack, **CI** (`.github/workflows/stock-e2e.yml`) or QA by env | BP-STOCK-01, 02 API body (BP-01, BP-02) |
| Opening balance, second approver (`documents/new`) | `gate-b-stock.e2e.spec.ts` G3 (skips without a second admin in env) | yes | same | BP-STOCK-07 API body |
| Count order (formal) | `gate-b-stock.e2e.spec.ts` G1 | partial (order only; sign, differences, post not driven) | same | BP-STOCK-09, 10 API body |
| Quick count (`/admin/stock/quick-count`, `web/src/modules/stock/stockRoutes.tsx::admin/stock/conclusions -> ConclusionsPage`) | none | **no** | — | BP-STOCK-08 (`BP-04-count.json`) API body |
| Stock workbook import (`/admin/stock/workbook-import`) | none | **no** | — | BP-STOCK-13 API body |
| Balances, movements, official forms (Z-1) | `gate-b-stock` G2b, G4; `gate-b-stock-print` | partial (read and download) | same | BP-STOCK-15 API body |
| Transfer, write-off, hand over, return documents | none named in a spec | **no** | — | BP-STOCK-03..06 API body |
| Catalog items, lots, codes (`/admin/catalog/items`, `/admin/codes`) | none | **no** | — | `master.json` rows |
| Locations, org (legal entities, sites, units, positions, employees) | `list-detail-slice4.e2e.spec.ts` (harness layout only) | partial (layout) | harness, not a CI gate | `master.json` rows |

### Procurement

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Purchase request form and approval (`/admin/procurement/requests/new`, `web/src/modules/procurement/procurementRoutes.tsx::new`) | none | **no** | — | BP-PROCUREMENT-01..05 API body; BP-PROCUREMENT-15 `partial` |

### Projects, HR

Projects: no module and no BP area on main. HR: `docs/bp/hr/` holds design pages only (README, processes, first-slice); no
screen and no BP json row. Not built, nothing to cover.

### Tenant administration (TENANT_ADMIN)

| Form / screen (route) | Browser spec | Exists | Needs QA login / where it runs | UAT of its BP row; full payload? |
|---|---|---|---|---|
| Users: create, edit, search (`/admin/users`) | `f5-admin-users.e2e.spec.ts` (11 fills) | **yes** | real stack, env credentials; no CI job | BP-TENANT-ADMIN-03 (no scenario file) |
| User detail (`/admin/users/:userId`) | `admin-user-detail.e2e.spec.ts` (6 fills) | yes | same | BP-TENANT-ADMIN-03, 05, 06 |
| Groups and tokens (`/admin/groups`, `/admin/tokens`) | `f5-admin-groups-tokens.e2e.spec.ts` (8 fills) | yes | same | BP-TENANT-ADMIN-08, 14 |
| Master data import (`/admin/import`) | `master-data-import.e2e.spec.ts` (template, dry run, import, summary) | yes | real stack, operator step (header says the frontend gate does not run it) | BP-TENANT-ADMIN-31 `partial` |
| Appearance (`/admin/appearance`) | `appearance-settings.e2e.spec.ts` (no fill) | partial | real stack | BP-TENANT-ADMIN-16 |
| Users import, currencies, number sequences, ledger settings, notification templates, scheduled jobs, official forms, module lifecycle, integration mappings | none | **no** | — | BP-TENANT-ADMIN-04, 26, 27, 29 and others |

## Top 10 owner-facing forms or screens with no (full) browser spec

Ranked by how much the owner uses them now (the owner's own list: tenant registration, maintenance, approval route, print
editor, WMS documents, assets, MES, HR). Rank 1 has a partial spec only; the rest have none.

| Rank | Form / screen | Reason | Spec that would cover it |
|---|---|---|---|
| 1 | Tenant creation form, task `tenant_data` | The owner's first use of the platform and the one that failed; no spec submits it and the scenario sends another shape | `pilot-register-tenant-submit-qa.e2e.spec.ts` (QA login): fill all 7 fields, leave `realm_id` empty, complete, find the tenant in `/admin/tenants`; plus a harness spec that asserts the POST body the form builds |
| 2 | Maintenance work request form | The module the owner runs daily; the only check is a jsdom component test | `maintenance-request.e2e.spec.ts` on the harness: fill, attach a photo, submit, see it in the list |
| 3 | Maintenance work order form, assign, complete, My work orders | Same module; the technician path ends on the phone page | `maintenance-order.e2e.spec.ts`: order from a request, assign, complete as the technician |
| 4 | Stock quick count | The warehouse's daily check; four-eyes switch changes the path | extend `gate-b-stock.e2e.spec.ts` with a quick-count test, switch ON and OFF |
| 5 | Asset hand over, write off, change responsible (submit) | Used on every asset move; the spec stops before submit | extend `asset-card-actions.e2e.spec.ts` to submit and read the posted document |
| 6 | Asset count | Yearly and ad hoc inventory; no browser check at all | `asset-count.e2e.spec.ts`: order, scan, close, decisions |
| 7 | Approval route rules | BP-PLATFORM-39/40, the owner's queue; the screen is mounted at `/admin/approval-rules` with a jsdom page test only | `approval-rules.e2e.spec.ts` on the harness: add a stage, save, refuse an empty approver |
| 8 | Print-template editor and preview | BP-PLATFORM-41/42 (planned); the page `/admin/print-templates` exists | `print-template-editor.e2e.spec.ts` once the editor lands: copy, insert field, preview |
| 9 | Purchase request form | Procurement is in use; form, approve, return all untested in a browser | `procurement-request.e2e.spec.ts`: raise, submit, approve as a second user |
| 10 | Stock workbook import | The way a company loads its opening stock; admin-only, high impact | `stock-workbook-import.e2e.spec.ts`: export, check, apply, cancel |

Not ranked because there is no screen to test: the maintenance period plan (M-6/M-7, BP-MAINTENANCE-24..27), MES, HR, projects.

## What to do about it (for the owner's queue, not done here)

- Every QA-login spec above stays out of CI; a form the owner uses should have a harness spec that records the request body
  the form builds, so the CI workflow `designer-e2e.yml` or `stock-e2e.yml` can run it without a login.
- A scenario that posts a body by hand (`API body`) should name, in its header, the form it stands for and say whether it
  sends what the form sends. Rank 1 shows why.

35 forms listed, 7 with a full spec.
