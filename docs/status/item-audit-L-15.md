# Item audit L-15 — "Saved views and a web report builder"

**The item.** L-15 of the team's item board: title "Saved views and a web report builder", outcome
"Users save a view of their data and build a report on screen", area `core`, state `designed`. The
portfolio's `ROADMAP.md` (Letflow table, row `L-15`) carries the same title with the state `open` and
the open tasks `T-0943, T-0971`; the team's own gap analysis already calls the item "L-15 report
builder designed" and refutes that as built (REQ-619, REQ-634).

**The outcome audited.** "Users save a view of their data and build a report on screen".

**Read at.** The product's `origin/main` = `336841128e2407b4408b1026f1034e2ce9a7f7b2` (2 January
2027) — the tree this branch was cut from and the tree every claim below was read in. The trunk has
since moved to `2b9ed01bd` (one commit, the status of REQ-967 and a status record; nothing this page
claims about) and this branch holds it (`git rev-list --count HEAD..origin/main` = 0,
`git merge-tree --write-tree origin/main HEAD` exits 0). Every part below is read in the code, the
screens, the business-process map and the requirement file; nothing is taken from the dashboard's own
state or from the wording of a document.

**Sources used.** `docs/requirements.yaml` (REQ-555, REQ-598, REQ-613, REQ-619, REQ-634, REQ-735,
REQ-790 and the asset entries REQ-689, REQ-704, REQ-714, REQ-728, REQ-729), the decision records
`docs/migration/decisions/0066-generic-saved-views-over-records.md` and
`docs/migration/decisions/0086-saved-stock-balance-report.md`, `docs/bp/designer.json` (BP-DESIGNER-07
and BP-DESIGNER-09), the specification `docs/assets/government-lists.md`, `docs/roles.md`,
`docs/design-system/navigation-exceptions.md`, the screens under `web/src`, the UAT files under
`test/uat` and `test/fixtures/uat`.

**The vocabulary of the table.** `built` — the code and the screen are on the trunk. `built, limited`
— the code is there but the user does not get the whole thing. `NOT built` — the code or the screen
is missing. A state that carries a reason in brackets names which of the two it is.

## The parts of the outcome

