# HR slice H2: the order engine (design, HR build slice 7, D-276)

Written 10 Dec 2026 by the business analyst (task T-4378). **A design page: docs only, no code, nothing installed, no tenant
created, nothing run on any host.** It is row 7 of [hr-audit-2026-12.md](hr-audit-2026-12.md) section 2 and the H2 row of
[first-slice.md](first-slice.md). Read at the product trunk of 10 Dec 2026 (commit `d9a3ff8bc`); every `file:line` below was
opened on it. The `lib/letflow/number_sequences.ex` pointers of this page were re-read and re-pointed at commit `c2666f31e`
(15 Dec 2026), the trunk this branch carries. Two designs it builds on are still open branches when this page is written, and are cited as such:
- **H1** (T-4377, `docs/bp/hr/h1-module-shell.md`, planned, not yet on main): the module `hr`, the HR permission `HrAccess` for
  the users in the Chief HR Officer list, the employee card `hr_employee_card`, the Company signer `hr_company_signer` and its
  function `signer_on/3`, the `/api/v1/modules/hr/` route family, the HR types hidden from the generic read routes. This page
  does not repeat those entities; it refers to them.
- **P-3** (T-4374, branch `team/T-4374`, commit `95f89d814`, planned, not yet on main): the optional `suffix` of a number
  sequence definition (printed after the number, "NN-К"), `NumberSequences.set_counter/5` (the officer sets the last used
  number of a series, with an audit line `number_sequence_counter.edit`, refused below a number already issued) and
  `current_counters/2`.

**Scope change of 10 Dec 2026 (owner, D-277):** masking, encryption at rest, a reveal action, a read log of personal fields and
field-level restriction work are POSTPONED by the owner. Nothing in H2 masks or encrypts; the order register never shows an IIN
or an identity document number ([controls.md](controls.md) section 5, "Printed registers"), which is a column choice, not a
protection mechanism.

**The owner's documents.** The example orders (outside every repository) were read in place on 10 Dec 2026 for ONE thing only:
how the number is printed. The personnel-series orders print it as "№ NN-Л/С" (two digits, a hyphen, the series letters after
the number); the other examples print a bare two-digit number in the place where this page reads the series К or П. Nothing was
copied; no name, number or personal datum of any real person is on this page. All sample values below are invented
("Employee A", "Employee B").

## 0. What H2 delivers, in one paragraph

The Chief HR Officer creates an **order** of a given kind as a draft, edits it, and presses **"Execute and approve"**: in one
action the order gets the next number of its **series** (П, К or Л/С), its state becomes `approved`, its kind's postings are
written (none in H2 itself; H3 to H6 plug in theirs) and the order's history shows two facts, "executed by X at T" and "approved
by X at T". The officer prints the filled order (state `printed`, the number is fixed), marks it `closed` after the paper
signature, and reads every order in the **order register** (per series: number, date, kind, employee, state). An approved,
printed or closed order is never edited: it is **cancelled by a cancelling order** (a new order of the kind `cancellation`
that cites it). When the cancelling order is approved, the old order becomes `cancelled`, its postings are reversed, and its
number goes back to the series if it is the last of that series, otherwise it stays as a logged gap (D-267 В2, the rule already
on main, BP-PLATFORM-32). H2 ships two order kinds so the engine can be used and tested end to end: **cancellation** and the
**bonus order** (К series, several employees, typed amounts, no postings), taken forward from H7 (decision 3 in section 9).

## 1. Rule of thumb (D-223) for each flow of H2

| Flow | Side of the rule | Why |
|---|---|---|
| Draft, edit, delete a draft order | document form, not a process (refinement 1) | one form, no routing, no waiting |
| Execute and approve, mode `one person` | document form with an approve event | one person, one action; the approve event posts to registers (D-225) |
| Execute, then approve by another person, mode `by process roles` | **business process** (a human decision by a second person, waiting) | the approval route stage of the module (section 5.4); NOT built in the first H2 tasks, listed as task B7 |
| Allocate the number at approval | function | no human inside; under the counter's row lock |
| Print, mark closed | document form | one action each, no routing |
| Cancel by a cancelling order | document form (the cancelling order) with an approve event | the approve event of the cancelling order reverses the postings of the old one |
| Return-or-gap of the cancelled number | function | `NumberSequences.cancel_number/4`, no human inside |
| Read the order register | function (a read) | no decision |

