# HR slice 9 design: H9, the working calendar (the company schedule, the public holidays, the transfers of working days)

Task T-4590, written 15 Dec 2026 by the business analyst (owner D-276: the HR build starts now, no questions to the owner; where a
source cannot be read the BA decides and marks it UNVERIFIED, and the PM is told afterwards). **Design only: no code, no tenant, no
module installed, nothing run on QA.** Place in the order of work: `hr-audit-2026-12.md` section 1.2, row "Working calendar per
country" (the row that ends "entry screen: no task yet") and section 2. Rules: `entities.md` 1.9 (the working calendar), 1.12 (the
print form is a tenant template with a country default); `README.md` A-11 (one company work schedule, the holidays and the
transfers entered once a year by the Chief HR Officer); `first-slice.md` H6 (the timesheet derives the cells from the calendar);
`controls.md` sections 3 to 5. Code read on origin/main of 15 Dec 2026; every `file:line` below was opened.

**Owner correction of 15 Dec 2026 (applied here).** This slice is the **ENTITY slice**: plain data. The list and the card live on the
ONE ListDetail (the forms in the panel), the create, the edit, the delete (a draft) and the cancel, the print buttons and the KZ
default print template. **No effect on other records** (the calendar writes nothing into a timesheet, an order or a card), **no
approval route**, **no process steps** (those are the WORKFLOW slice, p3). **No flag and no permission change** (D-277): the rows
are read and written under the existing `:HrAccess` of the Chief HR Officer.

**Personal data.** The calendar holds no personal data (dates and day names); no masking, no encryption and no read log are part of
it (D-277).

## 1. What the slice delivers, and what it does not

| Part | Rule and source | Who |
|---|---|---|
| A. The calendar of a year | the company enters the public holidays and the transfers of working days of a year once a year; the country default is the starting point (A-11; `entities.md` 1.9) | Chief HR Officer |
| B. The screen | ONE ListDetail: the list holds the days of the year, the panel holds the day (the card) and the create/edit forms; the shared month grid (`web/src/components/ui/CalendarGrid.tsx`) is the read-only month view of the same list | Chief HR Officer |
| C. The write actions | create (a holiday, a shortened day, a transfer of a day off), edit, delete (a draft row), cancel (a row that was in effect) | Chief HR Officer |
| D. The print | the calendar of a year prints with the KZ default template `hr_working_calendar` (filled and empty), a tenant copy editable like every other template (D-268) | Chief HR Officer |

Out of this slice (said so that nobody builds it here): the **WORKFLOW slice (p3)** — the approval of the calendar, the process steps,
the effect of a published calendar on a timesheet month; the **timesheet and the leave day count switching to the tenant's
calendar** (section 7: the read contract is designed here, the switch is p3); the **6-day week and the extra working days** (a
deviation of the platform, section 3.4); the **tenant's own print template editor** (it exists: `OfficialFormTemplates`); the payroll
and the accounting (out of the specification).

## 2. What the platform already has for this

### 2.1 The two modules compared

The working calendar touches two modules of the platform. They are compared here, because the slice reuses one of them and deviates
from the other.

| | **`country_pack` (the country data pack)** | **`hr` (the HR module of the tenant)** |
|---|---|---|
| what it holds today | the table of the days of a country and a year: the public holidays and the transfers (`lib/letflow/country_pack/working_calendar.ex:76`), the four day kinds (`:68`), the file `priv/country_pack/KZ/working_calendar_2026.json` | the tenant's own HR rows: the employee card, the signers, the orders, the timesheet rows (`lib/letflow/modules/hr/`) |
| who writes it | the platform build (the file is read at compile time, `lib/letflow/country_pack/working_calendar.ex:30-31`) | the Chief HR Officer, in his own company |
| where the rows live | the platform's own files, the same for every tenant | the tenant's own schema (schema-per-tenant, INV-1) |
| how it is read | a pure function of a country and a date (`working_day?/2` at `:85`) | the tenant's routes under `:HrAccess` |
| the print | the country default templates (`priv/country_pack/KZ/pack.json`, `print_forms`) | the tenant's active copy of a template (`lib/letflow/documents/official_form_templates.ex:209`) |

**Verdict for the slice: the country pack is REUSED as the default and the source of the day kinds; the HR module is REUSED as the
owner of the rows and of the screen; the pure functions of the country pack DEVIATE, because they read the platform's table only
and cannot see the tenant's rows (section 7).**

### 2.2 The parts that are reused, and where each one is

