# HR specification 1: entities

**V4 (7 Dec 2026, D-268):** 1.9 time types become the kind -> code translation table; 1.12 print forms are tenant-editable templates with a default per country. The rest is V3.

Mined from the 15 example documents (read in place, by kind; nothing copied). Values below are invented. Marks: CORE = as the
books and the law ask; TENANT = a company can change it by configuration, template or setting (D-252, D-253).
"Register" follows D-225: a **ledger** is an accounting register (stock, assets, payable, receivable); the registers below are **not
ledgers**, they are ready-made tables for reports and for the next step. Whether the platform's ledger machinery is reused for the
vacation balance is a designer's choice; the business rule is the same.

## 1.1 Company (existing platform record, extended)

Legal name, business identification number, legal address, bilingual header (generated), director (the **signer**: name, position,
a validity date range, so a change of signer applies from a date, A-9). Printed on every form. TENANT: the header text.
Source of the fields: the header and the signature block of every example order and of the contract (verified from the examples).

## 1.2 Employee

The employee is the org module's employee (`org_employee`: code, full name, org unit, position, user) extended by HR. The org
module's `code` is the **personnel number** (A-29; `lib/letflow/modules/org/import.ex` lists the org employee columns).

| Field | Notes | Protection |
|---|---|---|
| personnel number | one counter, assigned at hiring | open to HR |
| surname, name, patronymic | separate fields; "Surname I.O." and the full form are generated (A-30) | personal |
| gender | picks the endings of the printed text ("acquainted", m/f) | personal |
| birth date, birth place | personal sheet | personal |
| citizenship | personal sheet | personal |
| identity document: kind, **number**, issuer, issue date | the example contract and personal sheet carry them | ordinary field (D-277) |
| **IIN** (individual identification number) | contract, tax statement | ordinary field (D-277) |
| registration address, residence address | contract | personal |
| family data, education | personal sheet | personal |
| pensioner flag, disability flag | tax statement and personal sheet | personal, sensitive |
| status | candidate, working, dismissed | open to HR |

Everything else about a person is **not stored** (A-28: no scans). Invented sample: Employee A, personnel number 000000, IIN
"000000000000", document "000000000".

## 1.3 Position and org-unit assignment

- **Position**: a name taken from the org structure (A-2); no staff table, no vacancy, no grade.
- **Assignment (register, not a ledger)**: one row = employee, org unit, position, from date, to date (empty while working), the
  hiring order that opened it, the dismissal order that closed it. Written when the hiring order is **approved**; closed when the
  dismissal order is approved (the draft: "document on hiring generates a record placing the employee in an org unit"). Reports ask
  "who worked where on a date". A later transfer will close one row and open another (later process).
- Part-time and two positions: out of the first slice (A-31).

## 1.4 Labour contract

Number (stored as a number, printed with the same leading zeros everywhere, A-5), date, kind (open-ended or fixed-term; end date
only for fixed-term), parties (Company, Employee), position and unit, **salary amount typed once** (tenge, digits; words generated in
Russian), work place, probation (months, from, to; none allowed), the signer. The contract is a Russian and Kazakh bilingual text in
the example; Russian first (A-31, owner answer 8). A **contract register** lists contracts by number and date (В3, A-3).
CORE: the contract text follows the Labour Code (S1, UNVERIFIED which clauses). TENANT: the clause texts.

## 1.5 Order (one document kind per order kind)

Common fields of every order, as printed in the examples: series and number ("NN-suffix"), date, place, title ("About ..."), the
legal basis line (Labour Code article, as quoted in the example, UNVERIFIED), the body items, the **basis** (application, contract,
notice, consent, decision of the founder: free text, A-24), the signer, the acquaintance lines (empty, handwritten), the state.