| # | Part of the outcome | State | Evidence |
|---|---|---|---|
| 1 | Save a view of my records (which columns, which filter, which order) | built | The screen: `web/src/components/entities/EntityViewBar.tsx::EntityViewBar` (the selector, the column picker, the save and delete controls) in `web/src/pages/entities/EntityListBrowserPage.tsx::EntityListBrowserPage`. The backend: `lib/letflow/routers/entity_views.ex::Letflow.Routers.EntityViews` (five routes at `/entity-views`) and `lib/letflow/entities/views.ex::Letflow.Entities.Views` (the tenant-schema table `entity_views`). Requirements REQ-555 (backend) and REQ-556 (web). The map row BP-DESIGNER-09 "Save and share a list view of records" (`docs/bp/designer.json`, `implemented`). The UAT process scenario `test/uat/processes/BP-DESIGNER-09-saved-list-view.json` is designed but sits in no chain of `test/uat/chains/`. |
| 2 | Use a saved view again, and delete it | built | `web/src/pages/entities/EntityListBrowserPage.tsx::EntityListBrowserPage` (the apply, the clear and the delete handlers); the delete writes an audit entry in the same transaction (`lib/letflow/entities/views.ex::Letflow.Entities.Views`, decision 0066 D7). |
| 3 | The view belongs to the company, not to me alone | built (by decision) | Decision 0066 D1: every caller of the tenant who may read the type sees every saved view of that type; `lib/letflow/entities/views.ex::Letflow.Entities.Views` (`list/3` returns the views of the type and drops the types the caller may not read). Per-user views are deferred by the record itself ("Also deferred: per-user views (D1)"). |
| 4 | Only the administrator writes a view; a reader of the type may read and run one | built | The write routes need `EntitiesViewsManage`, which `docs/roles.md` gives to TENANT_ADMIN (and the platform admin) alone; the screen hides the save and delete controls without it (`web/src/components/entities/EntityViewBar.tsx::EntityViewBar`, the `canManage` prop). Reading needs `EntitiesQuery`, which `docs/roles.md` gives to many roles, and running the summary of a report needs `EntitiesAggregate`, which it does not give to the storekeeper: that caller opens a saved report and reads its definition, but the Run control is disabled and says which access is missing (`web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`, the `canAggregate` guard). |
| 5 | The record list screen where a view is saved can be opened from the menu | NOT built | The route exists (`web/src/router.tsx::router`, `entities/:entityType`), and `docs/design-system/navigation-exceptions.md` names it "Entity lists reached from their module" — but no link to it exists in the web tree: `grep -rn "/entities/" web/src --include=*.tsx --include=*.ts` outside `web/src/pages/entities` returns the three import lines of `web/src/router.tsx`, the development harness fixture and two comments about the query route, and nothing that navigates to the route; the module menus point at their own screens (`lib/letflow/modules/catalog_items/catalog_items.ex::Letflow.Modules.CatalogItems`, the `menu:` key, route `/admin/catalog/items`). |
| 6 | A saved view that shows groups and totals (a pivot) | built (the storage), NOT built (the screen) | The kind `pivot` is held and validated by `lib/letflow/entities/views/clauses.ex::Letflow.Entities.Views.Clauses` (REQ-598; tests `test/letflow/entities/views/pivot_views_test.exs` and `test/letflow/routers/entity_views_pivot_test.exs`). No screen creates or shows one: `grep -rn "'pivot'" web/src` returns one line, the type union `EntityViewKind` in `web/src/types/api.ts`. |
| 7 | A saved view that shows a chart (a graph) | built (the storage), NOT built (the screen) | The kind `graph` in `lib/letflow/entities/views/clauses.ex::Letflow.Entities.Views.Clauses` (REQ-613; tests `test/letflow/entities/views/graph_views_test.exs` and `test/letflow/routers/entity_views_graph_test.exs`). No screen reads a graph view: the same grep names the type union only. |
| 8 | A saved report: a summary and an optional listing, stored and replayed | built | The kind `report` in `lib/letflow/entities/views/clauses.ex::Letflow.Entities.Views.Clauses`, the writer `lib/letflow/entities/views.ex::Letflow.Entities.Views` (REQ-619; tests `test/letflow/entities/views/report_views_test.exs` and `test/letflow/routers/entity_views_report_test.exs`). A report stores no record value: it is replayed through the ordinary query and aggregate routes (decision 0066 D3). |
| 9 | The report builder on screen: create, edit, run and delete a report | built | `web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage` (the list of the reports of the type, the editor, the run panel, the delete confirmation), the route `web/src/router.tsx::router` (`entities/:entityType/reports`, wrapped in `RequirePermission` with `P.EntitiesQuery`), the client `web/src/api/entityViews.ts::reportViewsApi` (REQ-634; test `web/src/pages/entities/__tests__/ReportBuilderPage.test.tsx`). |
| 10 | Run a report: the summary | built | `web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage` (the run handler) sends one call to `POST /api/v1/entities/query/aggregate` (`web/src/api/entities.ts::entitiesApi`, `aggregateRecords`) with the stored groups and aggregates and the stored filter under the key `filters`, and draws the groups and the aggregate values as a table. |
| 11 | Run a report: the listing of the matching rows | built, limited (only the first page of the rows is shown) | The same run handler sends one call to `POST /api/v1/entities/query` (`web/src/api/entities.ts::entitiesApi`, `queryRecords`) when the report has columns, and draws the rows of that answer. The answer is ONE page: the query route without a `page_size` returns the default page of 50 rows (`lib/letflow/api/pagination.ex::Letflow.Api.Pagination`, `@default_page_size 50`), and the screen has no paging control and no notice of the limit — 50 rows of a larger set look like the whole report. |
| 12 | A menu page that lists the reports of every module | built | `web/src/pages/entities/ReportsIndexPage.tsx::ReportsIndexPage` (the reports grouped by module, each linking to the builder with `?open=<id>`), the menu entry `/reports` in `web/src/components/layout/AppShell.tsx::AppShell` (group `work`, permission `P.EntitiesQuery`), the test `web/src/pages/entities/__tests__/ReportsIndexPage.test.tsx`. |
| 13 | Start the first report of a type from the menu | NOT built | The index page's empty state (`web/src/pages/entities/ReportsIndexPage.tsx::ReportsIndexPage`, the `reports.index.empty` text) carries no create control, and the builder's route carries the record type in the path — so a user who has no report yet has to type `/entities/<type>/reports` by hand. The builder itself has a "New report" control (`web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`), but only once that page is open. |
| 14 | A report the company gets without building one | built for the assets module, NOT built for the stock module | `lib/letflow/modules/assets/reports.ex::Letflow.Modules.Assets.Reports` creates the report "Asset list" over `assets_card` when the module is installed; `grep -rn "Views.create" lib/letflow/modules/` finds that one file only, so no module ships a stock report. The stock balance report has a decision record in the tree (`docs/migration/decisions/0086-saved-stock-balance-report.md`, status `proposed`) and no build. |
| 15 | A report that totals something (a quantity, an amount, an hour) | NOT built | Only fields with `queried: true` are allowlisted (`lib/letflow/entities/query/allowlist.ex::Letflow.Entities.Query.Allowlist`), and `sum` and `avg` take only integer and decimal fields (`lib/letflow/entities/query/compiler.ex::Letflow.Entities.Query.Compiler`, `check_aggregate_field_type/2`). Of the 115 entity definitions of the product, 18 have a queried numeric field, and every one of them is a row's own number (a line number, a version, the year of a timesheet), not a quantity or an amount. The money fields of the asset card (`acquisition_cost`, `accumulated_depreciation`, `book_value` in `priv/modules/assets/entity_definitions/assets_card.json`) carry no `queried` flag, which is why the shipped "Asset list" report sums nothing: `lib/letflow/modules/assets/reports.ex::Letflow.Modules.Assets.Reports` says the summary is "the minimum legal one, a `count` without `group_by`". `docs/assets/government-lists.md` section 6 names the same gap. |
| 16 | The report shows only what the reader may read | built | The report is replayed through the ordinary query and aggregate routes, so the type gate, the field grants and the redaction of the query route apply exactly as for a hand-built request (decision 0066 D3); no view route returns a record value (`lib/letflow/routers/entity_views.ex::Letflow.Routers.EntityViews`, the moduledoc). One defect of this part is in the findings: the listing of the builder draws the redaction marker as text. |
| 17 | The builder in the company's three languages | built | 72 keys of the builder and of the index page in `web/src/i18n/entitiesMessages.ts::entitiesMessages`, the same 72 in en, ru and kk (`entities.reports.*` and `reports.index.*`). |
| 18 | Export or print a report; a scheduled or mailed report; several named sections in one report | NOT built, and outside the outcome audited | REQ-619 and REQ-634 name all three as out of scope and record them as open owner questions; the xlsx of the stock balances is a route of the stock module (`lib/letflow/modules/stock/xlsx_export.ex::Letflow.Modules.Stock.XlsxExport`), not an export of a saved report. The outcome audited here does not ask for them, so this report proposes no slice for them (see the slices section). |

