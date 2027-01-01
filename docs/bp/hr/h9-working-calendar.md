# HR slice 9 design: H9, the working calendar (the company schedule, the public holidays, the transfers of working days)

Task T-4590, written 15 Dec 2026 by the business analyst (owner D-276: the HR build starts now, no questions to the owner; where a
source cannot be read the BA decides and marks it UNVERIFIED, and the PM is told afterwards). **Design only: no code, no tenant, no
module installed, nothing run on QA.** Place in the order of work: `hr-audit-2026-12.md` section 1.2, the row "Working calendar per
country" (`docs/bp/hr/hr-audit-2026-12.md`, the row that ends "entry screen: no task yet") and section 2. Rules: `entities.md` 1.9
(the working calendar bullet, `docs/bp/hr/entities.md`), 1.12 (the print form is a tenant template with a country default);
`README.md` A-11 (`docs/bp/hr/README.md`: one company work schedule, the holidays and the transfers entered once a year by the
Chief HR Officer); `first-slice.md` H6 (the timesheet derives the cells from the calendar); `controls.md` sections 3 to 5.

**Code read on the trunk of 18 Dec 2026** (the trunk moved since the first draft of this page: the permissions and the route table of
the HR module now live in the module's access file `priv/modules/hr/access.json`, and the HR print forms of the web in
`web/src/modules/hr/hrPrintForms.ts`; every `file:line` below was opened on that trunk).

**Owner correction of 15 Dec 2026 (applied here).** This slice is the **ENTITY slice**: plain data. The list and the card live on the
ONE ListDetail (the forms in the panel), the create, the edit, the delete (a row of the company's own calendar) and the cancel, the
take-over of the country's default, the print buttons and the KZ default print template. **No effect on other records** (the calendar
writes nothing into a timesheet, an order or a card), **no approval route**, **no process steps** (those are the WORKFLOW slice, p3).
**No flag and no permission change** (D-277): the rows are read and written under the existing `:HrAccess` of the Chief HR Officer.

**Personal data.** The calendar holds no personal data (dates and day names); no masking, no encryption and no read log are part of
it (D-277).

## 1. What the slice delivers, and what it does not

| Part | Rule and source | Who |
|---|---|---|
| A. The calendar of a year | the company enters the public holidays and the transfers of working days of a year once a year; the country default is the starting point (A-11; `entities.md` 1.9) | Chief HR Officer |
| B. The screen | ONE ListDetail: the list holds the days of the year, the panel holds the day (the card) and the create/edit forms; the shared month grid (`web/src/components/ui/CalendarGrid.tsx`) is the read-only month view of the same list | Chief HR Officer |
| C. The write actions | open a year (take the country's default over), create (a holiday, a shortened day, a day off moved, a weekend worked instead), edit, delete (a row of the company's own calendar), cancel (a row that stays, marked cancelled) | Chief HR Officer |
| D. The print | the calendar of a year prints with the KZ default template `hr_working_calendar` (filled and empty), a tenant copy editable like every other template (D-268) | Chief HR Officer |

Out of this slice (said so that nobody builds it here): the **WORKFLOW slice (p3)** — the approval of the calendar, the process steps,
the effect of a published calendar on a timesheet month, the switch of the two readers onto the tenant's rows (section 7); the **6-day
week and the extra working days** (a deviation of the platform, section 3.4); the **tenant's own print template editor** (it exists:
`OfficialFormTemplates`); the payroll and the accounting (out of the specification).

## 2. What the platform already has for this

### 2.1 The two modules compared

The working calendar touches two modules of the platform. They are compared here, because the slice reuses one of them and deviates
from the other.

| | **`country_pack` (the country data pack)** | **`hr` (the HR module of the tenant)** |
|---|---|---|
| what it holds today | the table of the days of a country and a year: the public holidays and the transfers (`lib/letflow/country_pack/working_calendar.ex`), the four day kinds (`lib/letflow/country_pack/working_calendar.ex`), the file `priv/country_pack/KZ/working_calendar_2026.json` | the tenant's own HR rows: the employee card, the signers, the orders, the timesheet rows (`lib/letflow/modules/hr/`) |
| who writes it | the platform build (the file is read at compile time, `lib/letflow/country_pack/working_calendar.ex`) | the Chief HR Officer, in his own company |
| where the rows live | the platform's own files, the same for every tenant | the tenant's own schema (schema-per-tenant, INV-1) |
| how it is read | a pure function of a country and a date (`working_day?/2` at `lib/letflow/country_pack/working_calendar.ex`) | the tenant's routes under `:HrAccess` |
| the print | the country default templates (`priv/country_pack/KZ/pack.json`, the `print_forms` key) | the tenant's active copy of a template (`lib/letflow/documents/official_form_templates.ex`) |

**Verdict for the slice: the country pack is REUSED as the default and the source of the day kinds; the HR module is REUSED as the
owner of the rows and of the screen; the pure functions of the country pack DEVIATE, because they read the platform's table only
and cannot see the tenant's rows (section 7).**

### 2.2 The parts that are reused, and where each one is