The first HR business PROCESS with several steps is hiring (H3, [h3-hiring.md](h3-hiring.md), planned, T-4379); its step 3 is
an order of the kind `hiring` made with this engine.

## 2. Practice, sources, CORE and TENANT CUSTOMIZATION (D-251, D-252)

**Practice followed:** registration of organisational documents: every order gets a unique registration number in a register
kept per series at the moment it takes effect; a document that took effect is not altered but cancelled or amended by another
document of the same rank, citing it; the register keeps both.

| # | Source | What it gives | Mark |
|---|---|---|---|
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (acts of the employer: orders on hiring, dismissal, leave) | that hiring, dismissal and leave are made by the employer's act (order) | **UNVERIFIED**: no article text read (adilet.zan.kz returned only its header on 7 Dec 2026, [first-slice.md](first-slice.md)) |
| S9 | ISO 15489-1:2016 Records management, clause 9 (records processes: capture, registration with a unique identifier) | registration with a unique number at capture; records are not altered after capture | **UNVERIFIED**: clause text not opened in this task |
| S8 | ISO 9001:2015 clause 7.5.3 control of documented information (identification, change control, retention) | change control: a new version or a cancelling document, history kept | **UNVERIFIED**: clause text not opened |
| S3 | The owner's example orders (outside the repositories, read in place 10 Dec 2026) | the printed number form "№ NN-Л/С"; the series letters after the number; a two-digit number | verified from the examples (Л/С); **UNVERIFIED** where the К and П letters stand on the print (the examples read show a bare number) |

| CORE (as in the books) | TENANT CUSTOMIZATION |
|---|---|
| every order of effect has a unique number in its series, given when it takes effect (approval) | the series letters (the `suffix` of the series, P-3), the padding (2 by default) |
| a series restarts each year or never, per series | which series restarts (П and К yearly, Л/С never are the shipped defaults, D-262 item 4); upgrade-safe: definitions are insert-only on main (`lib/letflow/number_sequences/definition.ex`) |
| a number is never issued twice; a cancelled number is returned only when it is the last, else a logged gap (D-267 В2) | the last used number of a series (the officer sets it, P-3, with an audit line); never below a number already issued |
| an order of effect is not edited; it is cancelled by a cancelling order that cites it | the print template of each order kind (tenant copy of the country default, [entities.md](entities.md) 1.12) |
| every state move is in the history (who, when) | the approval mode of the module: `one person` (default) or `by process roles` (B7) |

**No deviation that needs the core is flagged by H2.** The engine reuses the number sequences (with P-3), the versioned record
history (as H1 does for the card), the print-template mechanism and the per-module approval route. One fit question is written
in section 4.2 (why the number lives on a register row, not on the order record).

## 3. Access

| Actor | Permission | May |
|---|---|---|
| Chief HR Officer | `HrAccess` (H1: users in the module's officer list) | everything of H2: create, edit, delete a draft; execute and approve (mode `one person`); print; close; cancel by a cancelling order; read the register; set the last used number of an HR series |
| Tenant administrator not in the list | none of HR | nothing of H2: the HR routes answer 403 on lists and 404 on an order id, the same 404 as an unknown id (INV-5) |
| Director (HR read-only) | not in H2 | the "waiting for signature" view is H7 (processes.md 2.7) |

**The counter edit of an HR series.** P-3's route for the counter edit is guarded by the permission T-4374 gives it (its
branch changes `lib/letflow/api/authorization.ex`; read it when B1 starts). H2 does NOT add a second route: the HR screen of
section 6 calls the P-3 route, and the Chief HR Officer holds that route's permission only if P-3 grants it to `HrAccess`
holders. **Need from P-3, to check at B1 (UNVERIFIED on this page):** the Chief HR Officer, who may not be a tenant
administrator (H1 section 2), can set the Л/С counter. If P-3 grants the edit to administrators only, B1 adds an HR route
`PUT /api/v1/modules/hr/series/:key/counter` that calls `NumberSequences.set_counter/5` for the three HR series keys only.