## The true status

**`on_qa`.**

- The mechanism is on the trunk that QA runs and nothing gates it: the five view routes
  (`lib/letflow/routers/entity_views.ex::Letflow.Routers.EntityViews`), the report builder
  (`web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`), the reports page
  (`web/src/pages/entities/ReportsIndexPage.tsx::ReportsIndexPage`) and the menu entry
  (`web/src/components/layout/AppShell.tsx::AppShell`). There is no feature flag, no company switch
  and no adapter in front of them. The QA deployment carries the tip of `main`
  (`.github/workflows/cd.yml`), so a user of a QA tenant that has the assets module installed opens
  "Reports" in the menu, sees the shipped "Asset list" and can run it; a user of a tenant without
  that module sees an empty reports page.
- It is not `accepted`: no owner walk of the report builder is recorded, and no UAT scenario of it
  is played. The scenario specifications exist
  (`test/fixtures/uat/scenarios/tenant-administration/tenant-admin-70-report-builder-screen-create-edit-and-delete.yaml`,
  `test/fixtures/uat/scenarios/tenant-administration/tenant-admin-71-report-builder-screen-run-and-server-errors.yaml`
  and `test/fixtures/uat/scenarios/tenant-administration/tenant-admin-72-report-builder-screen-read-only-access.yaml`),
  but no chain of `test/uat/chains/`
  plays them; the one process scenario of the saved list view
  (`test/uat/processes/BP-DESIGNER-09-saved-list-view.json`) is in no chain either.
