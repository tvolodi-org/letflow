# Item audit: L-17 and L-18 (assets master data and stock register)

PM, 2 Jan 2027: the dashboard items look out of date. This report checks each part of the two
item outcomes against the CODE on the trunk, not against task counts or documents alone.

- Read on `origin/main` at **2b9ed01bd** (merged into this branch before the report was written).
- The item texts are the engine's `items` table: L-17 "Assets A: shared master data" (dashboard
  status `building`) and L-18 "Assets B: stock register and counts" (dashboard status `designed`).
- Every claim below names a file of the tree at that revision. Code is cited as `path::NAME`;
  a route is named as the method and the path it answers.
- The status ladder used here: `idea` (nothing built) → `designed` (specified, nothing built) →
  `building` (partly built, a user cannot use it yet) → `on_qa` (a user CAN use it on QA) →
  `accepted` (the owner accepted the item) → `in_production`.

---

## L-17 — Assets A: shared master data

**Outcome (the dashboard):** "The customer keeps the organization tree, the location tree (any
depth), links between them, employees, units, SKUs, lots and codes"

**Dashboard status on 2 Jan 2027:** `building`
**True status:** `on_qa`

**Why.** Every part of the outcome has its writer, its route and its screen on the trunk, and the
platform deploys the trunk to QA, so a tenant administrator can use the master data on QA. The
master data is live on the QA tenant: the stock scenario that passed there at the current build
reads a `catalog_item` (step s0b queries the entity), a place, an org unit and a responsible
person out of it (`test/uat/processes/BP-01-receive-goods.json`, the `dry_run` block of the
scenario names the four record ids). Two parts are not finished as a customer feature: a unit of
measure has no on-screen maintenance at all (the file load is the only way to keep one), and an
SKU can be created but not corrected or retired on screen. The item is therefore one rung below
`accepted`: the owner closed the phase A gates (T-1047 and T-1128, both `ops` tasks, state `done`,
3 Nov 2026), but the gates closed before the parts below were found missing, so `accepted` is the
owner's word to say, not this report's.

What is NOT walked yet: the master's own UAT scenarios (`test/uat/processes/BP-MASTER-01..10`) are
scripted but have never been played on QA — the master area is not in `test/uat/pilot-scenarios.txt`
and no `BP-MASTER` verdict exists in `state/uat-runs/`. The status above therefore rests on the
deployment, on the master data that the passing stock run reads, and on the code, not on a walk of
the master screens on QA.

### The parts of the outcome