| Order kind | Series (from the examples) | Employees | Specific fields |
|---|---|---|---|
| Hiring | Л/С | one | position, unit, start date, salary (from the contract), probation months/from/to, basis = the contract |
| Dismissal | Л/С | one | dismissal type, last working day, contract number and date, unused-leave days (proposed) and amount (typed), basis |
| Annual paid leave | К | one | from, to, calendar days, basis = application, "pay with salary of month" (text) |
| Business trip | П | one | destination, purpose, from, to, calendar days (counted), allowance rate (typed), expense lines (text) |
| Weekend or holiday work | К | one (later several) | list of dates with hours each, pay note (text) |
| Overtime | К | one | date, hours (two decimals), pay multiplier (text), basis = the employee's consent |
| Bonus | К | **several** | list of employee and amount (typed, gross), reason, basis = free text (founder's decision in the example) |

The series letters are **prefix or suffix text kept as the company writes it** (owner answer 4). Printing: Russian body, bilingual
header (A-31). Words for amounts and dates ("02 февраля 2026 года" style) are generated in Russian.

### Numbering and registers

| Series | Used for | Restart | Start |
|---|---|---|---|
| П | business trip | every calendar year | 01 |
| К | other personnel orders (leave, weekend work, overtime, bonus) | every calendar year | 01 |
| Л/С | hiring, dismissal | **never** (counts from the creation of the company) | last used = **20**, next = 21 (owner answer 4) |

- The number is assigned when the order is **approved** (A-26). A gap can be reserved by the officer with a reason; a cancelled number
  stays used.
- The Л/С counter is a **setting** the Chief HR Officer can edit; every edit writes an audit line (old value, new value, who, when, reason).
- An **order register** per series is a printable list (number, date, kind, employee, state). Which registers the law requires of a
  private employer is UNVERIFIED (S1, В3).
- The assumption that П and К are two separate yearly series is A-31/В2, to confirm: in the examples the К-series numbers 03, 04, 05,
  17 appear across different dates, which looks like one running count of the year. Marked UNVERIFIED until she answers В2.

## 1.6 Application documents (inputs of steps)

Hiring application, leave application, dismissal application, and the **employer's notice** of dismissal for a negative probation
result. Each has a date, the employee, a short body and is printed prefilled or empty (A-4). They carry no number of the order
series; they may carry an incoming-document number (a simple counter, TENANT).

## 1.7 Tax-deduction statement

The Ministry form S2 (nine deduction lines, each with a tick box, "attached documents" lines). Printed with employer and employee
filled and the boxes empty; **V3 (В11, D-267):** the ticks the employee chose are stored on the employee card and printed (design: [h3-hiring.md](h3-hiring.md), section 4). CORE: the form. UNVERIFIED that it is still in force.

## 1.8 Personal sheet

Not a document with a state: it is the **employee card** filled step by step. It is printed filled or empty, bilingual in the
example. Its field list is section 1.2; the old-format example could be read only in fragments, so its exact field list is **to
re-read** when the print form is built (UNVERIFIED).

## 1.9 Timesheet

- **Time kind and code table (V4, D-268).** The system KINDS are fixed; the TENANT maps each kind to its own code in settings (table kind -> code, with a legend); documents, the timesheet screen and the print show the code through the table. All that the standard Kazakhstan form and the
  examples need: working day; night work; overtime; work on a day off or holiday; day off; public holiday; annual paid leave;
  additional leave; leave without pay; study leave; maternity or child-care leave; sick leave; business trip; downtime; absence without reason;
  shortened day. (Maternity and child-care leave exist as time types even though the first slice issues no order for them.)
- **Timesheet record (register, not a ledger)**: employee, date, time type, hours (two decimals), source (an order, the calendar, or
  "corrected by the officer" with a reason).
- **Month sheet**: month, state (open, closed), closed by, reopen history with reasons.
- **Working calendar**: company schedule (5 days, 8 hours, Mon-Fri), public holidays and transfers of working days, entered once a
  year by the Chief HR Officer (A-11).

## 1.10 Vacation balance (in scope by the owner's instruction)

- **Balance movements (register)**: employee, date, kind (accrual per working month, taken by an approved leave order, compensation at
  dismissal, manual correction with reason), days, the source order.
- **Balance**: earned minus taken minus compensated, shown on the card. Days per year come from the company setting (В5); **no
  default is invented here**. Calendar days (A-17).

## 1.11 Change log

Every change to an HR record (who, when, record, field, old value, new value). Kept for the life of the record. See controls.md section 5.
No read log of personal fields: it is postponed (D-277), see the postponed item in controls.md section 5.

## 1.12 Print form (V4, D-268)

A print form is a TEMPLATE that the tenant edits and prints as it wishes. The module ships a DEFAULT template per country (KZ now) per document kind, each with a prefilled print and an empty print (A-4); the tenant copies the default and changes its copy; the default itself is not changed by the tenant. The template can reach: the fields of the document, the fields of the employee card, and the fields of the Company record (the Director and his title, the company name and details); the time codes come through the translation table (1.9). What stays FIXED: the numbering (the number is assigned by the system at approval) and the data of the document (the template shows it, it cannot change it). Our own templates (A-25) are the defaults. Through the platform's official-form template route (`OfficialFormTemplatesManage`, `docs/roles.md`, T-2003; verified present on main as a permission name, the fit for HR to be checked by the designer).