- It is not `in production`: Letflow has no production deployment.
- But the outcome is only half delivered. A user can build a report and read a summary and a first
  page of rows; a user cannot reach the record list screen from the menu (part 5), cannot start the
  first report of a type from the menu (part 13), sees only the first page of a listing (part 11),
  and cannot total a quantity or an amount at all (part 15). The pivot and the graph are stored and
  replayed but have no screen (parts 6 and 7). The state the dashboard gives the item (`designed`)
  is out of date in the other direction: the mechanism is built and on QA, and the parts that are
  missing are named below.

## The slices

One slice per part that is NOT built. A slice that needs the owner (a decision only the owner can
make, a new grant, a real key or money) is marked **needs the owner** and is not buildable here.

### S1 — The record list screen is reachable from the menu

**Left over: the record list screen of a record type is reachable from the menu, so that a user can
save a view of their data at all.**

*Acceptance criteria.*

1. A user holding `EntitiesQuery` opens the record list of a type from the menu, without typing a
   URL. The place follows `docs/design-system/navigation-exceptions.md`, which already names the
   route as "Entity lists reached from their module": the menu entry of a module that owns record
   types carries a link to the list browser of that type
   (`lib/letflow/modules/menu.ex::Letflow.Modules.Menu`, the `menu:` key of the module manifests),
   or the main menu gains one entry that lists the types the caller may read
   (`web/src/components/layout/AppShell.tsx::AppShell`) — the slice states which of the two it built
   and why.
2. The link opens the same screen the route opens
   (`web/src/router.tsx::router`, `entities/:entityType`) with the saved-view bar
   (`web/src/components/entities/EntityViewBar.tsx::EntityViewBar`) and the rows of that type.
3. The list of the types a caller may read comes from the server, not from a hard-coded list: the
   caller sees a type it may not read nowhere in the menu.
4. The route stays in `docs/design-system/navigation-exceptions.md` with the entry point named
   there, and the nav parity guard
   (`web/src/components/layout/__tests__/navGuardParity.test.tsx`) stays green.
5. A test: the menu entry of a type with a saved view opens the list browser of that type, and the
   saved view of that type is the one applied.

*What it needs.* Nothing from the owner: the route, the screen and the permission
(`EntitiesQuery`) are already there. No new permission atom, no new grant, no key, no money.

### S2 — The reports page can start a new report

**Left over: a "New report" entry on the reports page, so that the first report of a type can be
started without typing a URL.**

*Acceptance criteria.*

1. The reports page (`web/src/pages/entities/ReportsIndexPage.tsx::ReportsIndexPage`) carries a
   control that starts a report, and its empty state carries the same control. The control is shown
   only to a caller holding `EntitiesViewsManage` (the same rule the builder uses).
