# HR slice H5: vacation: application, order, balance; holidays inside a leave as a tenant setting (design)

Written 10 Dec 2026 by the business analyst (task T-4381, HR build slice 10 of the order in
[hr-audit-2026-12.md](hr-audit-2026-12.md), section 2, row 10; owner decision D-276 "the HR build starts now", with the owner's
answer 2 "holidays inside a leave: a per-tenant setting, default excluded"; D-277 "masking and the rest of that security is
postponed"). **Design only: no code, no tenant, no module install.** The decisions on this page were taken by the business analyst
from the specification pages, the code on the product trunk and the owner's example documents, as the owner asked (D-276: no
questions to the owner on details); the PM is told afterwards. Every point that rests on a source the analyst could not read is
marked UNVERIFIED.

**Sources read for this page.**
- The specification: [processes.md](processes.md) 2.3 (vacation), 2.6 (cancel), [entities.md](entities.md) 1.5 (orders), 1.9
  (kinds of time), 1.10 (vacation balance), [controls.md](controls.md) 3 to 5, [first-slice.md](first-slice.md) (H5 row),
  [uat-outlines.md](uat-outlines.md) U-6, U-7, U-10, [README.md](README.md) (A-16, A-17, A-18, В5, "Legal claims", "Still open" 4).
- The codes-table design of the open branch of T-4376 (`docs/bp/hr/codes-table.md`, planned, not yet on main): the system kinds
  `annual_leave`, `unpaid_leave`, `study_leave` are used here by those names; this page adds no kind and no code.
- The sibling H4 design (T-4380, `docs/bp/hr/h4-dismissal.md`, planned, not yet on main), decision D1 there: "compensation typed
  until H5"; build task H5-5 below is the change that decision hands to H5.
- The owner's example documents in the folder outside every repository (the leave application, the leave order, the owner's
  draft). **Read in place for layout and field names only (D-261).** No name, number, date or amount of any person is on this page.
- The code of the trunk at the merge base of this branch (commit `d9a3ff8bc`, 10 Dec 2026); each reference below is `file:line`.

**What exists on the trunk for this slice (READ).**

| Part | Where | Use in H5 |
|---|---|---|
| The HR permission "Chief HR Officer" (P-1, option A) | `lib/letflow/api/authorization.ex` (`:HrAccess`, held by no built-in role) | every H5 route and screen asks for it |
| The working calendar of the country: rows `public_holiday`, `day_off_moved`, `worked_instead`, `short_day` | `lib/letflow/country_pack/working_calendar.ex` (kinds) (`rows/2`) (`covers?/2`) | the source of the public holidays inside a leave (decision D2) |
| The days of annual leave per year: tenant setting `leave.days_per_year`, never below the country minimum | `lib/letflow/identity/tenant_settings.ex` (allowed keys), `lib/letflow/identity/tenant.ex` (`validate_leave_days`), `lib/letflow/country_pack.ex` (`leave_minimum`), the effective value shown by `lib/letflow/routers/tenant_settings.ex::POST /api/v1/tenant/settings/country-pack/load` | the accrual rate of the balance (decision D4) |
| The tenant settings write: one route `PATCH /tenant/settings` under `:TenantSettingsManage` | `lib/letflow/routers/tenant_settings.ex` | the new holidays setting is one more allowed key of it (decision D1) |
| The country pack's own note that "a leave that spans a public holiday" changes an algorithm and was left out until a tenant needs it | `lib/letflow/country_pack.ex` | this slice is that moment: the algorithm is in core code, the choice is a tenant setting |
| One-action approval on a route stage (executor = approver, two log facts) | `lib/letflow/approval/stage.ex` (`one_action_fact!`) | "Execute and approve" in `one person` mode |
| The versioned documents service: draft, issue with a number, cancel | `lib/letflow/documents.ex` (`create_draft`) (`issue`) (`cancel`) | the application and the order are documents of this service |
| Number sequences, a cancelled number returns only if last, else a logged gap | `lib/letflow/number_sequences.ex` (`cancel_number`) | the К series of the order |
| The tenant copy of a country default print form | `lib/letflow/documents/official_form_templates.ex` (`copy_default`) (`active_for_print`) | the two print forms of this slice |

