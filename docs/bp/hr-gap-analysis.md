# HR gap analysis: the 22 partial and planned BP-HR rows with no open task

Task T-4822, written 20 Dec 2026. Analysis only: no code, no tenant, nothing run on QA. Every `file:line` below was
opened on the trunk of this branch (merged with `origin/main`, 0 commits behind at the start of the write).
`docs/bp/hr.json` and `docs/bp/hr.md` are generated; they were read, not edited.

Rows in scope: BP-HR-01 (planned), -02, -03, -04, -22, -23, -24, -25 (planned), -32, -34, -35, -41, -51, -52, -73
(planned), -81, -82, -91, -92, -93, -94, -95 (planned). BP-HR-72 has T-4699 and is skipped. The "conclusions extras"
X1 to X6 are not proposed (they wait for the owner).

Running tasks that own files (a proposed task that touches them is AFTER it): T-4431 (approval by process roles:
`lib/letflow/modules/hr/orders.ex`, `lib/letflow/modules/hr/hr.ex`, `lib/letflow/modules/hr/router.ex`), T-4699
(director read), T-4733 / T-4734 / T-4710 (print chain, `priv/print_forms/*_act_*.json`).

## 0. The main finding: the rows lag the code

The row texts of `docs/bp/hr.json` are older than the code in several places. Each line was checked against the file.

| Row says | The code at HEAD says | Source |
|---|---|---|
| BP-HR-01 planned, "TODAY: no hr module exists" | the module exists: install code, pack, access file, 17 record types | `lib/letflow/modules/hr/hr.ex (line 15)`, `priv/modules/hr/pack.json`, `priv/modules/hr/access.json`, `web/src/modules/registry.ts (line 19)` |
| BP-HR-04 "the screen is planned (task W3)" | the signer panel is registered on the card | `web/src/modules/hr/recordPanels.tsx (line 10),21` (`HrSignersPanel`), test `web/src/modules/hr/__tests__/hrSigners.test.tsx` |
| BP-HR-25 planned, "no code exists on main" | the kind `bonus` exists, starts as a draft form, prints from `hr_order_bonus` | `lib/letflow/modules/hr/order_kinds.ex (line 52)`, `priv/print_forms/hr_order_bonus.json`, `web/src/modules/hr/HrNewOrderMenu.tsx (line 10)` |
| BP-HR-51 "PLANNED: screens (H5-6)" | the leave tab is on the card | `web/src/modules/hr/HrEmployeeCardPage.tsx (line 203)` (tab `leave`), `web/src/modules/hr/HrLeaveTab.tsx`, test `hrLeave.test.tsx`, scenario `test/uat/browser/BP-HR-52-leave-ui.json` |
| BP-HR-82 "PLANNED: the empty form in the menu of the register" | the form is in the list of the module forms and the register has the empty-print menu | `web/src/modules/hr/hrPrintForms.ts (line 81)`, `web/src/modules/hr/HrOrdersPage.tsx (line 183-194)` (the menu reads the list; the task below opens it to the end) |

Consequence: three of the 22 rows (01, 04, 25) and parts of 51, 82 need a text and status correction, not code. That
is task P-01 below.

## 1. Per row: built, missing, promised and not done

### BP-HR-01 Install the HR module (planned, in fact built)
- Built: install activates the types, declares them managed and writes the restriction rows: `lib/letflow/modules/hr/hr.ex (line 11-15)` (moduledoc), the type list at `hr.ex (line 162-213)`; permission file `priv/modules/hr/access.json`; menu entry `web/src/modules/hr/index.ts`.
- Missing: no walkthrough script for the install (`ls test/uat/browser | grep HR-01` finds none; only `BP-HR-02-role-grant-ui.json` and others exist); the row text still says "planned".
- Promised and not done: "nobody holds the HR permission after install" has no test named in the row.
- Files for the fix: `docs/bp/hr/rows/BP-HR-01.json`, a scenario `test/uat/processes/BP-HR-01.json` (planned, not yet on main).