| Need | What exists on origin/main (read) | Verdict |
|---|---|---|
| the four day kinds and their names | `public_holiday`, `day_off_moved`, `worked_instead`, `short_day` — the module doc `lib/letflow/country_pack/working_calendar.ex:11-19`, the function `kinds/0` at `:68`, the atom table at `:21` | **Reused**: the same four kinds and the same names on the tenant's rows. A tenant does not get kinds of its own (the same rule as the kinds of time of the codes table, `docs/bp/hr/codes-table.md` section 3) |
| the country default of a year | the file `priv/country_pack/KZ/working_calendar_2026.json` (20 rows of 2026: 16 public holidays and 4 moved days off; its own `source` line marks it UNVERIFIED) | **Reused as the default**: it is the starting point the officer copies into his own calendar (section 4, D2) |
| the "the tenant's own rows over a country default" pattern | the codes table of slice 5: the tenant table `time_codes` holds only the rows the tenant EDITED, the read merges them over the country default (`lib/letflow/time_codes/row.ex:12`, the migration `priv/repo/migrations/20261211010001_create_time_codes.exs:1`, the defaults `lib/letflow/time_codes/kinds.ex:54`) | **Reused**: the tenant table, the change-log line and the "reset to the default" are the pattern of this slice too (section 5) |
| the calendar read in the timesheet | `lib/letflow/modules/hr/timesheets.ex:725` (`calendar_kinds/2`, the country rows of a year as a date-to-kind map), `:645` (`calendar_cell/2`, the kind of a day), `:696` (`working_days_in_month/3` of the country), `:607` (`calendar_missing` when the country has no rows of the year) | **Deviates** (section 7): the map is built from the tenant's calendar when the tenant has one; the rules that read the map do not change |
| the leave day count | `lib/letflow/country_pack/working_calendar.ex:146` (`leave_days/4`: the days of a span minus the `public_holiday` rows, or all the days when the setting `leave.public_holidays` is `counted`); the setting itself is on main (`lib/letflow/identity/tenant_settings.ex:40`) | **Deviates** (section 7): the excluded days come from the tenant's calendar; the rule and the setting do not change |
| the ONE list + detail shell | `web/src/components/ui/listDetail/ListDetail.tsx:73`; the HR screen that uses it: `web/src/modules/hr/HrEmployeesPage.tsx` (the list of the cards and the card in the panel, one route per record) | **Reused**: the calendar screen is the same shell, the same rule 2a (one record in the pane of the list) |
| the month grid | `web/src/components/ui/CalendarGrid.tsx:42` (read-only, one month, Monday first, `renderDay` per day); the screen that uses it: `web/src/modules/maintenance/MaintenanceCalendarPage.tsx:85` (prev/next month, the server's date as "today") | **Reused**: the calendar screen shows the same month view; the grid writes nothing, so the day is opened in the panel |
| the print of a form | the layout language `lib/letflow/documents/form_print.ex:71-75` (the block types `text`, `title`, `field`, `table`, `signature`, `proxy`, `boxed_pairs`, `annex_line`, `signature_table`, `page_break`), the message catalogue `priv/print_forms/messages.json`, the tenant's own copy (`lib/letflow/documents/official_form_templates.ex:209`), the two HR templates already shipped (`priv/print_forms/hr_order_bonus.json`, `hr_order_cancel.json`) and the registry of the web (`web/src/pages/admin/official-forms/officialFormsModel.ts:28`) | **Reused** with one new KZ default template `hr_working_calendar` (section 6) |
| the hours of a working day | the setting `timesheet.hours_per_day` of the HR module (`lib/letflow/modules/hr/settings.ex:78`, the default 8) | **Reused**: the company schedule's hours are this setting; H9 does not add a second one |

### 2.3 What is NOT there (the gap this slice closes)

The audit row 1.2 of `hr-audit-2026-12.md` ends with "**entry screen: no task yet**". The platform today has the country table and
the two read functions, but a company cannot enter its own calendar: the KZ pack has a file for 2026 only, and the H5 design already
names the consequence — "the working calendar of 2027 is not on the trunk (only `working_calendar_2026.json`); with the default
`excluded`, every leave that touches 2027 is refused at approval until the yearly calendar is entered" (`docs/bp/hr/h5-vacation.md`
section 7). This slice is the screen that enters it.

## 3. The screen

### 3.1 The ONE ListDetail

**The list pane holds the days of one year. The panel holds one day: its card, or the create form, or the edit form.** The route
names what the panel holds (`admin/hr/calendar`, `admin/hr/calendar/day/:id`, `admin/hr/calendar/new`), exactly as the employee
screen does (`web/src/modules/hr/hrRoutes.tsx:62-65`, one element for the three routes so the screen stays mounted).

Why the list is the DAYS and not the YEARS: the editable unit of a working calendar is a day (a holiday, a shortened day, a moved
day off), and the rule of the design system is that one record is read and written in the pane of the list — so the day is the
record. The year is the **filter of the list**, not a record of its own: it selects the year the officer works on (the officer
enters the calendar once a year, A-11), and it is a filter and not a record because a year has no fields of its own beyond the
schedule (section 3.4), which the platform holds already.

