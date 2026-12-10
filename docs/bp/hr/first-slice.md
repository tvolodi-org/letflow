# HR specification 7: first-slice proposal with sizes

**V4 (7 Dec 2026, D-268):** the timesheet codes are a TRANSLATION TABLE and the print forms are tenant-editable templates (see H6 below and entities.md 1.12); the open point "the letters of the three codes" is removed; the leave minimum is SECONDARY-READ (README). The rest is V3.

**V3 (7 Dec 2026, D-267):** the owner answered the six flagged points. H6 (timesheet) is now SPECIFIED below ("H6 timesheet, specified"); В1 closed; the list "still open for the owner" is at the end.

**V2 (7 Dec 2026, D-265): the owner ACCEPTED the first slice H1 to H4 and the design checks P-1 to P-3.** The build still waits for the owner's word. HR goes into a NEW tenant sss-co, created only when H1 is ready.

**A proposal. Nothing is queued or built before the owner's word** (owner handoff D-261, answer to the question page). Sizes are
the BA's estimate in units of "one change a developer finishes in one sitting"; S = 1, M = 2-3, L = 4-6 changes. They are guesses to
be checked by the designer after the platform gaps are settled.

## Step 0 (before any build): design checks (P-2 postponed, D-277), no code

| Id | Check | Why |
|---|---|---|
| P-1 | The permission carve-out: Chief HR Officer is not in the TENANT_ADMIN catch-all (README gap 1) | the tenant administrator must not read personal data |
| P-2 | **POSTPONED by the owner (D-277, 10 Dec 2026), not part of H1 or any later slice**: encrypted, masked and revealable field with a read log. The IIN and the document number are ordinary fields | none |
| P-3 | An editable numbering counter with an audit line (README gap 3) | the Л/С counter set to 20 |

If P-1 and P-3 need a core change, they come first and the owner sees them (D-253).

## Slices, in the order proposed