| Need | What exists on origin/main (read) | Verdict |
|---|---|---|
| the four day kinds and their names | `public_holiday`, `day_off_moved`, `worked_instead`, `short_day` — the module doc `lib/letflow/country_pack/working_calendar.ex` ("a day off by law", "a weekday that is a day off because a holiday was transferred to it", "a weekend day that is a working day in exchange for a moved day off", "a working day shortened before a holiday"), the function `kinds/0` at `lib/letflow/country_pack/working_calendar.ex`, the atom table at `lib/letflow/country_pack/working_calendar.ex` | **Reused**: the same four kinds and the same names on the tenant's rows. A tenant does not get kinds of its own (the same rule as the kinds of time of the codes table, `docs/bp/hr/codes-table.md` (section 3)) |
| the country default of a year | the file `priv/country_pack/KZ/working_calendar_2026.json` — 20 rows of 2026: **16 `public_holiday`, 4 `day_off_moved` and NO `worked_instead`**; its own `source` line marks it UNVERIFIED | **Reused as the default**: it is the starting point the officer copies into his own calendar (section 4, D2). Its four moved days off stand alone (D3) |
| the "the tenant's own rows over a country default" pattern | the codes table of slice 5: the tenant table `time_codes` holds only the rows the tenant EDITED, the read merges them over the country default (`lib/letflow/time_codes/row.ex`, the migration `priv/repo/migrations/20261211010001_create_time_codes.exs`, the defaults `lib/letflow/time_codes/kinds.ex`) | **Reused for the shape** (the tenant table, the change-log line, the "reset to the default"), but **not for the merge rule**: this slice merges by the WHOLE YEAR, not per date (D1) |
| the calendar read in the timesheet | `lib/letflow/modules/hr/timesheets.ex` (`calendar_kinds/2`, the country rows of a year as a date-to-kind map), `lib/letflow/modules/hr/timesheets.ex` (`calendar_cell/2`, the kind of a day), `lib/letflow/modules/hr/timesheets.ex` (`working_days_in_month/3` of the country), `lib/letflow/modules/hr/timesheets.ex` (`calendar_missing` when the country has no rows of the year) | **Deviates** (section 7): the map is built from the tenant's rows AND the fallback of the cell and the count of the working days read the tenant's rows too — that is nine call sites in three files, not one line |
| the leave day count | `lib/letflow/country_pack/working_calendar.ex` (`leave_days/4`: the days of a span minus the `public_holiday` rows, or all the days when the setting `leave.public_holidays` is `counted`; the rule in the doc at `lib/letflow/country_pack/working_calendar.ex`); the call site `lib/letflow/modules/hr/leave.ex`; the setting itself is on main (`lib/letflow/identity/tenant_settings.ex`, the key in the allowed list at `lib/letflow/identity/tenant_settings.ex`) | **Deviates** (section 7): the excluded days come from the tenant's calendar; the rule, the setting and the three answers stay |
| the ONE list + detail shell | `web/src/components/ui/listDetail/ListDetail.tsx`; the HR screen that uses it: `web/src/modules/hr/HrEmployeesPage.tsx` (the list of the cards and the card in the panel, one route per record) | **Reused**: the calendar screen is the same shell, the same rule 2a (one record in the pane of the list) |
| the month grid | `web/src/components/ui/CalendarGrid.tsx` (read-only, one month, Monday first, `renderDay` per day; the moduledoc at `web/src/components/ui/CalendarGrid.tsx`: "the grid never writes and has no drag"; the month is `YYYY-MM`, `web/src/components/ui/CalendarGrid.tsx`); the screen that uses it: `web/src/modules/maintenance/MaintenanceCalendarPage.tsx` (prev/next month, the server's date as "today") | **Reused**: the calendar screen shows the same month view; the grid writes nothing, so the day is opened in the panel |
| the print of a form | the layout language `lib/letflow/documents/form_print.ex` (the block types `text`, `title`, `field`, `table`, `signature`, `proxy`, `boxed_pairs`, `annex_line`, `signature_table`, `page_break`), the message catalogue `priv/print_forms/messages.json`, the tenant's own copy (`lib/letflow/documents/official_form_templates.ex`), the HR templates already shipped (the list in `priv/country_pack/KZ/pack.json`) and the registry of the web (`web/src/modules/hr/hrPrintForms.ts`, the list of the module's forms; `hr_order_bonus` at `web/src/modules/hr/hrPrintForms.ts`) | **Reused** with one new KZ default template `hr_working_calendar` (section 6) |
| the hours of a working day | the setting `timesheet.hours_per_day` of the HR module (`lib/letflow/modules/hr/settings.ex` the default "8", the reader at `lib/letflow/modules/hr/settings.ex`) | **Reused**: the company schedule's hours are this setting; H9 does not add a second one |
| the permission and the route table of the module | `priv/modules/hr/access.json` (the permission `HrAccess`, kind `restricted`: no built-in role holds it; the tenant administrator grants it per role, BP-HR-02) and `priv/modules/hr/access.json` (the route table: every route with the permission that guards it) | **Reused**: the calendar's routes go into that file in the same change (section 3.5). This is NOT a permission change (D-277): the same `:HrAccess`, the same grant overlay |

### 2.3 What is NOT there (the gap this slice closes)

The audit row 1.2 of `hr-audit-2026-12.md` ends with "**entry screen: no task yet**" (`docs/bp/hr/hr-audit-2026-12.md`). The platform
today has the country table and the two read functions, but a company cannot enter its own calendar: the KZ pack has a file for 2026
only, and the H5 design already names the consequence — "the working calendar of 2027 is not on the trunk (only
the 2026 calendar file, `working_calendar_2026`); with the default `excluded`, every leave that touches 2027 is refused at approval
until the yearly calendar is entered" (`docs/bp/hr/h5-vacation.md`). This slice is the screen that enters it.

Update of 1 Jan 2027 (T-5635): the KZ pack now holds the 2027 country default too
(`priv/country_pack/KZ/working_calendar_2027.json`), so the take-over of 2027 copies it. The rows above describe the trunk
that this page read.

## 3. The screen

### 3.1 The ONE ListDetail

**The list pane holds the days of one year. The panel holds one day: its card, or the create form, or the edit form.** The route
names what the panel holds (`admin/hr/calendar`, `admin/hr/calendar/day/:id`, `admin/hr/calendar/new`), exactly as the employee
screen does (`web/src/modules/hr/hrRoutes.tsx::admin/hr` the `admin/hr` path, `web/src/modules/hr/hrRoutes.tsx::employees -> HrEmployeesRoute`, `web/src/modules/hr/hrRoutes.tsx::employees/new -> HrEmployeesRoute` and `web/src/modules/hr/hrRoutes.tsx::employees/:id -> HrEmployeesRoute` its three employee routes — one element
for the three, so the screen stays mounted).

Why the list is the DAYS and not the YEARS: the editable unit of a working calendar is a day (a holiday, a shortened day, a moved
day off), and the rule of the design system is that one record is read and written in the pane of the list — so the day is the
record. The year is the **filter of the list**, not a record of its own: it selects the year the officer works on (the officer
enters the calendar once a year, A-11) and it carries the **state of that year** (whether the company has taken the country's calendar
over, section 4, D2). The year has no fields to type — one button opens it — so it stays a filter and not a form; the record of the
pane is the day.

The list (a table of the days of the year): date, kind, name, source, changed by and when. The rows are the days that are **not
plain working days**: a public holiday, a day off moved, a weekend day worked instead, a shortened day. A plain Monday-to-Friday
without a row is an ordinary working day and is not a row of the list (the platform's rule, `lib/letflow/country_pack/working_calendar.ex`).

### 3.2 The month grid (the reuse of the shared component)

The list pane carries a second view of the same list: the **month grid** of the shared component (`CalendarGrid`), the year
filter's year with a month inside it, prev/next month, the server's date as "today" — the pattern of the maintenance calendar
(`web/src/modules/maintenance/MaintenanceCalendarPage.tsx`). A click on a day opens that day in the panel, exactly as a click on a row of the table does.

**Why the year GRID is not the shape of the screen.** The shared component renders **one month** (`month` is `YYYY-MM`,
`web/src/components/ui/CalendarGrid.tsx`), is read-only ("the grid never writes and has no drag", `web/src/components/ui/CalendarGrid.tsx`) and its cells are given by
the caller. A year grid would therefore be twelve instances of the component in one pane: a pattern with no precedent on the trunk,
and a grid in which the officer cannot type — while typing a holiday into a grid cell is exactly the act the business needs. The
days list plus the card is the shape the platform already uses for master data, and the grid is added as the read-only view of the
same list, where it costs one component and no new pattern.

### 3.3 The card of a day

The card shows: the date, the kind (the four kinds, in the wording of the catalogue), the name (the title of the day, e.g.
"День Конституции"), the source (the company's own row, or the country default the officer has not taken over), the pair (for a
swap: the other date and its kind), who changed it and when, and the change log of that day.

The two write actions on a card: **Edit** (the form in the panel) and **Cancel** (the row stays, the day is no longer special).

### 3.4 The company schedule: where its two values live

The specification names one company work schedule: "5 days, 8 hours, Mon-Fri" (A-11). Its two values are already somewhere, and
H9 does not move them:

- **the hours of a working day**: the tenant setting `timesheet.hours_per_day` of the HR module (default 8,
  `lib/letflow/modules/hr/settings.ex`). It is shown in the header of the list ("Schedule: 5 days a week, 8 hours a day") and is
  edited where it is edited today.
- **the five-day week**: the platform's rule (`lib/letflow/country_pack/working_calendar.ex`: a day is a working day when it is Monday to Friday unless a
  row makes it a day off).