### BP-HR-02 Give a role the HR permission (partial)
- Built: the per-role overlay `GET/PUT /api/v1/tenant/role-grants` (`web/src/api/roleGrants.ts (line 1-12)`, screen `web/src/pages/admin/RolePermissionsCard.tsx`), the HR words `web/src/modules/hr/hrPermissionWords.ts (line 9)`, the scenario `test/uat/browser/BP-HR-02-role-grant-ui.json`.
- Missing: the scenario has not been walked on the QA (the row has no passed walk); no check that `HrOrdersSignRead` is grantable and `HrAccess` of an administrator is not implied.
- Promised and not done: "one audit line per change" has no assertion in the scenario that was opened for this page (not read to the end; the walk task opens it first).

### BP-HR-03 Keep the HR card and its history (partial)
- Built: create, list, read, change, history, archive and restore, deductions, print: `lib/letflow/modules/hr/router.ex (line 219-305)` (employees routes), `router.ex (line 690-703)` (archive, restore), `web/src/modules/hr/HrEmployeeCardPage.tsx (line 203),234-260` (tabs, archive dialog), print menu `HrEmployeeCardPage.tsx (line 53-54),242`.
- Missing: nothing in the code that the owner's list "see, edit, delete, print" asks for was found missing. DELETE is by decision an archive with a reason, no erase (row text: T-4742, D-283/D-284; `router.ex` has no `delete "/employees/:id"`). Remaining distance to "implemented" is the walk of `BP-HR-03-hr-employee-card.json` and `BP-HR-03-hr-employee-create.json`.
- Promised and not done: nothing found.

### BP-HR-04 Company signer with a date range (partial)
- Built: `lib/letflow/modules/hr/signers.ex` (periods, `signer_on`), routes `router.ex (line 345),354` and `PATCH /signers/:id` (the route that corrects or closes a period, REQ-948), panel `HrSignersPanel` (`recordPanels.tsx (line 21)`), scenario `test/uat/browser/BP-HR-04-hr-signer.json`.
- Missing: nothing in the code that the owner's list asks for was found missing: the route to correct or close a signer period exists since REQ-948 (`PATCH /api/v1/modules/hr/signers/:id`, `lib/letflow/modules/hr/router.ex`). The distance that is left is the walk of `BP-HR-04-hr-signer.json`.
- Promised and not done: the text "screen planned" is stale; walk not recorded.

### BP-HR-22 Cancel an order by a cancelling order (partial)
- Built: `POST /orders/:id/cancel` (`router.ex (line 474)`), the cancelling section of the order screen (`web/src/modules/hr/HrOrderPage.tsx (line 147),184`), scenario `BP-HR-22-cancel-order-ui.json`.
- Missing: the walk only (row: "PLANNED: the walk of the browser scenario").
- Promised and not done: nothing in code.

### BP-HR-23 Read the order register (partial)
- Built: list with series, state, year (`router.ex (line 367)`; `web/src/modules/hr/HrOrdersPage.tsx (line 72),94-95`), one order (`router.ex (line 425)`), printed register (`router.ex (line 408)`, `HrOrdersPage.tsx (line 129-144)`).
- Missing: THE HISTORY OF ONE ORDER. The row promises "opens an order and reads its history" and says "the history of one order (not built)". Confirmed: `router.ex` has no `/orders/:id/history` (compare `/employees/:id/history` at `router.ex (line 294)` and `/timesheets/:year/:month/history` at `router.ex (line 517)`); `web/src/modules/hr/hr.api.ts` has no `history` for orders (grep: only the card).
- The record history exists for the draft: `orders.ex (line 35-36)` says the history of a draft is the record history of the versioned record.

### BP-HR-24 Set the last used number of a series (partial)
- Built: `GET /series` (`router.ex (line 591)`, `lib/letflow/modules/hr/series.ex (line 30)`), screen `HrSeriesPage.tsx (line 83),195` (gap log with a truncation notice), counter change through the platform route, scenario `BP-HR-24-order-numbering-ui.json`.
- Missing: the walk ("Not walked yet", row text). No code gap found.

### BP-HR-25 Bonus order for several employees (planned, in fact built)
- Built: kind `bonus` in the К register `order_kinds.ex (line 52)`, print form `priv/print_forms/hr_order_bonus.json`, start `draft` in the menu (`HrNewOrderMenu.tsx (line 10)`), picker `HrEmployeePicker.tsx`.
- Missing: the walk; a check that the many-lines form (lines of employee and amount) exists on the screen: `web/src/modules/hr/HrOrderForms.tsx` was searched for `bonus` and the draft form of the kind was not opened to the end. The task below opens it and says so.

