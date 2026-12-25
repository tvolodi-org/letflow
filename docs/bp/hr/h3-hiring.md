# HR design H3: hiring in 5 steps, probation, registers, Russian templates (HR build slice 8)

Written 10 Dec 2026 by the business analyst (task T-4379, owner handoff D-276: "the HR build starts now"; scope change D-277).
**A design page, documentation only:** no code, no tenant, no module install.
**Row B9 (T-4440, 15 Dec 2026):** the contract form, the tax-deduction ticks and the probation block are BUILT
(the screens of the hiring panel and of the employee card, the two browser scenarios of the rows). The pointer
of `lib/letflow/modules/hr/hiring.ex` of this page was re-read and re-pointed at commit `00a2f8bcd` (15 Dec
2026), the trunk this branch carries, and every other pointer was re-read at the same commit. Code pointers are read on the product trunk at
commit `d9a3ff8bc` (10 Dec 2026); the `lib/letflow/number_sequences.ex` pointer of this page was re-read and re-pointed at commit
`c2666f31e` (15 Dec 2026), the trunk this branch carries. The pointers of `lib/letflow/api/authorization.ex` and
`lib/letflow/modules/hr/router.ex` were re-read and re-pointed again at commit `db328dd61` (15 Dec 2026), the trunk this
branch carries after the merge of T-4457 (the leave module moved the lines of the router). EVERY pointer of this page was read
again at commit `00a2f8bcd` (15 Dec 2026), the trunk this branch carries after the merge of the two print-template commits
(T-5739, T-5740), and all of them hold at it. The pointers that the merge of the trunk moved were re-read and re-pointed
again at commit `23df6cfa1` (15 Dec 2026), the trunk this branch carries after the merge of T-4555 (the HR access became
a role permission, the Chief HR Officer list is gone): the pointer of `lib/letflow/api/authorization.ex` (the rule of the
P-1 row of section 1 changed with it), the pointer of `lib/letflow/modules/hr/router.ex` and the pointer of
`lib/letflow/modules/hr/hr.ex` of the map. The owner asked for NO questions on details (D-276): where a source cannot be read, this page
decides by the specification pages and the owner's sample documents and marks the point **UNVERIFIED**; the PM is told afterwards.

**Amended by build task B10 (T-4441, 15 Dec 2026):** the addresses of the two registers (section 7) are the real
SPA paths of the HR module (`/admin/hr/registers/contracts` and `/admin/hr/registers/assignments`), the filter of the
assignment register is a period (`from`, `to`), the print row of section 7 says where the print buttons hang, and the
deviations of section 7 name the shape of the two registers (a table, not a list with a record beside it). The code
pointers of this page were re-read at commit `23df6cfa1` (15 Dec 2026), the trunk this branch carries.

**Sources read.** `docs/bp/hr/` (README V4, entities, processes, controls, first-slice, uat-outlines), `docs/bp/hr/hr-audit-2026-12.md`
(section 1.1 hiring, section 2 row 8), `docs/bp/uat-browser-scenario-format.md`, `docs/bp/README.md` (entry schema), and the code
named below. The owner's example documents (outside every repository) were opened **in place** for layout and field names only:
the hiring application, the labour contract, the hiring order, the tax-deduction statement and the personal sheet. No name,
number or other personal data from them is written here (D-261); every value on this page is invented.

**Scope change D-277 (10 Dec 2026).** The IIN and the identity-document number are ORDINARY fields under the normal permission
model. Masking, encryption at rest, a reveal action and a read log are **postponed by the owner (D-277)**: a postponed item, not
work of this slice.

## 1. What this slice delivers, and what it takes from earlier slices

| Needs (earlier slice) | What H3 uses from it | State on trunk `d9a3ff8bc` |
|---|---|---|
| P-1 (slice 1) | the permission `:HrAccess` (Chief HR Officer); out of the tenant administrator's catch-all, grantable to a ROLE of the company (`lib/letflow/api/authorization.ex` `grantable`; T-4555, owner D-276 point 1: every tenant-assignable role may carry it, and there is no per-user list of officers any more) | merged (#5642) |
| One-action approval (audit section 2, row 2) | "Execute and approve" as ONE button with TWO log facts when the module setting `approval` = one person | not on trunk; for ORDERS it is planned as H2 build task B3 ("execute and approve (mode one person)", [h2-order-engine.md](h2-order-engine.md) section 10); for the other H3 documents (application, contract) no task seen (finding 1) |
| P-3 (slice 3, T-4374) | the number suffix ("NN-Л/С") and the Л/С counter edited by the HR role with an audit line | in progress (T-4374, step checks), not merged |
| Codes table (slice 5, T-4376) | nothing directly; hiring writes no timesheet record | design in progress |
| H1 (slice 6, T-4377) | the HR module shell, the employee card (separate name fields, gender, IIN and document as ordinary fields, status candidate / working / dismissed), the setting `approval`, the Company signer with a date range, the change log, the area `hr` in the process map | design in progress (planned, not yet on main) |
| H2 (slice 7, T-4378) | the order engine: states, the series П, К, Л/С, the order register, numbering at approval, cancel by a cancelling order | design merged on trunk ([h2-order-engine.md](h2-order-engine.md)); its build tasks B1-B5, W1, W2, B7 are planned, not yet on main |

