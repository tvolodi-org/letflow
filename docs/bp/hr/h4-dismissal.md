# HR slice H4: dismissal, two types, compensation typed until H5 (design)

Written 10 Dec 2026 by the business analyst (task T-4380, HR build slice 9 of the order in
[hr-audit-2026-12.md](hr-audit-2026-12.md), section 2, row 9; owner decision D-276 "the HR build starts now", D-277 "masking and
the rest of that security is postponed"). **Design only: no code, no tenant, no module install.** The decisions on this page were
taken by the business analyst from the specification pages, the code on the product trunk and the owner's example documents, as
the owner asked (D-276: no questions to the owner on details); the PM is told afterwards. Every point that rests on a source the
analyst could not read is marked UNVERIFIED.

**Sources read for this page.**
- The specification: [processes.md](processes.md) 2.4 (dismissal), 2.6 (cancel), [entities.md](entities.md) 1.2, 1.3, 1.5, 1.6,
  1.10, [controls.md](controls.md) 3 to 5, [first-slice.md](first-slice.md) (H4 row), [uat-outlines.md](uat-outlines.md) U-7,
  U-8, U-10, U-13, [README.md](README.md) (A-19 to A-22, В9, sources S1 to S6).
- The owner's example documents in the folder outside every repository (an order "termination by agreement", an order
  "termination for a negative probation result", the employer's notice for a negative probation result, the owner's draft).
  **Read in place for layout and field names only (D-261).** No name, number, address or amount of any person is on this page.
- The code of the trunk at the merge base of this branch (commit `d9a3ff8bc`, 10 Dec 2026); each reference below is `file:line`.

**What exists on the trunk for this slice (READ).**

| Part | Where | Use in H4 |
|---|---|---|
| The HR permission "Chief HR Officer" (P-1, option A) | `lib/letflow/api/authorization.ex` (`:HrAccess`, held by no built-in role, grantable by the tenant administrator) | every H4 route and screen asks for it |
| One-action approval on a route stage (executor = approver, two log facts) | `lib/letflow/approval/stage.ex` (`one_action_fact!`) | "Execute and approve" in `one person` mode |
| The versioned documents service: draft, issue with a number, cancel | `lib/letflow/documents.ex` (`create_draft`) (`issue`) (`cancel`) | the application, the notice and the order are documents of this service |
| Number sequences, a cancelled number returns only if last, else a logged gap | `lib/letflow/number_sequences.ex` (`cancel_number`), `lib/letflow/number_sequences/gap_log.ex` | the Л/С series of the order; the notice series |
| The tenant copy of a country default print form | `lib/letflow/documents/official_form_templates.ex` (`copy_default`) (`active_for_print`) | the four print forms of this slice |
| The org employee record with an `active` flag | `priv/modules/org/entity_definitions/org_employee.json` | set off at dismissal (decision D4 below) |

**What H4 needs from the earlier HR slices (PLANNED, not on the trunk).** H1: the HR module shell, the employee card with the
status `candidate / working / dismissed` (entities.md 1.2), the change log, the Company signer with a date range. H2: the order
engine (states draft, executed, approved, printed, closed, cancelled; the series П, К, Л/С; the editable Л/С counter of P-3;
the cancelling order). H3: the labour contract (number, date, probation from/to/none), the assignment register (entities.md
1.3), the "probation passed" mark. **H4 is not built before H3 has merged**; the build tasks below say so one by one.

## 1. The process (rule of thumb D-223: a human at each step, so a business process)

Two types now (processes.md 2.4); the others ("own wish", "end of term", ...) come later from the owner's list and are added as a
new type row, not as a new process.