The list (a table of the days of the year): date, kind, name, source, changed by and when. The rows are the days that are **not
plain working days**: a public holiday, a day off moved, a weekend day worked instead, a shortened day. A plain Monday-to-Friday
without a row is an ordinary working day and is not a row of the list (the platform's rule, `lib/letflow/country_pack/working_calendar.ex:16`).

### 3.2 The month grid (the reuse of the shared component)

The list pane carries a second view of the same list: the **month grid** of the shared component (`CalendarGrid`), the year
filter's year with a month inside it, prev/next month, the server's date as "today" — the pattern of the maintenance calendar
(`web/src/modules/maintenance/MaintenanceCalendarPage.tsx:85`). A click on a day opens that day in the panel, exactly as a click on a row of the table does.

**Why the year GRID is not the shape of the screen.** The shared component renders **one month** (`month` is `YYYY-MM`,
`web/src/components/ui/CalendarGrid.tsx:9`), is read-only ("the grid never writes and has no drag", `web/src/components/ui/CalendarGrid.tsx:1-3`) and its cells are given by
the caller. A year grid would therefore be twelve instances of the component in one pane: a pattern with no precedent on the trunk,
and a grid in which the officer cannot type — while typing a holiday into a grid cell is exactly the act the business needs. The
days list plus the card is the shape the platform already uses for master data, and the grid is added as the read-only view of the
same list, where it costs one component and no new pattern.

### 3.3 The card of a day

The card shows: the date, the kind (the four kinds, in the wording of the catalogue), the name (the title of the day, e.g.
"День Конституции"), the source (the tenant's own row, or the country default the officer has not taken over), the pair (for a
transfer: the two dates and the kind of each), who changed it and when, and the change log of that day.

The two write actions on a card: **Edit** (the form in the panel) and **Cancel** (the row stays, the day is no longer special).

### 3.4 The company schedule: where its two values live

The specification names one company work schedule: "5 days, 8 hours, Mon-Fri" (A-11). Its two values are already somewhere, and
H9 does not move them:

- **the hours of a working day**: the tenant setting `timesheet.hours_per_day` of the HR module (default 8,
  `lib/letflow/modules/hr/settings.ex:78`). It is shown in the header of the list ("Schedule: 5 days a week, 8 hours a day") and is
  edited where it is edited today.
- **the five-day week**: the platform's rule (`lib/letflow/country_pack/working_calendar.ex:16`: a day is a working day when it is Monday to Friday unless a
  row makes it a day off).

**Deviation flagged to the owner (D-253), not decided here.** The module doc says in so many words: "Tenant extra days and the
6-day week are tenant customization and are not part of this module yet" (`lib/letflow/country_pack/working_calendar.ex:17-18`). A company that works six days
a week cannot be expressed by the platform today, and expressing it means changing `working_day?/2` (a **core** function of the
country pack) or adding a tenant setting the timesheet must read — a change of the timesheet's logic, which the owner put into the
WORKFLOW slice. Options: (A) a tenant setting `work_schedule.workdays` read by the tenant-aware calendar reader (p3); (B) a core
change of `working_day?/2`; (C) keep the five-day week and let the tenant express the extra days as day rows (a working Saturday
would then need a `worked_instead` row — the kind exists, so this works today). **BA recommendation: (C) now, (A) in p3** — (C) needs
no core change and no new setting, and the `worked_instead` kind is exactly what it means. The owner decides; nothing of this is
built in H9.

### 3.5 The routes of the screen (planned, not on main)

| Route (planned) | Permission | Answer |
|---|---|---|
| `GET /api/v1/modules/hr/working-calendar?year=` | `:HrAccess` | 200 `{"items": [...], "year": n, "source": "tenant"|"country", "schedule": {...}}` — the effective days of the year |
| `GET /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 200 the day; 404 for an id that is not a day of this tenant (INV-5) |
| `POST /api/v1/modules/hr/working-calendar` | `:HrAccess` | 201 the day (or the two rows of a transfer); 422 the reason codes of section 5.4 |
| `PATCH /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 200 the day; 422 `calendar_day_cancelled` |
| `DELETE /api/v1/modules/hr/working-calendar/:id` | `:HrAccess` | 204 (the row, or both rows of a transfer); 422 `calendar_day_in_use` |
| `POST /api/v1/modules/hr/working-calendar/:id/cancel` | `:HrAccess` | 200 the day, state `cancelled`; 422 `calendar_day_cancelled` |
| `POST /api/v1/modules/hr/working-calendar/print?year=&format=&lang=` | `:HrAccess` | 200 the printed calendar (`application/pdf` or `.docx`); 422 `invalid_format`, `invalid_lang`, `calendar_year_empty` |

The permission is the existing `:HrAccess` of the Chief HR Officer (`lib/letflow/api/authorization.ex:163`); **no new permission
atom, no flag** (D-277). Every route takes no tenant identifier: the tenant is the prefix of the token (INV-1), and a cross-tenant
negative test belongs to the build task (INV-10 has nothing to bind here: no route takes a tenant id).

