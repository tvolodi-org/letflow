# Consistency scan, 15 Dec 2026 — the 'nv' items, verified

Owner, 15 Dec 2026: one way to do a thing across all modules. The owner picked these 'nv' items
out of the consistency scan; this page verifies each of them by reading the body of the code.

**Read-only.** No code, no test and no behaviour changed by this task; the page is the whole
deliverable. Every pointer below was read at the revision named in the header, and every claim in
the table is a fact that page holds.

- Read at: `origin/main` 6529b731d — "feat(core): module independence, follow-up 1 of 4: the route
  rows of the stock and exam modules leave lib/letflow/api/route_scope.ex and live in their
  access.json routes (#5800)". The trunk's tip at the moment of writing.
- Date: 2026-12-18. Task: T-4692 (re-created from T-4575).

## How to read the tables

- **verified fact** — what the code says, with the file and the line it was read at. A pointer
  names a line; the name of the module or the function is written in plain text next to it, so
  that every pointer stands on its own.
- **the platform way** — the mechanism the platform already has for the same job.
- **smallest fix** — the least change that moves the item onto the platform way, or the fact that
  no change is owed. Two kinds of fix are named: **pass the prop** (the shared component has the
  capability and the page only has to switch it on) and **needs a feature** (the shared component
  has no such capability yet).
- **size (lines)** — the size of that change in lines of the product, with what moves counted.

No recommendation beyond these columns: what to queue is the owner's call.

## What the platform already has for this

Every path below was opened at the revision in the header.

**1. Print of an official form.** The platform engine is Letflow.Documents.FormPrint: the layout
is a data file under `priv/print_forms/<form>.json`, the wording comes from the catalog
`priv/print_forms/messages.json`, and the tenant's own company template comes through
Letflow.Documents.OfficialFormTemplates (`lib/letflow/documents/form_print.ex`,
`lib/letflow/documents/official_form_templates.ex`).

- stock — the Z forms and Inv-10 / Inv-18 print through that engine (`lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/counts/:id/print/:kind`). **Reused.**
- assets — the DA forms and Inv-8 print through that engine (`lib/letflow/modules/assets/router.ex::POST /api/v1/modules/assets/counts/:id/result/sign`). **Reused.**
- hr — the HR forms print through that engine (`lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/employees/print-empty`). **Reused.**

**2. Print of a module's own paper (not an official form).** The code-built layout path,
Letflow.Documents.PrintLayout (`lib/letflow/documents/print_layout.ex`): the blocks are page,
text, field, table and spacer only, so this path cannot draw an image, a stamp or a QR code.

- stock — the count paperwork: the order, the sheet and the differences sheet
  (`lib/letflow/modules/stock/count_print.ex`). **Reused.**
- assets — the count sheet (`lib/letflow/modules/assets/count_sheet_print.ex`) and the document
  print (`lib/letflow/modules/assets/form_act.ex` with the shipped layouts
  `priv/print_forms/asset_act_*.json`). **Reused.**
- exam — the certificate: its own renderer, not either engine. **Deviates because the certificate
  carries a QR code and a readable verification URL, and neither print engine has a block that
  draws an image** (`lib/letflow/documents/print_layout.ex`).

**3. Approval.** One route per installed module: the admin context Letflow.Approval.Routes
(`lib/letflow/approval/routes.ex`) over the route row (`lib/letflow/approval/route.ex`), the
run time Letflow.Approval.Stage (`lib/letflow/approval/stage.ex`), the decision row
(`lib/letflow/approval/decision.ex`), the admin screen
(`web/src/pages/admin/approval-routes/ApprovalRoutesPage.tsx`). The four-eyes switch and the
self-approval switch are a different thing: Letflow.ApprovalRules
(`lib/letflow/approval_rules.ex`), with its own admin screen
(`web/src/pages/admin/approval-rules/ApprovalRulesPage.tsx`).

- assets — the approval is a human task of the module's own process definition, and the four-eyes
  switch is already the platform one (`priv/modules/assets/pack.json::assets_acquire/decide`,
  `lib/letflow/approval_rules.ex`). **Reused for the switch; Deviates for the route because no
  node of the module carries the approval_route attribute, so the module has no route row and the
  tenant cannot name who approves.**
- stock — the same shape (`priv/modules/stock/pack.json::stock_opening/approve`). **Deviates for the route, for the
  same reason.**
- procurement — a decision table of the module's own (`lib/letflow/modules/procurement/decision.ex`).
  **Deviates because the decision row and the state machine are the module's own; the module says
  so itself (`lib/letflow/modules/procurement/decisions.ex`).**
- mes_core — the approval is a status field of a record row (`lib/letflow/modules/mes_core/recipes.ex`).
  **Deviates because the module has no route and no permission yet
  (`lib/letflow/modules/mes_core/mes_core.ex`).**

**4. Numbering.** Two engines, both of them platform ones.

- document numbers: the type row Letflow.Documents.DocumentType
  (`lib/letflow/documents/document_type.ex`) and the counter Letflow.Documents.DocumentSequence
  (`lib/letflow/documents/document_sequence.ex`), allocated by the Documents context
  (`lib/letflow/documents.ex`). stock **Reused**
  (`lib/letflow/modules/stock/stock.ex`); assets **Reused**
  (`lib/letflow/modules/assets/assets.ex`).
- register numbers: Letflow.NumberSequences (`lib/letflow/number_sequences.ex`), used by hr
  (`lib/letflow/modules/hr/hr.ex`) and by the generic entity records
  (`lib/letflow/entities/records.ex`). **Reused.**

**5. Lists.** One shell for every list-and-record screen: ListDetail
(`web/src/components/ui/listDetail/ListDetail.tsx`), the table pane DataTable
(`web/src/components/ui/DataTable.tsx`) and the list pane that already has search, sortable
headers, chips and a pager, RegistryList (`web/src/components/ui/registry/RegistryList.tsx`).

- catalog items — the screen that uses that pane (`web/src/modules/catalog_items/items/ItemsPage.tsx`). **Reused.**
- the six admin and scheduled-job screens of section 4 — the shared shell and the shared table, but
  neither the tools slot (`web/src/components/ui/listDetail/ListDetail.tsx`) nor a sortable column
  (`web/src/components/ui/DataTable.tsx`); the approval routes screen is the one the row quotes
  (`web/src/pages/admin/approval-routes/ApprovalRoutesPage.tsx`). **Deviates because the screens
  pass neither the tools slot nor a sortable column** — measured: `tools=` and `sortable` appear in
  none of the six files.
- the other six rows of section 4 — each one deviates in the way its own row states: the assets and
  stock document lists build their own list pane and their own filters
  (`web/src/modules/assets/documents/DocumentList.tsx`), the org legal-entities screen is a tree
  whose tools slot carries the show-retired switch (`web/src/modules/org/OrgScreen.tsx`), the
  maintenance plan is a plain table (`web/src/modules/maintenance/MaintenancePlanPage.tsx`), the
  dead-letter queue has its own search and two filters (`web/src/pages/dlq/DlqPage.tsx`) and two
  sortable columns (`web/src/pages/dlq/DlqPage.tsx`), and the assets settings screen holds no
  list at all (`web/src/modules/assets/settings/AssetsSettingsPage.tsx`). **Deviates because each
  of these screens builds its own shell, its own controls or its own table instead of the shared
  ones.**

## 1. Print: the count sheets and the certificate

| item | verified fact (path:line) | the platform way | smallest fix | size (lines) |
|---|---|---|---|---|
| stock count paperwork, kinds sheet and differences | the module says of itself "Not an official form: the titles and labels in Russian and Kazakh are a machine draft for the native check (UAT)" (`lib/letflow/modules/stock/count_print.ex`); its layout is built in code and rendered by the platform layout renderer (`lib/letflow/modules/stock/count_print.ex`). The official forms of the same two documents already exist and already print through the platform engine: Inv-18 for the differences sheet and Inv-10 for the sheet (`lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/counts/:id/print/:kind`, `lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/counts/:id/print/:kind`, `lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/counts/:id/print/:kind`), with the data of the official Inv-10 (`lib/letflow/modules/stock/form_count_inv10.ex`) and of the official Inv-18 (`lib/letflow/modules/stock/form_count_inv18.ex`) | the official form of the same document through the platform print engine; the order kind has no official form and keeps the code-built print | the plain print of the two kinds answers the official form instead of a second layout. Note the trade-off the code states: the plain print is the only count print with English, the official forms are ru and kk only (`lib/letflow/documents/form_print.ex`) — so the fix drops the English variant of the two kinds unless the official form gains English | about 10 lines changed in the router; about 250 lines go with it (the two kinds of the print module and their tests) |
| stock count paperwork, kind order | the same module, the same "Not an official form" line (`lib/letflow/modules/stock/count_print.ex`); no official form of the count order exists in the form list (`lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/counts/:id/print/:kind`) | the code-built layout path, which is the platform path for a module's own paper | none: the order has no official form to move to | 0 |
| assets count sheet | the module says of itself "Not an official form: the Russian and Kazakh wording is a machine draft for the native check (UAT)" (`lib/letflow/modules/assets/count_sheet_print.ex`) and names the official form eight lines above it (`lib/letflow/modules/assets/count_sheet_print.ex` — "The official form is `FormCountInv8`."); the official form exists and prints through the platform engine (`lib/letflow/modules/assets/router.ex::POST /api/v1/modules/assets/counts/:id/result/sign`), with its data at (`lib/letflow/modules/assets/form_count_inv8.ex`) | the official Inv-8 of the same sheet through the platform print engine | the plain print of the sheet answers the official form. The same trade-off holds: the plain print is the only count print of the assets module with English (`lib/letflow/modules/assets/count_sheet_print.ex`) | about 10 lines changed in the router; about 370 lines go with it (the print module and its test) |
| exam certificate | the module renders the certificate on its own: its own render function (`lib/letflow/modules/exam/certificate_document.ex`), its own PDF bytes (`lib/letflow/modules/exam/certificate_document.ex`) and its own QR matrix (`lib/letflow/modules/exam/certificate_document.ex`, the alias at `lib/letflow/modules/exam/certificate_document.ex`), with the two dependencies the decision record chose (`lib/letflow/modules/exam/certificate_document.ex`); the router's handler serves the bytes it returns (`lib/letflow/modules/exam/router.ex::POST /api/v1/modules/exam/grading-queue/:session_id/:question_id/grade`, `lib/letflow/modules/exam/router.ex::POST /api/v1/modules/exam/grading-queue/:session_id/:question_id/grade`), on the route row of the module's own table (`lib/letflow/modules/exam/router.ex`) | none: neither print engine can draw a QR code — the code-built path has the blocks page, text, field, table and spacer (`lib/letflow/documents/print_layout.ex`), and the official-form path is a layout file plus a catalog (`lib/letflow/documents/form_print.ex`) | none owed: the deviation is stated and the reason is a limit of the platform, not a choice of the module. If the platform ever needs a QR code, the block belongs in the platform layout renderer once, not in a second renderer per module | 0 |

## 2. Approval: the module-owned tables

| item | verified fact (path:line) | the platform way | smallest fix | size (lines) |
|---|---|---|---|---|
| procurement purchase-request decisions | the module's own read of its own decision rows (`lib/letflow/modules/procurement/decisions.ex`) over its own table (`lib/letflow/modules/procurement/decision.ex`); the module states that it holds no approval route, threshold, assignee or delegation logic of its own and that a process definition decides who is asked (`lib/letflow/modules/procurement/decisions.ex`) | the platform decision row written by the run time of the route (`lib/letflow/approval/decision.ex`, `lib/letflow/approval/stage.ex`), over the route of the module (`lib/letflow/approval/routes.ex`); the route itself is a tenant setting, not code (`lib/letflow/routers/approval_routes.ex`) | the decide task of the purchase-request definition carries the approval_route attribute, so the platform writes and reads the decision; the module's write path and read path move to the platform rows | about 150 lines changed in the module; about 871 lines go with it (the module's decision module, 447 lines, its table 24, its migration 51 and its test 349) |
| mes_core recipe approval | the approval is a status field of the version row, written by the module's own approve function (`lib/letflow/modules/mes_core/recipes.ex`), which also supersedes the previous approved version (`lib/letflow/modules/mes_core/recipes.ex`); the module has no route and no permission yet, and says that the first caller that exposes the writers brings its own (`lib/letflow/modules/mes_core/mes_core.ex`) | the platform route and the platform decision row, as above | none owed now: there is no route to move to and no caller. The status field leaves the version row when the first route lands and the approval moves with it | 0 now; about 80 lines when the first route of the module lands |
| assets document posting approval | the approval is a human task of the module's own process definition, kept apart from the request by the four-eyes switch (`lib/letflow/modules/assets/documents/posting.ex`); the post, submit and approve nodes are named by the module (`lib/letflow/modules/assets/documents/posting.ex`); a withdrawn request has no completed approval (`lib/letflow/modules/assets/documents/withdraw.ex`); the decide node of the acquisition and the approve node of the opening carry the four-eyes switch in the module's pack (the two pointers are under this table) | the four-eyes switch is already the platform one (`lib/letflow/approval_rules.ex`); the route is not — the run time of the platform route looks for the approval_route attribute on a human task (`lib/letflow/approval/stage.ex`) and no node of the module carries it | the decide and approve nodes carry the approval_route attribute; the route itself is a tenant setting (`lib/letflow/routers/approval_routes.ex`). The module keeps its process and its four-eyes switch | about 4 lines in the module pack (two attributes, the pack version, the manifest pin) |
| the platform approval screens | the route is administered by one route per module (`lib/letflow/approval/routes.ex`), the four-eyes switch by one row per definition and node (`lib/letflow/approval_rules.ex`); both are reachable by a tenant administrator (`lib/letflow/routers/approval_routes.ex`) | — | none: this row is the reference the three rows above are measured against | 0 |

The two nodes of the assets module that carry the four-eyes switch are in the module's pack: the
decide node of the acquisition (`priv/modules/assets/pack.json::assets_acquire/decide`) and the approve node of the
opening (`priv/modules/assets/pack.json::assets_opening/approve`). The stock module has the same shape: the approve
node of the opening (`priv/modules/stock/pack.json::stock_opening/approve`) and the approve node of the quick count
(`priv/modules/stock/pack.json::stock_quick_count/approve`).

## 3. Numbering: the assets documents

| item | verified fact (path:line) | the platform way | smallest fix | size (lines) |
|---|---|---|---|---|
| assets document numbering | the assets module registers document types of its own with the owner module assets (`lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/assets.ex`); the type row is the platform row (`lib/letflow/documents/document_type.ex`), the counter is the platform counter (`lib/letflow/documents/document_sequence.ex`), and the number is allocated by the Documents context (`lib/letflow/documents.ex`) | the document numbering of the platform, exactly as stock uses it | none owed: assets already uses the platform way. The other engine (`lib/letflow/number_sequences.ex`) is for register numbers (hr, `lib/letflow/modules/hr/hr.ex`) and for the generic entity records (`lib/letflow/entities/records.ex`), not for documents; the assets and stock modules name it nowhere | 0 |
| assets document types against the stock ones | the stock module registers its own types the same way, and the two modules share the same type row and the same counter (`lib/letflow/documents/document_type.ex`, `lib/letflow/documents/document_sequence.ex`) | one type row, one counter, one allocator for every module | none owed | 0 |

## 4. Lists: search, filter, sort and the empty state

What the shared components give for free, read at the revision in the header:

- **DataTable** (`web/src/components/ui/DataTable.tsx`) gives sort, the loading skeleton, the
  load error with a retry, the selected row, the density and the empty state
  (`web/src/components/ui/DataTable.tsx`). It has **no** search and **no** filter prop, and no
  pagination of its own. The sort is a prop of a column (`web/src/components/ui/DataTable.tsx`).
- **ListDetail** (`web/src/components/ui/listDetail/ListDetail.tsx`) is the shell: the divider,
  the remembered width, the back button under 900 px, the escape, the header slot, the tools slot
  (`web/src/components/ui/listDetail/ListDetail.tsx`), the footer slot and the empty state of
  the detail pane. It renders no search and no sort of its own: whatever a screen wants in the
  tools slot, the screen builds.
- **RegistryList** (`web/src/components/ui/registry/RegistryList.tsx`) is the list pane that
  already has the search box, the sortable headers, the filter chips, the show-retired switch and
  the pager. The catalog items screen is the one screen that uses it
  (`web/src/modules/catalog_items/items/ItemsPage.tsx`).
- **FilterBar** (`web/src/components/ui/FilterBar.tsx`) is a layout only: it holds no filter
  values, so a search box put into a tools slot is page code or a new shared piece.

The scan named the screens; the rows below name the screen and the file that carries it, so the
two can be matched: the assets and the stock **DocumentsWorkspace** screens render their own list
pane (`web/src/modules/assets/documents/DocumentsWorkspace.tsx`,
`web/src/modules/stock/documents/DocumentsWorkspace.tsx`), the org **LegalEntitiesPage** screen
renders the org shell (`web/src/modules/org/LegalEntitiesPage.tsx`), and the dead-letter queue
screen (**DlqItemsPage**) is a five-line wrapper that renders the queue page
(`web/src/pages/dlq/DlqItemsPage.tsx`). The admin screens, the maintenance plan screen and the
assets settings screen are named by their own file.

| item | verified fact (path:line) | the platform way | smallest fix | size (lines) |
|---|---|---|---|---|
| assets documents list (the DocumentsWorkspace screen) | the workspace renders the module's own list pane (`web/src/modules/assets/documents/DocumentsWorkspace.tsx`); the list pane is a section with a list of items, not the shared table (`web/src/modules/assets/documents/DocumentList.tsx`); the three dropdown filters are the module's own (`web/src/modules/assets/documents/DocumentList.tsx`); the empty state is hand-written markup, not the shared component (`web/src/modules/assets/documents/DocumentList.tsx`); the more control is the module's own button (`web/src/modules/assets/documents/DocumentList.tsx`) | the shared table and the shared list pane, as the catalog items screen does (`web/src/modules/catalog_items/items/ItemsPage.tsx`) | **needs a feature** for search and for sort: there is no search prop on the shared table and the list is not a table at all. The empty state needs no work, only the shared component instead of the hand-written markup | about 120 lines per module |
| stock documents list (the DocumentsWorkspace screen) | the workspace renders the module's own list pane (`web/src/modules/stock/documents/DocumentsWorkspace.tsx`); the same shape as the assets one: a section with a list of items, not the shared table (`web/src/modules/stock/documents/DocumentList.tsx`) | the same as the assets documents list | **needs a feature**, as the assets documents list | about 120 lines per module |
| org legal entities (the LegalEntitiesPage screen) | the screen renders the org shell (`web/src/modules/org/LegalEntitiesPage.tsx`); the shell is a tree, not a table: the shell with the tree kind (`web/src/modules/org/OrgScreen.tsx`), the tools slot carries the search field, the show-retired switch and the count (`web/src/modules/org/OrgScreen.tsx`), the detail pane shows the shared empty state (`web/src/modules/org/OrgScreen.tsx`) | the tools slot of the shell is where the search went (`web/src/components/ui/listDetail/ListDetail.tsx`); the search filters the nodes the page has already loaded, so the tree view still has no search prop and needs none | **done** (T-5119): the search of a tree is the org shell's own field in the tools slot, filtering the loaded nodes by name and code (`web/src/modules/org/orgModel.ts::filterNodes`); the ancestors of a match stay and are open. The empty state needs no work | delivered (T-5119): about 205 lines of the org code and 240 of the tests |
| maintenance plan (the MaintenancePlanPage screen) | the list is a plain table, not the shared one (`web/src/modules/maintenance/MaintenancePlanPage.tsx`); the empty case shows only the block for a plan with no class (`web/src/modules/maintenance/MaintenancePlanPage.tsx`); a plan with no entries renders the header of the table and no row (`web/src/modules/maintenance/MaintenancePlanPage.tsx`) | the shared table, which carries the sortable column (`web/src/components/ui/DataTable.tsx`) and the empty state (`web/src/components/ui/DataTable.tsx`) | the plain table becomes the shared table and the sort is a prop of the date column; a search is not owed on a plan of dated work | about 60 lines |
| admin approval routes (the ApprovalRoutesPage screen) | the shell and the shared table, but no tools slot and no sortable column (`web/src/pages/admin/approval-routes/ApprovalRoutesPage.tsx`) | the shared table (`web/src/components/ui/DataTable.tsx`) and the shared list pane (`web/src/components/ui/registry/RegistryList.tsx`) | **pass the prop** for the sort (one row per installed module). The search needs a feature: the shared table has no search prop | about 5 lines for the sort; about 40 for the search |
| admin approval rules (the ApprovalRulesPage screen) | the shell and the shared table, but no tools slot and no sortable column (`web/src/pages/admin/approval-rules/ApprovalRulesPage.tsx`) | the same as the admin approval routes | **pass the prop** for the sort. The search needs a feature | about 5 lines for the sort; about 40 for the search |
| admin number sequences (the NumberSequencesPage screen) | the shared table alone, with no shell and no tools slot (`web/src/pages/admin/number-sequences/NumberSequencesPage.tsx`) | the same as the admin approval routes | **pass the prop** for the sort. The search needs a feature | about 5 lines for the sort; about 40 for the search |
| admin official forms (the OfficialFormTemplatesPage screen) | the shell and the shared table, but no tools slot and no sortable column (`web/src/pages/admin/official-forms/OfficialFormTemplatesPage.tsx`) | the same as the admin approval routes | **pass the prop** for the sort. The search needs a feature | about 5 lines for the sort; about 40 for the search |
| admin time codes (the TimeCodesPage screen) | the shared table alone, with no shell and no tools slot (`web/src/pages/admin/time-codes/TimeCodesPage.tsx`) | the same as the admin approval routes | **pass the prop** for the sort. The search needs a feature | about 5 lines for the sort; about 40 for the search |
| scheduled jobs (the ScheduledJobsPage screen) | the shell and the shared table, but no tools slot and no sortable column (`web/src/pages/scheduledJobs/ScheduledJobsPage.tsx`) | the same as the admin approval routes | **pass the prop** for the sort. The search needs a feature | about 5 lines for the sort; about 40 for the search |
| dead-letter queue (the DlqItemsPage screen) | the wrapper renders the queue page (`web/src/pages/dlq/DlqItemsPage.tsx`); the search input and the two filters are hand-written controls of the page (`web/src/pages/dlq/DlqPage.tsx`, the filter bar at `web/src/pages/dlq/DlqPage.tsx`, the two selects at `web/src/pages/dlq/DlqPage.tsx` and `web/src/pages/dlq/DlqPage.tsx`); the sort is already there on two columns (`web/src/pages/dlq/DlqPage.tsx`); the empty state is the shared one (`web/src/pages/dlq/DlqPage.tsx`) | the shared list pane with its search, its chips and its pager (`web/src/components/ui/registry/RegistryList.tsx`) | the hand-written search moves into the shared piece: **needs a feature** for a shared search box. The sort and the empty state need no work | about 80 lines |
| assets settings (the AssetsSettingsPage screen) | the screen is a settings form, not a list: the sections of the form (`web/src/modules/assets/settings/AssetsSettingsPage.tsx`) | — | none owed: there is no list on this screen, so no search, no filter, no sort and no empty state are owed | 0 |

## What this page does not settle

- The sizes are the size of the change as it stands, counted in lines of the product: the code that
  moves, the code that goes with it and the tests that follow. They are estimates for the moves
  the owner has not yet ordered.
- The English variants of the count prints and the official forms are one open trade-off
  (section 1): the official forms are ru and kk only, the plain prints are ru, kk and en.
- The search of the lists is one open question, not one per screen: a search prop on the shared
  table or the shared list pane would settle the six admin and scheduled-job screens and the two
  document lists at once.

## Follow-up

None of the fixes above is in this task: it is a read-only verification. The follow-up work is
named in the tables above and nothing else.