| Step | By agreement of the parties | Negative probation result | Actor | Screen form | System functions | Result |
|---|---|---|---|---|---|---|
| 0 | start "Dismissal" from the card of a WORKING employee, choose the type | same | Chief HR Officer | employee card: button "Dismiss" and a type choice | refuse a second open dismissal of the same employee (R4); refuse the type "negative probation result" when the probation is "none" or passed (R2) | a dismissal process, open |
| 1 | **employee's application for dismissal** (kept, or printed empty for a hand-written one) | **employer's notice** of the negative probation result (replaces the application) | Chief HR Officer | application form / notice form | notice: its own number at approval (series "notice", D3); prints filled or empty | the basis document, approved or "not needed" with a reason (only for the application, A-3) |
| 2 | **dismissal order** (Л/С) "termination by agreement of the parties" | **dismissal order** (Л/С) "termination for a negative probation result" | Chief HR Officer | order form | takes the contract number and date, the position and the unit from H3; the last working day typed; compensation days and amount TYPED (D1); the article text from the template (UNVERIFIED); "Execute and approve" in one action with two log facts; Л/С number at approval | the order approved, numbered |
| 3 | print the order, sign on paper, mark it closed | same | Chief HR Officer | order form, print | print log; state printed, then closed | the process finished |

**At the approval of the order (one transaction, all or nothing):** the assignment record is closed with the last working day;
the employee's status becomes "dismissed" with the date; the org employee record is set inactive (D4); the card becomes read-only
(D5); the order keeps the compensation days and amount as typed. Nothing is written to a vacation balance: there is none until H5
(D1).

**The fields of the order** (from the layout of the examples, D-261; names only): number and series, date and city of the order,
title of the type, the legal basis sentence of the type (template text), the date of termination (= the last working day), the
contract number and date, the employee's full name, position and unit, the unused annual leave in calendar days (number and words),
the compensation amount, gross, in tenge (number and words; only the type "by agreement" carries an amount line in the example,
the BA decides both types carry the field and the template prints it when it is not empty: D2), the basis line (the application
or agreement of date D; the notice of date D), the control clause, the printed signer (Director from the Company record, В8), the
line "copy received" with an empty signature and date.

**The fields of the employer's notice:** number of the notice, date and city, the employee's full name, position and unit, the
employee's postal address and personal e-mail (both typed on the notice: the card has no such fields today; D6), the title, the
legal basis sentence (template text, UNVERIFIED), the list of grounds (free-text lines typed by the officer), the printed signer,
the line "notice received" with an empty date.

**Refusal rules (each refused with a plain sentence; nothing is written; no number is consumed):**
- R1: dismissal of an employee who is not "working" (a candidate, or already dismissed).
- R2: the type "negative probation result" when the probation of the contract is "none", already passed, or its end date is
  before the last working day (the probation is over by then). Source: processes.md 2.4; the third case is a BA decision
  (UNVERIFIED against the Code).
- R3: a last working day before the start date of the assignment.
- R4: a second open dismissal process for the same employee.
- R5: the order without its step 1 done or marked not needed (the notice can NOT be marked not needed: it is the basis of the
  type).
- R6: compensation days below zero, or not a whole number; an amount below zero.
- R7: any write by a user without the HR permission, including the tenant administrator: the same answer as for a record that does
  not exist (INV-5, controls.md 4); nothing changes.