## 4. The decisions (BA, by the documents; UNVERIFIED where marked)

**D1. The effective calendar of a year is the company's own calendar; the country default is the starting point, not the rule.**

- The tenant's rows of the year, if the tenant has any, ARE the calendar of that year. The country rows of that year are shown as
  the **default to take over** (source `country`), read-only; one button writes them as the company's own rows.
- If the tenant has no rows of the year, the country rows are the calendar (that is the state of every tenant today, and the state
  the platform's readers assume).
- **Why a whole-year rule and not a per-date merge.** The country file is marked UNVERIFIED in its own `source` line ("typed by the
  build task BP-PLATFORM-34 from the public production calendar; not the official government decree and not yet checked against the
  owner's sample timesheet workbook"). A default nobody has checked must not silently govern the days the officer did not touch: the
  company's own decree does. A per-date merge (the codes-table pattern) would leave the unchecked country rows in force on the days
  the officer did not type, which is the one outcome the officer cannot see.
- The rule is one line and both readers of the platform need one line each (section 7). A per-date merge would need a rule per kind
  and a rule for the pair of a transfer.

**D2. The KZ default is pre-filled per year.** The list of a year that the tenant has not taken over shows the country rows of that
year (for 2026: the 20 rows of `priv/country_pack/KZ/working_calendar_2026.json`), each marked "country default"; the button
"take the country default" writes them as the company's rows. For a year the pack has no file for (2027 and later today), the list
is empty and the screen says that the country has no default for that year — the officer enters the days (the year's own government
decree). The copy is refused with `calendar_year_taken` when the tenant already has rows of that year.

**D3. A transfer of a day off is ONE act and TWO rows.** The kind `day_off_moved` (a weekday that becomes a day off) and the kind
`worked_instead` (a weekend day that becomes a working day) are two halves of one decision: the government decree moves a day off
from one date to another (the KZ default of 2026 carries both halves: "2026-03-08 public_holiday International Women's Day" and
"2026-03-09 day_off_moved Day off moved from Sunday 8 March"). The form of a transfer asks for the two dates and the name; the
system writes the two rows and links them (a `pair_date` on each). The card of one half shows the other half. **Editing a transfer
moves both dates together; deleting or cancelling one half does both.** A half that stands alone is refused
(`calendar_transfer_unpaired`).

**D4. The four kinds are the platform's four.** A tenant does not add a kind of its own (the same rule as the kinds of time of the
codes table). The names of the kinds are the wording of the platform's catalogue, so the timesheet and the calendar speak one
language.

**D5. Delete (a draft) and cancel (a row that was in effect).**
- **DELETE** removes the company's own row (or both rows of a transfer) and the day returns to the plain weekday rule. It is
  refused with `calendar_day_in_use` when the year of the row has a **closed timesheet month**: the closed sheet was computed from
  that day and the company signed it (the timesheet close is on main: `POST /api/v1/modules/hr/timesheets/:year/:month/close`,
  `lib/letflow/modules/hr/router.ex:343`). This is a **read** of the timesheet's state, not an effect on it.
- **CANCEL** keeps the row with the state `cancelled` and the day returns to the plain weekday rule as well (the country default
  does **not** come back: the officer has said that this date is not a holiday, and the country default is only a starting point,
  D1). A cancelled row cannot be edited; to bring the day back the officer creates a new row (the change log keeps the history).
- **Why two paths.** The platform's own rule for a document is the same shape: a draft can be deleted, a document that has been
  issued is cancelled and kept (`lib/letflow/modules/hr/router.ex:277-286`, `DELETE /orders/:id` is refused for an order that is not
  a draft). The calendar is not a document and has no states of its own beyond the row's life, but the two paths answer two real
  situations: "I typed it by mistake" (delete) and "the company decided this day is not a holiday" (cancel, and the fact stays in
  the record).

**D6. The rows are the company's own; the country's rows are read-only.** A country row cannot be edited in place: the officer takes
the default over (D2) and then edits the company's own rows. The `source` column of the list says which a row is.

**D7. The change log of a day.** Every write (take over, create, edit, cancel, delete) writes the normal change-log line (who, when,
the row, the old and the new values), as every tenant configuration change does (`lib/letflow/modules/hr/settings.ex` writes no log
of its own, but the HR card's change log is the model's, `lib/letflow/modules/hr/router.ex:180-190`). The log of a day is read on the
card.

**D8. The refusals.** A caller without `:HrAccess` gets the plain 404 (INV-5) on every route, and the id is no oracle. The reason
codes of the writes are in section 5.4. Nothing is written when a write is refused.

**D9. The screen is the Chief HR Officer's; the company's director does not get it.** The calendar carries no personal data, but it
is HR configuration and the officer owns the entry of the calendar (A-11). The tenant administrator has no `:HrAccess` (the carve-out
of the HR permission), so the administrator does not see the calendar: the same rule as the rest of the HR module.

## 5. The data

### 5.1 The table

A new tenant table of the HR module, `hr_calendar_days`, schema-per-tenant (`prefix()`), `tenant_id` kept inside the table (INV-1),
registered in the manifest of `Letflow.TenantProvisioning` (both halves) — the pattern of the codes table
(`priv/repo/migrations/20261211010001_create_time_codes.exs:1`).

| Column | Type | Note |
|---|---|---|
| `id` | uuid, primary key | |
| `tenant_id` | uuid, not null | |
| `date` | date, not null | the day; one row per date (a unique index on `date`) |
| `kind` | text, not null | one of the four kinds (`public_holiday`, `day_off_moved`, `worked_instead`, `short_day`); a check constraint |
| `name` | text, not null | the title of the day, at most 200 characters |
| `state` | text, not null | `active` (the default) or `cancelled`; a check constraint |
| `pair_date` | date, nullable | the other half of a transfer (D3) |
| `changed_by` | uuid, nullable | who wrote the row |
| `inserted_at`, `updated_at` | timestamptz, not null | |

The table starts empty; the migration writes no data (no backfill: the country default is read from the pack, not copied).

### 5.2 The effective calendar of a year (the read)

`effective_rows(country, year, tenant_rows)`:
- the tenant has rows of the year → the tenant's rows are the calendar (the `cancelled` rows stay in the list, marked, and do not
  act as a kind);