## 4. Data

### 4.1 Types the module adds (in the `hr` pack of H1)

| Type (planned name) | One row is | Fields | Writer |
|---|---|---|---|
| `hr_order` | one order of any kind | `kind` (closed list, 4.3), `series` (`ls`, `k`, `p`: fixed by the kind), `state` (5.1), `order_date`, `place` (text), `title` (text), `legal_basis` (text), `basis` (free text, A-24), `body` (map of the kind's own fields), `employees` (list of H1 employee card ids, one or several by kind), `cancels_order_id` (only for kind `cancellation`), `cancelled_by_order_id` (set when cancelled), `register_row_id` (set at approval) | the HR order routes only; managed and hidden from the generic read routes like the H1 types (h1-module-shell.md 3.3) |
| `hr_order_reg_ls`, `hr_order_reg_k`, `hr_order_reg_p` | one REGISTER line of one series: the number of one approved order | `order_id`, `kind`, `order_date`, `employee_short_names` (text, "Surname I.O." as generated by H1, never an IIN), `approved_by`, `approved_at` | written only inside the approve transaction of the order (D-225: a register, not a ledger) |
| (from H1) `hr_employee_card`, `hr_company_signer` | see h1-module-shell.md 4.1 | | |

### 4.2 Why the number lives on a register row

On main a number sequence is bound to exactly ONE entity type (`lib/letflow/number_sequences/definition.ex`, unique index
on `entity_type`), and the records pipeline numbers a record of a bound type **when the record is created**
(`lib/letflow/entities/records.ex`, `maybe_allocate_number/2`, step `:allocate_number`). The owner wants the number **at approval** (A-26,
controls.md section 3) and three series across many kinds (Л/С serves both hiring and dismissal). So:
- the order (`hr_order`) is an UNBOUND type: a draft has no number;
- each series is one bound register type (`hr_order_reg_<series>`), each with its own definition: `hr.order.ls` (period
  `none`, suffix `Л/С`), `hr.order.k` (period `year`, suffix `К`), `hr.order.p` (period `year`, suffix `П`), padding 2;
- approving the order CREATES its register row in the same transaction: the number is allocated by the existing records step,
  the register line and the number appear together, and a failed approval rolls both back (no gap from a failed approve);
- the number of a YEAR series is taken from the sequence of the year of the order's OWN date (the owner, 2 Jan 2027: the year
  of the number and the year of the order never differ, even when the order of December is approved in January);
- cancelling calls `NumberSequences.cancel_number("hr_order_reg_<series>", register_row_id, actor_id, prefix)`
  (`lib/letflow/number_sequences.ex`), which returns the number if it is the last of its (series, period) or logs a gap,
  and refuses a second cancel (`:already_cancelled`). Its log is read by `list_gap_log/2` ().
The three definitions are created by the module install (one write each, `create_definition/2`) with the defaults above.
**Prefix:** the definition needs a prefix (1 to 8 letters or digits); B1 uses `HR`. The SYSTEM label of a number is then
`HR-2026-03-К` (year series) or `HR-21-Л/С` (period none) by `format/3` with P-3's suffix (branch `team/T-4374`); that label is
what the register screen shows. The PRINTED number is "№ NN-<letters>" as in the examples (S3): the print template prints the
plain number (`allocation.number`, padded) and the series letters, not the system label.

### 4.3 Order kinds (the closed list grows with the slices)

