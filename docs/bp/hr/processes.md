# HR specification 2: processes

Rule of thumb (D-223): a process with a human in it (a decision, an approval, a form in a sequence) is a business process; a flow
with no human is a function. Every process below has a human at each step, so each is a business process. Document states are on
controls.md (section 3); entities are on entities.md.

## 2.0 Common rules of every process

- **A process is a list of steps; each step is a document or a data form.** The system leads: after a step is closed, the screen
  offers the next step with one button (A-27). The home page lists "my open processes". Several processes may be open together.
- **A step can be marked "not needed" with a reason** (A-3); the process is finished when each step is done or marked not needed.
- **Executed and approved.** Setting "approval" of the module (per module): `one person` (start value) or `by process roles`.
  With `one person`, "Execute and approve" is ONE button for the Chief HR Officer, and the log records TWO facts: "executed by X at T"
  and "approved by X at T". With `by process roles` the company names the executor role and the approver role per step; the history
  of earlier documents is unchanged because the two facts were always recorded. TENANT: the setting and the role names; small
  companies use one role or preinstalled roles.
- **Printing** is allowed from the state "approved" on, prefilled; the empty form can be printed at any time (A-4). Printing a
  prefilled order moves it to "printed" and fixes it (controls.md).
- **Actor of every step**: the Chief HR Officer, unless the page says otherwise. The director has a read-only view (2.7).

## 2.1 Hiring (5 steps, in this order, A-3)

Preconditions: the Company record has the signer; the org structure has the unit and the position (A-2); the Л/С counter is set.

| Step | Document or form | Actor | Screen form | System functions | Result |
|---|---|---|---|---|---|
| 1 | **Job application** (prefilled or empty) | Chief HR Officer | employee card (new) + application form | create the candidate with name fields and the personnel number (one counter); same-name warning (A-31); print | candidate card; application printed or kept empty |
| 2 | **Labour contract** | Chief HR Officer | contract form | number (contract register); salary typed once; probation fields (months, from, to; mandatory field, "none" allowed); kind open-ended or fixed-term (end date only if fixed-term); generate the Russian text | contract in state approved, printed |
| 3 | **Hiring order** (series Л/С) | Chief HR Officer | order form | refuses to start without a contract (step 2 done); takes salary, position, unit, start date, probation from the contract; assigns the next Л/С number at approval; writes the **assignment record** (employee, unit, position, from date) | order approved, number given, assignment open, employee status "working", the vacation balance starts to accrue |
| 4 | **Tax-deduction statement** | Chief HR Officer | print form | print prefilled with employer and employee names, boxes empty or ticked from the card (A-8; V3 В11) | printed for the employee to tick and sign; **V3 (В11, D-267):** the ticks are stored on the card ([h3-hiring.md](h3-hiring.md)) |
| 5 | **Personal sheet** | Chief HR Officer | employee card data form | enter once the data of 1.2; IIN and document number are saved as ordinary fields (controls.md); print filled or empty | card complete |

Refusal rules: a step 3 without step 2 is refused; the hiring order of a person already "working" in the same position is refused
with a clear message; a fixed-term contract without an end date is refused; probation "from" later than "to" is refused.
Probation: the officer enters the length in months and the dates (mandatory field; a value of "none" is allowed with a reason).
The card shows "probation ends on D" and a "probation passed" mark the officer can set; **no document** exists for a passed probation (В10, A-3).
Source of the steps: the owner's draft, hiring section; example order kinds of 1.5.

## 2.2 Timesheet (4 steps)

Steps are not strictly sequential; the first is the monthly cycle, the other three are registrations that feed it.

| Step | Document or form | Screen form | System functions | Result |
|---|---|---|---|---|
| T1 | **Fill and print the timesheet** | month sheet | for each working employee, one record per day: working-calendar day and approved orders (leave, trip, weekend work, overtime) are applied, the officer corrects any day (reason typed), closes the month; print for signature of the officer and the director (A-15) | the closed month sheet |
| T2 | **Weekend or holiday work order** (К) | order form with a list of dates and hours | writes records "work on a day off" with hours per date | records, order printed |
| T3 | **Overtime order** (К) | order form: date, hours (two decimals), the employee's consent typed as basis | writes an "overtime" record | record, order printed |
| T4 | **Business trip order** (П) | order form: destination, purpose, from, to, allowance rate typed | the system counts the calendar days; writes "business trip" records; the expense report is later | records, order printed |

