# HR module (common): specification, V4 (7 Dec 2026, D-268)

**V4 (7 Dec 2026, D-268):** timesheet codes are a TRANSLATION TABLE (system kind of time to the tenant's own code); print forms are templates the tenant edits, with a default per country (KZ now); the leave minimum of 24 calendar days is marked SECONDARY-READ; the open point "the letters of the three codes" is removed (closed by the table). Applied in this page, controls.md, first-slice.md and entities.md. Nothing is built. The rest is V3.

**V3 (7 Dec 2026, D-267):** the owner answered the six points flagged in V2 (В2, В5, В8, В11, В4, В1). Applied in this page, controls.md and first-slice.md; the timesheet H6 is now specified (first-slice.md). Nothing is built.

## One-page summary (V4)

- **V4 = V3 plus D-268:** (1) codes are a table kind -> code set by each tenant, shown and printed through it; (2) print forms are tenant-editable templates with a default per country; (3) leave minimum 24 calendar days, SECONDARY-READ; (4) the open point about the code letters is removed.

- **V3 = V2 plus the answers of D-267:** В2 a cancelled order's number returns only if it is the last of its series, else a logged gap; В5 24 calendar days is the KZ minimum (SECONDARY-READ, see below), a tenant may not go below the legal minimum; В8 process signer = executor, printed signer = Director from the Company record; В11 deduction ticks stored on the card; В4 timesheet H6 specified; В1 the forms of the folder are enough.

- **V2 = V1 plus the answers of D-265** (the wife's В1 to В11 and the owner's answers 1, 3, 4). Nothing else changed; nothing is built.
- **Accepted by the owner:** the first slice H1 to H4 and the design checks P-1 to P-3 ([first-slice.md](first-slice.md)).
- **Where it runs:** a NEW tenant named **sss-co** (sss-company), created only when H1 is ready, not before.
- **Director:** the role is "Director" or "CEO" as a TENANT title; he need not sign in the system; the printed order is signed on
  paper; the Company signer with a date range stays for the print.
- **Wife's answers:** all eleven are in the table below with status *answered, 7 Dec 2026*. One reverses an assumption (В2: a cancelled order returns its number, V3: only if last of its series).
- **The six flagged points are answered** (section "Answered in V3", below). The list "still open for the owner" is at the end of that section.
- **Not verified:** every Labour Code article (leave days, timesheet). The official database (adilet.zan.kz) gave no article text to the BA's tools on 7 Dec 2026, so each legal claim is marked UNVERIFIED (section "Legal claims").

Task T-4121 (owner handoff D-261), written 5 Dec 2026 by the business analyst; updated to V2 on 7 Dec 2026 (task T-4187, owner handoff D-265) and to V3 the same day (task T-4195, owner handoff D-267). **Documentation only.** Nothing here is built, no
tenant is created, no module is installed. The first slice H1 to H4 is accepted (D-265); the build waits for the owner's word.

## Pages

| Page | Content |
|---|---|
| [README.md](README.md) (this page) | scope, owner answers applied, design rules, sources, assumptions, open points |
| [entities.md](entities.md) | 1. entities mined from the example documents, order kinds, numbering, registers |
| [processes.md](processes.md) | 2. processes (hiring, timesheet, vacation, dismissal, unlinked documents), later processes |
| [controls.md](controls.md) | 3. document states, 4. permissions, 5. data protection |
| [uat-outlines.md](uat-outlines.md) | 6. scenario outlines per process (API scenario tests and browser UAT) (invented data) |
| [first-slice.md](first-slice.md) | 7. first-slice proposal with sizes |
| [h1-module-shell.md](h1-module-shell.md) | design of slice H1 (10 Dec 2026, T-4377, D-276): module shell, Chief HR Officer list, employee card and history, Company signer, screens, browser scenario outlines, build tasks B1-B5 and W1-W3; process rows BP-MASTER-22 to 25 |
| [h2-order-engine.md](h2-order-engine.md) | design of slice H2 (HR build slice 7, T-4378, D-276): order states, series П, К, Л/С with the number at approval, the order register, cancel by a cancelling order, bonus order kind, screens, browser scenario outlines, build tasks B1-B5, W1, W2, B7; process rows BP-HR-21 to 26 |
| [h3-hiring.md](h3-hiring.md) | design of slice H3 (HR build slice 8, D-276): hiring in 5 steps, probation, registers, Russian templates, build tasks |
| [h4-dismissal.md](h4-dismissal.md) | design of slice H4 (dismissal, two types, compensation typed until H5; T-4380): decisions, refusals, browser scenario outlines, build tasks H4-1..H4-5 (BP-PLATFORM-64, 65) |
| [h5-vacation.md](h5-vacation.md) | design of slice H5 (vacation: application, order, balance; holidays inside a leave as a tenant setting, default excluded; T-4381): decisions, refusals, browser scenario outlines, build tasks H5-1..H5-7 (BP-PLATFORM-55, 56, 57) |
| [h6-timesheet.md](h6-timesheet.md) | design of slice H6 (the timesheet built from the owner's sample, the form as a tenant template; orders T2 to T4; close, reopen, print; T-4382): decisions, refusals, browser scenario outlines, build tasks H6-1..H6-7 (BP-PLATFORM-60 to 63) |
| [h7-bonus-director-open-processes.md](h7-bonus-director-open-processes.md) | design of slice H7 (HR build slice 12, T-4383, D-276): the card's Documents tab and "New document" (the bonus order kind itself is H2's), the director's read-only view of orders waiting for signature, "my open processes" on the home page; build tasks H7-1 to H7-5; process rows BP-HR-71 to 73 |
| owner-questions.md (not linked) | the round-1 question page (T-4120); on main when that task merges |
| [h9-working-calendar.md](h9-working-calendar.md) | design of slice H9 (the working calendar of a year: the company's own days over the country default, the ONE ListDetail, the month grid of the shared CalendarGrid, the take-over of the country's default, a substitute day off that stands alone and a swap of two dates, the KZ default print template; T-4590, D-276, D-277): decisions, refusals, browser scenario outlines, build tasks H9-1 to H9-6; process rows BP-HR-91 to 95 |
| [h8-order-transfer.md](h8-order-transfer.md) | design of slice H8 (the transfer order between units or positions as an ENTITY: the kind `transfer` in the К series, the fields (employee, new unit, new position, date of the move), the data checks, the form in the panel of the one orders screen, delete draft and cancel by a cancelling order, the KZ print template `hr_order_transfer`; T-4589): decisions D1 to D9, the effects left to the workflow slice p3, browser scenario outline, build tasks H8-1 and H8-2; process rows BP-HR-81 to 83 |

## Scope and shape (owner answers D-262)

- **HR is a COMMON module**, installable in any tenant, like the SSS packs. **For this company (D-265, owner answer 4) it is installed in a NEW tenant named sss-co (sss-company), created only when H1 is ready, not before.** D-239 and D-245
  ("separate tenant") describe a *deployment choice* for this company, not a rule of the module. The stock tenant stays untouched
  unless the owner installs HR there.
- **One role name everywhere: "Chief HR Officer"** (never "HRM-Officer"). In this company the Chief Accountant of the whole company
  also holds it. **Accounting rights are not in this system yet**: a note, not a requirement; HR gives no pay-amount or ledger rights.
- **Payroll is out** of this specification (later). Orders may carry amounts typed by hand as text.
- **Order numbers** keep prefix and suffix (for example "NN-K"). Numbering restarts every year **except** the personnel series
  "Л/С" (hiring, dismissal), which counts from the creation of the company. The last used Л/С number is **20**; the next order gets 21.
  The officer can edit that counter (a setting; every edit writes an audit line). **V3 (В2):** a cancelled order's number returns to its series only if it was the last of the series, otherwise it stays as a logged gap; a log line either way.
- **Timesheet time types**: all that the standard Kazakhstan timesheet form and the examples need (page 2).
- **Transfers between units or positions and change of salary**: the next stage, listed as later processes (processes.md, section 7).
- **Probation is mandatory**: probation fields in hiring; dismissal type "negative probation result".
- **Languages**: Russian forms first; Kazakh forms later (the officer will give examples). The printed header is bilingual as in the examples.
- **Approval is a setting PER MODULE**: approval by one person, or by process roles. Start: every step is executed and approved by
  the Chief HR Officer. When the approver is the same person, executing and approving are **ONE action** (one button), but the log
  still records **TWO facts** (executed by X, approved by X), so switching to separate approvers later changes no history.
- **Two features the owner's draft forgot, included by the BA at the owner's instruction** (answer 5): (a) a **read-only view for the
  company director of orders waiting for signature**; (b) the **vacation day balance**. The owner asked for both to be included;
  this is stated here on purpose.
- Personal data is HR-only; the IIN and document numbers are ordinary fields (masking, encryption and reveal are postponed, D-277); every change is logged; the own-data view for an
  employee is specified, delivered in a later slice (controls.md).
- The 15 example documents were read where they lie and are never copied. This specification, the tests and the scenario outlines use
  invented names and numbers ("Employee A", personnel number 000000).

## Requirement: browser UAT for every HR screen (owner definition, 8 Dec 2026)

- Every HR form and screen gets a browser UAT (a Playwright spec that opens the screen and fills and clicks every required field) from the first slice (H1 screens); an API scenario test alone does not close an HR row.
- **No prefill in a slice's browser outline (PM 18 Dec 2026, lesson of SR-15):** every HR or order slice's browser outline starts from the menu with NO prefill (no URL parameter, no card id in the address) and reaches a valid submit using only what a user sees: a picker, a list, a button.

## The kinds of the order register and where each starts (T-4750, 18 Dec 2026)

The "New order" menu of the register is built from the registry of the module
(`lib/letflow/modules/hr/order_kinds.ex`), so it offers EVERY kind the module knows and every entry opens
its own start. The registry owns the start; the menu reads it (`GET /api/v1/modules/hr/order-kinds`).

| Kind | Series | The menu entry opens | The screen |
|---|---|---|---|
| `bonus` | К | the draft of the kind | the order form in the pane of the register |
| `weekend_work` | К | the draft of the kind | the order form in the pane of the register |
| `overtime` | К | the draft of the kind | the order form in the pane of the register |
| `business_trip` | П | the draft of the kind | the order form in the pane of the register |
| `hiring` | Л/С | the hiring process starts | the hirings screen (the hiring order is written by the process) |
| `leave` | К | the employee is chosen with the picker | the Leave tab of that card (the application, then the order) |
| `dismissal` (by agreement of the parties) | Л/С | the employee is chosen with the picker | the Dismissal tab of that card, at that form |
| `dismissal` (negative probation result) | Л/С | the employee is chosen with the picker | the Dismissal tab of that card, at that form |
| `cancellation` | the series of the cancelled order | the order to cancel is chosen among the approved, printed and closed orders (searched by number) | the cancelling section of that order |

A kind the caller may not create is NOT in the menu (the server filters it and the web checks the permission
the server names). A kind that is registered but has no start in the web yet shows DISABLED with the reason
"not available yet" instead of disappearing; the registry names such a kind with its reason, and a registered
kind with neither an entry nor a documented reason is a defect the test of the registry reports.

## Design rules applied (D-251, D-252, D-253)

- **CORE as in the books; deviations in the tenant (preferred, not absolute, D-253).** Every page marks what is CORE and what is
  TENANT CUSTOMIZATION. Where a deviation cannot live in a tenant, the page says so and flags it (section "Platform gaps" below).
- **Two sources per rule where one exists.** No source was opened on the internet in this round (this step has no web access
  recorded), so **every external citation below is marked UNVERIFIED**, except facts read from the example documents, which are marked
  *verified from the example* (that is: the example contains the text; it does not prove the rule is in force today).

| Id | Source | Used for | Mark |
|---|---|---|---|
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (the date is quoted in the example orders; the number of the act is not quoted) | order kinds, contract, probation, dismissal grounds, leave, overtime, work on days off | the date *verified from the example*; every article number is UNVERIFIED |
| S2 | Order of the Minister of Finance of the Republic of Kazakhstan of 1 Feb 2018 No. 102, annex 1: statement of an individual on tax deductions | the tax-deduction statement form | *verified from the example* (printed on the form); still in force: UNVERIFIED |
| S3 | The owner's sample timesheet workbook (outside the repo) and the web page smena24.kz/blog/tabel-ucheta-rabochego-vremeni-2026 (read 7 Dec 2026, D-267); the Russian unified form T-13 is the family of forms | time types and codes, layout, 2026 calendar | the sample: *verified from the example*; the page: a blog, UNVERIFIED; no official text read |
| S4 | Law of the Republic of Kazakhstan on personal data and its protection | personal data rules, retention | UNVERIFIED (not opened) |
| S5 | EU General Data Protection Regulation, Article 5 (data minimisation, storage limitation) and Article 32 (security of processing) | modern Western default for data protection | UNVERIFIED (not opened); the articles are cited from memory |
| S6 | A handbook of HR practice (for example Armstrong, *Handbook of Human Resource Management Practice*; edition not fixed) | employee life cycle: recruit, onboard, probation, leave, exit | UNVERIFIED (edition and chapters not opened) |

A marked row is a lead to check before it goes into a printed form or a rule. **No clause number is invented**: where the examples
quote an article (hiring: article 34; dismissal on a negative probation result: item 7 of part 1 of article 52), the page says "as
quoted in the example" and adds UNVERIFIED.

## Platform gaps found (flagged under D-253, nothing decided)

1. **"A tenant administrator does NOT get Chief HR Officer rights" versus the platform.** `docs/roles.md` (the TENANT_ADMIN section and
   the module paragraph of `org`) shows that a tenant-scope permission reaches TENANT_ADMIN through a computed tenant-scope catch-all;
   only a few permissions are carved out (`TasksWorkInScope` and the admin-only switches). The HR permission therefore needs the same
   carve-out as `TasksWorkInScope`, or a TENANT_ADMIN reads personal data. This is a **core change** (an extension point), not a tenant
   customization. Flag for the owner: option A, a carve-out in the permission catalogue (recommended); option B, a module setting that
   blocks the admin at the module's routes; option C, accept that the admin can read (not recommended, contradicts D-239/D-245).
2. **Encrypted and masked fields: POSTPONED by the owner (D-277, 10 Dec 2026).** Not part of H1 or any later slice; the IIN and document numbers are ordinary fields. Nothing to verify now (controls.md, section 5, postponed item).
3. **Editable numbering counter with an audit line.** The platform has tenant number sequences (`NumberSequencesManage`, `docs/roles.md`,
   admin-only). Whether a sequence can be re-based by a non-admin module setting with an audit line is NOT verified; the designer checks it.
4. **Org structure exists** (module `org`: org units, positions, employees with a `code`, `lib/letflow/modules/org/import.ex`). HR
   reuses it (entities.md); the owner's "no staff table" answer holds.

## Assumptions register (the owner answered 1 to 9 and "OK" for the rest; each line is "recommended, to confirm"; V2 changes are marked)

Marks: **A** = recommended answer of the question page, taken because the owner said "OK" and did not change it. The question numbers
refer to `owner-questions.md`.

| Id | Assumption (recommended, to confirm) | Question |
|---|---|---|
| A-1 | Up to 50 employees and 500 orders a year (sizes lists only) | Q7 |
| A-2 | A position is a name from the org structure; no staff table | Q8 |
| A-3 | Hiring steps in the draft's order; the order step needs the contract first; any step can be marked "not needed" with a reason | Q9, Q10 |
| A-4 | Every form prints both prefilled and empty; the empty one carries no employee data and no number | Q11 |
| A-5 | Contract numbers are stored as numbers and printed with the same leading zeros everywhere; fixed-term and open-ended both; end date only for fixed-term | Q14, Q15 |
| A-6 | The salary is typed once on the hiring step and reused by contract and order; words generated in Russian; tenge only | Q16, Q71 |
| A-7 | Employee data is entered once on the card at the personal-sheet step | Q17 |
| A-8 | ~~The tax-deduction statement is printed only, ticks not stored~~ **V3 (В11, D-267):** the deduction ticks are stored on the employee card and printed | Q18, В11 |
| A-9 | One employer signer in the Company record, with a validity date range; a change of signer is a change from a date. **V2:** it stays for the print (owner answer 3); the signer of the PROCESS is the executor; the PRINTED signer is the Director from the Company record (В8, confirmed D-267) | Q19, В8 |
| A-10 | Timesheet is derived from approved orders and absences plus the working calendar; the officer corrects and closes the month; reopening needs a reason in the history | Q23, Q28 |
| A-11 | One company work schedule (5 days, 8 hours, Mon-Fri); holidays and transfers entered once a year by the Chief HR Officer | Q24 |
| A-12 | Hours stored as a number with two decimals; the meaning of "4,48" in the overtime example is asked of the owner's wife (В7) | Q25, В7 |
| A-13 | One weekend-work order may list several dates; "consent of the employee" is a typed basis; the pay multiplier is typed text | Q26 |
| A-14 | Business trip: destination, purpose, dates, calendar days counted by the system, allowance rate typed; expense report is later | Q27 |
| A-15 | Timesheet is printed for signature; file export later | Q29 |
| A-16 | Vacation types in the first slice: annual paid leave, leave without pay, study leave | Q31 |
| A-17 | Vacation counted in calendar days; accrual per working month; days per year are a tenant setting, 24 calendar days is the KZ minimum (SECONDARY-READ) and a tenant may not go below the legal minimum (В5, D-267); whether holidays inside leave are excluded is not settled | Q33, В5 |
| A-18 | Vacation overlap between employees: warning only | Q35 |
| A-19 | The two dismissal example orders with one number are two variants of one order | Q37 |
| A-20 | The compensation days are proposed from the balance; the amount is typed | Q39 |
| A-21 | Dismissed employee: data kept, read-only. **V2 (В9):** no deletion for now; no erase function. **T-4742 (SR-15):** a card made by mistake is ARCHIVED (reason required, hidden from the list by default, restorable), never deleted; a dismissed card is read-only, so it is not archived either | Q40, В9 |
| A-22 | The last working day is typed; the system does not compute a notice period | Q41 |
| A-23 | A mistaken order is corrected by a new order that cancels it; the old one is kept, marked cancelled. **V3 (В2, D-267):** the number returns only if the cancelled order is the last of its series, else a logged gap; a log line either way | Q42, В2 |
| A-24 | Unlinked documents = the bonus order only; one bonus order lists several employees; basis is free text | Q43, Q45, Q46 |
| A-25 | Our own templates, built from the examples, shown to the officer for approval; no upload of her own Word template | Q47 |
| A-26 | A number is assigned at approval; a gap can be reserved with a reason; the printed signature and acquaintance lines are empty and handwritten | Q49, Q52, Q53 |
| A-27 | After "closed" the screen offers the next step with one button; the home page lists "my open processes"; several hiring processes may be open | Q55, Q56 |
| A-28 | No scans of documents stored; no export except printing. **V2 (В9):** there is no erase function for now | Q60, Q61, Q62, В9 |
| A-29 | One personnel number, assigned at hiring by one counter, the same as the org module's employee code | Q66 |
| A-30 | Surname, name, patronymic stored separately; gender stored; endings and short forms generated | Q67, Q68 |
| A-31 | Same-name hiring shows a warning; part-time and two positions out of the first slice; web on a computer only; Almaty time; dates printed as Russian words | Q69, Q70, Q72, Q74 |
| A-32 | Only bonus (and later holiday-work) orders list several employees; others are for one person | Q73 |
| A-33 | Demo data: 5 invented employees | Q75 |
| A-34 | The own-data view for an employee is specified but starts in a later slice (the employee has no login at first) | Q59 |
| A-35 | The director's read-only view and the vacation balance are in scope by the owner's instruction (answer 5); the director's role is **"Director" or "CEO" as a TENANT title (D-265)**; he need not sign in the system, the printed order is signed on paper | answer 5, D-265 answer 3 |

### The owner's wife's questions (В1 to В11, Russian block): ANSWERED 7 Dec 2026 (D-265)

Status of every line: **answered, 7 Dec 2026**, in the words of D-265. "Read as" marks the PM's reading, which needs the owner's confirmation. The old assumption of V1 is replaced.

| Id | Her question (short) | Assumption written into the specification |
|---|---|---|
| В1 | Are the folder's forms the ones she needs, and are others missing (vacation schedule, salary-change order, employment certificate)? | **answered, 7 Dec 2026; confirmed V3 (D-267):** the forms of the folder are enough. Vacation schedule, salary-change order and employment certificate stay in the later list |
| В2 | Are the three letter series separate or one counter; restart at 01 each year; what after a cancelled order? | **answered, 7 Dec 2026:** **V3 (D-267):** the number returns ONLY if the cancelled order is the last of its series, otherwise a logged gap; a log line either way. Three series (П, К, Л/С); П and К restart yearly; Л/С continuous |
| В3 | Which journals does she keep and who checks them? | **answered, 7 Dec 2026:** the journals are kept in 1C; ours are system registers (order register per series, contract register) |
| В4 | Which timesheet form and codes does she use? | **answered, 7 Dec 2026:** the Kazakhstan timesheet form. **V3 (D-267):** the owner gave a sample and a web page; no mandatory form for a private company (UNVERIFIED); H6 specified in first-slice.md |
| В5 | Days of leave per year; accrual by day or month; calendar days; holidays inside leave; compensation | **answered, 7 Dec 2026:** days per year are a TENANT setting; the wife's "21" is DROPPED. **V3 (D-267):** 24 calendar days a year is the KZ minimum; days per year are a tenant setting and a tenant may NOT go below the legal minimum. Calendar days and monthly accrual stay; the legal claim is **SECONDARY-READ** (section "Legal claims") |
| В6 | Are the time codes (work, trip, annual leave, unpaid leave, sick, day off, holiday, weekend work, overtime, absence, study leave, downtime) enough? | **answered, 7 Dec 2026:** the codes are enough; the printed timesheet carries a legend of the codes |
| В7 | "4,48 hours": 4h48 or decimal? | **answered, 7 Dec 2026:** round to hours; other tenants may differ, so the rounding is a tenant setting (replaces "decimal, two places") |
| В8 | Who signs; deputy or proxy? | **answered, 7 Dec 2026:** **V3 (D-267):** the signer of the process is the executor; the signer printed on the order is the Director from the Company record |
| В9 | What to keep after dismissal and for how long; delete after the term? | **answered, 7 Dec 2026:** no deletion for now; no erase function; the data of a dismissed employee is kept |
| В10 | Is the probation notice a termination document, and is there a document for a passed probation? | **answered, 7 Dec 2026:** yes (probation notice is a termination document; no document for a passed probation, a mark on the card) |
| В11 | Store the employee's deduction ticks or only print the form? | **answered, 7 Dec 2026:** "yes". **V3 (D-267):** the deduction ticks are stored on the employee card (replaces "print only") |

## Answered in V3 (7 Dec 2026, D-267)

| Point | Owner's answer, applied |
|---|---|
| В2 | A cancelled order's number returns ONLY if it is the last of its series; otherwise it stays as a logged gap. A log line either way (series, number, order, who, when). Applied in controls.md, section 3 |
| В5 | 24 calendar days a year is the KZ minimum; days per year are a tenant setting; a tenant may not go below the legal minimum; the wife's "21" is dropped. Legal mark below |
| В8 | The signer of the PROCESS is the executor; the signer PRINTED on the order is the Director taken from the Company record. Applied in controls.md, section 4 |
| В11 | The deduction ticks are stored on the employee card (and printed). Applied in controls.md, section 5 |
| В4 | The timesheet is specified as H6: form as a tenant setting, codes as a tenant list with a legend (night work, overtime, work on a holiday added), working calendar as a country-pack table. See first-slice.md |
| В1 | The forms of the folder are enough; the rest stays in the later list |

### Legal claims (V4), each marked

| Claim | Mark |
|---|---|
| Annual paid leave: not less than 24 calendar days of main leave "if more is not set by the Code or other acts" (Art. 88 of the Labour Code of the Republic of Kazakhstan of 23 Nov 2015, as the PM read it on 7 Dec 2026, D-268) | **SECONDARY-READ**: the text of Art. 88 was read on prg.kz and in two other secondary sources (pro1c.kz, wageindicator); the official check on adilet.zan.kz is still open. Not READ, not UNVERIFIED. The rule "a tenant may not go below the legal minimum" is the owner's; the number is a country-pack value, 24 for KZ |
| No mandatory timesheet form for a private company; the employer sets form and codes by its own act (Art. 79 point 3, as the blog page says) | **UNVERIFIED** (blog page read; official text not read) |
| 2026 working-time norm and holiday list with transfers | **UNVERIFIED** (blog page and the owner's sample, not the official calendar) |

### Still open for the owner

1. Does the wife's own timesheet form match the sample layout and codes? (She sees the sample at the next review; H6 waits.)
2. A person checks the official Labour Code text (adilet.zan.kz) and gives article, paragraph and edition date for the leave minimum (SECONDARY-READ becomes READ) and the timesheet rule (UNVERIFIED becomes READ).
3. ~~The letters of the three added timesheet codes~~ **REMOVED in V4 (D-268):** closed by the translation table; each tenant assigns its own code to each kind.
4. Whether holidays inside annual leave are excluded from the leave days: not answered, not settled here.

**Two analysis notes of the owner (D-265, analysis only, no build):** (a) document approval is a standard feature for about 90 percent
of processes: one approver, two, N, and for hard cases a fixed route (operator, specialist, boss); this is the per-module approval
setting of the scope section, widened. (b) Tenants need localized business logic (Kazakhstan one algorithm, Ukraine another for the
same step): a way to find, not designed here.

## Out of this specification (listed, not decided)

Payroll and tax calculation; accounting rights; transfers, salary change, contract changes; recruiting; appraisals; part-time and two
positions; Kazakh print forms; scans; export; mobile; maternity and child-care leave (the timesheet carries their time type, the
vacation process does not issue them in the first slice).