| Kind | Series | Employees | Kind fields (`body`) | Postings at approve / reversal at cancel | Slice |
|---|---|---|---|---|---|
| `cancellation` | the series of the cancelled order (decision 2) | those of the cancelled order (read-only) | `cancels_order_id`, `reason` (text, required) | marks the cancelled order `cancelled`, calls the cancelled kind's reversal, then `cancel_number/4` | **H2** |
| `bonus` | К | several (1 to 200, decision 6) | lines of employee and amount (tenge, gross, > 0, two decimals), `reason` | none (the order register is its only record, entities.md 1.5) | **H2** (from H7) |
| `hiring` | Л/С | one | entities.md 1.5 | assignment row opens; card status `working` / reversed | H3 |
| `dismissal` | Л/С | one | entities.md 1.5 | assignment row closes; status `dismissed` / reversed | H4 |
| `leave` | К | one | entities.md 1.5 | balance movement "taken"; timesheet days / reversed | H5, H6 |
| `business_trip` | П | one | entities.md 1.5 | timesheet days / reversed | H6 |
| `weekend_work`, `overtime` | К | one | entities.md 1.5 | timesheet hours / reversed | H6 |

A kind is a row of a code-side registry of the `hr` module (kind, series, employee count rule, the validation of `body`, the
`post/3` and `reverse/3` functions, the print template id). H2 builds the registry and the first two rows; each later slice adds
its row and its two functions. A kind's `post/3` runs inside the approve transaction; a refusal there refuses the approval and
writes nothing (no number used).

### 4.4 Validation of an order (refusals write nothing)

| Rule | When | Refusal (planned atom) |
|---|---|---|
| kind is in the closed list | create | `unknown_order_kind` |
| employee count fits the kind (one, or 1 to 200); every id is a card of this tenant with status not `candidate` (bonus), as the kind says | create, edit, approve | `employees_invalid` |
| `order_date` present; for a year series its year equals the year of the approval instant in the tenant zone, or its month is December of the year before it AND the approval instant is in January of the tenant zone (decision 4, as amended by the owner on 2 Jan 2027: an order dated in December may be approved in January) | approve | `order_date_outside_period` |
| `basis` non-blank, at most 500 bytes; `title`, `legal_basis`, `place` at most 500 bytes each (byte bound first) | create, edit | `field_invalid` |
| edit or delete only in state `draft` | edit, delete | `order_not_draft` |
| approve only from `draft` (mode `one person`) | approve | `order_not_draft` |
| print only from `approved` or `printed` (reprint keeps `printed`) | print | `order_not_approved` |
| close only from `printed` | close | `order_not_printed` |
| a cancelling order cites an order of this tenant in state `approved`, `printed` or `closed`, not itself a `cancellation`, not already cancelled and not cited by another open draft cancellation | create and approve of a `cancellation` | `order_not_cancellable` |
| mode `by process roles` stored for `hr` while B7 is not built | approve | `approval_mode_not_supported` |

## 5. States and moves

### 5.1 States (controls.md section 3, mapped)

| State | Entered by | What is written |
|---|---|---|
| `draft` | create | the order record; no number; history "created by X at T" |
| `executed` | mode `by process roles` only (B7) | history fact 1 |
| `approved` | "Execute and approve" (mode `one person`) or the approval of the route stage (B7) | history facts 1 and 2 (`one person`: the same user, the same instant); the register row of the series and its number; the kind's postings |
| `printed` | print of the FILLED form (the empty form changes nothing) | history "printed by X at T"; the number is fixed |
| `closed` | the officer marks it after the paper signature | history "closed by X at T" |
| `cancelled` | approval of a cancelling order that cites it | history "cancelled by order <label> at T"; reversal of postings; one line of the gap log (returned or gap) |