**What H5 needs from the earlier HR slices (PLANNED, not on the trunk).** H1: the HR module shell, the employee card with the
status `candidate / working / dismissed`, the change log, the Company signer. H2: the order engine (states, the К series, the
cancelling order). H3: the assignment register with the start date (the accrual starts there). The codes table (T-4376 design):
the kinds of time of the leave types. **H5 is not built before H3 has merged**; the build tasks below say so one by one.
Two things are out of this slice: the vacation schedule (В1: not needed now) and maternity or
child-care leave (README scope: the timesheet carries its kind, this process does not issue it).

## 1. The process (rule of thumb D-223: a human at each step, so a business process)

| Step | Document | Actor | Screen form | System functions | Result |
|---|---|---|---|---|---|
| 0 | start "Leave" from the card of a WORKING employee; choose the type (annual paid, without pay, study) | Chief HR Officer | employee card: button "Leave", type choice; the card shows the **balance of days** | refuse when the employee is not working (R1) | a leave process, open |
| V1 | **leave application** (kept, or printed empty for a hand-written one; may be marked "not needed" with a reason, A-3) | Chief HR Officer | application form on the card | from and to typed; the system counts the leave days (D2) and shows them; shows the balance and a **warning** when an annual leave exceeds it (D5); a **warning** when another employee is on leave in the same period (A-18); refuses an overlap with the same employee's own approved leave (R4) | application approved, printed filled or empty |
| V2 | **leave order** (series К) | Chief HR Officer | order form | basis = the application (date taken from it); the from, to and the counted days are taken from the application and may be changed; "pay with the salary of month" typed text (D9); "Execute and approve" in one action with two log facts; the К number at approval; for an annual leave a "taken" movement of the counted days is written to the balance (D4); the counted days, the number of public holidays excluded and the value of the setting used are STORED on the order (D3) | order approved, numbered, balance reduced |
| V3 | print the order, sign on paper, mark it closed | Chief HR Officer | order form, print | print log; state printed, then closed | process finished |

**The fields of the application** (from the layout of the example, D-261; names only): the addressee (the Director, from the
Company record), "from" the employee's position and full name, the title, the type of leave, the dates from and to, the number of
days in figures and in words, the line about paying the leave pay with the salary of a month, the employee's full name, an empty
signature line, the date.

**The fields of the order:** number and series (К), date and city, the title of the type ("granting annual paid leave", "leave
without pay", "study leave") with the employee's name, the legal basis sentence (template text, UNVERIFIED: the example cites the
Labour Code of 23 Nov 2015 with no article), item 1: the employee, position, leave from and to, duration in calendar days; item 2
(annual paid leave only): to the chief accountant, pay the leave pay with the salary of the month typed; the basis line (the
application of date D); the printed signer (Director from the Company record, В8); the line "acquainted with the order" with an
empty signature and date.

**Refusal rules (each refused with a plain sentence; nothing is written; no number is consumed):**
- R1: a leave for an employee who is not "working" (a candidate or dismissed).
- R2: "to" before "from"; a "from" before the assignment start date.
- R3: counted days of zero (for example a leave made only of public holidays when they are excluded).
- R4: the period overlaps an approved, not cancelled leave of the SAME employee (another employee is a warning only, A-18).
- R5: the holidays setting is `excluded` and the working calendar of the country has no rows for a year the leave touches
  (`covers?/2` false): the days cannot be counted honestly, so the order is refused at approval with the sentence "the working
  calendar for year Y is not entered" (the application draft is kept, with the same text as a warning).