- the tenant has no rows of the year → the country rows of the year are the calendar.

The two readers of the platform (`working_day?/2`, `leave_days/4`) keep their rules; they are given the effective rows instead of
the country rows (section 7).

### 5.3 The fields of the day

| Field | Rule | Refused with |
|---|---|---|
| date | a real date; the year of the list is the year of the date | `field_invalid` |
| kind | one of the four (D4) | `calendar_kind_unknown` |
| name | not empty, at most 200 characters | `calendar_name_required`, `calendar_name_too_long` |
| the second date of a transfer | required for `day_off_moved` and `worked_instead`; the two dates must differ | `calendar_transfer_dates_required`, `calendar_transfer_same_date` |
| the pair | the two halves of a transfer name each other (D3) | `calendar_transfer_unpaired` |
| an existing row of the date | a date carries one row: a second row for a date that has one is refused (the officer edits the row) | `calendar_day_exists` |
| a cancelled row | cannot be edited | `calendar_day_cancelled` |
| a row of a year with a closed timesheet month | cannot be deleted | `calendar_day_in_use` |

### 5.4 The reasons of the writes (the codes the routes answer)

`field_invalid`, `calendar_kind_unknown`, `calendar_name_required`, `calendar_name_too_long`, `calendar_transfer_dates_required`,
`calendar_transfer_same_date`, `calendar_transfer_unpaired`, `calendar_day_exists`, `calendar_day_cancelled`, `calendar_day_in_use`,
`calendar_year_taken`, `calendar_year_empty` (the print of a year with no days), `invalid_format`, `invalid_lang`.

## 6. The print

The calendar of a year prints with a **KZ default template** `hr_working_calendar`, the third HR template of the pack
(the two first are `hr_order_bonus` and `hr_order_cancel`). It is a layout file under `priv/print_forms/` in the closed layout
language (`lib/letflow/documents/form_print.ex:71-75`), with its labels in the message catalogue `priv/print_forms/messages.json`
(`ru` and `kk`), and it is listed in the print forms of the KZ pack (`priv/country_pack/KZ/pack.json`, the `print_forms` key) and
in the registry of the web (`web/src/pages/admin/official-forms/officialFormsModel.ts:27-28`, where the two HR templates of the
module sit since PR #5714 added them; a template that is not in that registry does not reach the screen of the tenant
administrator, so the new one is listed there in the same change).

The sheet (one year):
- `boxed_pairs`: the company (the name and the BIN, the same keys as the orders) and the year;
- `title`: the title of the calendar of that year;
- `table`: the **months table** — the rows are the 31 days of a month, the columns are the 12 months, and the cell carries the
  letter of the kind of that day (П = a public holiday, В = a day off, Р = a weekend worked instead, С = a shortened day), the
  weekdays carry no letter. The layout language has no calendar block, and the `table` block expresses a year of days exactly
  (`table` with `rows` and `columns`, `lib/letflow/documents/form_print.ex:75`), so **no core change is needed for the grid of the print**;
- `table`: the **register of the days** — the rows are the days of the year, the columns are the date, the kind and the name;
- `signature_table`: "prepared by" and "approved by" (the signer of the process is the executor, the printed signer is the Director
  of the Company record — В8, `README.md`).