2. The control asks for the record type: a chooser of the types the caller may read, or a field the
   caller types the type into. The chooser is fed by the server (the active definitions the caller
   may read), not by a hard-coded list.
3. The control opens the builder of that type (`web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`,
   the route `entities/:entityType/reports` of `web/src/router.tsx::router`) in its "new" state, so
   that the user lands on a filled editor.
4. The texts of the control and of the chooser are in en, ru and kk
   (`web/src/i18n/entitiesMessages.ts::entitiesMessages`), the Kazakh read word by word against the
   English.
5. A test: the control opens the builder of the chosen type; a caller without `EntitiesViewsManage`
   sees neither the control nor the empty-state control.

*What it needs.* Nothing from the owner: the builder, the route and the permission are already
declared. No new permission atom, no new grant, no key, no money.

### S3 — The stock balance report — **needs the owner**

**Left over: a saved report of the stock balances by location and item — needs the owner (the
decision record must be accepted first).**

*Acceptance criteria.*

1. The decision record `docs/migration/decisions/0086-saved-stock-balance-report.md` is accepted
   (its status is `proposed` today) and its open question 1 ("who may save a report: the D6 choice
   of `StockReconcile` (administrators only) or also the storekeeper?") is answered.
2. The server part of the record's "Later work" is built: the tenant table and its migration, the
   list, create, rename and delete routes under the stock module with the D6 permissions, the
   audit, the route-scope pins and the tests T1 to T5 of the record.
3. The web part of the record's "Later work" is built: a "saved reports" selector on the balances
   screen, the save, rename and delete dialog for administrators, and the screen state matrix
   (test T6 of the record).
4. The stored keys stay the closed list of the record's D3 (the balance filter keys and the report
   name); a key outside it is refused at write time with the named 422 reason code.
5. The replay is an ordinary call of `GET /api/v1/modules/stock/balances` under the caller's own
   authorization; no saved-report route returns a balance row.