### BP-HR-32 Labour contract with probation (partial)
- Built: the contract form in the hiring panel (`HrHiringPage.tsx`), `Hiring.save_contract/4` (`lib/letflow/modules/hr/hiring.ex (line 68)`), scenario `BP-HR-32-contract-ui.json`.
- Missing: the approval of the contract with its NUMBER and the register row. Row: "the approval with the number and the register posting are later build tasks". Confirmed: the router has no contract approve route (`router.ex (line 652-714)` is the hiring group; `grep contract` on `router.ex` names only the register read at `router.ex (line 795)`); the series `hr.contract` is bound at install (`hr.ex (line 70-71)`) but no function allocates from it for a contract (`registers.ex (line 13-15)` describes the number as "allocated at the approval").
- Promised and not done: "approves it" (row first sentence).

### BP-HR-34 Contract and assignment registers (partial)
- Built: `GET /registers/contracts` and `/registers/assignments` (`router.ex (line 795),805`, `lib/letflow/modules/hr/registers.ex`), screen `HrRegistersPage.tsx`; the assignment row is written by the hiring order approval (`hiring.ex (line 12-13)`) and closed by the dismissal (`dismissal_effects.ex (line 37)`).
- Missing: the posting of an approved contract into `hr_contract_register`: `registers.ex (line 10-11)` "not built yet, so that register answers no row". The director read-only view "comes with H7" (T-4699 owns it: skipped).
- Closed by the same task as BP-HR-32.

### BP-HR-35 Print the hiring documents (partial)
- Built: five forms print filled and empty (`priv/print_forms/hr_order_hire.json`, `hr_app_hire.json`, `hr_tax_ded.json`, `hr_contract.json`, `hr_pers_sheet.json`), `web/src/modules/hr/hrPrint.ts (line 38-42)` (`CARD_PRINT_FORMS`), `router.ex (line 241),265,563`, scenario `BP-HR-35-hiring-print-ui.json`.
- Missing: the walk. "An empty print carries no employee data and no number": a test is not named in the row. The edit of the template copy by the tenant administrator is the existing platform function (`OfficialFormTemplatesManage`), not HR code.

### BP-HR-41 Dismissal (partial)
- Built: basis documents (`router.ex (line 722-779)`), the dismissal order and its effects (`lib/letflow/modules/hr/dismissal.ex`, `dismissal_effects.ex`), compensation of unused leave (row, T-4698), screens `HrDismissal.tsx`, tab on the card `HrEmployeeCardPage.tsx (line 203)`, scenario `BP-HR-41-dismissal-ui.json`.
- Missing: the walk. The two order kinds `hr_order_dismissal_agreement.json` and `hr_order_dismissal_probation.json` exist in `priv/print_forms/`; no code gap found.

### BP-HR-51 Leave application and order (partial)
- Built: application routes (`router.ex (line 730-786)`), `lib/letflow/modules/hr/leave.ex`, leave tab (`HrLeaveTab.tsx`, `HrLeaveForms.tsx`), templates `hr_app_leave.json`, `hr_order_leave.json`.
- Missing: the row text ("built (API only)", "PLANNED: screens") is stale; walk `BP-HR-52-leave-ui.json` not recorded. No code gap found.

### BP-HR-52 Leave balance register and correction (partial)
- Built: `GET /employees/:id/leave-balance`, `POST .../corrections` (`router.ex (line 321),334`), `lib/letflow/modules/hr/leave_movements.ex` (accrual per month, recalculation on read).
- Missing: the walk. The accrual is computed on read and nothing is stored (row, T-4593): by design.

### BP-HR-73 Own open HR processes on the home page (planned)
- Built: `GET /hirings` and `GET /hirings/:id` (`router.ex (line 652),664`); a similar panel exists in another module (`web/src/modules/maintenance/MyMaintenanceOrdersPage.tsx`: grep "open processes").
- Missing: everything the row promises: the panel on the home page, "the caller's unfinished processes" (the list route has no filter for the caller: `router.ex (line 652)`), Continue to the next step's form.
- Open question (not decided here): "own" means started by the caller or open for every holder of `HrAccess`; the proposed task takes "started by the caller" as a UAT assumption, to be confirmed by the process owner.