**Cancelling a dismissal (processes.md 2.6, H2's cancelling order):** a cancelling order of the dismissal order reopens the
assignment (the "to" date is emptied), sets the status back to "working", sets the org employee active again and makes the card
editable; the dismissal order keeps its number and is marked cancelled; both writes are in the change log. A cancelled draft
process can simply be deleted (no number was given).

## 2. Decisions of the business analyst (the PM is told afterwards)

| Id | Decision | Source and reason |
|---|---|---|
| D1 | **Compensation is TYPED in H4**: the officer types the unused leave days (whole calendar days, default empty) and the amount (gross, tenge). No balance is read and no balance movement is written. When H5 delivers the balance, the order PROPOSES the days from the balance (the officer may still change them) and the approval writes the "compensation" movement that closes the balance; that change belongs to an H5 build task, not to H4 | first-slice.md H4 row ("the proposal can start with zero"); entities.md 1.10; owner's title of the slice "compensation typed until H5" |
| D2 | Both types carry the days and the amount fields; the print template prints the amount line only when the amount is not empty | the examples: the agreement order has the amount line, the probation order shows the days line (layout read in place) |
| D3 | The employer's notice gets its own number series "notice", restarting each year, assigned at approval, configured on the number-sequences screen like any series. **UAT assumption, to be confirmed by the process owner**: the example shows a short own number, the specification names no series | example notice layout; D-262 item 4 (series per kind) |
| D4 | At dismissal the org employee record is set inactive (and active again on a cancel), so the other modules stop offering the person (for example as a responsible person) | entities.md, the section on the dismissal order ("dismissal order ... closes the assignment"); `priv/modules/org/entity_definitions/org_employee.json` |
| D5 | A dismissed card is read-only for everyone; a correction needs a cancelling order (2.6). Nothing is deleted: no erase function (В9) | controls.md 5, README A-21 |
| D6 | The notice's postal address and personal e-mail are typed ON THE NOTICE, not added to the card in this slice; adding them to the personal sheet is H1/H3's field list (entities.md 1.2), not H4's | the example notice carries them; the card field list is fixed by H1 |
| D7 | The basis of the type "by agreement" is the employee's application (spec 2.4); the basis LINE of the order is template text with the date typed, so a tenant whose practice is a signed agreement of the parties changes the template wording, not the process | the example order names an agreement as its basis; processes.md 2.4 names the application |
| D8 | The legal basis sentences are template text, one per type, and stay UNVERIFIED: the examples cite item 1 of article 49 (by agreement), sub-item 7 of item 1 of article 52 (negative probation result) and, for the notice, article 37. Nobody read the official Code (README "Legal claims") | README S1; a change of law is a template change |
| D9 | Masking, encryption, a reveal action and a read log are NOT part of this slice (owner D-277): the notice's address and e-mail are ordinary fields under the HR permission and the change log | D-277 |
| D10 | "Other types" are out: own wish, end of term and the rest are added later as new rows of the type list with their own template; the order engine needs no change for them | processes.md 2.4 |

## 3. CORE and TENANT CUSTOMIZATION (D-251, D-252)

**Practice followed:** termination of employment as an HR record-keeping event: a written ground document, a numbered order citing
the legal ground, the employee's acknowledgement, settlement of unused leave, and the employment record closed but kept (records
retention). Sources: S1 Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (articles quoted above: **UNVERIFIED**, the
official text was not read); S6 Armstrong, *Handbook of Human Resource Management Practice* (edition not fixed, as in the README sources table;
**UNVERIFIED**, not opened in this task); ISO 30414:2018 "Human resource management: guidelines for internal and external human capital reporting"
(turnover and leaver records as a reported metric; **UNVERIFIED**, clause not opened).

**CORE:** the two-step shape (ground document, then numbered order); the order is numbered at approval and never edited after;
the assignment closes on the last working day; the record is kept, read-only; a correction is a cancelling order; the HR permission
guards every read and write.

**TENANT CUSTOMIZATION (upgrade-safe):** the print templates of the application, the notice and the two orders (text of the
legal basis, the basis line, the control clause; copied from the KZ default and edited, `lib/letflow/documents/official_form_templates.ex`); the
prefix and suffix of the Л/С and notice series; the module's `approval` setting (`one person` or `by process roles`); the list of
dismissal types grows by configuration of a new type with its template (later types). **Not customizable:** the numbering at
approval, the refusal rules R1 to R7, the effects at approval.

## 4. The browser scenarios of the screens of this slice (D-275, format: ../uat-browser-scenario-format.md)

