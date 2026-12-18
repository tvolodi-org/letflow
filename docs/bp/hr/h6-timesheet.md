# HR slice H6: the timesheet (design, HR build slice 11, D-276)

Written 10 Dec 2026 by the business analyst (task T-4382). **A design page: docs only, no code, nothing installed, no tenant
created.** Owner decisions: D-276 (the HR build starts; the timesheet is built from the owner's sample and the form is a tenant
template or setting; no questions to the owner: the BA decides by the documents and the sample and marks UNVERIFIED what it
cannot read), D-268 item 4 (codes are a translation table) and item 5 (print forms are tenant templates), D-267 (В4: the
timesheet is specified), D-261 (the owner's files are read in place only: no name, number or personal data of a person is
copied here), D-277 (masking, encryption and reveal are postponed: nothing in this slice is masked or encrypted). Audit row:
[hr-audit-2026-12.md](hr-audit-2026-12.md) section 1.2 and section 2 row 11. Specification it builds on:
[first-slice.md](first-slice.md) "H6 timesheet, specified", [processes.md](processes.md) 2.2 (steps T1 to T4),
[entities.md](entities.md) 1.9 and 1.12, [controls.md](controls.md), [uat-outlines.md](uat-outlines.md) U-4. Read against the
trunk at commit d9a3ff8bc. Process rows: BP-PLATFORM-60 to BP-PLATFORM-63 in `docs/bp/platform.json` (status `partial`).

**The question "does the officer's own form match the sample?" (audit section 3 question 3) is CLOSED by D-276:** the owner
answered "built from the sample; the form is a tenant template/setting; no more questions". The default form below is the
sample's layout; a tenant that wants another layout edits its copy of the template (section 5).

## 0. What H6 delivers, in one paragraph

For each month the Chief HR Officer opens a month sheet: one row per employee who works in that month, one cell per day. Every
cell is filled by the system from the working calendar of the tenant's country and from the approved HR orders (leave, business
trip, work on a day off, overtime, dismissal); the officer corrects a cell with a typed reason; the sheet shows the totals and
the norm of the month; the officer closes the month (the sheet is frozen with the codes table of that day) and prints it for the
paper signatures "prepared by" and "head". A closed month refuses every change until it is reopened with a reason that stays in
its history. Three order kinds feed the sheet and are built here: work on a day off or holiday (series К), overtime (series К),
business trip (series П). Payroll stays out: hours are shown, not paid (README scope).

## What the platform already has for this

Read on 15 Dec 2026 (web task H6-4) at `origin/main` b9b33afdd (the tip of the product trunk after the merge of
the hirings screens) and re-read on 16 Dec 2026 at `origin/main` 23df6cfa1 (the tip after the merge of the HR role
grants, T-4555): every pointer below was re-read in that revision and in the tree this branch ships, and holds
there. Two modules compared for each problem that exists elsewhere.

- Month grid: the calendar `web/src/components/ui/CalendarGrid.tsx`, used by the maintenance calendar (`web/src/modules/maintenance/MaintenanceCalendarPage.tsx`). **Deviates because** its properties (`web/src/components/ui/CalendarGrid.tsx`) take one month and `renderDay(iso)`, and it lays the days out in weeks (`monthCells`, `web/src/components/ui/CalendarGrid.tsx`): it has no row dimension, so it cannot carry employees by days. **Reused:** the platform table `DataTable` (`web/src/components/ui/DataTable.tsx`), one row per employee, one column per day.
- Document lists: the HR order register (`web/src/modules/hr/HrOrdersPage.tsx`) and the asset cards (`web/src/modules/assets/AssetCardsPage.tsx`) are a list with a record panel (`ListDetail`). **Deviates because** the sheet is one document per month, picked by year and month, not a list of records (screen design accepted by the operator, 15 Dec 2026).
- Print: the print menus of stock (`web/src/modules/stock/forms/OfficialFormMenu.tsx`) and assets (`web/src/modules/assets/documents/AssetFormMenu.tsx`). **Reused:** their parts, `PortalMenu` (`web/src/components/ui/PortalMenu.tsx`) and `usePdfDownload` (`web/src/hooks/usePdfDownload.ts`), in the HR print menu `HrPrintMenu` (the HR module does not import another module). The routes and the template are row H6-5.
- Access: **Reused:** the permission `HrAccess`; the screen checks the permission only, never a role name. No approval route and no process step (owner, 15 Dec 2026).
- baseline: 1 (access by permission) followed by the screen; baseline: 3 (no sign screen) followed; baseline: 6 (history tab) followed; baseline: 7 (one way) followed; baseline: 9 and 10 (KZ words, three languages, 390 px, printable) followed.
- baseline: 2 (list and panel) DEVIATES because a month sheet is one document, not a list of records (operator, 15 Dec 2026).
- baseline: 5 (search, filter, sort) DEVIATES because the sheet is the whole month, filtered by year and month and ordered by full name (decision D3, section 8), with no row cap.