### BP-HR-81 Transfer order (partial)
- Built: kind `transfer` with data checks C1 to C5 and the К register line (`order_kinds.ex (line 17-30)`), print template `priv/print_forms/hr_order_transfer.json`.
- Missing: the form in the web. `order_kinds.ex (line 63-66)` lists `transfer` as `not_available_yet` ("has no form in the web yet"); `web/src/modules/hr/HrOrderForms.tsx` has no transfer form; the menu shows it disabled. The effects of a transfer (close one assignment row, open the next) are a separate workflow slice (design `docs/bp/hr/h8-order-transfer.md`, section 0) and are not part of this analysis.

### BP-HR-82 Print a transfer order (partial)
- Built: template `hr_order_transfer`, entry in `hrPrintForms.ts (line 81)`, the empty-form menu `HrOrdersPage.tsx (line 183-194)`.
- Missing: probably only the walk, because the entry is in the list the menu reads; to be confirmed when the form (BP-HR-81) exists.

### BP-HR-91 to BP-HR-94 Working calendar (partial: backend only)
- Built (backend, H9-1, T-4776): `GET /working-calendar`, `GET /working-calendar/:id`, `POST /working-calendar/:year/take-over`, `POST /working-calendar`, `PATCH`, `POST .../cancel`, `DELETE` (`router.ex (line 826-879)`), `lib/letflow/modules/hr/working_calendar.ex` (986 lines), migration `priv/repo/migrations/20261219090001_create_hr_calendar.exs`.
- Missing: THE SCREEN. A search of `web/src/modules/hr` for the calendar finds only order forms, the timesheet and leave words (`HrOrderForms.tsx`, `TimesheetPage.tsx`, `hrLeave.api.ts`, `hrMessages.ts`); there is no calendar page, API file, route or menu entry. Promised by the rows: the list of the days of a year with the state of the year (-91), the take-over button (-91), the create form (-92), the swap of two dates (-93), edit, cancel, delete (-94), the month grid (-91).

### BP-HR-95 Print the working calendar (planned)
- Built: nothing. `hr_working_calendar` is named only in `router.ex (line 181)` ("the print routes come with the template"); no file `priv/print_forms/hr_working_calendar.json`, no route `/working-calendar/print` in `router.ex (line 826-879)`.
- Missing: template, the filled print route, the empty print route (declared BEFORE `/working-calendar/:id`, `router.ex (line 835)`), the print button.

## 2. Proposed tasks

Rules used: at most 8 files and 450 lines each; INDEPENDENT = no file in common with another proposed task or with T-4431 / T-4699 / T-4733 / T-4734 / T-4710; AFTER-X = built on X. `router.ex` is touched by every route task, so all router tasks form one chain after T-4431. Web tasks share `hrMessages.ts` and `hrRoutes.tsx`: each web task puts its words in its own file and adds one import line (a mechanical conflict only). Model: "Sonnet" when the task touches authorization, roles or the signer; "MiniMax" otherwise.

### Group 0: hygiene (no code; makes the table honest first)
- **P-01 `docs(bp): hr rows 01, 04, 25, 51, 82 corrected to what the code does`**. Files: `docs/bp/hr/rows/BP-HR-01.json`, `-04.json`, `-25.json`, `-51.json`, `-82.json`, then regenerated `docs/bp/hr.json`, `docs/bp/hr.md` (7 files). Closes: nothing; removes the stale "planned/PLANNED" sentences of section 0. INDEPENDENT (no code file; the rows are not owned by a running task). Risk: low. Size: about 120 lines. MiniMax.