Moves: draft -> approved (one action) or draft -> executed -> approved (B7); approved -> printed; printed -> closed;
approved, printed or closed -> cancelled (only through a cancelling order). A draft can be deleted (it has no number); a
deleted draft is kept in the history of the record (the versioned record's delete event), not shown in the register.

### 5.2 Execute and approve (mode `one person`)

One request, one transaction: lock the order; check the rules of 4.4; create the register row of the series (the records
pipeline allocates the number under the counter lock, decision 0061 lock order as `number_sequences.ex` describes); set
`register_row_id`, state `approved`; write the history facts "executed by X at T" and "approved by X at T" (two separate
entries, so a later switch to `by process roles` does not rewrite history, controls.md section 3); run the kind's `post/3`.
Any refusal rolls back all of it: no number is used by a failed approval.

### 5.3 Cancel by a cancelling order

1. The officer opens an approved, printed or closed order and presses "Cancel by order". A draft of kind `cancellation` is
   created, citing it, with the same series and employees; the officer types the reason and the basis.
2. "Execute and approve" on the cancelling order, in ONE transaction: approve the cancelling order as in 5.2 (it gets the next
   number of the series); set the cited order `cancelled` and `cancelled_by_order_id`; call the cited kind's `reverse/3`; call
   `NumberSequences.cancel_number/4` for the cited order's register row.
3. **Return or gap, and the consequence of decision 2.** Because the cancelling order is numbered in the SAME series just
   before, the cited order's number is never the last one of the series at that instant, so `cancel_number/4` logs it as a
   GAP. This is the intended reading: the number of an order that took effect and was then cancelled stays used and visible in
   the register (processes.md 2.6, A-23), and the gap log line records it. The "return if last" branch of D-267 В2 stays the
   platform rule (BP-PLATFORM-32) and applies to any order cancelled WITHOUT a cancelling order; H2 has no such path. **For the
   PM (decision 2):** if the owner wants the number of a cancelled last order to come back, the cancelling order must be
   numbered in a different series; that is a one-line change of the `cancellation` row of the kind registry.
4. A cancelling order cannot itself be cancelled (refusal `order_not_cancellable`): to undo it the officer issues a new order
   of the original kind. UAT assumption, to be confirmed by the process owner.

### 5.4 Mode `by process roles` (B7, after the first H2 tasks)

The module's approval mode is the existing per-module approval route (`lib/letflow/approval/routes.ex` `put_route/4`; the
`hr` row exists once the module is installed, h1-module-shell.md section 5). No stored route for `hr` = mode `one person`.
A stored route = `by process roles`: "Execute" moves the order to `executed` and starts an approval instance whose stage
follows the route; the approve outcome runs 5.2 from "create the register row" on. On main the run time walks the stages
in order (`lib/letflow/approval/stage.ex` `route_for/3`, several stages since slice 2B, T-5064) and honours the
stage's `one_action` option: the starter may approve when `one_action` is on, and a second fact is logged
(`lib/letflow/approval/stage.ex`, `one_action_fact!/5` at ). This corrects audit section 1.6 (written before that code merged): the
one-action stage is on main. Until B7 merges, a stored route makes approval refuse with `approval_mode_not_supported`.

## 6. Screens, routes and the nav (planned; none of these labels exists in `web/src` today)

| Screen (planned path) | Nav label | Guard | Uses (planned routes) |
|---|---|---|---|
| `hr/orders` (the order register: series tabs Л/С, К, П; columns number, date, kind, employees, state; filter by state and by year) | "Orders" | `HrAccess` | `GET /api/v1/modules/hr/orders?series=&state=&year=` |
| `hr/orders/new?kind=` (draft form of a kind) | - (button "New order" on the register) | `HrAccess` | `POST /api/v1/modules/hr/orders` |
| `hr/orders/:id` (order: fields, state, history tab; buttons by state: Save, Delete draft, Execute and approve, Print, Print empty, Mark closed, Cancel by order) | - | `HrAccess` | `GET`, `PATCH`, `DELETE /api/v1/modules/hr/orders/:id`; `POST .../:id/approve`, `.../:id/print`, `.../:id/close`, `.../:id/cancel` (creates the cancelling draft); `GET .../:id/history`; `GET /api/v1/modules/hr/orders/print-empty?kind=` |
| `hr/series` (the three HR series: last used number, next number, "Set last used number" with a reason; the gap log of the HR series) | "Order numbering" | `HrAccess` | P-3's counter route (section 3), `GET /api/v1/number-sequences` filtered to the `hr.order.*` keys, the gap log read of BP-PLATFORM-32 |

