# HR audit, December 2026: what is done, what is missing

Written 10 Dec 2026 by the business analyst (task T-4350, the owner's request of 10 Dec 2026 through the PM). The date of this
page is the day it merges. **Analysis only:** nothing was built, no tenant was created, no module was installed, nothing was run
on QA for HR.

**Where this page lives.** The task asked for `docs/hr-audit-2026-12.md`; a business-process map task may change only `docs/bp/`
(the path guard of the map workflow), so the page sits beside the HR specification as `docs/bp/hr/hr-audit-2026-12.md`, with the
file name kept.

**What was read.** The HR specification on the product trunk, `docs/bp/hr/` (seven pages). The owner calls it "v2"; on trunk it is
**V4** (7 Dec 2026, owner decision D-268, `docs/bp/hr/README.md`). It was read against the code, screens, process definitions
and process map of the product trunk at commit `087ae1c0b` (10 Dec 2026). Every "done" or "partly" cell names a file and line on
that commit. The `lib/letflow/number_sequences.ex` cells below were re-read and re-pointed at commit `c2666f31e` (15 Dec 2026), the
trunk this branch carries.

**Owner decisions read.** The texts of D-261 to D-269 are rows of the portfolio decision register (`ai-dala-portfolio/DECISIONS.md`,
rows 407 to 415). That register is outside this repository, so the HR rows were copied into the task folder of T-4350 for the gate.
Not all of these decisions are about HR:

| Decision | Date | About HR? | What it says for HR |
|---|---|---|---|
| D-261 | 5 Dec | yes | The owner's rough HR draft goes to the BA (hiring, timesheet, vacation, dismissal, unlinked documents) |
| D-262 | 5 Dec | yes | HR is a common module; one role "Chief HR Officer"; payroll later; order numbers keep prefix and suffix, restart each year except the personnel series, whose last number is 20 and can be edited; probation is mandatory; approval is a setting PER MODULE, and when the executor is also the approver, executing and approving are ONE action |
| D-263 | 6 Dec | no | Lab test tiers |
| D-264 | 7 Dec | no | Product first, the lab stays small |
| D-265 | 7 Dec | yes | First slice H1 to H4 and design checks P-1 to P-3 accepted; new tenant "sss-co", created only when H1 is ready; the officer's answers В1 to В11; owner note: approval by one, two, N or a fixed route is standard for about 90 percent of processes |
| D-266 | 7 Dec | indirectly | HR pages are PRODUCT work, not lab work |
| D-267 | 7 Dec | yes | A cancelled order's number returns only if it is the last of its series, else a logged gap; leave minimum 24 calendar days, a tenant may not go below it; process signer = executor, printed signer = Director; deduction ticks stored on the card; timesheet form and codes are the employer's choice |
| D-268 | 7 Dec | yes (items 4 to 6) | Timesheet codes are a translation table (kind of time to the tenant's own code); print forms are templates each tenant edits, with a default per country; 24 days is SECONDARY-READ |
| D-269 | 7 Dec | no | Answers on exam, procurement and maintenance rows; nothing about HR |

**Personal data.** The owner's example documents were not opened in this task, not copied and not quoted. This page names kinds of
documents only.

**What could not be verified.** Every Labour Code article (leave days, timesheet, dismissal grounds) is UNVERIFIED or SECONDARY-READ,
as `docs/bp/hr/README.md` (section "Legal claims") says. This audit did not change those marks.

## 0. In one paragraph

**No HR module exists.** There is no HR code in `lib/`, no HR screen in `web/src`, and no HR process definition. HR is not in the
compiled module list (`config/config.exs`) or the web module list (`web/src/modules/registry.ts`). Since 7 Dec, the team
has built several **shared platform parts the HR slices will reuse**: the per-module approval route (one stage), the gap rule for
cancelled numbers, the year of a number in the tenant's time zone, the country data pack (working calendar, leave minimum, default
print forms), and the print-template editor. What is still missing for HR: every HR-specific part (employee card data, orders,
hiring, dismissal, vacation, timesheet, unlinked documents) and four platform gaps:
1. Keeping the tenant administrator out of HR data (P-1).
2. (P-2, encrypted, masked, revealable field: POSTPONED by the owner, D-277, 10 Dec 2026; not a gap to close.)
3. An editable counter and a number suffix (P-3).
4. One-action approval at run time: the setting is stored, but the run time refuses it.

## 1. Area by area

Legend: **DONE** = built, with the place. **PARTLY** = built in part, the missing part named. **MISSING** = nothing on trunk.
"Tasks" = task ids of the team's queue or history; "no task yet" when none covers it.

### 1.1 Hiring (`docs/bp/hr/processes.md`, section 2.1; slice H3)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Employee record with a personnel number | the org module's employee record: personnel number `code`, unit, position, optional login (`priv/modules/org/entity_definitions/org_employee.json`); screen Employees (`web/src/modules/org/orgRoutes.tsx::employees -> EmployeesPage`) | the record has only code, full name, unit, position, login, active and an import key (fields in `org_employee.json`); no surname, name and patronymic as separate fields, no gender, no personal-sheet data | personal-sheet data (README A-7, A-30), the same-name warning (A-31), the "working / dismissed" status | no task yet |
| Five steps: application, labour contract, hiring order, tax-deduction statement, personal sheet | - | - | all five forms, the process, "next step with one button", "my open processes" | no task yet |
| Probation fields, "probation passed" mark | - | - | all of it | no task yet |
| Assignment record and contract register | - | - | both registers | no task yet |
| Deduction ticks stored on the card (В11, D-267) | - | - | the stored ticks | no task yet |
| Print filled and empty | the print-template mechanism (see 1.8) | no HR template exists among the default print forms of the KZ pack (`priv/country_pack/KZ/pack.json`, key `print_forms`: stock and asset forms only, titles in `priv/print_forms/messages.json`) | the HR templates (application, contract, order, personal sheet, tax statement) | no task yet |

### 1.2 Timesheet (`processes.md` 2.2, `first-slice.md` "H6 timesheet, specified"; slice H6)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Working calendar per country (holidays, transferred days) | table and functions: `lib/letflow/country_pack/working_calendar.ex` (`working_day?`) (`working_days_in_month`); KZ 2026 seed (the file `working_calendar_2026.json` of the KZ pack folder, marked UNVERIFIED in its own `source` line) | the seed is not yet checked against the official calendar (README "Still open" 2); no screen where the Chief HR Officer enters next year's calendar | entering the calendar for 2027 and later years | T-4217 (done, BP-PLATFORM-34); entry screen: no task yet |
| Month sheet derived from approved orders, correct a day, close, reopen with a reason | - | - | all of it | no task yet |
| Weekend or holiday work, overtime, business trip orders | - | - | all three | no task yet |
| Rounding of hours as a tenant setting (В7) | - | - | the setting (not among the allowed tenant setting keys, `lib/letflow/identity/tenant_settings.ex`) | no task yet |
| Print for signature, with the legend of the codes | print-template mechanism (1.8) | - | the timesheet template | no task yet |

### 1.3 Vacation (`processes.md` 2.3; slice H5)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Legal minimum of leave days per country; a tenant may raise it, never go below (D-267) | pack value `leave_minimums` (`priv/country_pack/KZ/pack.json`, 24 calendar days, marked UNVERIFIED in its `source`), read by `lib/letflow/country_pack.ex` (`leave_minimum`); tenant setting `leave.days_per_year` (`lib/letflow/identity/tenant_settings.ex`), shown by `lib/letflow/routers/tenant_settings.ex::POST /api/v1/tenant/settings/country-pack/load`, checked at  | the 24 days are SECONDARY-READ (README "Legal claims") | - | T-4218 (done, BP-PLATFORM-35/36/37) |
| Leave application and leave order, three leave types | - | - | both documents, the types | no task yet |
| Vacation balance on the card (accrual per month, taken, correction, return on cancel) | - | - | the balance and its movements | no task yet |
| Overlap warning between employees (A-18) | - | - | the warning | no task yet |
| Whether holidays inside a leave are excluded | - | - | **not settled by the owner** (README "Still open" 4); `lib/letflow/country_pack.ex` names this case as the first one that would change an algorithm | owner question Q2 below |

### 1.4 Dismissal (`processes.md` 2.4; slice H4)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Two types: by agreement; negative probation result with the employer's notice | - | - | both types, the notice, the order | no task yet |
| Compensation days proposed from the balance | - | - | needs the balance of H5 (the first slice may start with a typed number, `first-slice.md`, H4 row) | no task yet |
| Close the assignment, card read-only, data kept, no erase (В9) | `active` flag on the employee record (`org_employee.json`) | `active` is a single flag, not a "dismissed" status with a date and a read-only card | assignment closing, read-only card | no task yet |

### 1.5 Unlinked documents (`processes.md` 2.5; slice H7)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| A bonus order on the employee card, several employees, typed amounts, free-text basis; a "Documents" tab on the card | a generic versioned-documents service: draft, issue with numbering, cancel (`lib/letflow/documents.ex` `create_draft` `issue`) | the service is there for a module to reuse; no HR document type is registered | the HR document type, the card tab, the "New document" button | no task yet |

### 1.6 Approval per module (D-262 item 9, D-265 owner note 1)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Approval is a setting PER MODULE: one person, or by process roles | per-module route table, 0 to 5 stages, "who" and "how many" (`lib/letflow/approval/routes.ex`, save at ); admin screen `admin/approval-routes` (`web/src/router.tsx::admin/approval-rules -> ApprovalRulesPage`) | the run time walks ONE stage only: a saved route of several stages fails closed (`lib/letflow/approval/stage.ex`); return to an earlier stage is open question Q4 (`docs/bp/approval-route-analysis.md`, listed in `docs/bp/approval-route-process.md`) | run time of several stages ("slice 2B") | T-4219, T-4220, T-4303, T-4304 (done); slice 2B: no task yet |
| When the executor is also the approver, ONE action and TWO logged facts | the route stores a `one_action` option (`lib/letflow/approval/routes.ex`); the older per-step four-eyes switch records a self-approval when four-eyes is off (`lib/letflow/platform_functions/approval_family.ex`) | **the run time does not read `one_action`**: a route stage refuses a decision by the person who started the instance (`lib/letflow/approval/stage.ex`, `:approval_route_starter`); so the HR start mode (the Chief HR Officer does both) works today only without a route, through the four-eyes switch | one-action self-approval on a route stage, with two log facts | no task yet (the T-4304 title says "one-action self-approval", but the code read above refuses it: **finding**) |

### 1.7 Codes table (kind of time to the tenant's own code, D-268 item 4)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Fixed system kinds of time; each tenant sets kind -> code with a legend; every screen and print goes through it | - | the working calendar has its own day kinds (`lib/letflow/country_pack/working_calendar.ex`, `kinds/0`: public holiday and transfers only), not the kinds of time of an employee | the kinds of time, the per-tenant table, its settings screen, the check "a kind with no code is flagged at month close" | design: `docs/bp/hr/codes-table.md` (T-4376, BP-PLATFORM-51/52, build tasks B1..B4) |

Note: the existing `codes` module (`lib/letflow/modules/codes/`) is about item labels and barcodes, not timesheet codes. It is not
this table.

### 1.8 Print templates (D-268 item 5)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Templates each tenant edits; a default per country | copy a country default (`lib/letflow/documents/official_form_templates.ex` `copy_default`), print the tenant's active copy ( `active_for_print`), field picker (`lib/letflow/documents/form_template/fields.ex` `catalog`); admin screen `admin/official-forms` (`web/src/router.tsx::admin/official-forms -> OfficialFormTemplatesPage`) | the KZ pack lists only stock and asset forms (its `print_forms` key); print overrides know only ru, kk and a default (`lib/letflow/documents/print_overrides.ex`) | the HR templates (Russian first; Kazakh later, README scope) and HR fields in the picker | T-4218, T-4254, T-4258 (done, BP-PLATFORM-38/41/42); HR templates: no task yet |
| Printed signer = Director from the Company record, with a date range (В8, A-9) | tenant settings `signatory_name`, `signatory_title` (`lib/letflow/identity/tenant_settings.ex`) | one signer, no date range | the date range | no task yet |

### 1.9 Order numbering (D-262 item 4, D-267 В2)

| What the owner asked | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| Series per order kind; П and К restart each year, Л/С never | number sequences with period `year` or `none` (`lib/letflow/number_sequences.ex`); admin screen `admin/number-sequences` (`web/src/router.tsx::admin/ledger-settings -> LedgerSettingsPage`) | - | - | T-4216 (done, BP-PLATFORM-33: the year follows the tenant time zone) |
| A cancelled order's number returns only if it is the last of its series, else a logged gap; a log line either way | `cancel_number` (`lib/letflow/number_sequences.ex`), log table `number_sequence_gap_log` (`lib/letflow/number_sequences/gap_log.ex`) | - | - | T-4215 (done, BP-PLATFORM-32) |
| Prefix AND suffix (for example "NN-K") | prefix and an optional suffix written after the number (`lib/letflow/number_sequences.ex`, column `suffix`, T-4374) | - | the suffix in the web create form | T-4374 (done, API level) |
| The Chief HR Officer sets the Л/С counter (last used 20), with an audit line | `PUT /number-sequences/:key/counter` for `HrAccess` with an audit line (who, series, old, new, reason) (`lib/letflow/routers/number_sequences.ex::PUT /api/v1/number-sequences/:key/counter`, `lib/letflow/number_sequences.ex`, T-4374) | no stored grant gives `HrAccess` to anyone yet (it comes with the HR module), so no caller can use the route today | the grant store; the edit screen with its browser scenario | T-4374 (done, API level); grant store and screen: queued as the remainder |

### 1.10 The three design checks before H1 (`first-slice.md`, Step 0)

| Check | DONE | PARTLY | MISSING | Tasks |
|---|---|---|---|---|
| P-1: the tenant administrator does NOT get the Chief HR Officer permission | the carve-out pattern exists for one permission: `TasksWorkInScope` (`lib/letflow/api/authorization.ex`, rule stated at ) | - | an HR permission and its carve-out from the tenant administrator's catch-all (a core change, README gap 1) | no task yet |
| P-2: POSTPONED by the owner (D-277, 10 Dec 2026); the IIN and document number are ordinary fields | - | - | - | not queued |
| P-3: editable numbering counter with an audit line | see 1.9 | see 1.9 | see 1.9 | T-4374 (API level) |

### 1.11 Two stale entries in the process map (a finding, not changed here)

`docs/bp/platform.json` still marks BP-PLATFORM-32, 33 and 34 as `planned`, but T-4215, T-4216 and T-4217 delivered them. The
descriptions of BP-PLATFORM-39 and 40 still say "there is NO route or stage object", which was true before T-4219. These entries
belong to the platform area; this task does not edit them.

## 2. Proposed order of the missing work (small slices first)

Sizes are the BA's estimate: S = one change, M = 2 to 3 changes, L = 4 to 6 changes (the scale of `docs/bp/hr/first-slice.md`).
The order follows the first slice the owner accepted (H1 to H4, D-265) and does the platform checks first (D-253). Nothing is
queued; the build waits for the owner's word (`docs/bp/hr/README.md`, header).

| # | Slice | Size | Needs from the owner |
|---|---|---|---|
| 1 | **P-1** HR permission "Chief HR Officer" and its carve-out from the tenant administrator (core change) | S | yes: option A (recommended in the README, gap 1) or B; this is a core change, so the owner sees it first |
| 2 | **One-action approval on a route stage**: the stored `one_action` option is honoured at run time, two log facts | S | no (owner rule D-262 item 9); the PM settles the finding in 1.6 first |
| 3 | **P-3** number suffix and editing the counter by the HR role, with an audit line | S | no (D-262 item 4); API level done in T-4374, the screen and the grant store remain |
| 4 | **P-2** POSTPONED by the owner (D-277, 10 Dec 2026): not built, not queued | - | - |
| 5 | **Codes table**: system kinds of time and the per-tenant kind -> code table with legend (needed by H5 and H6) | M | no (D-268 item 4) |
| 6 | **H1** module shell: install in any tenant, employee card data, change log, Company signer with a date range | L | the word to build; creating tenant "sss-co" when H1 is ready (D-265) |
| 7 | **H2** order engine: states, series П, К, Л/С, register, cancel by a cancelling order | L | none beyond H1 |
| 8 | **H3** hiring, 5 steps, probation, registers, Russian templates | L | the officer approves our templates (A-25) |
| 9 | **H4** dismissal, two types, compensation typed until H5 | M | none |
| 10 | **H5** vacation: application, order, balance | M | Q2 below (holidays inside a leave) |
| 11 | **H6** timesheet: month sheet, orders T2 to T4, close and reopen, print | L | Q3 below (the officer's form) |
| 12 | **H7** bonus order on the card, director's read-only view, "my open processes" | S | none |
| 13 | Approval route slice 2B (several stages at run time) | M | only when a module needs more than one stage; not needed for the HR start mode |

Every HR screen also needs a browser UAT from H1 on (owner definition of 8 Dec 2026, `docs/bp/hr/README.md`, section "Requirement:
browser UAT for every HR screen"). It is part of each slice's size above.

## 3. Questions for the owner (only what blocks something)

1. **P-1, the tenant administrator and HR data.** Option A (an HR permission carved out of the administrator's catch-all, as
   `TasksWorkInScope` is) or option B (a module setting that blocks the administrator at HR routes)? Blocks H1.
2. **Holidays inside an annual leave**: are they excluded from the leave days? (README "Still open" 4.) Blocks H5.
3. **The officer's timesheet form**: does it match the sample layout and codes? (README "Still open" 1.) Blocks H6.
4. **The word to build**, and with it the order above. Blocks everything. The specification says the build waits for the owner's
   word.

Not a question for the owner: the official check of the Labour Code articles (leave minimum, timesheet rule) is still open
(README "Still open" 2). A person with access to the official text does it before a template prints an article.