### Group 1: entity screens (card -03, register -23, cancel -22, series -24)
- **P-02 `feat(hr): history of one order, GET /orders/:id/history`**. Files: `lib/letflow/modules/hr/orders.ex`, `lib/letflow/modules/hr/router.ex`, `test/letflow/modules/hr/order_history_test.exs`, `test/letflow/routers/` route-count pins (listed by the implementer), `docs/bp/hr/rows/BP-HR-23.json`, `docs/bp/hr.json`, `docs/bp/hr.md` (7 files). Closes: BP-HR-23 (backend half). AFTER T-4431 (same `orders.ex`, `router.ex`). Risk: new route on personal data, `HrAccess`, the INV-5 same-404 and a cross-tenant probe are required. Size: about 250 lines. MiniMax.
- **P-03 `feat(web): history section on the order screen`**. Files: `web/src/modules/hr/hr.api.ts`, `web/src/modules/hr/HrOrderPage.tsx`, `web/src/modules/hr/hrOrderHistoryMessages.ts` (planned, not yet on main), `web/src/modules/hr/__tests__/hrOrderHistory.test.tsx` (planned), `web/src/dev/harness/fixtures/hr.tsx`, `STATE-TABLE` row (6 files). Closes: BP-HR-23. AFTER P-02 (the route). Risk: low. Size: about 300 lines. MiniMax.
- **P-04 `test(hr): walk BP-HR-22, -24, -03 on QA and flip their status`**. Files: `docs/bp/hr/rows/BP-HR-03.json`, `-22.json`, `-24.json`, the three existing scenarios `test/uat/browser/BP-HR-03-hr-employee-card.json`, `BP-HR-22-cancel-order-ui.json`, `BP-HR-24-order-numbering-ui.json` (only if the walk finds a fault), generated `hr.json`, `hr.md` (8 files). Closes: BP-HR-03, -22, -24 (to implemented if the walk passes). INDEPENDENT (rows and scenarios only; but run after P-01 because it regenerates the same two generated files: AFTER P-01 for the generated files). Risk: low. Size: about 150 lines. MiniMax.

### Group 2: print forms and calendar (-35, -82, -95, -91..-94)
- **P-05 `test(hr): walk BP-HR-35 and -82 and flip their status`**. Files: `docs/bp/hr/rows/BP-HR-35.json`, `-82.json`, scenario `BP-HR-35-hiring-print-ui.json`, generated `hr.json`, `hr.md` (5 files). Closes: BP-HR-35; BP-HR-82 (after P-10). AFTER P-01 (generated files). Risk: low. Size: about 100 lines. MiniMax.
- **P-06 `feat(hr): working calendar print routes and template hr_working_calendar`**. Files: `priv/print_forms/hr_working_calendar.json` (planned), `priv/print_forms/messages.json`, `priv/country_pack/KZ/pack.json`, `lib/letflow/modules/hr/working_calendar.ex` (or a new `calendar_print.ex`, planned), `lib/letflow/modules/hr/router.ex`, `test/letflow/modules/hr/calendar_print_test.exs` (planned), `docs/bp/hr/rows/BP-HR-95.json`, generated `hr.md` (8 files; `hr.json` regenerated counts as the ninth: the implementer splits the rows write into P-01-style follow-up if over 8). Closes: BP-HR-95 (backend; the button is in P-08). AFTER P-02 (router chain), and after T-4733/T-4734/T-4710 if it uses the shipped act layouts (it uses `FormPrint` per `router.ex (line 189)`, so INDEPENDENT of them unless the implementer finds it needs the changed file). Risk: low, no personal data. Size: about 400 lines. MiniMax.
- **P-07 `feat(web): working calendar page: year list, day panel, take-over`**. Files: `web/src/modules/hr/HrCalendarPage.tsx`, `web/src/modules/hr/hrCalendar.api.ts`, `web/src/modules/hr/hrCalendarMessages.ts`, `web/src/modules/hr/hrRoutes.tsx`, `web/src/modules/hr/hrNavLabels.ts`, `web/src/modules/hr/__tests__/hrCalendar.test.tsx`, `web/src/dev/harness/fixtures/hrCalendar.tsx`, `docs/design-system/navigation-exceptions.md` (all planned except the last two existing; 8 files). Closes: BP-HR-91. INDEPENDENT of the backend (routes exist, `router.ex (line 826-845)`); shares `hrRoutes.tsx`, `hrNavLabels.ts` with P-03 only if that task edits them (it does not). Risk: low; loading, empty, error, refused states and the three languages are required. Size: about 440 lines. MiniMax.
- **P-08 `feat(web): working calendar writes: enter a day, swap, correct, cancel, delete, print button`**. Files: `web/src/modules/hr/HrCalendarDayForm.tsx` (planned), `HrCalendarPage.tsx`, `hrCalendar.api.ts`, `hrCalendarMessages.ts`, `__tests__/hrCalendarDay.test.tsx` (planned), `hrCalendar` harness fixture, rows `BP-HR-92.json`, `-93.json` (8 files; `-94.json` and `-95.json` move to P-09). Closes: BP-HR-92, -93; part of -94 (the buttons). AFTER P-07 (same page), and its print button AFTER P-06. Risk: low. Size: about four and a half hundred lines. MiniMax.
- **P-09 `test(hr): walk the calendar (BP-HR-91..95) and flip their status`**. Files: rows `BP-HR-91.json` to `-95.json`, scenario `test/uat/processes/BP-HR-91.json` (planned), generated `hr.json`, `hr.md` (8 files). Closes: BP-HR-91, -92, -93, -94, -95. AFTER P-06, P-07, P-08. Risk: low. Size: about 300 lines. MiniMax.