Answers: no `HrAccess` -> 403 on a list, 404 on an order id (INV-5). The register never carries an IIN or a document number.
Detail and new routes go into `docs/design-system/navigation-exceptions.md` in the web task. Printing uses the print-template
mechanism: the tenant's active copy of the kind's template (`lib/letflow/documents/official_form_templates.ex`
`active_for_print/3`), copied from the KZ default ( `copy_default/5`); the order fields and the Company signer valid on
the order date (H1 `signer_on/3`) are added to the field picker (`lib/letflow/documents/form_template/fields.ex` `catalog/1`).
The KZ pack already lists the HR forms, among them `hr_order_bonus` and `hr_order_cancel` (its print_forms array);
H2 uses these two (Russian, our own templates, A-25: the officer's approval of our templates is a later step, UNVERIFIED).

## 7. Process rows (BP ids; the JSON entries come with the `hr` area)

The process map has no `hr` area yet (`scripts/uat/bp_inventory.py` has none; a map task may not edit `scripts/`), so, as the H3
design does, the rows are kept on this page and move into `docs/bp/hr.json` with H1's build task B1 (h1-module-shell.md section
7). Ids follow the convention of the H3 page (slice Hn uses BP-HR-n1 to BP-HR-n9); `git grep -n "BP-HR-2" origin/main -- docs
test` returned nothing on 10 Dec 2026. All rows are `planned`.

| Id | Title | Actor (permission) | Entry | Tasks: screen, route, function | Result |
|---|---|---|---|---|---|
| BP-HR-21 | Make, approve and print a personnel order | Chief HR Officer (`HrAccess`) | register "New order" | draft form (`POST /orders`, kind registry validation); edit (`PATCH /orders/:id`); "Execute and approve" (`POST /orders/:id/approve`: register row create, number allocation `NumberSequences.allocate/6` through the records step, kind `post/3`, two history facts); print filled (`POST /orders/:id/print`, `active_for_print/3`, `signer_on/3`); mark closed (`POST /orders/:id/close`) | order `closed` with its number; register line |
| BP-HR-22 | Cancel an order by a cancelling order | Chief HR Officer (`HrAccess`) | order screen "Cancel by order" | cancelling draft (`POST /orders/:id/cancel`); approve it (`POST /orders/:cid/approve`: cited order `cancelled`, kind `reverse/3`, `NumberSequences.cancel_number/4`) | old order `cancelled`, number stays as a logged gap; cancelling order numbered |
| BP-HR-23 | Read the order register | Chief HR Officer (`HrAccess`) | nav "Orders" | `GET /orders` by series, state, year; open an order; read its history (`GET /orders/:id/history`) | the list; no IIN |
| BP-HR-24 | Set the last used number of an HR series | Chief HR Officer (`HrAccess`, see section 3) | nav "Order numbering" | `current_counters/2`; `set_counter/5` with a reason (P-3) and its audit line; read the gap log (`list_gap_log/2`) | the next Л/С number is the set value plus one |
| BP-HR-25 | Issue a bonus order for several employees | Chief HR Officer (`HrAccess`) | "New order", kind bonus | BP-HR-21 with kind `bonus`: lines of employee and amount; no postings | bonus order in the К register |
| BP-HR-26 | Approve an order by process roles | executor and approver (`HrAccess`) | order "Execute" with a stored `hr` route | approval stage (`stage.ex` `route_for/3`, `decide/5`), then 5.2 | B7, after the first tasks |
| (refusal) | A user without the HR permission opens an order | tenant administrator not in the list | address `hr/orders/<id>` | 404 as for an unknown id; nothing changed | part of the browser group below |

## 8. Browser scenario outlines (D-275; one file per screen, written by the web build task that adds the screen)

Format: [../uat-browser-scenario-format.md](../uat-browser-scenario-format.md) (`"mode": "browser"`, `"language": "ru"`,
viewport 1440x900), played by the generic driver; the first nightly verdict of each file goes to the PM. The files are written
in the web tasks because the format checks every label against the catalog and the labels do not exist yet. Tenant: `sss-co`,
once H1 is ready (D-265). Data: invented employees created by the API steps of the file. **Numbers are never hard-coded:**
every step reads the register's last number of the series at the start of the run and expects the next one; on a shared tenant
the walk compares only the orders it made.