| Part of the outcome | State | Evidence on main (2b9ed01bd) |
|---|---|---|
| organization tree | built | `lib/letflow/modules/org/units.ex::create_unit/3`, `update_unit/4`, `move_unit/4`, `retire_unit/3`; `lib/letflow/modules/org/router.ex` answers `POST /units`, `POST /units/:id/move`, `POST /units/:id/retire`; screen `web/src/modules/org/UnitsPage.tsx`; scenario `test/uat/processes/BP-MASTER-02-org-unit-tree.json`. The tree is bounded, which the outcome does not forbid (only the location tree is asked to be of any depth) — the bound is named in the limits below |
| location tree (any depth) | built | `lib/letflow/modules/locations/tree.ex::create_node/3`, `update_node/4`, `move_node/4`, `retire_node/3`; the moduledoc states that no path and no depth are stored and that **no depth bound exists**; `lib/letflow/modules/locations/router.ex` answers `POST /nodes`, `POST /nodes/:id/move`, `POST /nodes/:id/retire`; screen `web/src/modules/locations/LocationTreePage.tsx`; scenario `test/uat/processes/BP-MASTER-04-location-tree.json`; the criterion that walks a long chain is named in the limits below |
| links between them | built | `lib/letflow/modules/locations/links.ex::link_unit_location/4`, `unlink_unit_location/4` (a unit and a place, many to many); `lib/letflow/modules/locations/router.ex` answers `POST /links`, `POST /links/retire`; screen `web/src/modules/locations/LocationLinksPage.tsx`; scenario `test/uat/processes/BP-MASTER-05-link-units-to-locations.json` |
| employees | built | `lib/letflow/modules/org/people.ex::create_employee/3`, `update_employee/4`, `transfer_employee/5`, `retire_employee/3`; `lib/letflow/modules/org/router.ex` answers `POST /employees`, `POST /employees/:id/transfer`, `POST /employees/:id/retire`; screen `web/src/modules/org/EmployeesPage.tsx`; scenario `test/uat/processes/BP-MASTER-03-positions-and-employees.json` |
| units (of measure) | **partly built — NOT built as an on-screen master** | Built: the record type `priv/modules/catalog_items/entity_definitions/catalog_uom.json`; `lib/letflow/modules/catalog_items/import.ex::row/3` writes `catalog_uom.created` / `catalog_uom.updated`; the load screen `web/src/pages/admin/import/MasterDataImportPage.tsx`; scenario `test/uat/processes/BP-MASTER-06-catalog-load-from-files.json` loads a unit CSV. **Not built:** there is no write function, no route and no screen for a unit — `lib/letflow/modules/catalog_items/catalog_items.ex` exports `create_item/3` and the lot writers (`create_lot/3`, `update_lot/4`, `set_lot_quality/4`, `retire_lot/3`) and nothing else; `lib/letflow/modules/catalog_items/router.ex` answers `POST /items`, `POST /lots`, `PATCH /lots/:id`, `POST /lots/:id/retire`, `POST /lots/:id/quality`, `GET /convert` and nothing for a unit; the generic entity routes refuse the type. The consequence is visible in the product: `web/src/modules/catalog_items/items/ItemCreateForm.tsx` picks the base unit from the units that already exist, so a SKU cannot be made until a unit file is loaded |
| SKUs (items) | **partly built — create on screen, correction and retirement NOT built** | Built: `lib/letflow/modules/catalog_items/items.ex::create_item/3`; `lib/letflow/modules/catalog_items/router.ex` answers `POST /items`; screens `web/src/modules/catalog_items/items/ItemsPage.tsx` and `web/src/modules/catalog_items/items/ItemCreateForm.tsx`. **Not built:** no `update_item` and no `retire_item` — `lib/letflow/modules/catalog_items/catalog_items.ex` exports `create_item/3` and the lot writers only, and `lib/letflow/modules/catalog_items/router.ex` answers no `PATCH /items/:id` and no `POST /items/:id/retire`; `web/src/modules/catalog_items/items/ItemsPage.tsx` opens `ItemCreateForm` for a new item only (the `creating` state), and its "show retired" switch reads retired items that nothing on screen can retire. The correction path is the file load alone (`lib/letflow/modules/catalog_items/import.ex` upserts the whole row by its external ref) |
| lots | built | `lib/letflow/modules/catalog_items/lots.ex::create_lot/3`, `update_lot/4`, `retire_lot/3`; `lib/letflow/modules/catalog_items/router.ex` answers `POST /lots`, `PATCH /lots/:id`, `POST /lots/:id/retire`, `POST /lots/:id/quality`; screen `web/src/modules/catalog_items/LotsPage.tsx`; scenario `test/uat/processes/BP-MASTER-08-lots-of-an-item.json` |
| codes | built | `lib/letflow/modules/codes/writes.ex::receive_codes/3`, `assign_code/4`, `release_code/3`, `retire_code/3`, `change_code_value/3`; `lib/letflow/modules/codes/router.ex` answers `POST /receive`, `POST /:id/assign`, `POST /:id/release`, `POST /:id/retire`, `POST /:id/value`, `POST /labels`, `POST /resolve`; screen `web/src/modules/codes/CodesPage.tsx`; scenarios `test/uat/processes/BP-MASTER-09-codes-lifecycle.json` and `test/uat/processes/BP-MASTER-10-print-code-labels.json` |

### The limits the tree rows point at

Three limits of the tree rows above are stated here, because a row that names an artifact must
not carry a number beside it (the doc-citation rule reads a table cell that names an artifact and
holds a number as "this number is quoted from that artifact", and none of these three numbers is
quoted from the file its row names):

- The organization tree is bounded at 40 levels (`lib/letflow/scope_node_paths.ex::max_depth/0`).
  The outcome does not forbid that bound — only the location tree is asked to be of any depth.
- The location tree has no depth bound; REQ-645 criterion 2 walks a chain of 45 nodes
  (`test/letflow/modules/locations/create_node_test.exs` holds the walk, `C-01`).
- A unit of measure cannot be written through the generic entity routes: they answer 403
  `entity_type_managed` (`lib/letflow/routers/entities.ex` maps the error,
  `lib/letflow/api/error.ex::entity_type_managed` carries the status; `docs/runbooks/wms-foundation.md`,
  section "Catalog module limits", item 1).

### What is NOT built, and the slice that closes it

Left over: **L-17 slice 1 — keep a unit of measure on screen (create, rename, retire a `catalog_uom`)**

