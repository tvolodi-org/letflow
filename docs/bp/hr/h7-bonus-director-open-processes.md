# HR slice 12 design: H7, the bonus order on the card, the director's read-only view, "my open processes"

Task T-4383, written 10 Dec 2026 by the business analyst (owner D-276: the HR build starts now, no questions to the owner; where a
source cannot be read the BA decides and marks it UNVERIFIED, and the PM is told afterwards). **Design only: no code, no tenant, no
module installed, nothing run on QA.** Place in the order of work: `hr-audit-2026-12.md` section 2, row 12 (H7, size S). Rules:
`processes.md` 2.0, 2.5 and 2.7; `controls.md` sections 3 to 5; `entities.md` 1.5; `uat-outlines.md` U-9, U-11 and U-13. Code read
on origin/main of 10 Dec 2026 (commit `d9a3ff8bc`); every `file:line` below was opened.

**Rework of 11 Dec 2026, after the merge of the H2 design (T-4378, [h2-order-engine.md](h2-order-engine.md)).** The H2 design took
the bonus order KIND into H2 (its section 9, decision 3: "H7 keeps the card's 'Documents' tab, the director's view and 'my open
processes'"): the kind `bonus`, its fields, its bound of 1 to 200 employees, its validation, its KZ print template
`hr_order_bonus`, its register screen and its browser scenario are H2's (rows BP-HR-21 and BP-HR-25, tasks B1, B5, W1). This page
follows that decision: it no longer designs the kind, it designs how the bonus order (and every other HR document) is REACHED from
the employee card. The process rows follow the H2 page's convention too: the map has no `hr` area yet, so the rows stay on this
page with ids BP-HR-71 to BP-HR-79 (slice Hn uses BP-HR-n1 to BP-HR-n9) and move into `docs/bp/hr.json` with H1's build task B1.
The first version of this page put three rows into `docs/bp/platform.json` (BP-PLATFORM-51 to 53); those ids were taken on the
trunk by the codes-table design (T-4376), and the rows are removed from the platform map.

**Scope change of the owner applied (D-277, 10 Dec 2026).** No masking, no encryption at rest, no reveal action, no read log of
personal fields, no field-level restriction work in this slice: they are POSTPONED by the owner (`controls.md` section 5, last
paragraph). The director's view is narrowed by the ordinary permission model only: the director's routes answer the fields a printed
order carries and nothing else.

**Personal data.** The owner's example documents were not reopened for this page; the field list of the bonus order is H2's (it
follows `entities.md` 1.5, which mined the examples by kind, nothing copied). All names and amounts in this page are invented.

## 1. What the slice delivers (the rules, already decided in the specification)

| Part | Rule and source | Who |
|---|---|---|
| A. Bonus order from the card | the bonus order is an "unlinked" document: no process, created from the employee card (`processes.md` 2.5); a bonus order shows on the card of EVERY employee it lists. The kind itself is H2's (`h2-order-engine.md` 4.3, row `bonus`) | Chief HR Officer |
| B. Documents tab | the employee card has a tab "Documents" listing every document of that employee, process and unlinked, and a button "New document" that offers the unlinked kinds (`processes.md` 2.5; A-24) | Chief HR Officer |
| C. Director's view | a read-only list of the orders in the states approved and printed, not closed ("waiting for signature"), with kind, employee, number, date; open for reading and print; never change, approve, close, or see personal sheet fields (`processes.md` 2.7; `controls.md` section 4, row "Director (HR read-only)") | Director |
| D. My open processes | the home page lists "my open processes"; several may be open together; the next step is one button (`processes.md` 2.0; A-27) | Chief HR Officer |

Out of this slice (said so that nobody builds it here): the bonus order kind, its form, its print template and the order register
(H2); the director's own timesheet line (`controls.md` section 4 names it; it needs the month sheet of H6 and goes with H6); a
signature of the director inside the system (`processes.md` 2.7: a later question, Q5); payroll (the amount is a typed number for
accounting, README A-1); the employee's own-data view (H8).

## 2. What exists today and what H7 takes from the earlier slices

| Need | What exists on main (read) | From which earlier slice |
|---|---|---|
| The HR permission | `:HrAccess`, the Chief HR Officer permission, held by no built-in role, outside both administrator catch-alls (`lib/letflow/api/authorization.ex`); grantable to TENANT_ADMIN through the overlay (); the overlay has no store for it yet (`lib/letflow/api/tenant_grants.ex`) | P-1 (done, T-4373). The store of the grant and the grant to a NAMED user: H1 (design merged: `h1-module-shell.md` 3.2, task B2) |
| The order engine and the bonus order kind | the generic versioned-documents service: draft (`lib/letflow/documents.ex`), issue with gap-free numbering (), cancel (); number sequences with a yearly period in the tenant's zone (`lib/letflow/number_sequences.ex` `period_for`). The HR orders, their states, the К series, the kind `bonus` and the routes `/api/v1/modules/hr/orders...`: planned, not yet on main (`h2-order-engine.md` sections 4 to 6) | H2 (B1 to B5, W1) |
| The employee card screen and the employee record | the org employee record (`priv/modules/org/entity_definitions/org_employee.json`); the HR card: none yet | H1 (the card), H3 (the "working" status) |
| A print of an order | the tenant's active copy of a country default template (`lib/letflow/documents/official_form_templates.ex`); the printed signer from the tenant settings `signatory_name`, `signatory_title` (`lib/letflow/identity/tenant_settings.ex`) | H1 (the signer with a date range), H2 (print of an order, the template `hr_order_bonus`) |
| The started-by person of a process | a platform instance keeps `started_by` (`lib/letflow/event_store/instance_projection.ex`, section at ); `GET /instances` filters by status, definition, correlation key, parent and start time, NOT by who started it (`lib/letflow/routers/instances.ex`) | H3 decides what an HR process record is (D4 below states what H7 needs from it) |
| The home page | the index route is the tenant dashboard (`web/src/router.tsx::/verify/:handle -> VerifyCertificatePage`); it reads definitions, instances and tasks (`web/src/pages/dashboard/TenantDashboardPage.tsx`) | none |

**Dependency rule for the operator.** H7 builds nothing before H2 is merged (the documents it lists and the bonus form it opens are
H2's). Part D also waits for H3 (an HR process exists only from H3 on). The build tasks in section 6 carry these `after` lines.

### 2.1 What the platform already has for this

For the Documents tab and "New document" of build row H7-3. Read on origin/main of 15 Dec 2026 (commit `533ebe259`, the trunk this
branch now holds) and in the tree of this branch, where row H7-3 is built. Every pointer below was re-read at `533ebe259`: the trunk
moved twice under the branch (from `031e10931` to `f8f306406`, a stock guide, and to `533ebe259`, the stock conclusions register), and
no pointer of this section moved with either commit. The pointers into the files of this branch
(`web/src/modules/hr/HrEmployeeCardPage.tsx`, `web/src/modules/hr/HrOrdersPage.tsx`, `web/src/modules/hr/HrOrderPage.tsx`) hold in
the tree the branch ships with, where row H7-3 is built.

Two modules solve the same kind of problem today. **stock** and **assets** keep their documents in a register of their own: the list in the
pane of the document workspace (`DocLayout`), a "New" menu in the header of that screen
(`web/src/modules/stock/documents/DocumentsWorkspace.tsx`, `web/src/modules/assets/documents/DocumentsWorkspace.tsx`) and a draft
form of a kind at `.../new?kind=<kind>`. **assets** starts a document FROM a card as well: the card's action menu opens the draft form
with the card as its line (`web/src/modules/assets/AssetCardActionsMenu.tsx`). **org** puts a record-scoped creation in the panel of the
chosen record (`web/src/modules/org/UnitsPage.tsx`). The pattern this row follows: the documents of a record are a tab of that record's
panel, the kinds come from the platform's one "New" menu, and the draft form of a kind opens with the record in the address.

| What the platform has | Where | Reused or Deviates |
|---|---|---|
| One screen, the list beside the record | `web/src/components/ui/listDetail/ListDetail.tsx`; the employees screen `web/src/modules/hr/HrEmployeesPage.tsx`, the asset cards `web/src/modules/assets/AssetCardsPage.tsx` | Reused: the Documents tab is a tab of the card panel, the detail pane of the employees screen; it is not a screen and not a route of its own (baseline item 2) |
| The tabs of a detail pane | the strip `web/src/components/ui/Tabs.tsx` and the tabs of a detail pane `web/src/components/ui/listDetail/DetailTabs.tsx` (the asset card `web/src/modules/assets/AssetCardsPage.tsx`); the card `web/src/modules/hr/HrEmployeeCardPage.tsx` | Reused: the Documents tab is the third tab of the strip the card already had (`web/src/modules/hr/HrEmployeeCardPage.tsx`), so the card carries one tab mechanism and not two; it keeps the shape of that screen, one panel at a time, because its panels are forms with their own state (`web/src/modules/hr/HrEmployeeCardPage.tsx`), which is not the assets module's variant (every panel stays mounted) |
| The rows of a list | `web/src/components/ui/DataTable.tsx` | Reused: the rows of the tab are a `DataTable` with the columns of the H2 register (kind, number, date, state) |
| The states of a list (loading, empty, error with a retry) | `web/src/components/ui/QueryStateBoundary.tsx` | Reused: the tab reads through that boundary and shows the error with a retry of its own |
| The notice of a longer list | `web/src/components/ui/TruncatedNotice.tsx`; the assets shell `web/src/modules/assets/AssetsShell.tsx` | Reused: the server caps the list and the tab says so instead of hiding the cap |
| The state of a row | `web/src/components/ui/StatusPill.tsx` | Reused: the state column is a pill with the tone of the order state |
| The one "New" menu of a screen (R3 of `docs/design-system/page-header-actions.md`) | `web/src/components/ui/NewMenu.tsx`; the stock documents workspace `web/src/modules/stock/documents/DocumentsWorkspace.tsx` | Reused: the menu of the tab is that component, labelled "New document"; an item opens the draft form of its kind (`web/src/modules/hr/HrEmployeeCardPage.tsx`) |
| One button per kind while the kinds are few (the same R3) | the start value of the kinds `lib/letflow/modules/hr/settings.ex` | Deviates because the kinds are a tenant setting read at runtime (`lib/letflow/modules/hr/settings.ex`), so the screen cannot know their number before the read; the menu takes the kinds of the server's answer (`web/src/modules/hr/HrEmployeeCardPage.tsx`) |
| Where a creation action sits (R2 of the same page) | the panel of the record: the org unit `web/src/modules/org/UnitsPage.tsx`, the location `web/src/modules/locations/LocationTreePage.tsx` | Reused: a record-scoped creation stays in the panel of its record (the exception R2 names); the menu sits in the head of the tab that lists the documents (`web/src/modules/hr/HrEmployeeCardPage.tsx`) |
| Starting a document of a kind from a record | the assets module: the card's action menu opens the draft form with the card as its line (`web/src/modules/assets/AssetCardActionsMenu.tsx`), the address carries the ids (`web/src/modules/assets/cardActions.ts`), the form prefills its lines (`web/src/modules/assets/documents/DocumentForm.tsx`) | Reused: the HR tab does the same, the address of the draft form carries the kind and the employee (`web/src/modules/hr/HrOrdersPage.tsx`), and the first line starts with that employee (`web/src/modules/hr/HrOrderPage.tsx`) |
| The permission of the read | `web/src/modules/hr/hrPermissions.ts`; the route `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/signers` | Reused: the tab is read with the module's own permission `HrAccess`, the atom the employee and order screens use; the route carries it and answers as not found for any other id |

## 3. Decisions (BA, by the documents; UNVERIFIED where marked)

**D1. The Documents tab and "New document".**
- The tab lists every HR document where the employee is THE employee of the document or one of its LINES (a bonus order shows on the
  card of each listed employee: `processes.md` 2.5). Columns: kind, number (empty until approved), date, state. Newest first. A row
  opens the H2 order screen (`hr/orders/:id`, planned).
- "New document" offers the unlinked kinds only; in this slice that list has ONE entry, the bonus order (A-24). It opens H2's draft
  form of the kind (`hr/orders/new?kind=bonus`, planned) with the card's employee already in the first line; the officer adds the
  others. The form, its fields, its bound of 1 to 200 employees and its refusals are H2's (`h2-order-engine.md` 4.3 and 4.4); H7
  adds only the prefill of the first line from the card.
- A document kind moves from "unlinked" to a process later by configuration (`processes.md` 2.5): the list of unlinked kinds is
  therefore a module setting (start value `["bonus"]`, the kind key of H2's registry), not a constant in the screen. TENANT
  customization point, upgrade-safe.

**D2. The director's permission.** A new HR module permission `HrOrdersSignRead` (name proposal; the module manifest declares it,
as the maintenance and assets modules declare theirs, `docs/roles.md` rows "Module maintenance" and "Module assets"). It is NOT
`:HrAccess` and does not include it. The director gets it the SAME way any user gets `:HrAccess`: through a ROLE (T-4555, owner D-276
point 1, 14 Dec 2026: the HR module follows the NORMAL model, there is no parallel list of people;
the Chief HR Officer list of H1 B2 is GONE). The overlay is per role
(`lib/letflow/api/tenant_grants.ex`), the grantable set is `Authorization.grantable/0`, and the
tenant administrator keeps it on the groups page under `UsersGroupsRolesManage`, one audit line per
change. H7 follows the same path and NOT a list: the director's signing right is a PERMISSION
(`:HrOrdersSignRead`), grantable to a role like every other permission (planned, not yet on main).
H7-2 must therefore add the permission atom to the closed set and read the overlay at the request
edge; it invents no list and no other path. Whether the tenant administrator holds `HrOrdersSignRead` through the catch-all: NO, same carve-out as `:HrAccess` (the
director's list shows order content of employees; `controls.md` section 4 says the tenant administrator has no HR data rights). A
holder of `:HrAccess` reads the director's list too (the Chief HR Officer sees everything in HR, `controls.md` section 4).

**D3. What the director sees and may do.**
- The list "Orders waiting for signature": orders of every HR kind in the states **approved** and **printed**; never draft, executed,
  closed or cancelled (H2's states, `h2-order-engine.md` 5.1). Columns: kind, number, order date, employee (for an order with several
  lines: the first name in the line order and "+N more"), state. Oldest first (the one waiting longest on top: BA decision).
- Open one order: the fields its PRINT carries (kind, number, date, title, body fields, lines with amounts, basis, printed signer)
  and nothing else of the card: no birth date, no IIN, no document number, no address, no personal sheet field (`processes.md` 2.7).
- Print it (prefilled). **The director's print does NOT move the order to "printed"**: H2's print route moves the state
  (`h2-order-engine.md` 5.1, row `printed`), and moving the state is the Chief HR Officer's action (`controls.md` section 3, row
  "printed": "who moves it: Chief HR Officer"). So the director prints through an H7 read route that renders the same template and
  leaves the state as it was; it writes the print log line like every prefilled print (`controls.md` section 5, row "Print log").
  BA decision; UAT assumption, to be confirmed by the process owner.
- Refusals: change, execute, approve, close, cancel, delete, open a draft or a closed order, open the employee card: the same answer as
  a record that does not exist (INV-5; `controls.md` section 4, last rule), and nothing changes.

Amendment (owner decision of 15 Dec 2026, T-4699): the director reads the register read-only, the `orders-for-signature` routes are its data source; there is no separate screen. A holder of `HrOrdersSignRead` without `HrAccess` opens the existing order register (`admin/hr/orders`, `admin/hr/orders/:id`): the ready filter "Waiting for signature" is on, one action Print, no write control rendered; the nav entry reads "Orders waiting for signature" for this user.

**D4. My open processes.**
- Where: a panel "My open processes" on the home page (the tenant dashboard, index route), shown only to a holder of `:HrAccess`.
- What: the HR processes (hiring, dismissal, vacation, later ones) that are not finished and that the caller STARTED. "Finished" =
  every step done or marked not needed (`processes.md` 2.0). Columns: process kind, employee, current step, started on; a button
  "Continue" opens the next step (the one-button rule, A-27). Oldest first. Several rows of the same kind are allowed (A-27).
- Source of the rows: the HR process record of H3. **What H7 needs from H3** (to be written into the H3 design; if H3 chooses
  otherwise, H7-4 follows H3 and says so): each HR process record carries its kind, its employee, its state (open or finished), its
  current step and the user who started it. If H3 runs an HR process as a platform instance, the started-by person is already kept
  (`lib/letflow/event_store/instance_projection.ex`) and H7-4 reads it through an HR module route, not by widening the generic
  `GET /instances` list (a filter by person on a core list is a core change with no other caller: avoided).
- With `approval` = `by process roles`, a step that waits for ANOTHER person's approval stays in the starter's list with the current
  step named (it is still the starter's open process). BA decision; UAT assumption.
- Not here: other people's open processes (an overview for the Chief HR Officer is a later screen if asked).

## 4. Common practice and sources (D-251, D-252)

CORE (as in the books):
- An employee file gathers every personnel document of that employee (orders, applications, notices), so the file of one person
  answers "what was decided about this employee" without searching the registers (S6 Armstrong, *Handbook of Human Resource
  Management Practice*, the chapter on HR administration and records: **edition and chapter UNVERIFIED**; Labour Code of the
  Republic of Kazakhstan of 23 Nov 2015, the articles on the employer's personnel documents: **article numbers UNVERIFIED, not
  opened**).
- Segregation of duties and a read-only reviewer: the person who prepares a document is not the person who only reads and signs it;
  the reader's access is limited to what the act needs (least privilege) (COSO, *Internal Control: Integrated Framework*, 2013,
  control activities: **principle number UNVERIFIED, not opened**; S5 GDPR Article 5(1)(c) data minimisation: **cited from memory,
  UNVERIFIED**).
- A work list of one's own open cases ("my open processes") is the ordinary inbox pattern of workflow systems (Workflow Management
  Coalition, *Workflow Reference Model*, TC00-1003, 1995, the worklist handler: **document number and year UNVERIFIED**).

TENANT CUSTOMIZATION (upgrade-safe unless said):
- the list of unlinked kinds offered by "New document" (D1);
- the print template of each order kind (H2; the director prints the same tenant copy);
- the `approval` setting `one person` or `by process roles` (`processes.md` 2.0), which decides what "current step" D4 shows;
- the role labels "Chief HR Officer" and "Director" (tenant titles, README A-35).
Not customizable in a tenant: the director's list never shows draft or closed orders, never personal fields (a deviation would be a
core change and is not proposed).