| Planned file | Actor | Steps (business words) | Expected | Cleanup |
|---|---|---|---|---|
| `test/uat/browser/BP-HR-21-orders-ui.json` | Chief HR Officer | read the К register's last number; "New order", kind bonus; add Employee A and Employee B with amounts; save; "Execute and approve"; print; mark closed; open the history | the order shows the next К number; state approved, then printed, then closed; the history shows "executed by" and "approved by" with the same user and time; the register shows the line with short names, no IIN; a draft with no basis is refused with a readable sentence under the field | the order is cancelled by a cancelling order (BP-HR-22 path); the walk says the К numbers it used stay used |
| `test/uat/browser/BP-HR-22-cancel-order-ui.json` | Chief HR Officer | API step makes and approves a bonus order; open it; "Cancel by order"; type the reason; "Execute and approve"; open the old order; open "Order numbering", gap log | old order `cancelled`, with a link to the cancelling order; the cancelling order is numbered next in К; the gap log shows the old number as a gap; "Cancel by order" on the cancelling order is not offered; editing the cancelled order is not offered | none beyond the run's own orders (cancelled orders stay, by design) |
| `test/uat/browser/BP-HR-24-order-numbering-ui.json` | Chief HR Officer | open "Order numbering"; read the Л/С last used number N; set it to N (same value) with a reason; try to set N - 1 when a number N was issued | the audit line of the set appears; the lower value is refused with a readable sentence; nothing changed | the counter stays N (the step writes the same value) |
| (refusal step, in BP-HR-21) | tenant administrator not in the officer list | open `hr/orders` by address | the not-found page; nothing changed | none |

## 9. Decisions taken here (for the PM, D-276: no question to the owner)

1. **The number lives on a register row of the series**, created at approval (4.2). Reason: one sequence per entity type and
   numbering at create on main; this gives numbering at approval with no core change.
2. **A cancelling order is numbered in the series of the order it cancels**; consequence: the cancelled number is logged as a
   gap, never returned (5.3 step 3). UAT assumption, to be confirmed by the process owner; one-line change if not.
3. **The bonus order kind moves from H7 into H2** as the engine's first kind (no postings, several employees): the engine and
   its screens need a real kind to be tested end to end. H7 keeps the card's "Documents" tab, the director's view and "my open
   processes".
4. **A year-series order is approved in the year of its order date** (refusal `order_date_outside_period`), so the year of
   the number and the year of the order never differ. The owner amended the rule of the year on 2 Jan 2027 (T-5689): the
   order date may also be in DECEMBER of the year before the approval, and such an order is numbered in the sequence of the
   year of its OWN date, not of the approval. The exception is open in JANUARY only: the order of December is approved on
   the last day of January and refused on the first of February. An order older than December of the year before the
   approval is still refused.
5. **A closed order can be cancelled** (controls.md section 3 lists approved and printed): a signed paper order is the usual
   case for a cancelling order. UAT assumption, to be confirmed by the process owner.
6. **A bonus order has 1 to 200 employees**: an input bound of this design, not a legal rule. UAT assumption.
7. A cancelling order cannot be cancelled (5.3 step 4). UAT assumption.
8. Mode `by process roles` is task B7, after the first tasks; until then a stored `hr` route refuses approval (5.4).
9. Series defaults: Л/С period `none`, К and П period `year`, padding 2, prefix `HR` (system label only). Whether П and К are
   two yearly series or one running count stays UNVERIFIED (entities.md 1.5, В2): the series are tenant data, so the answer is
   a setting, not a rebuild.

## 10. Build tasks of the slice (order, files, size; each under about 500 lines and 15 files)

Every backend task adds a tenant data path: it goes through the security review and moves the route-count and scope pins
(`length(snapshot) ==`). Every web task carries its browser scenario file and the screenshot matrix.

