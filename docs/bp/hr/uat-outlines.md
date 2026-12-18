# HR specification 6: UAT outlines

Outlines only, in business language. **All names and numbers are invented** ("Employee A", personnel number 000000, order numbers
derived at run time). They become scenarios only after the owner's word on the first slice. Expectations are derived from the
specification pages, not from code (nothing is built). A scenario never asserts an absolute number another session could change:
numbers are read from the register at the start and compared with the next one.

**One rule for every outline (PM 18 Dec 2026, lesson of SR-15):** every HR or order slice's browser outline starts from the menu
with NO prefill (no URL parameter, no card id in the address) and reaches a valid submit using only what a user sees: a picker, a
list, a button. An order form whose key field was a free-text card id passed its slice outline only through the URL prefill; the
clerk then met a refusal and no way to continue.

Actors: **Chief HR Officer** (user with the HR permission), **Tenant administrator** (installs the module, has no HR data rights),
**Director (HR read-only)**. Precondition of every outline: the module is installed in the acceptance tenant, the Company record has a
signer, the org structure has a unit and a position, the module setting `approval` = `one person`, the Л/С counter is set to 20.

| Id | Process | Steps (business words) | Expected |
|---|---|---|---|
| U-1 | Hiring, whole process | Chief HR Officer opens a new hiring for "Employee A": prints the empty application and the filled one; creates the contract (open-ended, probation 3 months, salary typed once); creates the hiring order and uses the one button "Execute and approve"; prints the tax-deduction statement; fills the personal sheet | Each step offers the next; the order gets the Л/С number that follows the register's last number (21 when the counter is the start value); the employee is "working" in the unit and position from the start date; the card shows "probation ends on" the end date; the log shows two facts for the order (executed by, approved by); the amount in the order equals the contract's |
| U-2 | Hiring refusals | try the hiring order before the contract; a fixed-term contract without an end date; probation dates reversed; a second hiring order for a working employee in the same position | each is refused with a clear message; no number is consumed; nothing is written |
| U-3 | Numbering | approve a bonus order, a leave order and a trip order in the current year; read the Л/С counter; edit the Л/С counter with a reason | the К and П series have their own numbers; Л/С is untouched by them; the edit shows an audit line with old value, new value, who, when, reason; the next Л/С order uses the new value |
| U-4 | Timesheet | register a weekend-work order (two dates) and an overtime order for Employee A; open the month sheet; correct one day with a reason; close the month; try to change a day; reopen with a reason | the sheet shows the work-on-day-off and overtime hours from the orders; the correction is logged; a closed month refuses changes; reopening without a reason is refused; the reopening shows in the history; printing gives a sheet for signature |
| U-5 | Business trip | create a trip order: destination, dates, allowance rate typed | the system counts the calendar days between the dates (compare with the dates typed); trip records appear on those days of the sheet |
| U-6 | Vacation and balance | read the balance of Employee A at the start; write the leave application; create the leave order for a number of days | the balance shown before equals the card's; the order counts the calendar days from the dates; after approval the balance falls by exactly those days and the sheet shows annual leave on those days; a leave longer than the balance shows a warning |
| U-7 | Dismissal by agreement | Chief HR Officer starts the dismissal of Employee A by agreement: application, then order with the last working day; one button; | the compensation days proposed equal the balance read at the start; the amount is typed; at approval the assignment closes with the last working day, the status is "dismissed", the card is read-only |
| U-8 | Dismissal for a negative probation result | on a second invented employee in probation: prepare the employer's notice, then the order of type "negative probation result" | the notice replaces the application; the order cites the probation and the contract; the type is refused for an employee whose probation is "none" or passed; the assignment closes |
| U-9 | Unlinked bonus order | from the card of Employee A: "New document", bonus order for three invented employees with typed amounts and a free-text basis | the order lists the three; each employee's card shows it; it takes the К number; in `one person` mode one button |
| U-10 | Cancel an approved order | cancel the leave order of U-6 by a cancelling order | the old order is marked cancelled and keeps its number; the balance returns; the sheet days return; the log has both |
| U-11 | Director's view | sign in as the Director; open the list; try to edit; try the personal sheet | the list shows approved and printed, not closed, orders; editing and personal fields are refused with the same answer as a record that does not exist; nothing changed |
| U-12 | Data protection | Chief HR Officer opens the card; looks at the change log and the register | the IIN and the document number are ordinary fields shown as typed to the Chief HR Officer; the change log has the change; the register never shows an IIN. Masking, reveal and a read log are postponed (D-277), not checked |
| U-13 | Access refusal (one per group) | the Tenant administrator, a user with no HR role, and a user with no credential open an employee card and a list of orders; the tenant administrator tries to give himself the Chief HR Officer permission without being allowed | all refused with identical answers; no data returned; this proves the platform gap (README gap 1) is closed |
| U-14 | Approval mode switch | switch `approval` to `by process roles` with two users; one executes, the other approves; read the history of an order from before the switch | the history of earlier orders is unchanged (two facts were always there); the new order shows executed by user 1, approved by user 2 |
| U-15 | Print forms | for each kind print the filled form and the empty form | the empty form carries no employee data and no number; the filled carries the signer, the header, the words of the amount and the date in Russian; the tax-deduction form has empty boxes |
| U-16 | Own-data view (later slice) | an employee with a login opens "my data" | own card and balance only; another employee's card is refused |

Cleanup of every outline: cancel or delete drafts created by the run; orders already approved stay and are cancelled by a cancelling
order; the invented employees are marked dismissed and erased with the logged "erase personal data" action; the counters are
restored by an audited edit. A scenario that has no way back lists that in its own header.