### Group 3: leave, dismissal, registers, install and roles (-51, -52, -41, -34, -32, -01, -02)
- **P-10 `feat(hr): transfer order form in the web and a start in the menu`**. Files: `lib/letflow/modules/hr/order_kinds.ex` (remove the `@not_available` entry, `order_kinds.ex (line 63-66)`, give `transfer` a `draft` start at `order_kinds.ex (line 52)`), `web/src/modules/hr/HrOrderForms.tsx`, `web/src/modules/hr/hrTransferMessages.ts` (planned), `web/src/modules/hr/hr.api.ts`, `__tests__/hrTransferForm.test.tsx` (planned), `test/letflow/modules/hr/order_kinds_test.exs`, harness fixture, `docs/bp/hr/rows/BP-HR-81.json` (8 files). Closes: BP-HR-81 (and BP-HR-82 with P-05). Not in T-4431's files; shares `hr.api.ts` and the fixture file with P-03: AFTER P-03. Risk: the unit and position pickers must exist in the web (not checked here: the task starts by listing them and returns FAIL with the missing picker as its own task). Size: about four hundred lines. MiniMax.
- **P-11 `test(hr): walk leave, dismissal and the registers (BP-HR-41, -51, -52) and flip their status`**. Files: rows `BP-HR-41.json`, `-51.json`, `-52.json`, scenarios `BP-HR-41-dismissal-ui.json`, `BP-HR-52-leave-ui.json`, generated `hr.json`, `hr.md` (7 files). Closes: BP-HR-41, -51, -52. AFTER P-01. Risk: low. Size: about 150 lines. MiniMax.
- **P-12 `feat(hr): approve the contract with its number and post it to the contract register`**. Files: `lib/letflow/modules/hr/hiring.ex`, `lib/letflow/modules/hr/registers.ex`, `lib/letflow/modules/hr/router.ex` (one approve route), `test/letflow/modules/hr/contract_approval_test.exs` (planned), route-count pins, `docs/bp/hr/rows/BP-HR-32.json`, `BP-HR-34.json`, generated `hr.md` (8 files). Closes: BP-HR-32 (backend), BP-HR-34 (the contract register is no longer empty). AFTER T-4431 (who may approve: the module approval route of T-4431 may apply) and AFTER P-02, P-06 (router chain). Touches the approval and who signs a contract: Sonnet. Risk: medium. Size: about 420 lines.
- **P-13 `feat(web): approve the contract on the hiring panel`**. Files: `web/src/modules/hr/HrHiringPage.tsx`, `hr.api.ts`, `hrContractApproveMessages.ts` (planned), `__tests__/hrHirings.test.tsx`, `test/uat/browser/BP-HR-32-contract-ui.json`, harness fixture (6 files). Closes: BP-HR-32 (screen half). AFTER P-12 (the route). Risk: low. Size: about two and a half hundred lines. MiniMax.
- **P-14 `feat(hr): own open hiring processes, filter by who started them`**. Files: `lib/letflow/modules/hr/hiring_process.ex`, `router.ex` (a `mine=true` query on `GET /hirings`, `router.ex (line 652)`), `test/letflow/modules/hr/hiring_mine_test.exs` (planned), `docs/bp/hr/rows/BP-HR-73.json` (4 files). Closes: BP-HR-73 (backend half). AFTER P-12 (router chain). Risk: low; the "own" meaning is an assumption (section 1). MiniMax.
- **P-15 `feat(web): My open HR processes panel on the home page, with Continue`**. Files: a home page panel file, `web/src/modules/hr/hrOpenProcessesPanel.tsx` (planned), `hr.api.ts`, messages file, test, harness fixture (6 files; the home page file is a core file that this analysis did not locate: the task starts by finding it, and returns FAIL if it needs more than 8 files). Closes: BP-HR-73. AFTER P-14. Risk: low. Size: about 300 lines. MiniMax.
- **P-16 `test(hr): walk the install, the role grant and the signer (BP-HR-01, -02, -04) and flip their status`**. Files: `test/uat/processes/BP-HR-01.json` (planned), `test/uat/browser/BP-HR-02-role-grant-ui.json`, `test/uat/browser/BP-HR-04-hr-signer.json`, rows `BP-HR-01.json`, `-02.json`, `-04.json`, generated `hr.json`, `hr.md` (8 files). Closes: BP-HR-01, -02, -04. AFTER P-01. Touches role grants and the signer: Sonnet. Risk: medium (a role grant on a QA tenant; the cleanup must restore the grants). Size: about 250 lines.