Two prints, as every HR form has (A-4): the **filled** calendar of a year and the **empty** one (the empty one carries no date and
no name: the officer's copy for the year). A tenant that edits its copy of the template prints from its copy
(`lib/letflow/documents/official_form_templates.ex:209`); the default is never changed by the tenant (D-268).

The print writes the print log line, as every prefilled print does (`controls.md` section 5).

## 7. How the timesheet and the leave day count read it (the contract; the switch is p3)

**The rule of the slice: the H9 slice does not change the logic of the timesheet and of the leave count.** It designs the read, so
that the WORKFLOW slice (p3) can switch the two readers in one line each.

| Reader | Where it reads the calendar today | The contract of H9 | The switch (p3) |
|---|---|---|---|
| the timesheet: the kind of a day | `lib/letflow/modules/hr/timesheets.ex:725` (`calendar_kinds/2`: the country rows of a year as a date-to-kind map) and `:645` (`calendar_cell/2`: the kind of the day, `public_holiday` / `day_off` / `shortened_day` / `worked_day`) | the map is built from the **effective rows of the tenant** (section 5.2), the same four kinds and the same keys | one function: `calendar_kinds/2` takes the effective rows instead of the country rows |
| the timesheet: the norm of the month | `lib/letflow/modules/hr/timesheets.ex:696` (`working_days_in_month/3`) and the shortened days at `:701` | the working days of the month are counted over the effective calendar | the count is taken over the effective rows |
| the timesheet: the missing calendar | `lib/letflow/modules/hr/timesheets.ex:607` (`calendar_missing` when the country has no rows of the year) | a year is covered when the **tenant's calendar has rows of it**, or, when the tenant has none, when the country has | the check moves from the country to the effective rows |
| the leave day count | `lib/letflow/country_pack/working_calendar.ex:146` (`leave_days/4`: the days of a span minus the `public_holiday` rows of the country; the setting `leave.public_holidays` decides whether they are excluded) | the excluded days are the `public_holiday` rows of the **effective calendar**; the setting, the rule and the answer `{:error, :calendar_missing}` stay | the excluded list is taken from the effective rows; the function keeps its name and its answers |

**What does not change in the timesheet and in the leave count** (the owner's correction): no state of a timesheet month moves, no
cell of an open month is written, no leave order changes, no balance changes. A change of a calendar row shows **at once** in the
open months (the cells are derived at read time, `h6-timesheet.md` section 3) and **never** in a closed month (the closed sheet
keeps its snapshot). The entity slice writes nothing into a timesheet.

**The reader H9 delivers** (so that p3 is one line each): a function that returns the effective rows of a year for a tenant
(the tenant's rows, or the country rows of that year), beside the country pack's own functions. It is a new function of the HR
module (`Letflow.Modules.Hr.WorkingCalendar`), because the country pack's functions are tenant-free by design (they take a country,
not a tenant) and a tenant-aware read does not belong there.

## 8. Common practice and sources (D-251, D-252)

**Practice followed:** a company's working calendar for a year is published once a year as one document (the government decree of
the holidays and the transfers), every month of the year is worked from that one calendar, and a correction of the calendar applies
from the moment it is made.

| # | Source | What it gives this design | Mark |
|---|---|---|---|
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (the date is quoted in the owner's example orders) | the employer's duty to keep a working calendar; the rule of the shortened day before a holiday | **UNVERIFIED**: the official text was not opened (adilet.zan.kz gave no article text to the BA's tools, `README.md` "Legal claims"); no article number is invented |
| S3 | the owner's sample timesheet workbook (outside every repository, read in place on 10 Dec 2026 by the H6 design, nothing copied) — it carries a holidays sheet and colours the weekends and the holidays of every month | the calendar is entered per year; the sheet reads the calendar; the day kinds of the print | *verified from the example* (the example contains the sheet; it does not prove the rule is in force) |
| S9 | the KZ country pack's own file `priv/country_pack/KZ/working_calendar_2026.json` (the `source` line of the file) | the four kinds and their names; the shape of a day's row (date, kind, name) | the file marks itself **UNVERIFIED** ("not the official government decree") |
| S10 | ISO/IEC 27001:2022, A.8.3 (information life-cycle) and A.5.33 (protection of records): **clause text UNVERIFIED, not opened** | the change log of a row; a cancelled row is kept | UNVERIFIED |

### CORE (as in the books)

- The working calendar of a year is entered once, by one role (the person who keeps the personnel records), and the months of the
  year are worked from it (S3: the sample's holidays sheet).
- The day kinds are a closed list (a holiday, a day off moved, a weekend worked instead, a shortened day): the platform's four
  (`lib/letflow/country_pack/working_calendar.ex:21`).
- A moved day off is one decision with two halves; the two halves move together (the KZ default of 2026 carries them as one
  decree).
- A correction of a calendar row is logged, and a closed month is not recomputed (S10, UNVERIFIED).

### TENANT CUSTOMIZATION (what a tenant may change; all upgrade-safe)

- the days of the company's own calendar (the whole point of the slice);
- the name of a day (the wording the company prints);
- the hours of a working day (the setting `timesheet.hours_per_day`, already on main);
- the print template (the tenant's own copy of `hr_working_calendar`, as of every form, D-268).

**Not customizable in a tenant** (a deviation would be a core change and is not proposed): the four kinds of a day; the rule that
a day is a working day from Monday to Friday (section 3.4, the 6-day week is flagged for the owner); the rule that a transfer
moves both halves; the rule that a year with a closed timesheet month keeps its days.

## 9. The process rows (BP ids)

The `hr` area of the map exists (`scripts/uat/bp_inventory.py`, the area `hr`), so the rows go into `docs/bp/hr.json` with this
page. The ids follow the convention of the HR slices (slice Hn uses BP-HR-n1 to BP-HR-n9); `git grep -n "BP-HR-9" origin/main --
docs test` returned nothing on 15 Dec 2026, and no open branch holds one. All rows are `planned`: **nothing of H9 is built**.

| Id | Title | Actor (permission) | Tasks: screen, route, function | Result |
|---|---|---|---|---|
| BP-HR-91 | See the working calendar of a year and the day in it | Chief HR Officer (`HrAccess`) | the list of the days of the year (`GET /api/v1/modules/hr/working-calendar?year=`); the month grid (the shared `CalendarGrid`); the day card (`GET /api/v1/modules/hr/working-calendar/:id`) | the officer sees the days of the year and the day that is open |
| BP-HR-92 | Enter a public holiday or a shortened day of the working calendar | Chief HR Officer (`HrAccess`) | the create form in the panel (`POST /api/v1/modules/hr/working-calendar`); the change log of the day | the company's own row of that day |
| BP-HR-93 | Move a day off to another date (a transfer of a working day) | Chief HR Officer (`HrAccess`) | the create form of a transfer (two dates, one name) (`POST /api/v1/modules/hr/working-calendar`); the two linked rows | the two halves of the transfer, linked |
| BP-HR-94 | Correct, cancel or delete a day of the working calendar | Chief HR Officer (`HrAccess`) | the edit form in the panel (`PATCH .../:id`); the cancel (`POST .../:id/cancel`); the delete (`DELETE .../:id`) | the day is corrected, kept as cancelled, or removed |
| BP-HR-95 | Print the working calendar of a year | Chief HR Officer (`HrAccess`) | the print buttons of the list; the print of the year (`POST /api/v1/modules/hr/working-calendar/print`); the KZ default template `hr_working_calendar`; the print log line | the printed calendar of the year |

The refusal of every row: a caller without `:HrAccess` gets the plain 404 on every route and nothing changes; a day of another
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
| `test/uat/browser/BP-HR-91-calendar-ui.json` | Chief HR Officer; a user without `:HrAccess` (refusal) | setup (API): a tenant with the country default of the run year not taken over. U1 open "Working calendar", pick the year. U2 read the list: the rows of the country default, marked as such. U3 take the default over (the button); U4 open a day, edit its name, save. U5 the month grid: click a day, the card of that day opens in the panel. U6 (refusal) the user without the HR permission opens the screen URL | U1: the list of the year. U2: the rows carry the country source; no row of another year. U3: the rows are the company's own (the source column changes); the button is gone. U4: the card shows the new name and the change log has a line. U5: the card of that day. U6: the same page as a screen that does not exist | delete the rows the run created (the delete of a row of a year with no closed month is allowed) |
| `test/uat/browser/BP-HR-92-holiday-ui.json` | Chief HR Officer | setup: a year with no rows of the company. U1 "New holiday" in the panel: the date, the kind, the name. U2 save. U3 the row in the list. U4 a second row for the same date. U5 a holiday in another year | U1: the form. U2: the row exists. U3: the row of the list shows the date, the kind and the name. U4: the refusal on the form, nothing written. U5: the row lands in the other year's list | delete the rows the run created |
| `test/uat/browser/BP-HR-93-transfer-ui.json` | Chief HR Officer | setup: a year with no rows. U1 "New transfer": the weekend date, the weekday date, the name. U2 save. U3 the card of one half: the other half is named. U4 delete one half | U2: two linked rows. U3: the card names both dates and both kinds. U4: both halves are gone | nothing to clean up (the rows are deleted in the run) |
| `test/uat/browser/BP-HR-95-calendar-print-ui.json` | Chief HR Officer | setup: a year with a few rows. U1 print the year (filled). U2 print the empty calendar. U3 the tenant administrator opens the official forms screen and reads the list of the templates | U1: the sheet with the months table and the register of the days. U2: the empty sheet, no date and no name. U3: `hr_working_calendar` is in the list | delete the rows the run created |

## 11. Build tasks of the slice (in order; each under about 500 lines and 15 files)

The audit sized the calendar entry as a missing screen of a known row; this slice is one small module. Paths under
`lib/letflow/modules/hr/` and `web/src/modules/hr/` are **planned, not yet on main** for the calendar parts (the module itself is on
main since H1). Every backend task adds a tenant data path: it goes through the security review and moves the route-count and scope
pins (`length(snapshot) ==`). Every web task carries its browser scenario file and the screenshot matrix.

| # | Task (title proposal) | Files (planned) | Needs | Acceptance (checkable) |
|---|---|---|---|---|
| H9-1 | `feat(hr): the working calendar of a year (the tenant's rows over the country default)` | the tenant table and its migration (registered in the manifest of `Letflow.TenantProvisioning`), the module `Letflow.Modules.Hr.WorkingCalendar` (the effective rows, the take-over of the default, the create, the edit, the cancel, the delete), the routes, the change-log line, the tests (the refusals of section 5.3, a cross-tenant negative test, a no-permission test as not found); ~450 lines, ~9 files | H1 merged (the module and the `:HrAccess`) | the list answers the effective days of the year; a tenant's rows win over the country rows; the take-over writes the country rows as the company's rows and is refused the second time; the four kinds are refused outside the list; the delete is refused for a year with a closed month |
| H9-2 | `feat(hr): the print of the working calendar (the KZ default template `hr_working_calendar`, filled and empty)` | the layout file `priv/print_forms/hr_working_calendar.json`, the labels in `priv/print_forms/messages.json`, the entry in the print forms of the KZ pack, the mapper and the print route, the print log line, the registry of the web and its messages, the tests; ~350 lines, ~8 files | H9-1 | the filled sheet carries the months table and the register of the days; the empty sheet carries no date and no name; a tenant's own copy of the template is used when it has one |
| H9-3 | `feat(web): the working calendar screen (the ONE ListDetail: the days of the year, the month grid, the day card and the forms in the panel)` | the screen, the routes of `hrRoutes.tsx`, the messages (ru/en/kk), the unit tests, the harness fixture, the shots, the browser file `BP-HR-91-calendar-ui.json`; ~450 lines, ~10 files | H9-1 | the list shows the days of the year with the source; the panel holds the card and the forms; the grid opens the day; the browser file passes the format guard; the shots matrix is complete |
| H9-4 | `feat(web): the create, the edit, the cancel and the delete of a day, and the transfer form` | the forms of the panel (holiday, shortened day, transfer), the refusal messages, the unit tests, the browser files `BP-HR-92`, `BP-HR-93`; ~400 lines, ~9 files | H9-3 | the refusals of section 5.3 are shown on the form; the two halves of a transfer move together; the delete of a row of a year with a closed month is refused |
| H9-5 | `feat(web): the print buttons of the working calendar (the filled and the empty print)` | the buttons, the download of the printed file, the unit tests, the browser file `BP-HR-95-calendar-print-ui.json`; ~250 lines, ~6 files | H9-2, H9-3 | the print of the year downloads; the empty print carries no date; the template is in the list of the official forms of the administrator |
| H9-6 | `docs(hr): the working calendar rows in the map (BP-HR-91 to BP-HR-95) become `partial`, and the audit row 1.2 of `hr-audit-2026-12.md` names the slice` | `docs/bp/hr.json`, `docs/bp/hr.md` (regenerated), `docs/bp/hr/hr-audit-2026-12.md`; ~60 lines, ~3 files | H9-1 to H9-5 | the rows name the built routes and the tests; `bp_doc.py --check` passes; `check_catalog.py` is green |

Order: H9-1, then H9-2 and H9-3 (they touch the module router and the screen separately), then H9-4 and H9-5, then H9-6. **The
WORKFLOW slice (p3) waits for H9-1** (it is the slice that switches the timesheet and the leave count to the tenant's calendar).

## 12. Open points (none blocks the build; the PM is told)

1. **The 6-day week and the extra working days** (section 3.4): a deviation of the platform, flagged to the owner with the three
   options. The BA recommends (C) now (a working Saturday is a `worked_instead` row) and (A) in p3.
2. **The switch of the readers** (section 7): the timesheet and the leave day count read the tenant's calendar in the WORKFLOW
   slice (p3), not here. Until then the country's rows are what they read, and the entity is in place for the switch.
3. **The KZ default of 2027 and later**: the pack has a file for 2026 only. The screen shows that the country has no default for
   those years; the officer enters the company's own days. A new country file is a new file in the pack (the country pack's own
   rule, `lib/letflow/country_pack/working_calendar.ex:30-31`), not a change of this slice.
4. **The legal claims** (section 8): the Labour Code articles on the working calendar and the ISO clauses are UNVERIFIED; a person
   with access to the texts checks them before a printed sheet names an article. The printed sheet of this slice names no article
   (it is a calendar, not an order), so nothing waits on that.
5. **Values marked "UAT assumption, to be confirmed by the process owner"**: the take-over of the country default writes the
   country's rows as the company's rows (D2); the delete is refused for a year with a closed timesheet month (D5); the company's own
   calendar wins as a whole over the country default (D1).