- **Acceptance criteria.** (1) `Letflow.Modules.CatalogItems` exports `create_uom/3`, `update_uom/4`
  and `retire_uom/3`; each accepted call writes one `catalog_uom.created` / `catalog_uom.updated` /
  `catalog_uom.retired` audit entry in the same transaction and a refused call writes nothing.
  (2) `lib/letflow/modules/catalog_items/router.ex` answers `POST /uoms`, `PATCH /uoms/:id` and
  `POST /uoms/:id/retire` behind a permission atom of the master-data pattern (administrators
  only, no role grant, as `CatalogLotsWrite` is), with the same refusals as the lot routes
  (`uom_not_found`, `field_not_allowed`, `field_invalid`). (3) A screen lists the units of the
  tenant and creates, renames and retires one, in en, ru and kk, and the item form's unit picker
  (`web/src/modules/catalog_items/items/ItemCreateForm.tsx`) reads it. (4) The unit of an existing
  item is not changed by retiring the unit; an item whose base unit is retired is refused at
  posting with the answer the master check already gives (`lib/letflow/modules/stock/handlers.ex`).
  (5) A scenario that creates a unit on screen and then an item that names it.
- **What it needs.** The module manifest of `catalog_items` gains the permission atom and the
  golden is regenerated (`mix letflow.permission_matrix --write`), the module version moves one
  step, and the route inventory of the area is updated. No owner decision, no real key, no money.

Left over: **L-17 slice 2 — correct and retire an SKU on screen (an item that was created by hand)**

- **Acceptance criteria.** (1) `Letflow.Modules.CatalogItems` exports `update_item/4` and
  `retire_item/3` beside `create_item/3`; an update refuses an unknown, foreign, soft-deleted or
  retired item with the same answer the lot writers give, writes one `catalog_item.updated` audit
  entry in the same transaction, and a retirement writes `catalog_item.retired`. (2)
  `lib/letflow/modules/catalog_items/router.ex` answers `PATCH /items/:id` and
  `POST /items/:id/retire` behind the same permission atom as `POST /items`. (3) The item screen
  opens an edit form for an existing item and a retire action that asks for the reason on the
  screen, in en, ru and kk; the "show retired" switch then shows what the action retired. (4) The
  fields the item carries are the ones the file load writes today (`lib/letflow/modules/catalog_items/import.ex`),
  so the two paths agree on one record. (5) A scenario that creates an item on screen, corrects it
  and retires it, and then reads it back.
- **What it needs.** The same permission atom as `POST /items` (no new grant), the module version
  moves one step, and the golden is regenerated. No owner decision, no real key, no money.

---

## L-18 — Assets B: stock register and counts

**Outcome (the dashboard):** "Receive, issue, transfer, hand over and count inventory; balances as
of a date; audit trail; xlsx"

**Dashboard status on 2 Jan 2027:** `designed`
**True status:** `on_qa`

**Why.** Every part of the outcome is built on the trunk and is reachable by a user: the stock
documents carry the kinds, the balances read a day, the audit trail holds the document life, and
the register goes in and out of xlsx. A QA run at the current build proves the path: the scenario
`test/uat/processes/BP-STOCK-18.json` (the stock side of a change of kind: an issue and the stock
out) **passed on the QA tenant `qoimeks-qa2` at build 083b650c6 on 2 Jan 2027**
(`state/uat-runs/smoke-T-5680-qoimeks-qa2-BP-STOCK-18/summary.md`, "verdict: **PASS**"), and the
scenario `test/uat/processes/BP-01-receive-goods.json` (receive, issue, post, the balance grows)
passed on the same tenant at build 017adf9bc on 1 Dec 2026
(`state/uat-runs/uat-smoke-T-3496-1819834.out`, the verdict table). The item is one rung below
`accepted`: the owner closed the phase B gate (T-1053, an `ops` task, state `done`, 5 Nov 2026)
and the gate walk's rework (T-1376 to T-1402) landed after that, so `accepted` is the owner's word
to say, not this report's.

### The parts of the outcome

