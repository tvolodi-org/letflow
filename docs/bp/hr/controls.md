# HR specification 3, 4, 5: document states, permissions, data protection

**V4 (7 Dec 2026, D-268):** time types in settings are the translation table (kind -> tenant code), see first-slice.md; the printed order and timesheet come from tenant-editable templates (entities.md 1.12). Permissions and states unchanged; the rest is V3.

**V3 (7 Dec 2026, D-267):** the owner answered the flagged points. Changed here: the number of a cancelled order (В2, state table and edges), the two signers (В8, rules of section 4), the deduction ticks on the card (В11, section 5).

## 3. Document states

Applies to every order and every application. The state names are business words; the designer maps them to the platform.

| State | Meaning | Who moves it | What happens |
|---|---|---|---|
| draft | being typed; fully editable | Chief HR Officer | nothing is registered |
| executed | prepared and checked by the executor | executor | **log fact 1**: "executed by X at T". Only visible with separate approvers |
| approved | accepted | approver | **log fact 2**: "approved by X at T"; the order **gets its number**; its records are written (assignment, timesheet, balance); editing stops |
| printed | the prefilled print was made for signature | Chief HR Officer | the printed number cannot change; the document can only be cancelled |
| closed | signed on paper and acquainted; the officer marks it | Chief HR Officer | the step is done; the next step is offered |
| cancelled | replaced by a cancelling order (2.6) | Chief HR Officer | records reversed. **V3 (В2, D-267):** the number returns to its series ONLY if the cancelled order is the LAST number of that series; otherwise the number stays as a LOGGED GAP. Either way one log line is written (series, number, order, returned or gap, who, when) |

Edges: draft to executed (or straight to approved in `one person` mode, one button, two log facts), executed to approved, approved to
printed, printed to closed, approved or printed to cancelled. A draft can be deleted (it has no number). Printing the **empty** form
changes nothing. The "waiting for signature" list of the director is the states approved and printed (2.7).

The `approval` setting of the module is per module and has two values (`one person`, `by process roles`); switching it never rewrites
history because both facts are always recorded (owner answer 9). Compare the platform's four-eyes switch per process step
(`ApprovalRulesManage`, `docs/roles.md`, TENANT_ADMIN only): HR's setting follows the same idea; whether the module reuses that switch or has its own is for the designer.

## 4. Permissions

| Role | Who | May | May not |
|---|---|---|---|
| **Chief HR Officer** | the Chief Accountant in this company (an extra role of that person) | everything in HR: cards, processes, orders, timesheet, vacation, calendar, numbering counter setting, print, cancel orders, erase personal data (logged) | accounting actions (not in this system yet); administer the tenant |
| **Director (HR read-only)** (proposed name, A-35) | the company director | read the orders waiting for signature and print them; read the director's own timesheet line | change anything; see personal sheet fields |
| **Employee (own data)**, later | an employee with a login | read own card, orders, timesheet, balance | anything else |
| Tenant administrator | the tenant admin | install and configure the module (setting `approval`, role names, the time-code table, print templates) **without the HR data rights** | read personal data: **a tenant administrator does NOT get the Chief HR Officer permission** (owner answer, D-239, D-245) |
| Any other role | | nothing | everything |

Rules:
- **Chief HR Officer is its own permission**, assigned by the tenant administrator to a named user. The role is "common": the module
  can be installed in any tenant (README, owner answer 1).
- **Platform gap, flagged (README, gap 1):** `docs/roles.md` shows a tenant-scope catch-all reaching TENANT_ADMIN; the HR permission
  needs a carve-out like `TasksWorkInScope`. Without it, the statement above fails. The designer must settle this before any build;
  an API scenario test step proves it (uat-outlines.md, U-13).
- **Two signers, two meanings (V3, В8, D-267).** The signer of the PROCESS is the executor: the user who executes and approves the step in the system (log facts 1 and 2). The signer PRINTED on the order is the Director, read from the Company record with its date range; he signs on paper and need not sign in the system. The printed signer never follows the executor.
- One person may hold both Chief HR Officer and a business role of another module (the Chief Accountant); the two sets of rights
  stay separate.
- The module's setting `approval` = `by process roles` lets a company name an approver role per step; the first approver role of the
  start state is the Chief HR Officer.
- Refusals (one unauthorized-access step per process outline): no credential, a role without the permission, or the tenant admin
  is refused with the same answer as for a record that does not exist (platform rule INV-5: not-found and forbidden are
  indistinguishable) and nothing changes.

## 5. Data protection

Principle (S5, S4, UNVERIFIED): keep what the personal sheet needs, nothing else; the more sensitive a field, the fewer people see it.

| Rule | Detail |
|---|---|
| Visible to HR only | all personal fields (1.2 of entities.md) are readable only by the Chief HR Officer; the tenant administrator and other roles do not see them; the director sees only what a printed order carries |
| **IIN and identity document number** | ordinary fields under the normal permission model (HR permission P-1, change log). Searching by an IIN is a plain search. Masking, encryption at rest, a reveal action and a read log are POSTPONED by the owner (D-277, 10 Dec 2026): see the postponed item below |
| **Change log** | every create, change, state move and delete of an HR record: who, when, record, field, old value, new value; the normal change log of records applies to every field, personal fields included |
| Print log | every print of a prefilled document (no read log of personal fields: postponed, D-277) |
| Own-data view | an employee sees only own data (2.8); later slice (A-34) |
| No scans | no copies of identity documents are stored (A-28) |
| No export | no export except printing (A-28); an export for accounting is a later process |
| After dismissal | card read-only; kept; **V2 (В9, 7 Dec 2026): no deletion for now, no erase function** (S1, S4, В9) |
| Test and demo data | **invented only** (5 demo employees, A-33); the real example documents never enter the repository, a test, a screenshot, a log or a finding |
| **Deduction ticks (V3, В11, D-267)** | the ticks of the tax-deduction statement are STORED on the employee card (so they print prefilled the next time); they are personal data: HR-only like every card field, changes in the change log (the fact, not the value) |
| Printed registers | an order register shows number, date, kind and employee name, never an IIN or a document number |

CORE: the logs, the least-privilege rule. TENANT: the retention period, who may print.
**POSTPONED, not part of H1 or any later slice (by the owner, D-277, 10 Dec 2026):** masking of personal fields, encryption at rest, a reveal action, a read log of personal fields, the P-2 slice (encrypted, masked, revealable field) and field-level restriction. Nobody builds them unless the owner asks. Owner's words: "Let postpone masked, postponed fields and all this security. If somebody will ask, then we will." Kept: the HR permission P-1, the audit line on the number counter (P-3), the normal change log, the weekly audit and the audit before production.