**Delivered by H3:** the hiring process (5 steps in order, a step "not needed" with a reason, the next step offered with one
button), two new document kinds (hiring application, labour contract), the hiring order as one order kind of H2's engine, the
tax-deduction ticks on the card, the personal-sheet step on H1's card form, probation fields and the "probation passed" mark, two
registers (assignments, contracts), five Russian print templates with a KZ country default, filled and empty print.

**Not in H3:** dismissal (H4, T-4380), the vacation balance (H5; H3 only records the start date the accrual of H5 will read),
"my open processes" on the home page (H7, T-4383; H3 gives the list of open hiring processes inside the module), Kazakh templates
(README scope: later), part-time and two positions (A-31).

## 2. Rule of thumb (D-223) for every flow of the slice

| Flow | Side | Why |
|---|---|---|
| Hiring (5 steps) | **business process** | a person fills each step in a sequence, decides "not needed" and approves |
| Labour contract, hiring application | document forms inside the process | each is one document form; the routing belongs to the hiring process (refinement 1) |
| Contract number, Л/С number | function | no human; called at approval |
| Assignment and contract register rows | function (a posting at the approve event, D-225) | no human; written by the approval of a document |
| Amount and date in Russian words, gender endings | function | pure text generation |
| "Probation passed" mark | a data form on the card | one action, no routing, no waiting, no document (В10) |
| Print filled / empty | function | no human decision beyond "print" |

## 3. The process, step by step

Actor of every step: the **Chief HR Officer** (a user holding `:HrAccess`). Module setting `approval` = `one person` (the start
value, D-262 item 9): each document step ends with the ONE button "Execute and approve"; the log records two facts (executed by X,
approved by X). With `by process roles` (later) the same step goes to the approver named by the tenant; nothing in H3 changes.

| Step | Document / form | Screen form (planned) | System functions (planned unless a file is named) | Posting at the approve event (D-225) | Result |
|---|---|---|---|---|---|
| 0 | start | Hirings list, button "New hiring" | start one hiring process (definition `hr_hiring` in the HR pack); several may be open | - | a hiring process, step 1 open |
| 1 | **Hiring application** | employee card (new, from H1) + application form | create the candidate (status `candidate`) with surname, name, patronymic, gender; same-name warning (A-31); personnel number from the one counter (A-29: the org employee `code`, `priv/modules/org/entity_definitions/org_employee.json`); application date and wished start date and position; print filled or empty | none | candidate card; application kept or printed |
| 2 | **Labour contract** | contract form | contract number from the contract series (a number sequence with period `none`, `lib/letflow/number_sequences.ex` `period_for` `allocate`), padded with leading zeros the same way everywhere (A-5; the sample shows two digits: padding 2, TENANT setting); kind open-ended / fixed-term (end date only for fixed-term); position and unit from the org structure (A-2); work place (text); start date; salary typed once (tenge, digits; A-6); probation (section 5); print | **contract register** row (not a ledger) | contract approved, number given |
| 3 | **Hiring order** (series Л/С) | H2's order form, kind `hiring` | refuses to start without an approved contract of this process; takes position, unit, start date, salary, probation from the contract (read-only on the order); the next Л/С number at approval (H2, P-3); basis line "labour contract No N of D" generated; legal line "article 34", as quoted in the example, **UNVERIFIED** (S1) | **assignment register** row (not a ledger): employee, unit, position, from = start date, to empty, the order; the employee status becomes `working` | order approved, number given, assignment open |
| 4 | **Tax-deduction statement** | ticks form on the card (nine lines) | the nine deduction kinds of the form (S2, annex 1 of the order of the Minister of Finance of 1 Feb 2018 No. 102, as printed on the example; in force: **UNVERIFIED**) stored on the card as nine yes/no fields plus the date of the statement (**V3, В11, D-267**: stored); print filled (boxes ticked from the card) or empty | none (card data, change log) | ticks on the card; statement printed |
| 5 | **Personal sheet** | H1's employee card data form | the personal-sheet fields (entities.md 1.2), IIN and document number as ordinary fields (D-277); print filled or empty | none (card data, change log) | card complete; process closed |

**After each step** the screen offers the next step with one button (A-27). **Any step can be marked "not needed"** with a
typed reason (A-3), except step 3 (the hiring order is the legal act of hiring; a hiring without it is not a hiring: BA decision,
UAT assumption, to be confirmed by the process owner). The process is closed when every step is done or marked not needed.