## 1. Sources and practice (D-251, D-252)

**Practice followed:** working time is recorded per employee per day by KIND of time, worked time as a number of hours and
absences by a letter code; the record is derived from approved personnel documents and the working calendar; a monthly sheet
with a legend of the codes is closed and signed by the person who prepared it and the head. This is the practice of the T-13
family of timesheet forms and of the sample.

| # | Source | What it gives this design | Mark |
|---|---|---|---|
| S3 | The owner's sample timesheet workbook (outside every repository; read IN PLACE on 10 Dec 2026, nothing copied) | the layout: an instruction sheet, one sheet per month, a holidays sheet; per month the organisation line, the title with month and year, the norm (working days and hours of a 40-hour week) under the title; columns: row number, full name, position, one column per day with the weekday under the day number; totals per row: days (count of hour cells), hours (sum of hour cells), and the counts of the codes О, Б, К, Н; up to 15 employee rows; the legend of eight codes; weekends and holidays coloured; two signature lines "prepared by" and "head" | verified from the example |
| S3b | The owner's example orders of the three kinds (same folder, read in place; kinds and field names only) | work on a day off: a list of dates with hours per date, series К; overtime: a date, hours with two decimals, the basis "the employee's consent of date", series К; business trip: from, to, destination, purpose, the number of calendar days, the daily allowance rate typed, series П; each ends with the director's signature and "acquainted" lines | verified from the example |
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015: Art. 79 (records of working time; the employer sets the form), the articles on overtime limits and on work on days off | the employer owns the form; overtime needs consent | **UNVERIFIED**: the official text was not read (README "Legal claims") |
| S7 | Unified form T-13 "Timesheet" of the Russian Federation (State Statistics Committee resolution No. 1 of 5 Jan 2004) | the family of the form: per-day cells, kind codes, totals, two signatures | **UNVERIFIED**: cited from the BA's knowledge, not opened in this task |
| S8 | smena24.kz/blog/tabel-ucheta-rabochego-vremeni-2026 (read 7 Dec 2026, README S3) | the same layout and codes as the sample; the 2026 norm | a commercial blog, UNVERIFIED |

### CORE (as in the books)

- One record per employee per day, by KIND of time; the system stores the kind, never the code (codes table design,
  [codes-table.md](codes-table.md) section 2).
- The record derives from approved documents and the calendar; a manual change of a derived day carries a reason.
- A month is closed and signed; a closed month is not changed silently: reopening leaves a trace.
- The sheet shows the norm of the month and the totals, and carries the legend of the codes it uses.

### TENANT CUSTOMIZATION (what a tenant may change; all upgrade-safe, kept in the tenant)

| Point | Where it lives | Default |
|---|---|---|
| The printed layout of the sheet | the tenant's copy of the default template `hr_timesheet` (official-form templates, `lib/letflow/documents/official_form_templates.ex` `copy_default` `active_for_print`) | the sample's layout (section 5) |
| The code, legend and "counts as worked / in totals" flags of each kind | the codes table (slice 5, [codes-table.md](codes-table.md)) | the KZ defaults of that page |
| Hours of a working day and the working week | HR module setting `timesheet.hours_per_day` (planned) | 8 (five-day week Mon to Fri, A-11) |
| Rounding of hours (В7) | HR module setting `timesheet.hours_rounding` (planned): `0.01`, `0.25`, `0.5` or `1` | `0.01` (two decimals, as the overtime example writes hours) |
| Warn or refuse at close when an order is still open | HR module setting `timesheet.close_with_open_orders` (planned): `warn` or `refuse` | `warn` (processes.md 2.2: "shown with a warning before closing") |