Two files, played by the generic driver; language `ru` (the HR screens ship Russian first, README scope); invented data only; the
tenant is the HR acceptance tenant (sss-co, created when H1 is ready, D-265): **BLOCKED-by-environment until that tenant exists and
H4 is built**. Actor: the Chief HR Officer of the roster of that tenant (the roster has no such actor yet: it is added when the
tenant is created; no step is written for an actor that does not exist). Labels are named in the files only after the screens
exist, from their catalogue (rule 4 of the format); the outlines below say what the user does, not the label texts.

**`test/uat/browser/BP-PLATFORM-64-dismissal-by-agreement-ui.json` (planned, not yet on main)**
1. API setup: an invented employee hired through H3 (contract, hiring order approved), read the Л/С register's last number.
2. UI: open the card, press Dismiss, choose "by agreement"; fill the application; mark it done.
3. UI: open the order; check the contract number, position and unit are prefilled; type the last working day, 5 days and an
   invented amount; press "Execute and approve".
4. UI expect: the order number is the register's last number plus one; the card shows the status dismissed and the date; the edit
   buttons of the card are gone; the order's history shows two facts (executed by, approved by).
5. UI: print the order (filled), then mark it closed.
6. Refusal (one per group): the tenant administrator opens the card and the order: the same answer as a record that does not exist.
7. Cleanup: a cancelling order returns the employee to working (the order keeps its number, as designed); the invented employee
   stays (no erase function, В9) and is reused by the next run.

**`test/uat/browser/BP-PLATFORM-65-dismissal-probation-ui.json` (planned, not yet on main)**
1. API setup: an invented employee hired with a probation that is still running; a second invented employee hired with probation
   "none".
2. UI: on the second employee choose "negative probation result": a readable refusal (R2).
3. UI: on the first employee choose that type; fill the notice with three invented grounds; execute and approve: the notice gets
   its number.
4. UI: the order: basis = the notice, typed days, no amount; execute and approve; expect dismissed, read-only, two facts.
5. UI: try "Dismiss" again on the same employee: a readable refusal (R1).
6. Cleanup: as above.

Expectations of both files come from this page and processes.md 2.4, never from fixed numbers (numbers are read at the start).

## 5. Build tasks of the slice (each under about 500 lines and 15 files; in this order)

| # | Task | Files (planned) | Needs |
|---|---|---|---|
| H4-1 | Backend: the dismissal types, the application, the notice and the dismissal order as HR document kinds; the fields above; refusal rules R1 to R6; the notice series | the HR module's definitions and handlers (paths set by H1), their tests | H3 merged (contract, assignment, probation); P-3 merged (T-4374) |
| H4-2 | Backend: the effects at approval (assignment closed, status dismissed, org employee inactive, card read-only) and their reversal by the cancelling order; the one-dismissal-at-a-time rule | the same handlers, the H2 cancelling-order hook, tests incl. the cross-tenant negative test of each new route (INV-10) | H4-1, H2 |
| H4-3 | The four KZ default print templates (application, notice, two orders) in Russian, with the legal sentences marked UNVERIFIED in their source line | `priv/country_pack/KZ/pack.json` (`print_forms`), `priv/print_forms/` and its messages, pin tests | H4-1 |
| H4-4 | Web: the Dismiss button and type choice on the card, the application, notice and order forms, the read-only card, ru/kk/en labels; screenshot matrix | the HR module's pages in `web/src/modules/` (path set by H1) | H4-2 |
| H4-5 | The two browser scenarios of section 4 and the status of BP-PLATFORM-64/65 moved to implemented | `test/uat/browser/`, `docs/bp/platform.json` | H4-4 merged, the tenant sss-co and its Chief HR Officer actor exist |
| (H5) | NOT H4: the order proposes the days from the balance and writes the compensation movement (D1) | H5's balance files | H5 |

## 6. Open points (none blocks the design)

1. UNVERIFIED: every article number (D8); the handbook S6 and ISO 30414 clauses (section 3).
2. UAT assumption, to be confirmed by the process owner: the notice series (D3), R2's third case.
3. An employee with a login (later, A-34): whether a dismissal also ends the login is a decision for the identity design, not H4.