Rule of thumb (D-223): the bonus order is ONE document form with no routing and no waiting beyond its own approval: a document form,
not a business process (refinement 1; H2 owns it). The Documents tab and the director's view are read screens. "My open processes"
is a read screen over business processes. None of the three is a new business process; the rows below are process entries of the
map because the map lists what a person DOES (forms and functions), as `docs/bp/README.md` asks.

## 5. Process rows (BP ids; the JSON entries come with the `hr` area)

The process map has no `hr` area yet (`scripts/uat/bp_inventory.py` has none; a map task may not edit `scripts/`), so, as the H2
design does (`h2-order-engine.md` section 7), the rows are kept on this page and move into `docs/bp/hr.json` with H1's build task
B1. Ids follow the convention of that page (slice Hn uses BP-HR-n1 to BP-HR-n9); `git grep -n "BP-HR-7" origin/main -- docs test`
returned nothing on 11 Dec 2026. All rows are `planned`; every route below is planned, not yet on main.

| Id | Title | Actor (permission) | Entry | Tasks: screen, route, function | Result |
|---|---|---|---|---|---|
| BP-HR-71 | See an employee's documents and start an unlinked document from the card | Chief HR Officer (`HrAccess`) | employee card (H1), tab "Documents" | list (`GET /api/v1/modules/hr/employees/:id/documents`: the employee as the order's employee or as a line); "New document" -> the unlinked kinds of the module setting -> H2's draft form `hr/orders/new?kind=bonus` with the first line prefilled; then BP-HR-25 (H2) for save, "Execute and approve" and print | the order is a row of the Documents tab of every employee it lists |
| BP-HR-72 | The director reads and prints the HR orders waiting for signature | Director (`HrOrdersSignRead`, D2) | nav "Orders" (existing order register; "Orders waiting for signature" for this user) | list (`GET /api/v1/modules/hr/orders-for-signature`: states approved and printed); one order (`GET .../orders-for-signature/:id`: the printed fields only); print (`POST .../orders-for-signature/:id/print`: the tenant's active template, `active_for_print/3`, no state change, print log line) | the director has read and printed; the order's state is unchanged |
| BP-HR-73 | The Chief HR Officer sees and continues own open HR processes from the home page | Chief HR Officer (`HrAccess`) | home page (tenant dashboard), panel "My open processes" | list (`GET /api/v1/modules/hr/processes/mine`: the caller's unfinished HR processes, over H3's process records); "Continue" -> the next step's form of that process (H3 screens) | the officer is on the next step of the chosen process |

Refusal cases of the three rows (one per browser file, section 5.1): a caller without `HrAccess` gets the not-found answer on the
documents list and no panel on the home page; a director who asks for a change, a draft, a closed order or the employee card gets the
not-found answer and nothing changes.

### 5.1 Browser scenario outlines (D-275; format `docs/bp/uat-browser-scenario-format.md`)

Every visible label below is a business description, NOT a label to type into a scenario yet: the labels do not exist in the
message catalogue (nothing is built), and rule 4 of the format page ("names are checked against the catalogue") applies when the
build task writes the file. Language of the files: `ru` (HR is Russian first, README scope); viewport 1440x900. All data invented.
Each file prepares its data by API steps and removes it in cleanup (format page, rule 5).

| File (planned) | Actor | Steps | Expected | Cleanup |
|---|---|---|---|---|
| `test/uat/browser/BP-HR-71-card-documents-ui.json` | Chief HR Officer; tenant administrator without the HR grant (refusal) | setup (API): three invented working employees A, B, C. U1 open the card of A, tab Documents; record the rows shown. U2 "New document", choose the bonus order: A is already in line 1; add B and C with amounts, reason and basis; save; "Execute and approve" (H2 screen). U3 open the cards of B and C. U4 (refusal) the tenant administrator opens the card URL of A | U2: the order shows state approved and the next К number after the one the run read at the start (compared, never an absolute number). U3: the order is a row of the Documents tab of B and of C. U4: the same page as a card that does not exist; the Documents rows of A as after U3 | the order is cancelled by a cancelling order (H2, BP-HR-22); its К number stays used as a logged gap (`h2-order-engine.md` 5.3 step 3): the cleanup checks the gap log line, not the number |
| `test/uat/browser/BP-HR-72-director-orders-ui.json` | Director (holds `HrOrdersSignRead` only); Chief HR Officer (setup) | setup (API, Chief HR Officer): one bonus order approved, one printed, one closed, one draft (invented employees, an invented birth date and IIN on the cards). U1 the director opens "Orders for signature". U2 opens the approved order. U3 prints it. U4 (refusal) opens the card URL of the employee and the edit URL of the order | U1: rows of the approved and the printed order; no row of the closed or the draft. U2: the printed fields; the invented birth date and IIN are NOT on the screen (`expect_not_text`). U3: the state stays approved (read by the Chief HR Officer by API after the step). U4: the same page as a record that does not exist; the order is unchanged | cancel the approved and printed orders by cancelling orders, delete the draft; the closed order stays (cancelled orders and their numbers stay, by design) |
| `test/uat/browser/BP-HR-73-my-open-processes-ui.json` | Chief HR Officer 1 and Chief HR Officer 2 (two holders, to show "mine only"); a user without `HrAccess` (refusal) | setup (API): officer 1 starts two hiring processes and finishes step 1 of one; officer 2 starts one. U1 officer 1 opens the home page. U2 "Continue" on the row whose step 1 is done. U3 on the screen, marks the remaining steps of one process "not needed" with a reason, back to the home page. U4 (refusal) the user without `HrAccess` opens the home page | U1: two rows in "My open processes", none of officer 2. U2: the step-2 form (contract) opens. U3: that row is gone. U4: no panel and no row | cancel or close the processes the run started (the cleanup rule H3 provides; if H3 has no cancel of a process, this file is BLOCKED until it has, and says so) |

## 6. Build tasks of the slice (in order; each under about 500 lines and 15 files)

The audit sized H7 as S; after H2 took the kind, the print template and the order form, it splits into five small tasks, because
each screen has its own browser scenario (D-275). Paths under `lib/letflow/modules/hr/` and `web/src/modules/hr/` are **planned, not
yet on main** (H1 creates the module). Every backend task adds a tenant data path: it goes through the security review and moves the
route-count and scope pins (`length(snapshot) ==`). Every web task carries its browser scenario file and the screenshot matrix.

| # | Task (title proposal) | Files (planned) | Needs | Acceptance (checkable) |
|---|---|---|---|---|
| H7-1 | `feat(hr): documents of an employee (as the employee or as a line) and the unlinked-kinds setting` | one HR router function, one query, the module setting key, tests incl. a cross-tenant negative test (INV-10) and a no-permission test (INV-5); ~300 lines, ~5 files | H2 B2 (orders) merged | the list returns a bonus order on the card of each listed employee; another tenant's employee id answers as not found; a caller without `HrAccess` answers as not found; the setting starts as `["bonus"]` |
| H7-2 | `feat(hr): the director's permission and the orders-for-signature read (list, one order, print without a state change)` | the HR manifest permission, three routes, tests (refusals as not found for change, draft, closed, card; cross-tenant negative test), the permission matrix golden; ~450 lines, ~8 files | H2 B5 (print) merged; H1 B2 (the per-user list) merged | the list holds approved and printed orders only; the one-order answer has no personal sheet field; the director's print leaves the state as it was and writes the print log line; the tenant administrator without the grant is refused as not found |
| H7-3 | `feat(hr): card tab Documents and New document (prefilled bonus form)` (web) + test/uat/browser/BP-HR-71-card-documents-ui.json | the card tab, the "New document" menu, the prefill of H2's form, ru/kk/en messages, unit tests, harness fixture, shots, the browser file; ~400 lines, ~10 files | H7-1; H2 W1 (order screens); H1 card screen | the browser file passes the format guard; the shots matrix is complete |
| H7-4 | `feat(hr): "my open processes" (HR route over the process records of H3, home-page panel for an HR holder)` + `test/uat/browser/BP-HR-73-my-open-processes-ui.json` | one HR route, the dashboard panel component, messages, tests, the browser file, shots; ~450 lines, ~10 files (split the route from the panel if it grows) | H3 merged | rows are the caller's unfinished HR processes only; a process with every step done or not needed is absent; a caller without `HrAccess` gets no panel and the route answers as not found |
| H7-5 | `feat(hr): the director reads the orders waiting for signature in the existing order register` (web, T-4699) + `test/uat/browser/BP-HR-72-director-orders-ui.json` | the screen, the nav entry for a holder of the director's permission, messages, tests, shots, the browser file; size: small, about ten files | H7-2 | the existing order register opens read-only with no write control; the browser file passes the format guard |

Order: H7-1 and H7-2 (both touch the HR router: give H7-2 `after` H7-1), then H7-3 and H7-5; H7-4 whenever H3 has merged. The first
nightly verdict of each browser file goes to the PM (D-275).

## 7. Open points (none blocks the build; the PM is told)

1. The grant of an HR permission is a ROLE grant (T-4555, owner D-276 point 1: the Chief HR Officer
   list is gone); D2 reuses it with the permission `:HrOrdersSignRead` -- NOT with a second list
   `hr_order_signers`. The atom is on main since H7-2 (T-4443, merged 14 Dec 2026); T-4555 reads it
   from the same role overlay at the request edge (the per-user list that carried it is gone).
2. The HR process record of H3 must carry kind, employee, state, current step and starter (D4); this page asks the H3 design to
   state it.
3. The Labour Code articles on personnel documents and the COSO and WfMC references are UNVERIFIED (section 4); a person with access
   to the texts checks them before a template prints an article.
4. Values marked "UAT assumption, to be confirmed by the process owner": the director's print without a state change, the starter
   keeps a process waiting for another approver, the oldest-first order of the director's list.