| # | Task (planned title) | Files (planned) | Needs | Size |
|---|---|---|---|---|
| B1 | feat(hr): the order types, the three HR series and the kind registry | `priv/modules/hr/entity_definitions/hr_order.json`, `hr_order_reg_{ls,k,p}.json`, `priv/modules/hr/pack.json` (version bump), `lib/letflow/modules/hr/order_kinds.ex` (registry with `cancellation` and `bonus`), the install hook creating the three definitions with suffix (P-3), tests; pins: `previous_pack_test.exs`, module version | H1 B1 and B2 merged; **P-3 merged** (T-4374, suffix and `set_counter/5`) | ~400 lines, ~10 files |
| B2 | feat(hr): draft orders: create, edit, delete, read, list (register) | `lib/letflow/modules/hr/orders.ex`, the hr router (order routes), tests incl. INV-5 404 and the cross-tenant negative test | B1 | ~450 lines, ~5 files |
| B3 | feat(hr): execute and approve (mode one person): number at approval, two history facts, kind `post/3` | `orders.ex` (`approve/3`), router, tests (number at approval, rollback on a refused post uses no number, two facts, year rule) | B2 | ~350 lines, ~4 files |
| B4 | feat(hr): cancel by a cancelling order: reversal and gap log | `orders.ex` (`cancel/3`), router, tests (gap line, second cancel refused, cancelling order not cancellable) | B3 | ~300 lines, ~4 files |
| B5 | feat(hr): print of an order (filled and empty), print and close states; KZ default templates `hr_order_bonus`, `hr_order_cancel` (already listed in the pack, so B5 only wires them) | the KZ country pack (priv/country_pack/KZ/pack.json), `priv/print_forms/` (two templates and titles), `lib/letflow/documents/form_template/fields.ex` (HR order fields), router, tests | B3; H1 B5 (`signer_on/3`) | size: 450 lines in about 8 files |
| W1 | feat(hr): order register and order screens + browser scenarios BP-HR-21, BP-HR-22 | `web/src/modules/hr/` (register page, order page, hooks, messages en/ru/kk), navigation-exceptions, nav pins, the two browser files, shots | B4, H1 W1 | ~500 lines, ~12 files (split register from order page if it grows) |
| W2 | feat(hr): "Order numbering" screen + browser scenario BP-HR-24 | page, hook, messages, browser file, shots | B1, W1 (and the HR route of section 3 if P-3 does not grant the edit to `HrAccess`) | ~300 lines, ~6 files |
| B7 | feat(hr): approval mode by process roles through the module's approval route | `orders.ex`, an approval process definition of the hr pack, tests | B3; one stage only until slice 2B | ~400 lines, ~6 files |

B1 to B4 are strictly in order (one module file, one router). B5 can run after B3 in parallel with B4 only if given `after` on
B4 (same router). The kind registry is the extension point H3 to H6 use: each adds its kind row, its `post/3` and `reverse/3`,
and its print template, and needs B3 and B4 merged.

## 11. Postponed (owner, D-277, 10 Dec 2026), not part of H2

Masking of personal fields, encryption at rest, a reveal action, a read log of personal fields, the P-2 slice and field-level
restriction. Nobody builds them unless the owner asks.

## The employee picker of the order forms (QA report SR-15)

The employee of an order line is not a typed card id. `web/src/modules/hr/HrEmployeePicker.tsx` searches the employee cards of the company through the existing list (`GET /api/v1/modules/hr/employees`, the same HR permission and tenant scope as the list page): 12 digits are an IIN (exact), any other text is tried as a personnel number (exact, `code`) and as the START of a surname (`surname_prefix`, the filter the list route reads for the picker; the list page keeps its exact `surname`). Each match is shown as "surname name, personnel number, position"; the IIN is never shown. The line keeps the card id, "Replace" clears it, and a card id from the URL prefill is read once and shown the same way. Keyboard: arrow keys and Enter. A refused search (403) and an empty result have their own sentences in kk, ru and en.