## 3. Order of the owner and summary table

Order: (1) entity screens: P-02, P-03, P-04; (2) print forms and calendar: P-05, P-06, P-07, P-08, P-09; (3) leave, dismissal, registers, install and roles: P-10, P-11, P-12, P-13, P-14, P-15, P-16. P-01 first as hygiene. Within a group the independent tasks come first (P-01, P-04 after P-01, P-07).

| Proposal | Title (short) | Closes rows | Files | Independent / after | Risk | Size | Model |
|---|---|---|---|---|---|---|---|
| P-01 | docs: rows 01, 04, 25, 51, 82 corrected | none (text) | 7 | INDEPENDENT | low | ~120 | MiniMax |
| P-02 | feat(hr): history of one order | 23 | 7 | AFTER T-4431 | medium (route) | ~250 | MiniMax |
| P-03 | feat(web): order history section | 23 | 6 | AFTER P-02 | low | ~300 | MiniMax |
| P-04 | test(hr): walk 03, 22, 24 | 03, 22, 24 | 8 | AFTER P-01 (generated files) | low | ~150 | MiniMax |
| P-05 | test(hr): walk 35, 82 | 35 (82 after P-10) | 5 | AFTER P-01 | low | ~100 | MiniMax |
| P-06 | feat(hr): calendar print routes and template | 95 | 8 | AFTER P-02 (router chain) | low | ~400 | MiniMax |
| P-07 | feat(web): calendar page, take-over | 91 | 8 | INDEPENDENT | low | ~440 | MiniMax |
| P-08 | feat(web): calendar writes and print button | 92, 93, 94 | 8 | AFTER P-07, P-06 | low | ~450 | MiniMax |
| P-09 | test(hr): walk the calendar | 91 to 95 | 8 | AFTER P-06, P-07, P-08 | low | ~300 | MiniMax |
| P-10 | feat(hr): transfer order form | 81 (82 with P-05) | 8 | AFTER P-03 | low | ~420 | MiniMax |
| P-11 | test(hr): walk 41, 51, 52 | 41, 51, 52 | 7 | AFTER P-01 | low | ~150 | MiniMax |
| P-12 | feat(hr): contract approval, register posting | 32, 34 | 8 | AFTER T-4431, P-02, P-06 | medium (approval) | ~420 | Sonnet |
| P-13 | feat(web): approve the contract | 32 | 6 | AFTER P-12 | low | ~250 | MiniMax |
| P-14 | feat(hr): own open hiring processes | 73 | 4 | AFTER P-12 | low | ~150 | MiniMax |
| P-15 | feat(web): My open HR processes panel | 73 | 6 | AFTER P-14 | low | ~300 | MiniMax |
| P-16 | test(hr): walk install, roles, signer | 01, 02, 04 | 8 | AFTER P-01 | medium (roles) | ~250 | Sonnet |

Tasks that touch authorization, roles or the signer (Sonnet): P-12 and P-16. Rows with no proposed code task because none was found missing: 03, 22, 24, 35, 41, 51, 52 (walk only).

## 4. What was not checked

- The bodies of the existing browser scenarios were not read to the end; "the walk is recorded or not" comes from the row texts and from the file listing of `test/uat/browser`.
- `HrOrderForms.tsx` was searched by kind names only; the bonus form (BP-HR-25) is not confirmed to carry employee-and-amount lines.
- The home page file for BP-HR-73 was not located.
- The unit and position pickers for the transfer form were not searched.
- Nothing was run: no test, no `bp_check`; the generated files were not touched.