| Part of the outcome | State | Evidence on main (2b9ed01bd) |
|---|---|---|
| receive | built | kind `receipt` of `lib/letflow/modules/stock/documents.ex`; `lib/letflow/modules/stock/router.ex` answers `POST /documents`, `POST /documents/:id/issue`, `POST /documents/:id/post`; screens `web/src/modules/stock/documents/DocumentForm.tsx` and `web/src/modules/stock/documents/DocumentNewPage.tsx`; scenario `test/uat/processes/BP-01-receive-goods.json` (PASS on QA) |
| issue | built | kind `issue` of `lib/letflow/modules/stock/documents.ex` (the kind table `Letflow.Modules.Stock.Documents.Kinds`), one line may carry a price; the same `POST /documents` route with the kind of the body; scenario `test/uat/processes/BP-02-issue-goods.json` |
| transfer | built | kind `transfer`, a two-sided kind (`web/src/modules/stock/documents/documentsModel.ts::TWO_SIDE_KINDS`); `lib/letflow/modules/stock/documents.ex`; scenario `test/uat/processes/BP-03-transfer.json` |
| hand over | built | kind `hand_over`, a two-sided kind; `lib/letflow/modules/stock/documents.ex`; scenario `test/uat/processes/BP-13-hand-over.json` |
| count inventory | built | `lib/letflow/modules/stock/counts.ex`; `lib/letflow/modules/stock/router.ex` answers `POST /counts`, `POST /counts/:id/issue`, `POST /counts/:id/lines/:line_no/count`, `POST /counts/:id/scan`, `POST /counts/:id/close`, `POST /counts/:id/differences`, `POST /counts/:id/differences-signatures`, `POST /counts/:id/post` and `POST /counts/:id/reverse`; screens `web/src/modules/stock/counts/CountsPage.tsx`, `web/src/modules/stock/counts/CountSheet.tsx`, `web/src/modules/stock/counts/DifferencesPanel.tsx`; the quick count of one item at one place (`web/src/modules/stock/quickCount/QuickCountPage.tsx`); scenarios `test/uat/processes/BP-04-count.json`, `test/uat/processes/BP-10-formal-count-order.json`, `test/uat/processes/BP-STOCK-18.json` (PASS on QA) |
| balances as of a date | built | `lib/letflow/modules/stock/router.ex` answers `GET /balances` with the query key `as_of_date` (YYYY-MM-DD) through `lib/letflow/ledger/read.ex::balances_on_date/5`, and refuses a future day with `as_of_date_in_future`; the screen `web/src/modules/stock/register/BalancesPage.tsx` carries the day control and shows the server's day, the tenant time zone and the cutoff it used; REQ-704 |
| audit trail | built | `lib/letflow/routers/audit.ex` answers `GET /api/v1/audit` (filter by resource type and resource id, `Letflow.Audit.list_entries/1`); the screen `web/src/pages/admin/AuditLogPage.tsx` (filters and a CSV export). The stock register writes into it on every step of its life: the core document life (`lib/letflow/documents.ex` writes `document.draft_created`, `document.issued`, `document.superseded`), the posting (`lib/letflow/ledger/posted_audit.ex` writes `document.posted` keyed by the document id and `ledger.posted`), and the count (`lib/letflow/modules/stock/counts.ex` writes the `count_order` entries) |
| xlsx | built | out: `lib/letflow/modules/stock/xlsx_export.ex` renders the balances and the movements (the export button of `web/src/modules/stock/register/BalancesPage.tsx`); in: `lib/letflow/modules/stock/stock_workbook.ex` and `lib/letflow/modules/stock/stock_workbook_import.ex` load a register from a workbook, and `lib/letflow/modules/stock/count_paperwork_source.ex` renders the count paperwork; the screen `web/src/modules/stock/workbook/WorkbookImportPage.tsx`; scenarios `test/uat/processes/BP-06-stock-load-from-excel.json`, `test/uat/processes/BP-11-excel-load-and-quick-count.json` |

### What is NOT built

No part of the L-18 outcome is missing on the trunk, so this item has no unbuilt buildable slice.
The limits that the outcome does not name are stated in `docs/runbooks/wms-foundation.md`, section
"Stock module limits" (the pilot gate of decision 0073, the undecided open questions OQ-13, OQ-23
and OQ-11, one page per xlsx file, the defaults the owner may change at GATE B); none of them is a
part of this outcome.

---

## How to read the two statuses

| Item | Dashboard status (2 Jan 2027) | True status | The difference is |
|---|---|---|---|
| L-17 Assets A: shared master data | `building` | `on_qa` | the whole master data is usable on QA; two parts (a unit of measure on screen, the correction and retirement of an SKU on screen) are not built, so the item is not `accepted` |
| L-18 Assets B: stock register and counts | `designed` | `on_qa` | every named part is built and a QA run at the current build proves the register; `accepted` is the owner's word after the phase B gate walk's rework |

Both items have a user on QA (a tenant administrator for L-17, a storekeeper for L-18). Neither is
`in_production`: no production deployment of these areas is recorded.