The module settings live in the HR module's tenant row (`tenant_modules.settings`), as the HR role grants live there now
(T-4555, owner D-276 point 1: the key `role_grants` of that row holds `role => [permission]`; h1-module-shell.md section 3.2
keeps the design record of the officers list this replaced). The allowed tenant setting keys
(`lib/letflow/identity/tenant_settings.ex`) are NOT extended: they are platform settings, these are HR settings.

NOT changeable by a tenant: the list of kinds (system-fixed, D-268), the rule that a closed month refuses changes, the reason
required for a correction and for a reopening. A tenant that wants another rule there asks for a core change (none is asked).

## 2. Rule of thumb (D-223) for each flow

| Flow | Side of the rule | Why |
|---|---|---|
| Derive the cells of a month (calendar + approved orders) | function, run at every read of an open month | no human inside; a high volume per employee-day never runs one process per record |
| Correct a cell, close a month, reopen a month | document form with a state (open, closed), not a process (refinement 1) | one form, one person, no routing, no waiting |
| Work on a day off, overtime, business trip order | business process (the H2 order engine: draft, approval per the module's approval setting, number at approval) | a human decision (the approval) |
| Print | function (template render) | no human decision |

## 3. Data (planned; names follow the codes-table page and the H1 page)

### 3.1 Registers (D-225: registers, not ledgers)

| Type (planned) | One row = | Fields | Written when |
|---|---|---|---|
| `hr_time_record` (register, not a ledger) | one kind of time of one employee on one day from ONE source | employee card id, date, kind (from the codes table's kind list), hours (0 to 24, two decimals, null for a kind without hours), source (`order` with the order id, or `correction` with the reason and the actor) | an order of a kind that writes time is APPROVED (the approve event, D-225): one row per day it covers; a correction is saved |
| `hr_timesheet_month` | one month of the tenant | year, month, state (`open`, `closed`), closed by, closed at, the frozen sheet (the computed cells, the norm and the totals at close), the codes snapshot (`Letflow.TimeCodes.snapshot/1`, codes-table.md section 5), the history (close and reopen events, each with actor, time and, for a reopen, the reason) | the first read of a month creates it as `open`; close and reopen change it |

The calendar days are NOT stored as rows: they are computed at read time from the working calendar
(`lib/letflow/country_pack/working_calendar.ex` `working_day?` `working_days_in_month`, the day kinds at ).
So a calendar correction of an open month shows at once; a closed month keeps its frozen sheet.

### 3.2 How a cell is computed (decision D2, the BA's, from processes.md 2.2 and A-10)

For an employee and a day, in this order, the first that applies wins:

1. a `correction` row of that day (the officer's word);
2. the `order` rows of that day (approved orders only). Two orders of DIFFERENT kinds on one day (for example a trip and a
   leave) are a CONFLICT: the cell shows both kinds and a conflict mark; the month cannot close until the officer saves a
   correction for that cell (processes.md 2.2: "the officer chooses"). Work on a day off and overtime ADD to the day's kind:
   the cell shows the day's kind and the extra hours (an overtime of 2 hours on a worked day shows the day's hours and "+2"
   under the overtime code);
3. the calendar: a working day gives `worked_day` with `timesheet.hours_per_day` hours; a shortened working day
   (a pre-holiday day, if the country calendar marks one) gives `shortened_day`; a weekend gives `day_off`; a public holiday
   gives `public_holiday`; a transferred day follows its transfer kind;
4. a day before the hiring date or after the dismissal date of the employee (from the H1 card and the H3/H4 assignment) is
   EMPTY (no kind, not counted).

An employee is a row of the month when the card status is `working` on at least one day of the month (hired on or before the
last day, not dismissed before the first day). Rows are ordered by full name (decision D3; the sample numbers its rows).

### 3.3 Totals and norm (the sample's columns, through the codes table)

- **Days**: the number of cells whose kind "counts as worked" (codes table flag) and has hours. **Hours**: the sum of those hours
  plus the overtime and day-off-work hours.
- **One count per kind flagged "in totals"** (codes table flag); the KZ default flags О, Б, К, Н as the sample does.
- **Norm** under the title: working days of the month from `working_days_in_month` and hours = days x `timesheet.hours_per_day`
  (minus one hour per shortened day, if the calendar marks them: UNVERIFIED rule, S1 not read; UAT assumption, to be confirmed
  by the process owner).
- Rounding: every hours value is rounded by `timesheet.hours_rounding` when it is saved, not when it is printed.

## 4. Steps, rules and refusals

### 4.1 The month sheet (BP-PLATFORM-60, processes.md T1)

| Step | Actor (permission) | Screen | Route | Function | Result |
|---|---|---|---|---|---|
| open a month | Chief HR Officer (`HrAccess`, `lib/letflow/api/authorization.ex`) | `hr/timesheets` (month and year picker, the grid) | `GET /api/v1/modules/hr/timesheets/:year/:month` | `Letflow.Modules.Hr.Timesheets.sheet/4` (derive 3.2, totals 3.3, warnings) | the grid with codes through `Letflow.TimeCodes.code_for/2`, the norm, the totals, the warnings (open orders, conflicts, kinds with no code) |
| correct a cell | same | cell dialog: kind (a list of kinds shown by their names), hours, reason (required) | `POST /api/v1/modules/hr/timesheets/:year/:month/corrections` | `Timesheets.correct/5` | an `hr_time_record` row with source `correction`; the change-log line |
| remove a correction | same | cell dialog, "Back to computed" | `DELETE /api/v1/modules/hr/timesheets/:year/:month/corrections/:id` | `Timesheets.uncorrect/5` | the cell is computed again; the change-log line |
| close the month | same | "Close month" button, a confirmation that lists the warnings | `POST /api/v1/modules/hr/timesheets/:year/:month/close` | `Timesheets.close/4` (checks, freeze, `TimeCodes.snapshot/1`) | state `closed`; the frozen sheet; a history line |
| reopen the month | same | "Reopen" button, reason (required) | `POST /api/v1/modules/hr/timesheets/:year/:month/reopen` | `Timesheets.reopen/5` | state `open`; a history line with the reason |
| print | same | "Print" button (filled), "Print empty" (A-4) | `GET /api/v1/modules/hr/timesheets/:year/:month/print` (planned, H6-5: not served yet) | `OfficialFormTemplates.active_for_print/3` (`lib/letflow/documents/official_form_templates.ex`) with the sheet (frozen if closed) | the sheet for the paper signatures |
| see the history | same | tab "History" of the month | `GET /api/v1/modules/hr/timesheets/:year/:month/history` | `Timesheets.history/3` | close and reopen events with actor, time, reason; corrections with old and new value |

The functions of the table are the built ones (H6-1 and H6-2, T-4412 and T-4413, on the trunk of 15 Dec 2026): the module is
`Letflow.Modules.Hr.Timesheets`, and every function of it that writes takes the actor in its options (`%{actor_id: ...}`).

Refusals (each names its field; planned reasons):

| Rule | Reason |
|---|---|
| a correction or a removal in a `closed` month | `timesheet_month_closed` |
| a correction without a reason, or a reason over 500 characters | `reason_required`, `reason_too_long` |
| a correction for a day outside the employee's employment (3.2 item 4) | `day_outside_employment` |
| hours below 0 or above 24 on one day (all kinds of that day together), or hours on a kind that takes none | `hours_invalid` |
| close while a cell is in conflict | `timesheet_conflict` (names the employee row and the day) |
| close while a kind used in the month has no code in the codes table (`TimeCodes.missing/2`) | `time_code_missing` (names the kinds) |
| close while an order with a day of the month is not approved and the setting is `refuse` (with `warn` the confirmation lists it and the close goes on) | `order_open_in_month` |
| close of a month whose working calendar is missing (`covers?`, `lib/letflow/country_pack/working_calendar.ex`) | `calendar_missing` |
| close of a month that has not ended yet (UAT assumption, to be confirmed by the process owner: a month is closed on or after its last day) | `month_not_ended` |
| reopen without a reason | `reason_required` |
| a caller without `HrAccess` (the tenant administrator holds no HR grant until he grants the atom to a role) | the platform's forbidden answer on the month routes; a correction id of another tenant or unknown is the same not-found (INV-5); nothing changes |

### 4.2 The three orders (BP-PLATFORM-61, 62, 63; processes.md T2, T3, T4)

Each is an order KIND of the H2 order engine (draft, approval per the HR module's approval setting, the number of its series at
approval, the print, the cancelling order of processes.md 2.6). H6 adds to each kind: its form fields, its checks and its
effect at approval (writes `hr_time_record` rows) and the reversal of that effect when a cancelling order is approved.

| Kind | Series | Form fields (from S3b, kinds of fields only) | Effect at approval | Checks (refusal reasons, planned) |
|---|---|---|---|---|
| Work on a day off or holiday (T2) | К | employee(s), a list of dates each with hours, the basis text (reason of the work), "with consent" tick | one `holiday_work` row per date with its hours | each date is a day off or a holiday in the calendar (`working_day?` false), else `date_is_working_day`; hours above 0 and at most 24 (`hours_invalid`); at least one date (`dates_required`) |
| Overtime (T3) | К | employee, date, hours (two decimals), the basis "the employee's consent of date" (typed, required) | one `overtime` row | hours above 0 (`hours_invalid`); the consent text present (`consent_required`); over 2 hours a day or 12 hours a month: a WARNING on the form, not a refusal (S1 limits UNVERIFIED; UAT assumption, to be confirmed by the process owner) |
| Business trip (T4) | П | employee, destination, purpose, from, to, the daily allowance rate (typed text: payroll is out) | one `business_trip` row per calendar day from "from" to "to" inclusive; the form shows the count of calendar days | to on or after from (`period_invalid`); destination present (`destination_required`) |

Overtime warning: the order form warns over 2 hours on one day. The monthly half (12 hours a month) is not built yet: it needs the
time rows of the month, which come with the effects of the order kinds (task T-4447).

Common to the three (decision D5): the approval of an order that has a day in a CLOSED month is refused
(`timesheet_month_closed`): the officer reopens the month with a reason first. The same holds for the approval of the
cancelling order of such an order. A pending order with a day of an open month shows in the month's warnings (4.1).

The existing leave order (H5) and dismissal order (H4) write their rows through the same register: H6 gives them the writer
`Timesheets.record_order_days/3` and its reversal; H5 and H4 call it (if they are built before H6, H6-2 adds the calls).

## 5. The form as a tenant template (D-268 item 5, D-276)

The module ships ONE country default template `hr_timesheet` for KZ (Russian first; Kazakh later, README scope), built on the
sample's layout (S3): organisation line; title "Timesheet for <month> <year>"; the norm line under the title; columns row number,
full name, position, days 1 to 28..31 with the weekday under each day, the totals Days and Hours and one column per kind flagged
"in totals"; weekends and holidays shaded; the legend of the codes USED in the month (`TimeCodes.legend_for/2`, frozen with the
snapshot for a closed month); the two signature lines "prepared by" and "head" (the head = the Company signer valid on the last
day of the month, H1 section 4.4). The tenant copies the default (`copy_default`) and edits its copy on the existing admin screen
`admin/official-forms` (`web/src/router.tsx::admin/official-forms -> OfficialFormTemplatesPage`); the data of the sheet cannot be changed by the template.

**Check for the build (UNVERIFIED here):** whether the template mechanism can render a table with a variable number of day
columns and per-row totals (`lib/letflow/documents/form_template/fields.ex` `catalog` lists the fields a form reaches; a
repeating row block with 31 columns was not found in this read). If it cannot, the build task H6-5 adds a "timesheet grid" block
to the template renderer as a CORE change of the print module, and says so (D-252 item 2: a missing extension point, the option
named, not done silently). The empty print (A-4) is the same template with the cells empty and the employees listed.

Rows per page: the sample holds 15 employee rows; the default template repeats the header on every page and puts the legend and
the signatures after the last row (decision D6; UAT assumption, to be confirmed by the process owner).

## 6. Browser scenario outlines (D-275; one file per screen, written by the web build task)

Each becomes `test/uat/browser/BP-PLATFORM-<n>-<name>.json` in the format of `docs/bp/uat-browser-scenario-format.md`, played by
the generic driver; its first nightly verdict goes to the PM. The files are written in the build task that adds the screen
(the format checks every label against the catalog, and the labels do not exist yet). Tenant: the HR acceptance tenant (sss-co,
created when H1 is ready, D-265): **BLOCKED-by-environment until that tenant exists** (the screen of H6-4 is built; the print
route of H6-5 and the order forms of H6-6 are not). Actor: the tenant administrator of that tenant (the inputs
`tenant_admin_username` and `tenant_admin_password`); the HR permission is a permission of a ROLE (owner D-276 point 1: there
is no parallel list of HR officers any more, BP-HR-02), so the run grants `HrAccess` to the Tenant administrator role the
acting user holds and puts the grants of that role back in its cleanup; no step is written for an actor that does not exist.
Data: invented ("Employee A"), created by the API steps of the
file and cleaned by them. Values are read at the start (the month's norm, the computed cell), never hard-coded.

| Planned file | Steps (business words) | Expected |
|---|---|---|
| `BP-PLATFORM-60-hr-timesheet-ui.json` | API: grant the HR permission to the Tenant administrator role (the HR access follows the role, owner D-276 point 1) and read the grants of that role back; API: create Employee A working since before the month; open "Timesheet" for a past open month; read the cell of a working day and of a weekend; correct one working day to sick leave with a reason; save; close the month; try to correct another day; reopen without a reason; reopen with a reason; open "History"; print | the cells show the codes of the codes table; the correction shows its code and the totals move by one day; the closed month refuses the change with a readable sentence; reopen without a reason is refused; History shows close and reopen with the reason; the print opens. Cleanup: dismiss Employee A, leave the month open as it was at the start, put the permissions of the role back |
| `BP-PLATFORM-61-hr-weekend-work-order-ui.json` | create a work-on-a-day-off order for Employee A with two dates that are days off; approve it; open the month | the two cells show the holiday-work code and the hours; a date that is a working day is refused on the form. Cleanup: a cancelling order (H2) |
| `BP-PLATFORM-62-hr-overtime-order-ui.json` | create an overtime order with hours with two decimals and the consent text; approve; open the month | the day shows the overtime hours beside the day's kind; without the consent text the order is refused. Cleanup: a cancelling order |
| `BP-PLATFORM-63-hr-business-trip-order-ui.json` | create a trip order over four calendar days; approve; open the month | the form shows four calendar days; four cells show the trip code; "to" before "from" is refused. Cleanup: a cancelling order |
| refusal step (one per group) | a tenant user without `HrAccess` opens the timesheet address directly | the not-allowed page; nothing changed |

## 7. Build tasks of the slice (order, files, size; each under about 500 lines and 15 files)

| # | Task (planned title) | Files (planned) | Needs | Size |
|---|---|---|---|---|
| H6-1 | feat(hr): the time register and the month sheet read: `hr_time_record`, `hr_timesheet_month`, the derivation of 3.2, totals and norm of 3.3, the two module settings | `lib/letflow/modules/hr/timesheets.ex`, `priv/modules/hr/entity_definitions/hr_time_record.json`, `.../hr_timesheet_month.json`, the hr pack line, tests | H1 (module, cards, `HrAccess` edge), the codes table B1 (`TimeCodes`) | ~450 lines, ~6 files |
| H6-2 | feat(hr): corrections, close (with the snapshot) and reopen, history; the month routes; `record_order_days/3` and its reversal; the H4/H5 calls if they are on main | `timesheets.ex`, the hr router, tests incl. the INV-10 cross-tenant negative test of each new route and the forbidden case of the administrator not in the list | H6-1 | ~450 lines, ~5 files; moves the route-count pins |
| H6-3 | feat(hr): the three order kinds (work on a day off, overtime, business trip): forms, checks, effects at approval and the reversal by the cancelling order; the closed-month refusal at approval | order kind definitions under `priv/modules/hr/`, the kind handlers, tests | H6-2, H2 (order engine, series К and П) | ~450 lines, ~8 files (split per kind if it grows) |
| H6-4 | feat(web): the Timesheet screen (grid, cell dialog, close, reopen, history) + `BP-PLATFORM-60` browser file | `web/src/modules/hr/` page, hook, messages en/ru/kk, navigation, tests, the browser file, the screenshot matrix | H6-2, the H1 web shell (W1) | ~500 lines, ~10 files |
| H6-5 | feat(hr): the KZ default template `hr_timesheet` (filled and empty) and the two print routes the screen of H6-4 already calls, `GET /api/v1/modules/hr/timesheets/:year/:month/print` and `GET /api/v1/modules/hr/timesheets/print-empty`; the grid block in the renderer if section 5's check says it is missing (then flagged as a core change of the print module) | `priv/country_pack/KZ/` template file and `pack.json` `print_forms` line, `priv/print_forms/messages.json`, the print route, tests | H6-2 | ~400 lines, ~6 files |
| H6-6 | feat(web): the three order forms on the H2 order screen + `BP-PLATFORM-61/62/63` browser files | `web/src/modules/hr/` order form sections, messages, tests, three browser files, shots | H6-3, the H2 web order screen | ~450 lines, ~10 files |
| H6-7 | docs(bp): BP-PLATFORM-60..63 to `implemented` with their code_refs and browser files | `docs/bp/platform.json`, `docs/bp/platform.md` | H6-4, H6-5, H6-6 merged; the tenant sss-co and its tenant administrator account exist | small |

Order: H6-1, H6-2, then H6-3 / H6-4 / H6-5 in parallel (H6-3 and H6-5 both touch the hr router: give H6-5 `after` H6-3), then
H6-6, then H6-7. Every backend task is a tenant-data path: security review, and the route-count and scope pins
(`length(snapshot) ==`) move with each new route.

## 8. Decisions taken here (for the PM; D-276: no question to the owner)

1. **D1** The form is the sample's layout as the KZ default template; the tenant's own layout is its copy of the template
   (section 5). The audit's open question 3 is closed by D-276.
2. **D2** Calendar days are computed, not stored; order days and corrections are stored rows; a correction wins over an order,
   an order over the calendar; two different absence kinds on a day are a conflict that blocks the close (3.2).
3. **D3** The rows of a month are the employees working on at least one day of it, ordered by full name.
4. **D4** Hours per day (8) and rounding (two decimals) are HR module settings; the platform tenant settings are not extended.
5. **D5** A closed month refuses corrections and the approval of an order (or its cancelling order) with a day in it; reopen
   with a reason first.
6. **D6** Page break every 15 rows with the header repeated: UAT assumption, to be confirmed by the process owner.
7. **D7** Overtime limits are a warning, not a refusal, because the article text was not read (S1 UNVERIFIED).
8. **D8** A month closes only after its last day: UAT assumption, to be confirmed by the process owner.
9. **D9** The BP rows sit in `docs/bp/platform.json` (BP-PLATFORM-60 to 63), as the H4 and H7 designs do, because the map has no
   `hr` area yet; the numbers leave a gap above the ids the open HR design branches hold (49 to 53) so that parallel tasks do not
   collide.

## 9. Not in this slice

Payroll and the pay of overtime or trips (README scope); the expense report of a trip (processes.md T4: "later"); the yearly
entry screen of the working calendar (audit 1.2: no task yet); a director's read of his own timesheet line (H7); the employee's
own view (later, A-34); file export of the sheet (A-15: later); Kazakh template text. Postponed by the owner (D-277, 10 Dec 2026),
not part of H6: masking of personal fields, encryption at rest, a reveal action, a read log of personal fields, the P-2 slice.