Rules: the timesheet derives from approved documents and the calendar (A-10); a month with an open order that has a day of that month
is shown with a warning before closing; **closing** fixes the month; **reopening** needs a reason that goes into the history (A-10);
a day with two conflicting time types (a trip and a leave on one day) is flagged and the officer chooses. Payroll is out: hours are
shown, not paid. Time types and codes: entities.md 1.9 (UNVERIFIED codes).
The first step of the draft ("find the standard form on the internet") is a sourcing task: the form is to be opened and its layout
approved by the owner's wife (В4) before the print form is built. Not opened in this round.

## 2.3 Vacation (2 steps)

| Step | Document | Screen form | System functions | Result |
|---|---|---|---|---|
| V1 | **Leave application** (prefilled or empty) | application form on the card | shows the **balance of days** and a warning if the leave exceeds it; same-period overlap with another employee is a warning only (A-18) | application printed or kept |
| V2 | **Leave order** (К) | order form | basis = the application; counts calendar days from "from" and "to"; assigns the К number at approval; writes "annual paid leave" records into the timesheet; writes a "taken" movement to the balance | order approved, balance reduced |

Types in the first slice: annual paid leave, leave without pay, study leave (A-16). A leave without pay does not reduce the balance
(UNVERIFIED rule, to confirm with В5). The balance also has monthly accrual movements and a manual correction with a reason.
An order that is cancelled (2.6) returns the days to the balance.

## 2.4 Dismissal (2 steps; two types now, others later)

The dismissal process has a **type**. The first-slice types come from the examples; other types are added later from the owner's list.

| Type | First document (step 1) | Order (step 2) |
|---|---|---|
| **By agreement of the parties** (now) | employee's application for dismissal | order Л/С "termination of the contract by agreement" |
| **Negative probation result** (mandatory, owner answer 7) | **employer's notice** to the employee about the negative probation result (it replaces the application) | order Л/С "termination of the contract for a negative probation result" |
| Later: own wish, end of term, others | to be provided | to be provided |

Step 2 (both types): the order takes the contract number and date, the last working day (typed, no notice computed, A-22), the
**compensation days** proposed from the balance (typed amount, A-20), the type's article text quoted from the template (as quoted in
the examples: for the negative probation result "item 7 of part 1 of article 52", for the hiring "article 34"; UNVERIFIED until the Code is opened;
a change of law is a template change). At approval: number from the Л/С series; the **assignment record is closed** with the last
working day; the employee's status becomes "dismissed"; the card becomes read-only; the balance is closed with the compensation movement.

Rules: a negative-probation dismissal is refused if the employee's probation is "none" or already passed; the last working day
before the start date is refused; one dismissal process per employee at a time. The two example dismissal orders share one number
and are treated as two variants (A-19); the system never gives one number twice.

## 2.5 Unlinked documents on the employee card

Documents with no process (yet): the **bonus order** (К). The card has a tab "Documents" listing every document of the employee
(process and unlinked) and a button "New document" that offers the unlinked kinds (A-24). A bonus order lists several employees
with an amount each (typed, gross) and a free-text basis; each listed employee's card shows the order. States as 3 on controls.md.
A document kind moves from "unlinked" to a process by configuration later; the probation order of the draft is **not** an unlinked
document (it is the dismissal type of 2.4, see the owner's question Q13).

## 2.6 Cancel or correct an approved order

An approved or printed order is never edited. A **cancelling order** (a new order citing the old) marks the old one "cancelled"; its
number stays used and visible in the register; its records in the timesheet, the balance and the assignment are reversed by the
cancelling order (A-23). Both writes appear in the change log.

## 2.7 Director's read-only view (included at the owner's instruction)

A role **Director (HR read-only)**, proposed name A-35: sees the list of orders in the states approved and printed, not yet closed ("waiting for signature"), with kind,
employee, number, date, and can open the order for reading and print it. Cannot change, approve, close, or see personal sheet fields
beyond what the printed order carries. Closing an order after the paper signature is the Chief HR Officer's action. Whether the
director must sign inside the system is a later question (Q5).

## 2.8 Own-data view for an employee (specified, later slice)

A signed-in employee sees only own card (personal sheet fields, own orders, own timesheet, own vacation balance), read-only. Not in the first slice: the employee has no login (A-34).

## 2.9 Later processes (listed, not specified, owner answers 3 and 6)

Transfer between units or positions; change of salary; change of contract terms; payroll (gross, tax, pension, per diem, vacation pay);
recruiting; appraisals; other dismissal types; maternity and child-care leave; sick-leave sheets; expense report of a trip; Kazakh print
forms; export to a file for accounting; scans of documents.