**A hiring that will not happen is cancelled** (T-4587, built): `POST /api/v1/modules/hr/hirings/:id/cancel` with a
required reason, while the candidate has no approved hiring order. The hiring becomes `cancelled` (closed, kept in the list) with
who, when and why; the DRAFT application, contract and hiring order of the candidate are deleted, approved documents stay. Once
a hiring order is approved the cancel is refused (422 `hiring_order_approved`, with the id of the order): the cancelling order of
H2 is the way, and after it an unfinished hiring can be cancelled. On the screen the action is the button "Cancel the hiring" in
the pane of the hiring, with the reason in the field it opens; the panel of a cancelled hiring says who cancelled it, when and
why, and the browser scenario `BP-HR-31-hiring-ui.json` walks the path.

**Who runs it (D-169).** The process is a BPM definition of the HR pack (`hr_hiring`: five user tasks in order, each completed by
the step's document approval or the "not needed" action), so the map counts it as "definition". Recommended over hard-coded routes
because the order of steps and the "not needed" rule are then tenant-visible data. The developer of build task B3 confirms the pack
format against the existing packs (`priv/modules/<m>/pack.json`).

### Refusal rules (each a clear message; nothing is written and no number is consumed)

| Rule | Where checked | Source |
|---|---|---|
| Hiring order before an approved contract of the same process | step 3 start | processes.md 2.1 |
| A second hiring order for an employee already `working` in the same position | step 3 approval | processes.md 2.1 |
| Fixed-term contract without an end date; open-ended contract with an end date | step 2 save | A-5 |
| Probation "from" later than "to"; probation length not "none" and empty dates | step 2 save | processes.md 2.1 |
| Salary empty, zero or negative | step 2 save | A-6 (BA decision: a contract without a salary is not printable) |
| Contract start date earlier than the application date | step 2 save | **UAT assumption, to be confirmed by the process owner** |
| Step 3 marked "not needed" | the "not needed" action | this page, section 3 |
| A user without `:HrAccess` (tenant administrator without the grant included) | every HR route | P-1, controls.md section 4 |

## 4. Data added by H3 (on top of H1 and H2)

| Record | Fields | Note |
|---|---|---|
| Hiring process | state (open, closed), steps with state (open, done, not needed + reason), employee, started by, started at | one per hiring; several open at once |
| Hiring application (document kind) | date, employee, wished position and unit, wished start date, free text | no order-series number (entities.md 1.6); an incoming number is a TENANT option, off by default |
| Labour contract (document kind) | number, date, kind, start date, end date (fixed-term only), position, unit, work place (text), salary (tenge), probation months, probation from, probation to, probation reason when "none" | numbered by its own series, period `none` (BA decision: contracts count from the creation of the company like Л/С; **UAT assumption, to be confirmed by the process owner**) |
| Hiring order (H2 order kind `hiring`) | the H2 common fields + contract ref, position, unit, start date, salary, probation from/to (copied at approval, fixed) | series Л/С |
| Card: tax-deduction ticks | nine yes/no fields, statement date | В11; old values kept by the change log |
| Card: probation | probation end date (from the approved order), "probation passed" mark: date, who | no document (В10) |
| **Contract register** (not a ledger) | number, date, employee, kind, start, end, state (valid, ended) | written at the contract's approval; "ended" is written by H4 |
| **Assignment register** (not a ledger) | employee, unit, position, from, to (empty while working), opening order, closing order | written at the hiring order's approval; closed by H4; "who worked where on a date" |

The registers are plain tables of the HR module read by report screens, not ledgers (D-225: ledgers are stock, fixed assets,
payable, receivable). They are not written by hand: only the approve event of their document writes them, and the cancelling order
of H2 reverses them (processes.md 2.6).

## 5. Probation (mandatory field, D-262)

- On the contract: **length in months** (a whole number, or "none" with a typed reason), **from**, **to**. The system proposes
  from = the contract start date and to = from plus the length in months, the same day of the month, as the example order prints it;
  the officer may correct "to". Whether "to" is that day or the day before is a legal convention **UNVERIFIED** (S1, not opened).
- The upper limit of the length is **not enforced** in H3: the Labour Code limit was not read (**UNVERIFIED**, S1). The form shows
  a warning above 3 months (the value of the example), never a refusal. UAT assumption, to be confirmed by the process owner.
- The hiring order copies the three values; the card shows "probation ends on D".
- **"Probation passed"**: a mark on the card that the Chief HR Officer sets (date, who, logged in the change log). It is allowed only
  while the employee is `working`, the probation is not "none" and the mark is not set. **No document** (В10). After the mark, H4's
  dismissal type "negative probation result" is refused (processes.md 2.4).
- Probation is a CORE field (the contract of the example carries it; S1 UNVERIFIED); the warning limit is TENANT.

## 6. Print templates: Russian, tenant-editable, KZ default (D-268 item 5)

Mechanism on trunk (reused, not changed in kind): a form is a layout file `priv/print_forms/<form>.json` with closed block types
(`lib/letflow/documents/form_print.ex`: text, title, field, table, signature, signature_table, boxed_pairs, annex_line,
page_break, proxy) and texts in `priv/print_forms/messages.json` (ru, kk); the country lists its defaults
(`priv/country_pack/KZ/pack.json`, key `print_forms`, read by `lib/letflow/country_pack.ex` `print_forms`); a tenant copies the
default (`lib/letflow/documents/official_form_templates.ex` `copy_default`), edits its copy on the admin screen
`admin/official-forms` (`web/src/router.tsx::admin/official-forms -> OfficialFormTemplatesPage`), and printing takes the active copy ( `active_for_print`
`print_docx`); the field picker reads `lib/letflow/documents/form_template/fields.ex` `catalog`.

| Form id (planned) | Document | Layout from the example (kinds of blocks only) | Fields |
|---|---|---|---|
| `hr_app_hire` | hiring application | addressee (company, director), from (employee), body "please hire me as ... from ...", date, signature line | company, director, employee full name, position, unit, wished start date, date |
| `hr_contract` | labour contract | the eleven sections of the owner's reference contract in Russian and in Kazakh (REQ-960 slice 1): the subject, the rights and the duties of the employee, the rights and the duties of the employer, the working time, the pay, the term, the liability, the personal data, the final provisions and the requisites; the clauses that state a term or a probation print only for a contract that carries that fact; the header block, the requisites block and the signature blocks of the file come with slice 3 | contract fields of section 4, company details, employee details (IIN and document as ordinary fields), salary in figures and Russian words |
| `hr_order_hire` | hiring order Л/С | bilingual company header, ПРИКАЗ, date, city, number with suffix; title "О приеме на работу ..."; legal line; body (position, unit, start date, salary, probation from/to); basis; signer (Director from the Company record, A-9); acquaintance line, empty | order fields, Director and title from the Company signer valid on the order date |
| `hr_tax_ded` | tax-deduction statement | the Ministry form: annex line, "to / from" lines, nine deduction lines with a box each, attached documents lines, confirmations, signature and date | company name and BIN, employee full name and IIN, the nine ticks from the card |
| `hr_pers_sheet` | personal sheet | the old-format sheet of the example (read only in fragments: its exact field list is **UNVERIFIED**, entities.md 1.8) | the card fields of entities.md 1.2 |

Rules:
- **Filled and empty** (A-4): the empty print carries no employee data and no number; the company header and the signer lines stay.
- **Russian words**: dates as "02 февраля 2026 года" (invented) and the salary amount in words in tenge are generated (A-6); the Russian
  endings for "ознакомлен(-а)" and "гражданин(-ка)" follow the card's gender (A-30).
- **Legal texts** inside a template (article 34, the contract clauses) are template text the tenant may change; they are quoted as
  the example prints them and each is **UNVERIFIED** (S1). A change of law is a template change.
- **The officer's approval of our templates (A-25) is NOT asked** (D-276): **UNVERIFIED**. The templates ship as the KZ default;
  the tenant edits its copy.
- **Kazakh** templates: later (README scope). Each new message key still needs a `kk` value (catalog shape `key -> {ru, kk, kk_status}`,
  `lib/letflow/documents/form_print.ex`); B6 ships a draft `kk` text with `kk_status` = `machine_draft`, the value the
  module already recognises (`lib/letflow/documents/form_print.ex`), so the Kazakh copy is visibly unchecked until the officer's examples come.
  B7 (the labour contract) is the exception since REQ-960 slice 1: its wording is the wording of the owner's reference
  contract in Russian and in Kazakh, so every key of the form is `official` and a Kazakh print carries no draft notice.
- CORE: the tax-deduction statement is a fixed state form (S2); the order and contract follow the Labour Code (S1). TENANT: every
  text of the templates, the padding of the contract number, the incoming number of applications.

**Gaps of the mechanism found while reading (for the build tasks, not decided here):**
1. The block types hold static labels and single fields; a sentence with fields inside it ("Принять X на должность Y с D") needs
   either a field per fragment or a new block kind of text with placeholders. Build task B6 checks `form_print.ex` and picks the
   smaller change; a new block kind is a core change of the print mechanism and is stated in its PR.
2. No function on trunk turns an amount or a date into Russian words (`git grep -n "in_words\|прописью" origin/main -- lib/`:
   no hit). Build task B4 adds it as a pure function.
3. Whether `print_docx` can print a form with no data and no number ("empty") is to be checked by B6; if not, B6 adds the mode.

## 7. Screens (all planned) and their browser scenarios (D-275)

Every HR screen comes with its browser scenario `test/uat/browser/<BP>-<name>.json` in the format of
`docs/bp/uat-browser-scenario-format.md`, played by the generic driver. The file is written **by the build task that builds the
screen**, because its labels must be read from the i18n catalog of that change (the scenario style rule: never name a label not in
the catalog). Language of the scenarios: `ru` (Russian forms first). Tenant: **sss-co**, which does not exist yet (created when H1
is ready, D-265): every scenario is **BLOCKED-by-environment** until then. Actor: a Chief HR Officer login of sss-co, which is **not
in the actor roster** (`test/fixtures/uat/actors.yaml`): a precondition that the H1 environment task must add; no step is written
for an actor that does not exist.

| Screen (planned route) | What it shows | Browser scenario (planned file) | Outline (business words) |
|---|---|---|---|
| Hirings (ListDetail) `/admin/hr/hirings` | ONE screen: the list of the open and closed hiring processes on the left (button "New hiring"), the hiring that is open in the pane on the right — its 5 steps with their state, the "next step" button, "not needed" with reason and "Cancel the hiring" with its reason; the address names the open hiring (`/admin/hr/hirings/:id`) | `BP-HR-31-hiring-ui.json` | open the list; start a new hiring; record the count of open hirings at the start and compare after; walk steps 1 to 5 with one button each; mark step 4 "not needed" with a reason in a second run; try to mark step 3 not needed: readable refusal; cancel the hiring with a reason and read its state |
| Application form (step 1) | candidate name fields, gender, position, unit, wished start — INSIDE the pane of the hiring, not a page of its own | `BP-HR-31-hiring-ui.json` | fill every required field; same-name warning appears for a second candidate with the same names |
| Contract form (step 2) | section 4 fields, probation — INSIDE the pane of the hiring, not a page of its own (B9, T-4440) | `BP-HR-32-contract-ui.json` | fill; fixed-term without end date: readable refusal; probation dates reversed: readable refusal; the contract is saved and the step is done; the contract number and the register row come with the approval of the contract (`POST /contracts/:id/approve`, T-4836, built; the approve button on this panel is P-13) |
| Hiring order (step 3, H2's order form) | copied fields read-only, Л/С number at approval | `BP-HR-31-hiring-ui.json` | "Execute and approve"; the Л/С number is the next after the one read from the order register at the start; the employee shows "working" |
| Tax-deduction ticks (step 4) | nine ticks, date — the form is on the CARD (the data lives there) and in the pane of the hiring (B9, T-4440) | `BP-HR-33-card-hiring-ui.json` | tick two lines; the statement is written on the card; the change log shows the two ticks |
| Card: probation block and "probation passed" | probation end, mark — in the pane of the employee card (B9, T-4440) | `BP-HR-33-card-hiring-ui.json` | the mark is offered only to a working employee with a probation; set the mark; the mark button disappears; the change log has it |
| Contract register `/admin/hr/registers/contracts` | rows | `BP-HR-34-registers-ui.json` | the contract of this run is a row (not asserted until the posting of a contract into the register is built) |
| Assignment register `/admin/hr/registers/assignments` | rows, filter by period (`from`, `to`) | `BP-HR-34-registers-ui.json` | the assignment of this run is a row with an empty "to" |
| Print (every form, filled and empty) | the docx: the FILLED form of the four documents of the card hangs on the card, the EMPTY form of the four hangs on the list of the cards; the hiring order prints from its card and its empty form from the register of the orders | `BP-HR-35-hiring-print-ui.json` | print each of the five forms filled and empty; the empty one carries no employee data and no number |

**Known limits of the contract form as built (B9, T-4440).**
1. The form stores the contract with the state `approved`; the number and the register row come from the approval event, built
   in T-4836 (21 Dec 2026): `POST /api/v1/modules/hr/contracts/:id/approve` (`HrAccess`) allocates the number of the series
   `hr.contract` and posts one row of `hr_contract_register` in one transaction under a row lock. A contract the form already
   stored as `approved` without a number is posted too; a second approval is 422 `contract_already_approved` and takes no new
   number. The approve BUTTON on the hiring panel is not built yet (P-13).
2. A contract is linked to the card (`employee_id`), not to a hiring. `contract_of/2` of `lib/letflow/modules/hr/hiring.ex` picks
   the newest contract of the card and a save rewrites it in place, so a second hiring of the same card (after a cancelled order)
   rewrites the contract the cancelled order cites by `contract_id`. Scoping it needs a hiring link on the contract; not built here.

**One refusal step per group** (the scenario style rule): a user without `:HrAccess` (and the tenant administrator without the
grant) opens the hirings list and a hiring process: refused, identical answers, nothing changed.
A REFUSED screen shows NO action of the header (the rule 3 of the design system: a no-permission state hides the action; owner
checklist 13: no dead button): the button "New hiring" is gone next to the refusal of the server, because it could only fail
there. `web/src/modules/hr/HrHiringsPage.tsx` passes `actions` only while the list is not refused.
**Cleanup**: drafts are discarded; an approved hiring order is cancelled by a cancelling order of H2 (the assignment row is
reversed, the Л/С number stays used or returns only if it is the last of its series, В2); after the cancel the card of the run's
candidate returns to `candidate` (BA decision for B2); the employees of the run carry invented names only. A Л/С number
used by a run cannot be returned if a later order exists: the scenario header says so (no way back for that number).

### What the platform already has for this

The hiring screens are ONE screen on the shell the platform already has (the rule 2a of the design system, the master-detail
verdict D-136: a record is read and written in the pane of the list, never on a page of its own). This section names what is
REUSED and what DEVIATES, with the file that carries it.

**REUSED**

| What | File | Why it is reused |
|---|---|---|
| The shell of the list and the record (the divider, the pane of the list, the pane of the record, the back button under 900 px, the Escape key) | `web/src/components/ui/listDetail/ListDetail.tsx` | the one shell of the platform for a list with a record next to it; the divider, the remembered size of the pane and the narrow-host rule come with it |
| The list + the record as ONE screen, with the address naming the record | `web/src/modules/hr/HrEmployeesPage.tsx` (the employee cards, build row W2) and `web/src/modules/hr/hrRoutes.tsx` (one route element `HrEmployeesRoute` for the three addresses) | the pattern the owner named for the hirings: every address of the screen renders ONE element, so the screen stays mounted when the address changes (the list, its columns and its rows survive a click on a row) |
| The panel keyed by the record it shows | `web/src/modules/hr/HrEmployeesPage.tsx` (`key={picked}`) | an unsaved form never carries into the next record; the hirings panel carries the key of the hiring the same way |
| The Escape key guarded while a form holds something unsent | `web/src/modules/hr/HrEmployeesPage.tsx` (`escapeCloses={!formDirty}`, the card reports it through `onDirtyChange`) | the same rule: a close would drop what the officer wrote |
| The register of the module with its filters in the pane of the list | `web/src/modules/hr/HrOrdersPage.tsx` + `web/src/modules/hr/HrOrderPage.tsx` (build row W1 of H2) | the sibling screen of the same module: the filters and the table live in the pane of the list, the order in the pane of the record |
| The table, the page header, the states (the skeleton, the empty state, the banner with the retry, the refusal), the pill of the state, the fields of the form, the notice of a truncated list | `web/src/components/ui/DataTable.tsx`, `PageHeader.tsx`, `QueryStateBoundary.tsx`, `StatusPill.tsx`, `Field.tsx`, `Select.tsx`, `FormSection.tsx`, `DetailHeader.tsx`, `TruncatedNotice.tsx` | the shared components of the design system; a screen of the module that hand-rolled a table or a form would break the rules of the system |
| A document list with a record in the pane, outside HR | `web/src/modules/stock/documents/` and `web/src/modules/assets/AssetCardsPage.tsx` | the second module to compare with (the rule 2a is a rule of the platform, not of the HR module): the rows carry the number and the name of the document, the record opens in the pane |
| The fields of a form: the text field, the picker, the date field, the box of a tick, the section and the row of a form | `web/src/components/ui/Field.tsx`, `Select.tsx`, `DateField.tsx`, `Checkbox.tsx`, `FormSection.tsx` | the contract form, the form of the statement and the block of the probation use the shared controls of the design system (the dates are the calendar field of the platform, not a plain text box: rule 10) |
| A form that writes on the card of an employee | `web/src/modules/hr/HrEmployeeForm.tsx` (the personal sheet of H1) and `web/src/modules/hr/HrEmployeeCardPage.tsx` (its panel) | the same card panel carries the other forms of the card (the statement of the tax deductions and the probation): one card, one panel, one place to read the card |

**DEVIATES**

| What | Why it deviates |
|---|---|
| The list of the hirings has NO search field | the server's list of a hiring carries no name, no personnel number and no IIN of the candidate — only the id of the hiring, its state, its steps and the date it started (`lib/letflow/modules/hr/hiring_process.ex`, `view/1`) — and the design says the list shows no name of a person (the candidate is bound at the first step and its card lives on the employee screen). The employee list searches by the personnel number, the surname and the IIN (`web/src/modules/hr/HrEmployeesPage.tsx`); a search here would match nothing (a dead control, owner checklist 13). It comes with the row that gives the list the candidate's name. |
| The list of the hirings filters and sorts in the BROWSER, not on the server | the route `GET /api/v1/modules/hr/hirings` takes no filter and no sort (`lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/timesheets/:year/:month/reopen`); build row B8 is a WEB row (web pages, routes, i18n keys, the scenario file), so a server-side filter would be a backend change of another row. The list therefore narrows the rows the server sent to one state (open, closed, cancelled, error) with the `Select` of the pane of the list (`web/src/modules/hr/HrHiringsPage.tsx`, the `tools` of the `ListDetail`), and the header of the column "Started" reverses the order in the browser (the shared `DataTable` in its uncontrolled mode, the way the assets, codes and items screens do it). The notice of a truncated list stays under the table, so the officer still sees that only the first 200 hirings were read. |
| The panel of a hiring shows the steps and the form of the OPEN step only | the form of the OPEN step only: the contract (step 2) and the ticks (step 4) are in the SAME panel (build row B9, T-4440), not pages of their own. The hiring order (step 3) and the personal sheet (step 5) have no form yet: their steps are completed with the button of the panel, and the server refuses the step whose evidence is missing. |
| No masking, no encryption at rest, no reveal action, no read log of the personal data | postponed by the owner (D-277, 10 Dec 2026): not part of this process |
| The salary and the length of the probation are typed as digits, not picked from a list | the salary is a decimal of the contract (an amount in tenge, A-6) and the probation a whole number of months with no upper limit (design 5: the limit of the law was not read): a picker would have to carry every amount the officer may type |
| The form of the contract checks the rules of the save before the server is asked | the rules live on the server (`Letflow.Modules.Hr.ContractRules`, B1) and the server refuses the same rules; the screen checks them too, so the officer sees the field that is wrong before the write. The check of the screen is not the rule of the platform (the server is) |
| The two registers are TABLES, not a list with a record beside it | a row of the contract register is a number, a date, an employee, a kind and a state; a row of the assignment register is an employee, a unit, a position and two dates. A row is written by the approve event of its document and is never written by hand, so there is nothing to open and nothing to edit beside it: the screen keeps the grid of the design system (the owner order of 15 Dec 2026: a screen with no list+record shape keeps its shape and says so) |

## 8. Process-map rows (BP docs)

The map has no area `hr` yet: `AREAS` of `scripts/uat/bp_inventory.py` does not list it, and a `docs/bp/hr.json` with an unknown
area name fails `check_catalog.py`. H1 (T-4377) adds the area. So the rows below are written HERE, as planned rows, and move into
`docs/bp/hr.json` with the build task that builds each one (status `planned` until code and a test exist). Ids: the block
**BP-HR-31 to BP-HR-35** is taken by H3 (BA convention proposed on this page: slice Hn uses BP-HR-n1 to BP-HR-n9, so parallel
slice designs do not collide; `git grep -n "BP-HR" origin/main -- docs test` returned nothing on 10 Dec 2026).

| Id | Title (user's words) | Actors (role + permission) | Tasks: screen form / system function / route | Status |
|---|---|---|---|---|
| BP-HR-31 | Hire an employee in five steps | Chief HR Officer (`:HrAccess`) | start (Hirings list, start of `hr_hiring`); step 1 application form, create candidate, same-name check; step 2 contract (BP-HR-32); step 3 hiring order (H2 order engine, Л/С allocate at approval, assignment posting); step 4 ticks (BP-HR-33); step 5 personal sheet (H1 card); "not needed" with reason; next step offered | planned |
| BP-HR-32 | Conclude a labour contract with probation | Chief HR Officer (`:HrAccess`) | contract form; contract number (sequence, period none); validation rules of section 3; contract register posting at approval; print `hr_contract` | planned |
| BP-HR-33 | Record the tax-deduction ticks and the probation result on the card | Chief HR Officer (`:HrAccess`) | ticks form; "probation passed" mark; change log | planned |
| BP-HR-34 | Read the contract and assignment registers | Chief HR Officer (`:HrAccess`); Director read-only view comes with H7 | register screens; filter by date | planned |
| BP-HR-35 | Print the hiring documents, filled or empty | Chief HR Officer (`:HrAccess`); tenant administrator edits the template copy (`OfficialFormTemplatesManage`, existing) | five layouts, KZ default, `copy_default`, `active_for_print`, `print_docx`; Russian words function | planned |

Inputs of BP-HR-31: invented candidate names and gender, position and unit existing in the org structure, start date, salary,
probation. Outputs: the employee `working`, one contract register row, one assignment register row, one Л/С order. Refusals:
section 3.

## 9. Build tasks of the slice (small; each under about 500 lines and 15 files)

Order top to bottom. "Needs" names what must be MERGED first (a task that only wrote a design does not count).

| # | Task (title proposal) | Files (planned) | Needs | Size |
|---|---|---|---|---|
| B1 | feat(hr): the hiring application and the labour contract as document kinds, the contract number series and the contract register | the HR module's entity definitions (application, contract, contract register), the contract numbering binding, the validation rules of section 3 for step 2, tests; `docs/bp/hr.json` BP-HR-32 | H1 build, P-3 (suffix not needed here, but the counter edit is) | M (about 8 files) |
| B2 | feat(hr): the hiring order kind on the order engine, the assignment register posting at approval, status `working`, refusals of step 3 | the order kind definition, the posting handler, the cancel reversal, tests | H2 build B1-B4 ([h2-order-engine.md](h2-order-engine.md) section 10), B1 | M (about 8 files) |
| B3 | feat(hr): the hiring process (`hr_hiring`, five steps, "not needed" with reason, next step), probation fields, the "probation passed" mark | the HR pack definition, the step-completion handler, the card mark, tests; `docs/bp/hr.json` BP-HR-31, BP-HR-33 | B2, one-action approval (audit row 2) | M (about 10 files) |
| B4 | feat(platform): Russian words for amounts in tenge and for dates, gender endings | one pure module and its test | none | S (2 to 3 files) |
| B5 | feat(hr): the tax-deduction ticks on the card | card fields (H1 card definition), tests | H1 build | S |
| B6 | feat(hr): print templates 1: hiring order, application, tax-deduction statement (ru, KZ default, filled and empty) | three layouts, message keys, the KZ pack list, the empty-print mode if missing, tests | B2, B4, B5 | M (about 8 files) |
| B7 | feat(hr): print templates 2: the labour contract and the personal sheet (ru, KZ default) | two layouts, message keys (the contract is the longest text), pack list, tests; BP-HR-35 | B6, B1 | M (about 6 files; split the contract alone if its text passes 500 lines) |
| B8 | feat(hr): screens: Hirings list, hiring process view, application form, with browser scenario `BP-HR-31-hiring-ui.json` and the shot matrix | web pages under the HR module, route registration, i18n keys, the scenario file | B3 | M (about 10 files) |
| B9 | feat(hr): screens: contract form, ticks form, probation block, with `BP-HR-32-contract-ui.json` and `BP-HR-33-card-hiring-ui.json` — BUILT (T-4440, 15 Dec 2026: the screens are in the panel of the hiring and on the card of the employee; the contract is written by the server with the rules of B1) | web pages, i18n keys, two scenario files | B8, B5 | M (about 10 files) |
| B10 | feat(hr): screens: contract and assignment registers, print buttons, with `BP-HR-34-registers-ui.json` and `BP-HR-35-hiring-print-ui.json` | web pages, i18n keys, two scenario files, the two read routes of the registers (`lib/letflow/modules/hr/registers.ex`); BP-HR-34 | B9, B7 | M (about 8 files) |

Every build task runs on a test tenant of the suite; none creates a tenant or installs the module on a host (D-276). The browser
scenarios' first nightly verdict goes to the PM (D-275) once sss-co exists.

## 10. Decisions taken on this page (for the PM), each with its source

| # | Decision | Source or mark |
|---|---|---|
| 1 | The tax-deduction ticks are stored on the card (nine yes/no + date); processes.md 2.1 and entities.md 1.7 corrected in this change | В11, D-267 |
| 2 | Step 3 (hiring order) cannot be marked "not needed" | BA decision; UAT assumption, to be confirmed by the process owner |
| 3 | Contracts have their own series with period `none` and padding 2 (TENANT) | example layout; UAT assumption, to be confirmed by the process owner |
| 4 | Probation "to" proposed as the same day N months later, editable; no hard upper limit, a warning above 3 months | example order; legal convention UNVERIFIED (S1) |
| 5 | Contract start date not earlier than the application date | UAT assumption, to be confirmed by the process owner |
| 6 | Templates ship as the KZ default without the officer's approval | D-276; officer's approval UNVERIFIED (A-25) |
| 7 | The hiring process is a BPM definition of the HR pack, not hard-coded routes | D-169, D-223; to be confirmed by B3's developer against the pack format |
| 8 | BP ids BP-HR-31..35 (slice-numbered block) | this page; check against the siblings' pages at merge |
| 9 | IIN and document number are ordinary fields; no masking, encryption, reveal or read log | D-277 (postponed by the owner) |

## 11. Findings

1. **One-action approval at run time is not on trunk** (audit 1.6: the stored `one_action` is not read; a route stage refuses the
   starter). H3's "Execute and approve" depends on it (B3). For the hiring ORDER it comes with H2 build task B3 (one-person
   execute and approve of an order, [h2-order-engine.md](h2-order-engine.md) section 10); for the hiring application and the
   labour contract no build task was seen on the board on 10 Dec 2026: it must be queued before H3's B3 (or H2's `approve/3`
   made reusable for HR documents of other kinds).
2. The `hr` area is not in the map's `AREAS` table; H1 adds it. Until then the rows of section 8 live on this page.
3. The browser scenarios need a Chief HR Officer login on sss-co in the actor roster: a precondition for the H1 environment task.
4. **The "wished start" of section 7 has no place on the server yet** (found while building B8). The evidence of the `application`
   step is the candidate card and the body of the completion carries nothing but `employee_id`
   (`lib/letflow/modules/hr/hiring_process.ex`, the clause of the `application` step of `complete/5`), and the card carries no date of its own but the birth date and the
   date of the identity document (`lib/letflow/modules/hr/cards.ex`). The kind `hr_hiring_application` carries `wished_start_date`
   (`priv/modules/hr/pack.json`), but no route writes it: B1 built the kind, not the route. The form of step 1 therefore
   collects the candidate's names, gender, personnel number, unit and position; the "wished start" rides with the route
   that writes the application document, which is a backend task of its own.
