# HR specification 7: first-slice proposal with sizes

**V2 (7 Dec 2026, D-265): the owner ACCEPTED the first slice H1 to H4 and the design checks P-1 to P-3.** The build still waits for the owner's word. HR goes into a NEW tenant sss-co, created only when H1 is ready.

**A proposal. Nothing is queued or built before the owner's word** (owner handoff D-261, answer to the question page). Sizes are
the BA's estimate in units of "one change a developer finishes in one sitting"; S = 1, M = 2-3, L = 4-6 changes. They are guesses to
be checked by the designer after the platform gaps are settled.

## Step 0 (before any build): three design checks, no code

| Id | Check | Why |
|---|---|---|
| P-1 | The permission carve-out: Chief HR Officer is not in the TENANT_ADMIN catch-all (README gap 1) | the tenant administrator must not read personal data |
| P-2 | Encrypted, masked and revealable field type with a read log (README gap 2) | the IIN and the document number |
| P-3 | An editable numbering counter with an audit line (README gap 3) | the Л/С counter set to 20 |

If P-1 to P-3 need a core change, they come first and the owner sees them (D-253).

## Slices, in the order proposed

| Slice | Content | Size | Depends on |
|---|---|---|---|
| H1 | The module shell: common module installable in any tenant; Chief HR Officer permission; setting `approval` (one person); Company signer with a date range; employee card (data of 1.2 on the org employee); change log and read log; masking | L | P-1, P-2 |
| H2 | Order engine: states (3), numbering series П, К, Л/С with the editable Л/С counter, order register list, "execute and approve" as one action with two log facts, cancel by a cancelling order | L | H1, P-3 |
| H3 | Hiring process, 5 steps, with probation fields, the assignment register, contract register, personal sheet, tax-deduction statement; print filled and empty with our Russian templates | L | H2 |
| H4 | Dismissal process, two types (by agreement; negative probation result with the employer's notice), compensation days proposed (needs the balance movement of H5, so the proposal can start with zero) | M | H3 |
| H5 | Vacation: application, order, balance movements and balance on the card, three leave types | M | H3 |
| H6 | Timesheet: time types, working calendar, month sheet derived from approved orders, close and reopen, weekend work, overtime, trip orders, print; **starts only after the owner's wife approves the form and codes (В4)** | L | H5 |
| H7 | The unlinked bonus order on the card; the director's read-only view; "my open processes" list | S | H2 |
| H8 | Own-data view of an employee (later) | S | an employee login |

## Recommended first slice

**H1 + H2 + H3 + H4** (the employee, the order engine, hiring, dismissal). This is where the owner's draft starts and where the
examples are most complete (hiring, both dismissal orders, the notice, the contract, the tax statement). The timesheet (H6) waits
for the confirmed form; vacation (H5) is the second delivery because the dismissal compensation can start with a typed number.
H7 can be pulled in whenever the owner wishes (the director's view and the bonus order are small). The owner decides: this
paragraph is a recommendation, "recommended, to confirm".

## What was answered (D-265) and what is still open

1. Slice H1 to H4 and checks P-1 to P-3: **accepted**.
2. The wife's В1 to В11: **answered 7 Dec 2026** (README table); В1 and В11 are readings to confirm; В2, В4, В5, В8 are flagged (README, "For the owner").
3. The director's role: "Director" or "CEO" as a tenant title; he need not sign in the system; paper signature.
4. Where HR is installed: a new tenant sss-co, not created before H1 is ready.