**Deviation flagged to the owner (D-253), not decided here.** The module doc says in so many words: "Tenant extra days and the
6-day week are tenant customization and are not part of this module yet" (`lib/letflow/country_pack/working_calendar.ex`). A company that works six days
a week cannot be expressed by the platform today, and expressing it means changing `working_day?/2` (a **core** function of the
country pack) or adding a tenant setting the timesheet must read — a change of the timesheet's logic, which the owner put into the
WORKFLOW slice. Options: (A) a tenant setting `work_schedule.workdays` read by the tenant-aware calendar reader (p3); (B) a core
change of `working_day?/2`; (C) keep the five-day week and let the tenant express the extra days as day rows (a working Saturday
would then be a `worked_instead` row, and that kind may stand alone on its own — D3). **BA recommendation: (C) now, (A) in p3** —
(C) needs no core change and no new setting, and the `worked_instead` kind is exactly what it means.

Two honest limits of (C), both said here so that nobody is surprised: the row itself did not exist when this page was written (no
tenant could write any row of any calendar — H9-1 builds that: the take-over and the writes of a day), and a tenant
`worked_instead` Saturday becomes a working day of the timesheet only when the readers switch onto the tenant's rows (p3, section
7). Until then the country table decides, as it decides today. The owner decides; the switch of the readers is not built in H9.

### 3.5 The routes of the screen (planned, not on main)

| Route (planned) | Permission | Answer |
|---|---|---|
| `GET /api/v1/modules/hr/working-calendar?year=` | `:HrAccess` | 200 `{"items": [...], "year": n, "source": "company"|"country", "schedule": {...}}` — the effective days of the year and the state of the year |
| `GET /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 200 the day; 404 for an id that is not a day of this tenant (INV-5) |
| `POST /api/v1/modules/hr/working-calendar/:year/take-over` | `:HrAccess` | 200 the year (the company's own calendar of that year); 422 `calendar_year_taken` |
| `POST /api/v1/modules/hr/working-calendar` | `:HrAccess` | 201 the day (the other half of a swap carries its `pair_id` and is read through `GET /api/v1/modules/hr/working-calendar/:id`); 422 the reason codes of section 5.4 |
| `PATCH /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 200 the day; 422 `calendar_day_cancelled` |
| `DELETE /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 204 (the row, or both rows of a swap); 422 `calendar_day_in_use` |
| `POST /api/v1/modules/hr/working-calendar/:id/cancel` | `:HrAccess` | 200 the day, state `cancelled`; 422 `calendar_day_cancelled` |
| `GET /api/v1/modules/hr/working-calendar/print?year=&format=&lang=` | `:HrAccess` | 200 the printed calendar (`application/pdf` or `.docx`); 422 `invalid_format`, `invalid_lang`, `field_invalid` (a year the platform does not know), `calendar_year_empty` |
| `GET /api/v1/modules/hr/working-calendar/print-empty?year=&format=&lang=` | `:HrAccess` | 200 the EMPTY calendar of that year (the officer's blank copy); 422 `invalid_format`, `invalid_lang`, `field_invalid` (a year the platform does not know) |

The permission is the existing `:HrAccess` of the Chief HR Officer (`priv/modules/hr/access.json`); **no new permission atom, no
flag** (D-277). The module's router is mounted at `/api/v1/modules/hr` (`lib/letflow/modules/hr/router.ex`), and the nine routes
of the calendar go into the module's route table (`priv/modules/hr/access.json`) in the same change, each with `:HrAccess` —
the file is the module's own declaration of its routes and their permission, so a route that is not in it is a route the module does
not declare.

The two print routes follow the pattern of the module: a filled print and an **empty print of its own route**
(`GET /orders/print-empty`, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders/print-empty`; `GET /timesheets/print-empty`, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/timesheets/print-empty`). The empty print is
never refused for an empty year — an empty calendar is exactly what the officer asks for; the refusal `calendar_year_empty` belongs
to the FILLED print of a year with no days (section 6).

Every route takes no tenant identifier: the tenant is the prefix of the token (INV-1), and a cross-tenant negative test belongs to
the build task (INV-10 has nothing to bind here: no route takes a tenant id).

## 4. The decisions (BA, by the documents; UNVERIFIED where marked)

**D1. The company's own calendar wins as a whole over the country default; the country default is the starting point, not the rule.**

- A year is either **the company's own** (the company has opened it, D2) or **the country's** (it has not).
- If the year is the company's own, its days ARE the calendar of that year. The country's rows of that year are kept only as the
  reference of what was taken over; they are not the rule.
- If the year is not the company's own, the country's rows are the calendar (that is the state of every tenant today, and the state
  the platform's readers assume) and they are read-only.
- **Why a whole-year rule and not a per-date merge.** The country file is marked UNVERIFIED in its own `source` line ("typed by the
  build task BP-PLATFORM-34 from the public production calendar; not the official government decree and not yet checked against the
  owner's sample timesheet workbook"). A default nobody has checked must not silently govern the days the officer did not touch: the
  company's own decree does. A per-date merge (the codes-table pattern) would leave the unchecked country rows in force on the days
  the officer did not type, which is the one outcome the officer cannot see.
- **What the whole-year rule costs, said plainly.** A company that wants only one special day in a year the country also fills must
  take the year over (one button) and then cancel the days it does not want; the change log keeps that, so nothing is silent. The
  other way round is impossible: a company cannot add one day to the country's calendar and leave the rest in force (that is the
  per-date merge, rejected above).

**D2. The year is opened (the country default is taken over) before any day is typed.**

- The list of a year that the company has not opened shows the country's rows of that year (for 2026: the 20 rows of
  `priv/country_pack/KZ/working_calendar_2026.json`), read-only, each marked "country default"; the button "take the country
  default" writes them as the company's own days and opens the year.
- For a year the pack has no file for (2027 and later today), the list is empty and the screen says that the country has no default
  for that year; the same button opens the year ("open the company's calendar for 2027") and the officer enters the days (the year's
  own government decree).
- The take-over is refused the second time for the same year (`calendar_year_taken`).
- **A day cannot be typed into a year that is not the company's own.** The create is refused (`calendar_year_not_taken`) and the
  message names the button. This is what keeps D1 honest: one typed day must not silently drop the country's other holidays of that
  year. (Without this rule the first create of a year would make that one row the whole calendar of the year — the trap this rule
  closes.)
- The take-over is a write action of the slice: it writes the country's rows as the company's own days, it writes a change-log line
  and it is refused the second time. It has its own route (section 3.5) and its own step in the walkthrough (BP-HR-91).

**D3. The four kinds; each of them may stand alone; a swap is one act with two dates.**

- The kinds are the platform's four (`lib/letflow/country_pack/working_calendar.ex`,
  `lib/letflow/country_pack/working_calendar.ex`): `public_holiday` (a day off by
  law, also when it falls on a weekend), `day_off_moved` (a weekday that is a day off because a holiday was transferred to it),
  `worked_instead` (a weekend day that is a working day in exchange for a moved day off), `short_day` (a working day shortened
  before a holiday).
- **Each kind may stand alone.** The KZ default of 2026 is the proof, and it is the reason the first draft of this page was wrong:
  that file holds 16 `public_holiday` rows and **4 `day_off_moved` rows and no `worked_instead` row at all**
  (`priv/country_pack/KZ/working_calendar_2026.json`). Its four moved days off — 2026-03-09 "Day off moved from Sunday 8 March",
  2026-05-11, 2026-08-31, 2026-10-26 — each name the weekend day the holiday came from, and no weekend day is worked instead in
  that file. A substitute day off therefore stands on its own: the day it comes from is in the NAME of the day, not in a link.
- **A swap is one act with two dates.** When the decree also makes the weekend day a working day, the officer types both dates in
  one form: the weekday that becomes a day off (kind `day_off_moved`) and the weekend day that is worked instead (kind
  `worked_instead`). The system writes the two rows and links them (`pair_id`, section 5.1). Editing a swap moves both dates
  together; deleting or cancelling one half does both.
- The second date is required only in the swap mode of the form (`calendar_transfer_dates_required`); the two dates must differ
  (`calendar_transfer_same_date`). **A kind that stands alone is not refused**: in this model there is no such thing as an
  "unpaired half", and the refusal `calendar_transfer_unpaired` of the first draft is withdrawn.

**D4. The four kinds are the platform's four.** A tenant does not add a kind of its own (the same rule as the kinds of time of the
codes table). The names of the kinds are the wording of the platform's catalogue, so the timesheet and the calendar speak one
language.

**D5. Delete and cancel — the calendar has no draft.**

- **There is no draft state.** The rows of the calendar have two states only, `active` and `cancelled` (section 5.1): a day the
  officer typed is in effect from the moment it is saved. The task text's "delete a draft" means "delete a row of the company's own
  calendar"; this page says so rather than inventing a draft the table does not have.
- **DELETE** removes the row (both rows of a swap) and the day returns to the plain weekday rule. It is refused with
  `calendar_day_in_use` when the year of the row has a **closed timesheet month**: the closed sheet was computed from that day and
  the company signed it (the timesheet close is on main: `POST /api/v1/modules/hr/timesheets/:year/:month/close`,
  `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/timesheets/:year/:month/close`). This is a **read** of the timesheet's state, not an effect on it. A cancelled row can be
  deleted as well; then only the change log keeps it.
- **CANCEL** keeps the row with the state `cancelled` and the day returns to the plain weekday rule as well (the country default
  does **not** come back: the officer has said that this date is not a holiday, and the country default is only a starting point,
  D1). A cancelled row cannot be edited; to bring the day back the officer creates a new row (the change log keeps the history).
- **Why two paths.** The platform's own rule for a document is the same shape: a draft order is deleted and an issued order is
  cancelled and kept (`DELETE /orders/:id`, `lib/letflow/modules/hr/router.ex::DELETE /api/v1/modules/hr/orders/:id`, is refused for an order that is not a draft —
  `lib/letflow/modules/hr/orders.ex`). The calendar is not a document and has no draft, but the two paths answer two real
  situations: "I typed it by mistake" (delete) and "the company decided this day is not a holiday" (cancel, and the fact stays in
  the record).

**D6. The rows are the company's own; the country's rows are read-only.** A country row cannot be edited in place: the officer takes
the default over (D2) and then edits the company's own rows. The `source` column of the list says which a row is.

**D7. The change log of a day.** Every write (take over, create, edit, cancel, delete) writes the normal change-log line (who, when,
the row, the old and the new values), as every tenant configuration change does. The log of a day is read on the card; the pattern
is the HR card's change log (`GET /employees/:id/history`, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/employees/:id/history`).