| Slice | Content | Size | Depends on |
|---|---|---|---|
| H1 | The module shell: common module installable in any tenant; Chief HR Officer permission; setting `approval` (one person); Company signer with a date range; employee card (data of 1.2 on the org employee); change log | L | P-1 |
| H2 | Order engine: states (3), numbering series П, К, Л/С with the editable Л/С counter, order register list, "execute and approve" as one action with two log facts, cancel by a cancelling order | L | H1, P-3 |
| H3 | Hiring process, 5 steps, with probation fields, the assignment register, contract register, personal sheet, tax-deduction statement; print filled and empty with our Russian templates | L | H2 |
| H4 | Dismissal process, two types (by agreement; negative probation result with the employer's notice), compensation days proposed (needs the balance movement of H5, so the proposal can start with zero) | M | H3 |
| H5 | Vacation: application, order, balance movements and balance on the card, three leave types | M | H3 |
| H6 | Timesheet: form as a tenant setting, codes as a tenant list with a legend, working calendar as a country-pack table, month sheet derived from approved orders, close and reopen, weekend work, overtime, trip orders, print; **V3: specified below; the build still waits for the owner's word and for the wife to see that her form matches the sample layout** | L | H5 |
| H7 | The unlinked bonus order on the card; the director's read-only view; "my open processes" list | S | H2 |
| H8 | Own-data view of an employee (later) | S | an employee login |

## Recommended first slice

**H1 + H2 + H3 + H4** (the employee, the order engine, hiring, dismissal). This is where the owner's draft starts and where the
examples are most complete (hiring, both dismissal orders, the notice, the contract, the tax statement). The timesheet (H6) waits
for the confirmed form; vacation (H5) is the second delivery because the dismissal compensation can start with a typed number.
H7 can be pulled in whenever the owner wishes (the director's view and the bonus order are small). The owner decides: this
paragraph is a recommendation, "recommended, to confirm".

## H6 timesheet, specified (V3, 7 Dec 2026, D-267)

**Sources.** The owner's sample file (a workbook: one sheet of instructions, twelve month sheets, one sheet "holidays 2026"; it stays outside the repository, no names or numbers are copied here) and the page smena24.kz/blog/tabel-ucheta-rabochego-vremeni-2026 (read as a web page, 7 Dec 2026; a commercial blog, **not** an official source). Official text (adilet.zan.kz, Labour Code of 23 Nov 2015): tried 7 Dec 2026, the site returned only its header, **no article text was read**.

**Legal claims, each marked** (READ = read in the official text; UNVERIFIED = not):

| Claim | Mark |
|---|---|
| There is no mandatory timesheet form for a private company; the employer sets form and codes by its own act (the page cites Art. 79 point 3 of the Labour Code) | **UNVERIFIED**: stated by the blog page, not read in the official text. To verify: article, point, edition date |
| The employer must keep records of hours actually worked (the page cites Art. 79 point 1) | **UNVERIFIED** (same) |
| A form approved by the Ministry of Finance is mandatory for state institutions only (the page) | **UNVERIFIED** |
| 2026 norm for a five-day, 40-hour week: 247 working days, 1,976 hours (the page; the owner's sample agrees) | **UNVERIFIED** (the page and the sample agree with each other, but neither is the official calendar) |
| The list of 2026 holidays and transfers (the page and the sample) | **UNVERIFIED**; it is DATA in the country-pack table and a person checks it against the official calendar each year |

**CORE (the books: S1 Labour Code of Kazakhstan, S6 handbook of HR practice, both UNVERIFIED):** working time is recorded per employee per day; the record derives from approved documents and the calendar; a closed month is signed.

**TENANT CUSTOMIZATION (upgrade-safe):**

1. **The form is a tenant setting.** Because no form is mandatory (UNVERIFIED), the tenant chooses the layout and the module ships one default, built on the sample's layout: one sheet per month; organisation, month and year in the header; the norm of days and hours under the title; per employee: full name, position, one cell per day, totals (days, hours, and per code О, Б, К, Н); two signature lines "prepared by" and "head"; weekends and holidays marked. The wife's own form may differ: see "still open".
2. **Codes are a TRANSLATION TABLE (V4, D-268).** The system has fixed KINDS of time: worked day, night work, overtime, work on a holiday or day off, day off, public holiday, annual paid leave, additional leave, leave without pay, study leave, maternity or child-care leave, sick leave, business trip, downtime, absence without good reason, shortened day. The documents, the timesheet screen and the printed form always work with the KIND; the TENANT sets in settings a table kind -> code (with a legend text per row) and every screen and print shows the code through that table. Two tenants may print different codes for the same kind; a tenant may change a code later and old prints are not changed. Starting content for KZ (from the sample, invented values where the sample has none): hours as a number (8, 11, 4.5) for worked time, В day off, П holiday, О annual paid leave, Б sick, К business trip, Н absence without good reason, ОЗ leave without pay; night work, overtime and work on a holiday get the tenant's own codes (no letter is fixed here). A kind with no code in the table is flagged at the month close. Each row: kind, code, meaning, counts as worked time (yes/no), counts in the totals. The printed sheet carries the legend of the codes used (В6).
3. **The working calendar is a COUNTRY-PACK table** (see localization-by-tenant-analysis.md, section 3: KZ data, a later UA tenant has its own): year, date, kind (holiday, transferred day off, transferred working day), norm of days and hours per month. Entered once a year by the Chief HR Officer from the official calendar; the 2026 list of the sample is the first content to check. The norm per month is computed from it and the tenant work schedule (A-11).
4. **Rounding of hours** stays a tenant setting (В7).

**Flow (unchanged from processes.md 2.2):** the month sheet is derived from the calendar and the approved orders (leave, trip, weekend work, overtime, dismissal); the officer corrects a day with a typed reason; closes the month; reopening needs a reason in the history; print for signature.

**Check list for the designer (no code now):** (a) the kind -> code table per tenant with legend, and every screen and print going through it; (b) a country-pack calendar table with the transfer kinds; (c) the form as a setting; (d) a print with the norm under the title and the totals per code.

## What was answered (D-265) and what is still open

1. Slice H1 to H4 and checks P-1 to P-3: **accepted**.
2. The wife's В1 to В11: **answered 7 Dec 2026** (README table). **V3 (D-267):** the owner answered the six flagged points (README, "Answered in V3"); В1 closed (the forms of the folder are enough; vacation schedule, salary-change order and employment certificate stay in the later list).
3. The director's role: "Director" or "CEO" as a tenant title; he need not sign in the system; paper signature.
4. Where HR is installed: a new tenant sss-co, not created before H1 is ready.

## Still open for the owner (V3)

1. Does the wife's own timesheet form match the sample layout and its codes? She sees the sample at the next review; H6 is built only after that.
2. The legal claims (README, section "Legal claims"): the leave minimum of 24 calendar days is SECONDARY-READ (Art. 88, read on prg.kz and two more sites); a person checks adilet.zan.kz and gives article, paragraph and edition date; the timesheet rule stays UNVERIFIED. Until then the minimum is shipped as a country-pack value marked secondary-read.
3. ~~The letters of the three added codes~~ **REMOVED in V4 (D-268):** closed by the translation table.
4. Who enters and checks the yearly working calendar (holidays and transfers): proposed, the Chief HR Officer, a person verifies it against the official calendar.