*What it needs.* The owner: the record is a proposal, and its own "Later work" says the build
requirements are registered after the record is accepted. Its open question 3 (the price and the
value of a balance) is a money rule and stays outside this slice, exactly as the record says. No new
permission atom and no new grant are needed (the record's D6 reuses the existing atoms). **This
slice is not buildable by the team until the record is accepted.**

### S4 — A report can total a quantity or an amount

**Left over: a report can total a quantity or an amount — the entity definitions carry the
`queried` flags that the aggregate route needs.**

*Acceptance criteria.*

1. The entity definitions of the business quantities and amounts carry `queried: true` on the fields
   a company reports on. The slice names the fields it changes, one row per definition (the stock
   receipt line `quantity`, `unit_price` and `line_value`; the asset card `acquisition_cost`,
   `accumulated_depreciation` and `book_value`; the reading of a meter, and the rest the slice
   names) and says for each why the field may be filtered, grouped and summed.
2. The change is a definition change with the module version bump it needs
   (`priv/modules/assets/pack.json`, the top-level `version` key), so that the tenants that
   installed the module earlier get the new definition on the next rollout.
3. A report over the changed type can sum the changed field: a test that stores a report with a
   `sum` of that field and replays it through `POST /api/v1/entities/query/aggregate` gets the
   total.
4. A field that stays `queried: false` is still refused by the server with the same 422 code as
   today (`field_not_allowed`), so the slice narrows nothing that a grant depends on.
5. The shipped reports of the modules follow the change: the summary of the "Asset list"
   (`lib/letflow/modules/assets/reports.ex::Letflow.Modules.Assets.Reports`) gains the sums of
   section 3 of `docs/assets/government-lists.md` once the flags are there, and the slice says
   which sums and which groups it adds.

*What it needs.* Nothing from the owner for the flags themselves: the fields exist, and no money
rule is decided here (a sum of a stored amount is not a price of a balance). The money rule of
`docs/assets/government-lists.md` section 7 (the price of a balance built from several receipts)
belongs to the owner and stays outside this slice. No new permission atom, no new grant, no key, no
money.

### S5 — The builder offers only the fields a report can use

**Left over: the report builder offers only the fields a report can use, so that a field the
server refuses is not offered in the first place.**

*Acceptance criteria.*

1. The field choices of the editor (the filter builder, the group field and the aggregate field)
   come from the fields the server accepts for that type, and not from the whole definition. The
   screen reads the accepted set from the server (the same source the list browser and the filter
   builder of the platform use); where no such read exists today, the slice adds one or names the
   rule it uses.
2. A field that is not accepted is not offered in the list of choices, and a report that names it
   anyway is refused by the server with the same 422 code as today
   (`field_not_allowed`, `lib/letflow/entities/query/compiler.ex::Letflow.Entities.Query.Compiler`).
3. The `sum` and `avg` choices are offered only for the fields whose type they take
   (`check_aggregate_field_type/2` of the same module), and `count` stays available for every field.
4. The texts of the changed controls are in en, ru and kk
   (`web/src/i18n/entitiesMessages.ts::entitiesMessages`), the Kazakh read word by word against the
   English.
5. A test: the editor offers the accepted fields and not the others; a report that names a field
   the editor did not offer is refused by the server with the named code and the screen shows the
   server's reason text.

*What it needs.* Nothing from the owner: the rule of the server is already written and already
enforced. No new permission atom, no new grant, no key, no money.

### S6 — The listing of a report shows every matching row

**Left over: the listing of a report shows every matching row, or says how many rows it does not
show.**

*Acceptance criteria.*

1. The listing of the run panel of `web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`
   pages through the rows of the query answer the way the record list browser does (the cursor and
   the page size of `POST /api/v1/entities/query`, `lib/letflow/api/pagination.ex::Letflow.Api.Pagination`),
   or states in plain words how many rows of the answer the table does not show.
2. The page size the report's own listing uses is the one the report asks for, and a stored report
   keeps no page size of its own (the requirement that delivered the builder stores none).
3. The aggregate part is not silently cut: the summary shows every group of the answer, or names the
   number of the groups it does not show.
4. The screen keeps its own states (loading, empty, error with a retry) and the notice of a limit
   is in en, ru and kk.
5. A test: a report over more rows than one page shows the second page when the user asks for it,
   and the screen says how many rows the whole answer holds.

*What it needs.* Nothing from the owner: the cursor and the page size of the query route are
already there, and the report stores no limit of its own. No new permission atom, no new grant, no
key, no money.

### S7 — The saved-view bar of the record list shows only list views

**Left over: the saved-view bar of the record list screen shows only list views — a saved report
does not appear in it as if it were one.**

*Acceptance criteria.*

1. The list of the saved views of `web/src/pages/entities/EntityListBrowserPage.tsx::EntityListBrowserPage`
   holds the views of the kind `list` only. The list route returns every kind of the type
   (`lib/letflow/entities/views.ex::Letflow.Entities.Views`, `list/3`), so the screen filters by
   kind the way `web/src/api/entityViews.ts::reportViewsApi` already filters the reports.
2. A report of the type does not appear in the selector of the record list, and applying the bar
   never drops the summary of a report.
3. The other kinds keep their own place: a pivot and a graph are not shown as list views either.
4. A test: the type holds a list view and a report; the bar lists the list view only.

*What it needs.* Nothing from the owner: the filter is a change of the screen that reads the
answer the server already sends. No new permission atom, no new grant, no key, no money.

### S8 — A field the reader may not see is an empty cell in the listing of a report

**Left over: a field the reader may not see is an empty cell in the listing of a report — the
builder draws the redaction marker as text.**

*Acceptance criteria.*

1. The listing of the run panel of `web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`
   renders a redacted field as an empty cell, the way the record list browser renders it
   (`web/src/lib/entities/fieldRedaction.ts::isRedacted`, the marker
   `web/src/lib/entities/fieldRedaction.ts::FIELD_REDACTED` that
   `lib/letflow/entities/query/field_grants.ex::Letflow.Entities.Query.FieldGrants` puts in
   `field_values`).
2. The marker never reaches the screen: no cell of the report shows the text of the marker.
3. The rule is one rule for every table of the screen (the summary and the listing).
4. A test: a field the caller has no grant on is an empty cell of the listing, and the marker text
   is nowhere in the rendered screen.

*What it needs.* Nothing from the owner: the marker and the rule are already written in the record
list browser. No new permission atom, no new grant, no key, no money.

### S9 — A saved pivot is shown on screen

**Left over: a saved pivot is shown on screen — the storage and the replay are there, the screen is
not.**

*Acceptance criteria.*

1. A screen (in the same place of the menu as the report builder) lists the pivots of one record
   type and shows one of them as a table of groups and aggregate values, replayed through
   `POST /api/v1/entities/query/aggregate` with the stored filter, groups and aggregates.
2. The screen creates, edits and deletes a pivot through the same view routes
   (`lib/letflow/routers/entity_views.ex::Letflow.Routers.EntityViews`), with the same permission
   rule as the reports (`EntitiesViewsManage` to write, `EntitiesQuery` to read).
3. The screen refuses what the server refuses: a pivot names exactly one record type, needs a
   non-empty aggregates list, and its fields are the allowlisted ones
   (`lib/letflow/entities/views/clauses.ex::Letflow.Entities.Views.Clauses`).
4. The texts are in en, ru and kk, and the screen has its own states (loading, empty, error with a
   retry, no permission).
5. A test: a pivot stored by the test is shown as the groups and the totals the aggregate route
   answers.

*What it needs.* Nothing from the owner: the storage, the validation and the replay are built
(REQ-598). No new permission atom, no new grant, no key, no money.

### S10 — A saved graph is shown on screen

**Left over: a saved graph is shown on screen — the storage and the replay are there, the chart is
not.**

*Acceptance criteria.*

1. A screen lists the graphs of one record type and draws one of them as a chart of the stored
   groups and aggregate values, replayed through `POST /api/v1/entities/query/aggregate`, with the
   chart type the stored view names (`chart_type`).
2. The screen creates, edits and deletes a graph through the same view routes
   (`lib/letflow/routers/entity_views.ex::Letflow.Routers.EntityViews`), with the same permission
   rule as the reports.
3. A graph names exactly one group and at most three aggregates, as the server demands
   (`lib/letflow/entities/views/clauses.ex::Letflow.Entities.Views.Clauses`); the screen refuses what
   the server refuses.
4. The chart uses the components and the tokens of the design system; the texts of the screen are
   in en, ru and kk.
5. A test: a graph stored by the test is drawn from the answer of the aggregate route.

*What it needs.* Nothing from the owner: the storage, the validation and the replay are built
(REQ-613). No new permission atom, no new grant, no key, no money.

## What this report does not claim

- It reads the code of the trunk, not a running QA instance: whether the QA deployment runs this
  trunk is the operator's fact, not one this page can see.
- It claims nothing about the parts of the outcome the platform has not built yet: no feature is
  proposed here that the outcome does not ask for. The export of a report, a scheduled report and
  several named sections in one report are named in the table because they are recorded as open
  owner questions of the requirement that delivered the item, and they get no slice.
- The money rules of the government lists (the price of a balance built from several receipts, the
  currency of the money columns) stay with the owner
  (`docs/assets/government-lists.md` section 7); this report does not settle them.
- No status was changed and no code was changed: the state of the item lives in the team's item
  board and in the portfolio's `ROADMAP.md`, both outside this repository, so the report only states
  what the code supports.