- R6: the order without its step V1 done or marked not needed.
- R7: a balance correction (section 3) with no reason, or with a days value of zero or more than two decimals.
- R8: any read or write by a user without the HR permission, including the tenant administrator: the same answer as for a record
  that does not exist (INV-5, controls.md 4); nothing changes.

**Cancelling a leave (processes.md 2.6, H2's cancelling order):** a cancelling order of the leave order writes a "returned"
movement of the same days to the balance (the "taken" movement is never deleted, the register only grows); the order keeps its
number and is marked cancelled; both writes are in the change log. A cancelled draft process can simply be deleted (no number
was given). A leave already started is cancelled the same way; a partial recall (return from leave) is a later order kind, not
this slice.

## 2. Holidays inside a leave: the per-tenant setting (owner answer 2, D-276)

| Item | Design |
|---|---|
| Key | `leave.public_holidays` in the tenant settings (one more key of `@allowed_keys`, `lib/letflow/identity/tenant_settings.ex`), values `excluded` and `counted`; an absent key reads `excluded` (the owner's default), the way an absent `country` reads KZ (`lib/letflow/country_pack.ex`) |
| Who sets it | the tenant administrator through the existing `PATCH /tenant/settings` (`:TenantSettingsManage`, `lib/letflow/routers/tenant_settings.ex`). It is company configuration, not HR data, so it stays with the administrator like `leave.days_per_year`; the GET of the same router shows the effective value as it shows `leave.days_per_year` (). Any other value is refused by the settings validation with a plain sentence |
| `excluded` | leave days = the calendar days from "from" to "to", both included, MINUS the days that carry a `public_holiday` row of the tenant's country calendar (`WorkingCalendar.rows/2`, kinds at `lib/letflow/country_pack/working_calendar.ex`). A public holiday on a Saturday or Sunday is excluded too (it is a calendar day of the leave and a holiday by the row) |
| `counted` | leave days = the calendar days from "from" to "to", both included |
| Not excluded in either mode | `day_off_moved` days (a weekday that is a day off by transfer, not a holiday by law), weekends, `short_day` and `worked_instead` days: they are calendar days of the leave. **BA decision, UNVERIFIED against the Labour Code** (the analyst read no article saying which days are excluded; a tenant whose practice differs sets `counted` and corrects by the balance correction, or asks for a core change: a deviation flagged in section 6) |
| Which leave types | the setting applies to all three types of this slice: annual paid, without pay, study (the order prints one number of calendar days for every type). UAT assumption, to be confirmed by the process owner |
| The "to" date | the officer types "from" and "to"; the screen shows the counted days and, when holidays were excluded, the line "N public holidays not counted" with their dates. A helper "end date for N days" (the screen proposes "to" so that the counted days equal N) is offered on the application form; the officer may accept or overwrite it |
| A change of the setting | applies to applications and orders approved AFTER the change: an approved order keeps the counted days, the number of excluded holidays and the setting value it was counted with (stored on the order, D3); nothing is recounted |

## 3. The vacation balance (entities.md 1.10)

- **The register.** One row per movement: employee, date, kind, days (two decimals, positive or negative), the source document (the
  order or the correction), the reason (for a correction). Kinds: `taken` (an approved annual-leave order, negative), `returned`
  (its cancelling order, positive), `compensation` (an approved dismissal order, negative: build task H5-5), `correction`
  (manual, with a reason, either sign; the first correction of an employee hired before the system is the opening balance).
  The register is not a ledger (D-225: a ready-made register for reporting, posted at the approve event of the order).
- **Accrual is computed, not stored** (D4): earned = `leave.days_per_year` / 12 for each full month of employment from the
  assignment start date to the date asked for, two decimals. The card shows the accrual as one line per month on demand (a
  derived line, not a stored row). Reason: no scheduled job and no row per employee per month (the rule of thumb D-223: a
  machine-only flow over every record is a function, not a process); entities.md line 9 leaves the storage of the balance to the
  designer, the business rule is the same.
- **Balance** = earned + the sum of the stored movements, shown on the card with the date it is valid for, and on the application
  and order forms.
- **Leave without pay and study leave** do not change the balance (processes.md 2.3: UNVERIFIED rule, to confirm with В5; kept).
  Whether a long leave without pay shortens the months that earn leave is UNVERIFIED and out of this slice (a later correction can
  express it).
- **A change of `leave.days_per_year`** changes the computed accrual of every month (the simple rule). UAT assumption, to be
  confirmed by the process owner: a tenant that wants the old rate kept for past months records a correction.

## 4. Decisions of the business analyst (the PM is told afterwards)

| Id | Decision | Source and reason |
|---|---|---|
| D1 | The holidays rule is ONE tenant setting `leave.public_holidays` = `excluded` (default) or `counted`, set by the tenant administrator through the existing tenant settings route | owner answer 2 (D-276); `tenant_settings.ex`; `lib/letflow/country_pack.ex` (an algorithm, not a table) |
| D2 | Only `public_holiday` rows of the country calendar are excluded; transferred days off are counted | BA decision, UNVERIFIED (section 2) |
| D3 | The order stores the counted days, the number of excluded holidays and the setting value used; nothing is recounted later | an approved order is fixed (controls.md 3) |
| D4 | Accrual is computed from the assignment start and `leave.days_per_year`; only taken, returned, compensation and correction movements are stored | entities.md 1.10 and line 9 (designer's choice); D-223 |
| D5 | An annual leave longer than the balance is a WARNING, not a refusal (a leave in advance is common practice); the warning text names the balance and the excess | processes.md 2.3 V1 ("a warning if the leave exceeds it") |
| D6 | An overlap with another employee is a warning (A-18); an overlap with the same employee's approved leave is refused (R4) | README A-18; a person cannot be on two leaves |
| D7 | The order is in series К, numbered at approval, one employee per order | entities.md 1.5 (the order table), README A-32 |
| D8 | H5 writes NOTHING to a timesheet: H6 derives the month sheet from the approved orders (the leave order's type gives the kind `annual_leave`, `unpaid_leave` or `study_leave` of the codes table) | first-slice.md, H6 flow ("derived from the calendar and the approved orders"); avoids a dependency on H6 |
| D9 | "Pay with the salary of month" is typed text on the order (no payroll in the product, D-262) | the example order; entities.md 1.5 |
| D10 | Legal basis sentences are template text and stay UNVERIFIED | README "Legal claims" |
| D11 | Masking, encryption, a reveal action and a read log are NOT part of this slice (owner D-277): every field is an ordinary field under the HR permission and the change log | D-277 |
| D12 | The holidays setting is configuration, not HR data, so it is NOT behind `:HrAccess`: the tenant administrator sets it, as he sets `leave.days_per_year` | P-1 carve-out is for HR data only (`lib/letflow/api/authorization.ex`) |

## 5. CORE and TENANT CUSTOMIZATION (D-251, D-252)

**Practice followed:** paid annual leave as an entitlement accrued over the service year and recorded per employee (an
entitlement register with accrual, taking, compensation on termination), granted on a written request and a numbered order;
public holidays falling within the leave are not counted towards it in countries whose law says so. Sources: S1 Labour Code of
the Republic of Kazakhstan of 23 Nov 2015 (the leave minimum of 24 calendar days, Art. 88: SECONDARY-READ as in the README; the
exclusion of holidays: **UNVERIFIED**, no article read); ILO Holidays with Pay Convention (Revised), 1970 (No. 132), Article 6
paragraph 1 (public and customary holidays within the annual holiday are not counted as part of the minimum annual holiday with
pay): **UNVERIFIED**, cited from the analyst's knowledge, the text was not opened in this task; S6 Armstrong, *Handbook of Human
Resource Management Practice* (edition not fixed; **UNVERIFIED**, not opened).

**CORE:** the two-step shape (request, then numbered order); the count of calendar days with the holiday rule; the stored count on
the approved order; the balance as accrual plus stored movements; the "returned" movement of a cancelling order; the HR
permission guards every read and write.

**TENANT CUSTOMIZATION (upgrade-safe):** `leave.public_holidays` (excluded or counted); `leave.days_per_year` (never below the
country minimum, existing); the print templates of the application and the order (copied from the KZ default and edited,
`lib/letflow/documents/official_form_templates.ex`); the prefix and suffix of the К series; the module's `approval` setting. **Not customizable:**
which calendar kinds count as holidays (D2), the numbering at approval, the refusal rules R1 to R8.

## 6. Deviations flagged (none blocks the design)

1. A tenant whose law or practice also excludes transferred days off (D2) cannot express it by a setting. Options: (a) keep D2 and
   correct by a balance correction; (b) a third value of the setting `excluded_with_transfers`; (c) a core change of D2 after a
   person reads the Code. Recommended: (a) until a tenant asks; it is UNVERIFIED either way.
2. The working calendar of 2027 is not on the trunk (only the 2026 calendar file, `working_calendar_2026`); with the default `excluded`, every leave
   that touches 2027 is refused at approval (R5) until the yearly calendar is entered (README "Still open"; the entry screen has no
   task yet, audit 1.2). This is intended (an honest count) and is named in the build task H5-2 as a precondition of the UAT.
   Update of 1 Jan 2027 (T-5635): the KZ pack now holds `priv/country_pack/KZ/working_calendar_2027.json`; the text above is
   the state when this page was written.

## 7. The browser scenarios of the screens of this slice (D-275, format: ../uat-browser-scenario-format.md)

Two files, played by the generic driver; language `ru` (the HR screens ship Russian first, README scope); invented data only; the
tenant is the HR acceptance tenant (sss-co, created when H1 is ready, D-265): **BLOCKED-by-environment until that tenant exists and
H5 is built**. Actor: the Chief HR Officer of the roster of that tenant (the roster has no such actor yet: it is added when the
tenant is created; no step is written for an actor that does not exist); the tenant administrator of that tenant for the refusal
step. Labels are named in the files only after the screens exist, from their catalogue (rule 4 of the format); the outlines below
say what the user does, not the label texts. Dates of the leaves are chosen at run time from the rows of the working calendar
(a span with one public holiday inside, read at the start), never typed as fixed dates.

**`test/uat/browser/BP-PLATFORM-55-annual-leave-ui.json` (planned, not yet on main)**
1. API setup: an invented employee hired through H3; read the tenant's `leave.public_holidays` (expect absent = excluded); read
   the employee's balance B at the start; pick from the working calendar a span of N calendar days that contains exactly one
   public holiday.
2. UI: open the card, press Leave, choose annual paid leave; type the span; expect the counted days N-1 and the line naming the one
   public holiday not counted; the balance B is shown.
3. UI: approve the application; open the order: basis, dates and N-1 days prefilled; type the month text; press "Execute and
   approve".
4. UI expect: the К number is assigned; the card's balance is B-(N-1); the order's history shows two facts (executed by, approved
   by).
5. UI: a second application overlapping the first: a readable refusal (R4).
6. UI: an application longer than the balance: a warning, not a refusal (D5); discard it.
7. Refusal (one per group): the tenant administrator opens the card and the order: the same answer as a record that does not exist.
8. Cleanup: a cancelling order of the leave order; expect the balance back to B and the order marked cancelled with its number.

**`test/uat/browser/BP-PLATFORM-57-leave-holidays-setting-ui.json` (planned, not yet on main)**
1. API setup: as above; the tenant administrator sets `leave.public_holidays` = `counted` (setup step, the undo is in cleanup).
2. UI (Chief HR Officer): the same span of N days counts N, with no "not counted" line.
3. UI: an order approved under `counted` keeps N after the administrator sets the value back to `excluded` (D3).
4. UI: a balance correction with no reason: a readable refusal (R7); with a reason and +1.5 days: the balance rises by 1.5.
5. Cleanup: the cancelling order of the leave; a correction of -1.5 with the reason "UAT cleanup"; the setting removed (absent =
   excluded).

Expectations of both files come from this page and processes.md 2.3, never from fixed numbers (numbers are read at the start).

## 8. Build tasks of the slice (each under about 500 lines and 15 files; in this order)

| # | Task | Files (planned) | Needs |
|---|---|---|---|
| H5-1 | Backend, core: the setting `leave.public_holidays` (allowed key, validation of the two values, effective value in the GET) and the pure function that counts the leave days of a span for a country and a setting value, with the list of excluded holidays and the "calendar missing" answer; unit tests on the KZ 2026 rows (a span with a holiday, a weekend holiday, a transferred day off, a span crossing into an uncovered year) | `lib/letflow/identity/tenant_settings.ex`, `lib/letflow/identity/tenant.ex`, `lib/letflow/routers/tenant_settings.ex`, a new function beside `lib/letflow/country_pack/working_calendar.ex` (name set by the developer), their tests, the runbook settings table if it lists the keys | nothing from HR: can be built first, in parallel with H1 to H3 |
| H5-2 | Backend: the leave types, the application and the leave order as HR document kinds; the fields above; refusal rules R1 to R6; the stored count (D3); the warnings D5 and A-18 | the HR module's definitions and handlers (paths set by H1), their tests incl. the cross-tenant negative test of each new route (INV-10) | H5-1, H3 merged, H2 merged |
| H5-3 | Backend: the balance register (taken, returned, correction), the computed accrual, the balance read for the card and the forms, the correction route with R7, the "returned" movement written by the cancelling order | the HR module's register and its handlers, the H2 cancelling-order hook, tests | H5-2 |
| H5-4 | The two KZ default print templates (application, order) in Russian, with the legal sentence marked UNVERIFIED in their source line | `priv/country_pack/KZ/pack.json` (`print_forms`), `priv/print_forms/` and its messages, pin tests | H5-2 |
| H5-5 | Backend: the dismissal order of H4 PROPOSES the unused days from the balance (the officer may change them) and its approval writes the `compensation` movement; the cancelling order of a dismissal writes it back (closes H4's decision D1) | H4's handlers, the register of H5-3, tests | H5-3, H4-2 merged |
| H5-6 | Web: the Leave button and the balance on the card, the application and order forms (counted days, the holidays line, the end-date helper, the warnings), the balance movements list with the correction form; ru/kk/en labels; screenshot matrix | the HR module's pages in `web/src/modules/` (path set by H1) | H5-3 |
| H5-7 | The two browser scenarios of section 7 and the status of BP-PLATFORM-55/56/57 moved to implemented | `test/uat/browser/`, `docs/bp/platform.json` | H5-6 merged, the tenant sss-co, its Chief HR Officer actor and the working calendar of the run year exist |

The design rows of this slice in the process map: BP-PLATFORM-55 (annual leave: application, order, balance), BP-PLATFORM-56
(balance correction), BP-PLATFORM-57 (the holidays setting), all `planned` in `docs/bp/platform.json`.

## 9. Open points (none blocks the design)

1. UNVERIFIED: which days the Labour Code excludes from a leave (D2); the ILO C132 and handbook citations (section 5); every
   article of the templates (D10).
2. UAT assumption, to be confirmed by the process owner: the setting applies to all three types (section 2); the accrual rate of
   past months follows the current `leave.days_per_year` (section 3).
3. Not this slice: the vacation schedule (В1), maternity or child-care leave orders, a recall from leave, the effect of a long
   unpaid leave on the months that earn leave, the employee's own view of the balance (U-16, later).