**D8. The refusals.** A caller without `:HrAccess` is refused with 403 on every route (the permission is not concealed; the
platform's own rule, `lib/letflow/plugs/authorize.ex`), and an id that is not a day of this tenant gets the plain 404 (INV-5), so
the id is no oracle. The reason codes of the writes are in section 5.4. Nothing is written when a write is refused.

**D9. The screen is the Chief HR Officer's; the company's director does not get it.** The calendar carries no personal data, but it
is HR configuration and the officer owns the entry of the calendar (A-11). The tenant administrator has no `:HrAccess` (the carve-out
of the HR permission), so the administrator does not see the calendar: the same rule as the rest of the HR module.

## 5. The data

### 5.1 The tables

Two new tenant tables of the HR module, schema-per-tenant (`prefix()`), `tenant_id` kept inside each table (INV-1), registered in
the manifest of `Letflow.TenantProvisioning` (both halves) — the pattern of the codes table
(`priv/repo/migrations/20261211010001_create_time_codes.exs`).

**`hr_calendar_years` — the state of a year for the company** (the marker that makes D1 and D2 checkable; without it "the company
has opened this year" would be indistinguishable from "the company has no rows this year", and a year the company emptied by
mistake would silently fall back to the country default):

| Column | Type | Note |
|---|---|---|
| `id` | uuid, primary key | |
| `tenant_id` | uuid, not null | |
| `year` | integer, not null | the year; a unique index on `(tenant_id, year)` |
| `source` | text, not null | `country` (the country's rows were copied) or `manual` (the company entered the year itself, because the country has no default for it); a check constraint |
| `taken_over_at` | timestamptz, not null | when the year became the company's own |
| `taken_over_by` | uuid, nullable | who opened it |
| `inserted_at`, `updated_at` | timestamptz, not null | |

**`hr_calendar_days` — a day of the company's own calendar:**

| Column | Type | Note |
|---|---|---|
| `id` | uuid, primary key | |
| `tenant_id` | uuid, not null | |
| `year_id` | uuid, not null | the year this day belongs to (the row of `hr_calendar_years`) |
| `date` | date, not null | the day; one row per date within the year (a unique index on `(year_id, date)`) |
| `kind` | text, not null | one of the four kinds (`public_holiday`, `day_off_moved`, `worked_instead`, `short_day`); a check constraint |
| `name` | text, not null | the title of the day, at most 200 characters |
| `state` | text, not null | `active` (the default) or `cancelled`; a check constraint. **There is no draft** (D5) |
| `pair_id` | uuid, nullable | the other half of a swap (D3) |
| `changed_by` | uuid, nullable | who wrote the row |
| `inserted_at`, `updated_at` | timestamptz, not null | |

Both tables start empty; the migration writes no data (no backfill: the country default is read from the pack, not copied).

### 5.2 The effective calendar of a year (the read)

`effective_rows(country, year, tenant)`:
- the company has opened the year (the row of `hr_calendar_years` exists) → the company's own days of that year are the calendar
  (the `cancelled` rows stay in the list, marked, and act as no kind);
- the company has not opened the year → the country rows of that year are the calendar, read-only (the default to take over).

The readers of the platform keep their rules; in p3 they read the effective rows instead of the country rows — through new rows-aware
functions of the HR module, because the country pack's own functions take a country and read the platform's table (section 7).

### 5.3 The fields of the day

| Field | Rule | Refused with |
|---|---|---|
| date | a real date; the year of the date is the year of the list | `field_invalid` |
| the year of the day | the year must be the company's own (the officer opens it first, D2) | `calendar_year_not_taken` |
| kind | one of the four (D4) | `calendar_kind_unknown` |
| name | not empty, at most 200 characters | `calendar_name_required`, `calendar_name_too_long` |
| the second date of a swap | required in the swap mode of the form; the two dates must differ | `calendar_transfer_dates_required`, `calendar_transfer_same_date` |
| an existing row of the date | a date carries one row: a second row for a date that has one is refused (the officer edits the row) | `calendar_day_exists` |
| a cancelled row | cannot be edited | `calendar_day_cancelled` |
| a row of a year with a closed timesheet month | cannot be deleted | `calendar_day_in_use` |

### 5.4 The reasons of the writes (the codes the routes answer)

`field_invalid`, `calendar_kind_unknown`, `calendar_name_required`, `calendar_name_too_long`, `calendar_year_not_taken`,
`calendar_year_taken`, `calendar_transfer_dates_required`, `calendar_transfer_same_date`, `calendar_day_exists`,
`calendar_day_cancelled`, `calendar_day_in_use`, `calendar_year_empty` (the FILLED print of a year with no days), `invalid_format`,
`invalid_lang`.

## 6. The print

The calendar of a year prints with a **KZ default template** `hr_working_calendar`, one more HR template of the pack (the list of the
shipped ones is in `priv/country_pack/KZ/pack.json`). It is a layout file under `priv/print_forms/` in the closed layout language
(`lib/letflow/documents/form_print.ex`), with its labels in the message catalogue `priv/print_forms/messages.json` (`ru` and
`kk`), and it is listed in the print forms of the KZ pack and in the registry of the web
(`web/src/modules/hr/hrPrintForms.ts`, where the HR templates of the module sit; a template that is not in that registry does not
reach the screen of the tenant administrator, so the new one is listed there in the same change).

The sheet (one year):
- `boxed_pairs`: the company (the name and the BIN, the same keys as the orders) and the year;
- `title`: the title of the calendar of that year;
- `table`: the **months table** — the rows are the 31 days of a month, the columns are the 12 months, and the cell carries the
  letter of the kind of that day (П = a public holiday, В = a day off, Р = a weekend worked instead, С = a shortened day), the
  weekdays carry no letter. A date carries ONE row (5.3 — the officer edits the row that is there, the write path refuses a second
  row for a date and the database holds a unique index on the year and the date), so the letter of a date is the letter of its kind,
  with no choice to make. The layout language has no calendar block, and the `table` block expresses a year of days exactly
  (`table` with `rows` and `columns`, `lib/letflow/documents/form_print.ex`), so **no core change is needed for the grid of the print**;
- `table`: the **register of the days** — the rows are the days of the year, the columns are the date, the kind and the name;
- `signature_table`: "prepared by" and "approved by" (the signer of the process is the executor, the printed signer is the Director
  of the Company record — В8, `README.md`). The printed signer is the Company signer valid on the **first day of the printed
  year** — the date of the document, the rule of the order print (`lib/letflow/modules/hr/calendar_print.ex`). The month sheet
  takes the signer of the last day of its month; the calendar is printed for a whole year, so the sheet names the signer of the
  year it opens. A signer who changed in the middle of the printed year is worth the owner's eye before the sheet ships.

Two prints, as every HR form has (A-4): the **filled** calendar of a year and the **empty** one (the empty one carries no date and
no name: the officer's copy for the year). The empty sheet is the SAME sheet with the cells empty: it keeps the letterhead of the
tenant (the company — the name and the BIN — and the head, the Company signer of the first day of the printed year) and the year,
and carries no day of the calendar (no date, no letter, no name) and an empty register. They are two routes (section 3.5), as the module already does it
(`GET /orders/print-empty`, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders/print-empty`). **The empty print is never refused for an empty year** — an
empty calendar is exactly what the officer asks for; the refusal `calendar_year_empty` belongs to the FILLED print of a year with no
days, where there is nothing to print. A tenant that edits its copy of the template prints the `.docx` from its copy
(`lib/letflow/documents/official_form_templates.ex`; while that copy is usable for the language of the print the PDF is refused -- `pdf_own_template`, 0089 D6 as amended on 27 Dec 2026, T-5368 -- so the sheet prints as Word only while the Word-to-PDF converter is off; with it on, the PDF is that filled copy converted, decision 0096); the default is never changed by the tenant (D-268).

The FILLED print writes the print log line, as every prefilled print does (`controls.md` section 5): who printed the calendar of
which year, when — the year and the format only, never the printed text. The EMPTY print is the same sheet with the cells empty:
it carries the year, the company and the head, but no day of the calendar, so it prints no day of the calendar and writes no
print log line (the pattern of the module: the month sheet's empty print writes none either).

## 7. How the timesheet and the leave day count read it (the contract; the switch is p3)

**The rule of the slice: the H9 slice does not change the logic of the timesheet and of the leave count.** It delivers the rows and
the reader; the WORKFLOW slice (p3) switches the readers.

**The switch is NOT one line per reader.** The country pack's readers take a **country** and read the platform's compile-time table
(`lib/letflow/country_pack/working_calendar.ex`), so they cannot be handed the tenant's rows, and the HR module calls them in
**nine places in three files**. Every one of them is named here, so that p3 is built from this list and not from a hope. (The first
draft of this page said "one line each" and "the rules that read the map do not change"; both claims are withdrawn — see 7.3.)

### 7.1 The rows-aware reader H9 delivers (a new module of the HR module)

`Letflow.Modules.Hr.WorkingCalendar` (planned), beside the country's own functions:

- `effective_rows(prefix, year)` → the effective rows of the year for the tenant (section 5.2): the company's own days when the year
  is the company's own, the country's rows otherwise. It reads the tenant's schema (schema-per-tenant, INV-1) and the country pack.
- `working_day?(rows, date)` → the tenant's twin of `WorkingCalendar.working_day?/2` (`lib/letflow/country_pack/working_calendar.ex`): a `worked_instead`
  row → true; a `public_holiday` or a `day_off_moved` row → false; otherwise Monday to Friday (the same rule, `lib/letflow/country_pack/working_calendar.ex`).
- `working_days_between(rows, from, to)` and `working_days_in_month(rows, year, month)` → the tenant's twins of `lib/letflow/country_pack/working_calendar.ex::working_days_between`
  and `lib/letflow/country_pack/working_calendar.ex::working_days_in_month`.
- `leave_days(rows_by_year, from, to, setting)` → the tenant's twin of `lib/letflow/country_pack/working_calendar.ex`: the same three answers
  (`{:ok, %{days, excluded, setting}}`, `{:error, :calendar_missing}`, `{:error, :bad_span}`) and the same rule — only the
  `public_holiday` rows are excluded when the setting `leave.public_holidays` is `excluded`; the moved days off, the weekends, the
  short days and the worked-instead days always count (the H5 decision D2, the doc at `lib/letflow/country_pack/working_calendar.ex`).

Why a new module and not a change of the country pack: the country pack's functions are tenant-free by design (they take a country,
not a tenant) and they answer for the platform's country info (`lib/letflow/country_pack.ex`, `lib/letflow/country_pack.ex`). The rows-aware twins are
tenant-aware, so they belong to the module that owns the tenant's rows. **The country pack's own functions are not touched** — that
is the "Deviates" verdict of section 2.1.

### 7.2 Every call site that changes in p3 (read on the trunk of 18 Dec 2026)

| # | The call site | What it does today | What it becomes |
|---|---|---|---|
| 1 | `lib/letflow/modules/hr/timesheets.ex` (`cal = calendar_kinds(country, year)`) and `lib/letflow/modules/hr/timesheets.ex` (`calendar_kinds/2`, the country rows of the year as a date-to-kind map) | the map of the country's rows | the map of the effective rows |
| 2 | `lib/letflow/modules/hr/timesheets.ex` (`calendar_cell/2`, the kind of a day with no correction and no order; the fallback at `lib/letflow/modules/hr/timesheets.ex`) | the map for the three kinds it knows (`public_holiday`, `day_off_moved`, `short_day`) and the country's `working_day?/2` for everything else | the map for the **four** kinds — a `worked_instead` row becomes "worked_day", as the country's own rule does (`lib/letflow/country_pack/working_calendar.ex`) — and the rows-aware `working_day?/2` for the rest |
| 3 | `lib/letflow/modules/hr/timesheets.ex` (`working_days_in_month(ctx.country, year, month)`) | the working days of the month from the country | the rows-aware count: a tenant `worked_instead` Saturday counts, a tenant `public_holiday` on a weekday does not |
| 4 | `lib/letflow/modules/hr/timesheets.ex` (the shortened days of the month: `Map.get(ctx.cal, &1) == :short_day and WorkingCalendar.working_day?(ctx.country, &1)`) | the country's `working_day?/2` | the rows-aware `working_day?/2` |
| 5 | `lib/letflow/modules/hr/timesheets.ex` (`"calendar_missing" => not WorkingCalendar.covers?(country, year)`) | the warning "the country has no calendar of that year" | the warning "neither the company nor the country has a calendar of that year": the year is covered when the company has opened it, or, when it has not, when the country has rows |
| 6 | `lib/letflow/modules/hr/leave.ex` (`WorkingCalendar.leave_days(country, from, to, setting)`) | the count of the leave days over the country | the rows-aware `leave_days` (the reader section above) |
| 7 | `lib/letflow/modules/hr/leave.ex` (`covers?(country, &1)` — the year named in the `calendar_missing` error) | the first year the country does not cover | the first year that neither the company nor the country covers |
| 8 | `lib/letflow/modules/hr/time_orders.ex` (`Enum.any?(dates, &WorkingCalendar.working_day?(country, &1))` — the weekend-work order) | the order is refused when a date is not a working day of the country | the rows-aware `working_day?`: a tenant `worked_instead` Saturday IS a working day, so the order is accepted |
| 9 | the whole of the HR module's use of the country pack: the grep `WorkingCalendar\.` over `lib/` and `web/` on the trunk of 18 Dec 2026 returns exactly the eight call sites above, plus `lib/letflow/country_pack.ex` and `lib/letflow/country_pack.ex` (the platform's country info — they stay) | | the list above is the whole of it: nothing else in the HR module reads the calendar |

### 7.3 What the switch DOES change (and what it does not)

- **It changes the numbers of the open months.** A tenant `worked_instead` Saturday adds a working day to the norm of the month and a
  cell becomes "worked_day"; a tenant `public_holiday` on a weekday takes a working day away; a cancelled country holiday becomes a
  plain working day. That is the POINT of the slice (the company works from its own calendar), but it means the switch is **not** a
  no-op for the timesheet — the wording of the first draft of this page ("one line each", "the rules that read the map do not
  change") was wrong and is withdrawn here.
- **It does not change** the rules of the cell (the map of the kinds; a correction and an order win over the calendar), the states of
  the timesheet months, the closed months (the closed sheet keeps its snapshot — the cells are derived at read time,
  `docs/bp/hr/h6-timesheet.md`), the leave order, the balance, and the rules of the leave count (only the rows change).
- The entity slice writes nothing into a timesheet, an order or a card.

### 7.4 What H9 delivers and what p3 does

- **H9** delivers: the two tables, the effective-rows read, the screen, the take-over, the print, and the module
  `Letflow.Modules.Hr.WorkingCalendar` with its rows-aware functions (they are read-only helpers with their own tests; nothing calls
  them until p3 — the build task H9-1 says so in the same words).
- **p3** delivers: the switch of the nine places of 7.2 (the eight calls of the country pack's functions and the builder of the map
  at `lib/letflow/modules/hr/timesheets.ex`) and the WORKFLOW slice's approval of the calendar.

## 8. Common practice and sources (D-251, D-252)

**Practice followed:** a company's working calendar for a year is published once a year as one document (the government decree of
the holidays and the transfers), every month of the year is worked from that one calendar, and a correction of the calendar applies
from the moment it is made.

| # | Source | What it gives this design | Mark |
|---|---|---|---|
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (the date is quoted in the owner's example orders) | the employer's duty to keep a working calendar; the rule of the shortened day before a holiday | **UNVERIFIED**: the official text was not opened (adilet.zan.kz gave no article text to the BA's tools, `README.md` "Legal claims"); no article number is invented |
| S3 | the owner's sample timesheet workbook (outside every repository, read in place on 10 Dec 2026 by the H6 design, nothing copied) — it carries a holidays sheet and colours the weekends and the holidays of every month | the calendar is entered per year; the sheet reads the calendar; the day kinds of the print | *verified from the example* (the example contains the sheet; it does not prove the rule is in force) |
| S9 | the KZ country pack's own file `priv/country_pack/KZ/working_calendar_2026.json` (the `source` line of the file) | the four kinds and their names; the shape of a day's row (date, kind, name); the fact that a substitute day off stands alone (four of them, no `worked_instead`) | the file marks itself **UNVERIFIED** ("not the official government decree") |
| S10 | ISO/IEC 27001:2022, Annex A control 5.33 (protection of records): **clause text UNVERIFIED, not opened** | the change log of a row; a cancelled row is kept | UNVERIFIED |
| S11 | ISO 9001:2015, clause 7.5 (documented information): **clause text UNVERIFIED, not opened** | the calendar of a year is a documented information of the company; the change log of it | UNVERIFIED |

### CORE (as in the books)

- The working calendar of a year is entered once, by one role (the person who keeps the personnel records), and the months of the
  year are worked from it (S3: the sample's holidays sheet).
- The day kinds are a closed list (a holiday, a day off moved, a weekend worked instead, a shortened day): the platform's four
  (`lib/letflow/country_pack/working_calendar.ex`).
- A moved day off is one decision. When the decree also makes the weekend day a working day, the decision has two halves and the two
  halves move together; a substitute day off may stand alone (the KZ default of 2026 records four of them — 2026-03-09, 2026-05-11,
  2026-08-31, 2026-10-26 — and no weekend worked instead, `priv/country_pack/KZ/working_calendar_2026.json`).
- A correction of a calendar row is logged, and a closed month is not recomputed (S10, S11, UNVERIFIED).

### TENANT CUSTOMIZATION (what a tenant may change; all upgrade-safe)

- the days of the company's own calendar (the whole point of the slice);
- the name of a day (the wording the company prints);
- the hours of a working day (the setting `timesheet.hours_per_day`, already on main);
- the print template (the tenant's own copy of `hr_working_calendar`, as of every form, D-268).

**Not customizable in a tenant** (a deviation would be a core change and is not proposed): the four kinds of a day; the rule that
a day is a working day from Monday to Friday (section 3.4, the 6-day week is flagged for the owner); the rule that a swap moves both
halves; the rule that a year with a closed timesheet month keeps its days.

## 9. The process rows (BP ids)

The `hr` area of the map exists (`scripts/uat/bp_inventory.py`, the area `hr`), so the rows go into `docs/bp/hr.json` with this
page. The ids follow the convention of the HR slices (slice Hn uses BP-HR-n1 to BP-HR-n9); `git grep -n "BP-HR-9" origin/main --
docs test` returned nothing on 15 Dec 2026, and no open branch holds one. All rows are `planned`: **nothing of H9 is built**.

| Id | Title | Actor (permission) | Tasks: screen, route, function | Result |
|---|---|---|---|---|
| BP-HR-91 | See the working calendar of a year and the day in it | Chief HR Officer (`HrAccess`) | the list of the days of the year (`GET /api/v1/modules/hr/working-calendar?year=`); the month grid (the shared `CalendarGrid`); the day card (`GET /api/v1/modules/hr/working-calendar/:id`); **the take-over of the country default** (`POST /api/v1/modules/hr/working-calendar/:year/take-over`) | the officer sees the days of the year and the day that is open; the year becomes the company's own |
| BP-HR-92 | Enter a public holiday or a shortened day of the working calendar | Chief HR Officer (`HrAccess`) | the create form in the panel (`POST /api/v1/modules/hr/working-calendar`); the change log of the day | the company's own row of that day |
| BP-HR-93 | Move a day off to another date (a swap of a working day) | Chief HR Officer (`HrAccess`) | the create form of a swap (two dates, one name) (`POST /api/v1/modules/hr/working-calendar`); the two linked rows; a substitute day off alone (one date, one name) | the two halves of the swap, linked |
| BP-HR-94 | Correct, cancel or delete a day of the working calendar | Chief HR Officer (`HrAccess`) | the edit form in the panel (`PATCH .../:id`); the cancel (`POST .../:id/cancel`); the delete (`DELETE .../:id`) | the day is corrected, kept as cancelled, or removed |
| BP-HR-95 | Print the working calendar of a year | Chief HR Officer (`HrAccess`) | the print buttons of the list; the filled print of the year (`GET /api/v1/modules/hr/working-calendar/print`); the empty print (`GET /api/v1/modules/hr/working-calendar/print-empty`); the KZ default template `hr_working_calendar`; the print log line | the printed calendar of the year |

The refusal of every row: a caller without `:HrAccess` is refused with 403 on every route and nothing changes; a day of another
tenant is not reachable (INV-1, and no route takes a tenant id, INV-10).

**Which side of the rule of thumb (D-223) each row is on.** The calendar is master data with a human typing it: no routing, no
waiting, no approval (the owner correction). By refinement 1 it is a **data form, not a business process**; the rows are in the map
because the map lists what a person DOES (the forms and the functions they use), the same reason the rows of the H7 page are in the
map. The WORKFLOW slice (p3) is where a process (an approval of the calendar, a step, a wait) would appear — if the owner wants one
at all.

## 10. Browser scenario outlines (D-275; the format page `docs/bp/uat-browser-scenario-format.md`)

Every visible label below is a business description, NOT a label to type into a scenario yet: the screen does not exist, so the
labels are not in the message catalogue, and rule 4 of the format page applies when the build task writes the file. Language of the
files: `ru`; viewport 1440x900. All data invented.

| File (planned) | Actor | Steps | Expected | Cleanup |
|---|---|---|---|---|
| `test/uat/browser/BP-HR-91-calendar-ui.json` | Chief HR Officer; a user without `:HrAccess` (refusal) | setup (API): a tenant with the country default of the run year not taken over. U1 open "Working calendar", pick the year. U2 read the list: the rows of the country default, marked as such. U3 take the default over (the button). U4 open a day, edit its name, save. U5 the month grid: click a day, the card of that day opens in the panel. U6 (refusal) the user without the HR permission opens the screen URL | U1: the list of the year. U2: the rows carry the country source; no row of another year. U3: the rows are the company's own (the source column changes); the button is gone. U4: the card shows the new name and the change log has a line. U5: the card of that day. U6: the same page as a screen that does not exist | delete the rows the run created (the delete of a row of a year with no closed month is allowed) |
| `test/uat/browser/BP-HR-92-holiday-ui.json` | Chief HR Officer | setup: a year the company has opened and no days in it. U1 "New holiday" in the panel: the date, the kind, the name. U2 save. U3 the row in the list. U4 a second row for the same date. U5 a holiday in another year. U6 a holiday typed into a year that is not the company's own | U1: the form. U2: the row exists. U3: the row of the list shows the date, the kind and the name. U4: the refusal on the form, nothing written. U5: the row lands in the other year's list. U6: the refusal on the form, nothing written | delete the rows the run created |
| `test/uat/browser/BP-HR-93-transfer-ui.json` | Chief HR Officer | setup: an opened year with no days. U1 "New swap": the weekend date, the weekday date, the name. U2 save. U3 the card of one half: the other half is named. U4 delete one half. U5 a substitute day off alone: one date, one name | U2: two linked rows. U3: the card names both dates and both kinds. U4: both halves are gone. U5: one row of the kind "a day off moved", with no partner | nothing to clean up (the rows are deleted in the run) |
| `test/uat/browser/BP-HR-95-calendar-print-ui.json` | Chief HR Officer | setup: a year with a few rows. U1 print the year (filled). U2 print the empty calendar. U3 the tenant administrator opens the official forms screen and reads the list of the templates | U1: the sheet with the months table and the register of the days. U2: the empty sheet, no date and no name. U3: `hr_working_calendar` is in the list | delete the rows the run created |

## 11. Build tasks of the slice (in order; each under about 500 lines and 15 files)

The audit sized the calendar entry as a missing screen of a known row; this slice is one small module. Paths under
`lib/letflow/modules/hr/` and `web/src/modules/hr/` were **planned, not yet on main** when this page was written for the calendar
parts (the module itself is on main since H1; the backend of the slice is on main since H9-1, the web parts come with H9-3 and H9-4).
Every backend task adds a tenant data path: it goes through the security review and moves the route-count and scope
pins (`length(snapshot) ==`). Every web task carries its browser scenario file and the screenshot matrix.

| # | Task (title proposal) | Files (planned) | Needs | Acceptance (checkable) |
|---|---|---|---|---|
| H9-1 | `feat(hr): the working calendar of a year (the company's own rows over the country default)` | the two tenant tables and their migrations (registered in the manifest of `Letflow.TenantProvisioning`), the module `Letflow.Modules.Hr.WorkingCalendar` (the effective rows, the rows-aware readers of the reader section, the take-over, the create, the edit, the cancel, the delete), the routes and their rows in the module's access file `priv/modules/hr/access.json`, the change-log line, the tests (the refusals of the fields-of-the-day section, a cross-tenant negative test, a no-permission test); about five hundred lines, eleven files | H1 merged (the module and the `:HrAccess`) | the list answers the effective days of the year and the state of the year; a company's rows win over the country rows; the take-over writes the country rows as the company's rows and is refused the second time; a day cannot be typed into a year that is not the company's own; the four kinds are refused outside the list; the delete is refused for a year with a closed month; the rows-aware readers answer as the reader section says; the refusals of the two tests are the platform's own: a caller without `:HrAccess` is refused and an id of another tenant is a plain not-found (the codes are in D8) |
| H9-2 | `feat(hr): the print of the working calendar (the KZ default template `hr_working_calendar`, filled and empty)` | the layout file `priv/print_forms/hr_working_calendar.json`, the labels in `priv/print_forms/messages.json`, the entry in the print forms of the KZ pack, the mapper and the two print routes, the print log line, the widening of the CHECK of `official_form_templates.form_id` (a tenant could not store a copy of a form whose id is longer than eight characters, so the copy of the calendar could not exist), the registry of the web and its messages, the tests; about eight hundred and twenty lines, thirty-six files | H9-1 | the filled sheet carries the months table and the register of the days; the empty sheet carries no date and no name (it keeps the letterhead of the tenant — the company, the BIN and the head — and the year) and is never refused for an empty year; a tenant's own copy of the template is used when it has one (the `.docx`; the PDF of that language is refused -- `pdf_own_template`, 0089 D6 as amended on 27 Dec 2026, T-5368) |
| H9-3 | `feat(web): the working calendar screen (the ONE ListDetail: the days of the year, the month grid, the day card and the forms in the panel)` | the screen, the routes of `hrRoutes.tsx`, the messages (ru/en/kk), the unit tests, the harness fixture, the shots, the browser file `BP-HR-91-calendar-ui.json`; about four hundred and fifty lines, ten files | H9-1 | the list shows the days of the year with the source; the panel holds the card and the forms; the grid opens the day; the browser file passes the format guard; the shots matrix is complete |
| H9-4 | `feat(web): the create, the edit, the cancel and the delete of a day, and the swap form` | the forms of the panel (holiday, shortened day, swap, substitute day off), the refusal messages, the unit tests, the browser files `BP-HR-92`, `BP-HR-93`; about four hundred lines, nine files | H9-3 | the refusals of the fields-of-the-day section are shown on the form; the two halves of a swap move together; a substitute day off stands alone; the delete of a row of a year with a closed month is refused |
| H9-5 | `feat(web): the print buttons of the working calendar (the filled and the empty print)` | the buttons, the download of the printed file, the unit tests, the browser file `BP-HR-95-calendar-print-ui.json`; about two hundred and fifty lines, six files | H9-2, H9-3 | the print of the year downloads; the empty print carries no date; the template is in the list of the official forms of the administrator |
| H9-6 | `docs(hr): the working calendar rows in the map (BP-HR-91 to BP-HR-95) become `partial`, and the audit row 1.2 of `hr-audit-2026-12.md` names the slice` | `docs/bp/hr.json`, `docs/bp/hr.md` (regenerated), `docs/bp/hr/hr-audit-2026-12.md`; about sixty lines, three files | H9-1 to H9-5 | the rows name the built routes and the tests; `bp_doc.py --check` passes; `check_catalog.py` is green |

Order: H9-1, then H9-2 and H9-3 (they touch the module router and the screen separately), then H9-4 and H9-5, then H9-6. **The
WORKFLOW slice (p3) waits for H9-1** (it is the slice that switches the timesheet and the leave count to the tenant's calendar, at
the nine call sites of section 7.2).

**The sizes of the rows of the table.** The sizes were measured with `git diff --numstat origin/main` on the
branch of T-4832 of 21 Dec 2026: the row H9-2 is thirty-six files, of which the print itself is seventeen files,
and the other nineteen are the tenant migration that widens the CHECK of the form id, its entry in the manifest of
`Letflow.TenantProvisioning` and the seventeen test files whose one-line manifest position pin the migration moves by
exactly one index.

## 12. Open points (none blocks the build; the PM is told)

1. **The 6-day week and the extra working days** (section 3.4): a deviation of the platform, flagged to the owner with the three
   options. The BA recommends (C) now (a working Saturday is a `worked_instead` row) and (A) in p3. Two limits of (C) are named in
   section 3.4: the row itself did not exist until H9-1 built it, and it only reaches the timesheet when the readers switch
   (p3).
2. **The switch of the readers** (section 7): the timesheet and the leave day count read the tenant's calendar in the WORKFLOW slice
   (p3), not here. Until then the country's rows are what they read, and the entity and the rows-aware reader are in place for the
   switch. The switch is nine call sites, not one line per reader (section 7.2).
3. **The KZ default of 2027 and later**: the pack has a file for 2026 only. The screen shows that the country has no default for
   those years; the officer opens the year and enters the company's own days. A new country file is a new file in the pack (the
   country pack's own rule, `lib/letflow/country_pack/working_calendar.ex`), not a change of this slice.
4. **The legal claims** (section 8): the Labour Code articles on the working calendar and the ISO clauses (S10, S11) are UNVERIFIED; a
   person with access to the texts checks them before a printed sheet names an article. The printed sheet of this slice names no
   article (it is a calendar, not an order), so nothing waits on that.
5. **Values marked "UAT assumption, to be confirmed by the process owner"**: the company's own calendar wins as a whole over the
   country default (D1); the take-over writes the country's rows as the company's rows and a day cannot be typed before it (D2); the
   delete is refused for a year with a closed timesheet month and the cancel keeps the row (D5); a substitute day off may stand alone
   and a swap moves both halves (D3).
