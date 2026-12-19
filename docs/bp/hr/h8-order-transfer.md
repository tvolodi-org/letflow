# HR slice H8: the transfer order (between units or positions) as an entity (design)

Task T-4589, written 15 Dec 2026 by the business analyst; **re-read and corrected on 18 Dec 2026** against the product
trunk `6529b731d` ("module independence, follow-up 1 of 4": the routes of the modules live in the module's own
`access.json`), after the gate of attempt 1 found two things this page had missed and the trunk had moved under
it. **Design only: docs, no code, no tenant, no module installed, nothing run on QA.** Every `file:line` below was
opened on `6529b731d`.

**The scope, corrected by the owner on 15 Dec 2026 (through the PM).** This slice is the **ENTITY** slice: the
transfer order as plain data — the list and the card on the ONE ListDetail of the orders (the form in the panel),
create, edit, delete a draft, cancel by a cancelling order, the print buttons and the KZ default print template.
**No** effects on other records, **no** approval route, **no** process steps: the EFFECTS of a transfer (the
assignment register closing one row and opening the next) are a separate WORKFLOW slice (p3) and are **not** in
the build tasks of this page (section 6 lists what the workflow slice must decide). **No flag and no permission
change** (D-277): the existing `:HrAccess` guards everything.

**The name of the slice.** The task and the owner's plan call this slice H8 (the transfer order). `first-slice.md`
uses H8 for another slice (the employee's own-data view, a later slice of the same plan). This page is the transfer
order; the own-data view keeps its row in `first-slice.md` and is untouched here. The BP ids of this page are
BP-HR-81 to BP-HR-83 (the convention of the H2, H3 and H7 pages: slice Hn uses BP-HR-n1 to BP-HR-n9).

**Where the transfer sits in the specification.** `processes.md` 2.9 lists "transfer between units or positions"
among the later processes, and `entities.md` 1.3 says: "A later transfer will close one row and open another (later
process)". This page designs the DOCUMENT of that transfer; the workflow that moves the employee is the p3 slice.

**The owner's example documents were not opened for this page.** They live in a folder outside every repository, and
that folder is not on this host (the only office documents on the machine are the Ministry of Finance application
templates in `~/Documents/KZ-MinFin-DocTemplates`, which are not the owner's HR orders). **Even with the folder at
hand the examples could not decide the series of this order: there is no transfer order among them.** `entities.md`
1.5 is "mined from the 15 example documents" and lists the kinds the examples carry (hiring, dismissal, leave, trip,
weekend work, overtime, bonus); the transfer is not one of them, and `processes.md` 2.9 lists the transfer as a later
process. The series is therefore decided from the module's own series table (decision D1), and the decision is
marked as an assumption for the process owner.

## 0. What H8 delivers, in one paragraph

The Chief HR Officer writes a **transfer order** in the order register of the company: the employee, the new unit,
the new position and the date the move begins, with the ground (the engine's `basis`). The order is a draft until
"Execute and approve" gives it the next number of its series (**К**, decision D1), writes its line in the К register
and freezes it; it prints (filled or empty) from the KZ default template `hr_order_transfer`; and it is never
edited afterwards — a mistaken transfer is cancelled by a cancelling order (the engine's path, unchanged). The order
**changes nothing else**: the employee's org record, the assignment register and the card are not touched by this
slice (the effects are the workflow slice p3). The order will appear on the card of its employee in the Documents
tab like every order that names the employee (BP-HR-71, **implemented** on the trunk: the tab of the card is at
`web/src/modules/hr/HrEmployeeCardPage.tsx`, and its list is the route `GET /employees/:id/documents`
(`lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/employees/:id/documents`, the read `lib/letflow/modules/hr/orders.ex`), which lists every order
where the card is the employee or a line — so a transfer shows there without a line of new code).

## 1. Rule of thumb (D-223) for each flow of H8

| Flow | Side of the rule | Why |
|---|---|---|
| Write a draft of a transfer order, edit it, delete it | document form, not a process (refinement 1) | one form, no routing, no waiting |
| Execute and approve (mode `one person`) | document form with an approve event | one person, one action; the approve event writes the register row and the number (the engine's own behaviour, H2 5.2) |
| Print the filled order, print the empty form | document form | one action each, no routing |
| Cancel by a cancelling order | document form with an approve event | the approve event of the cancelling order marks the transfer order `cancelled`; the transfer posted nothing, so nothing is reversed (D4) |
| The move of the employee (the assignment rows) | **out of this slice** | a business process of the workflow slice p3: a human decision with effects on other records |

So the transfer order of this slice is a **document form**; the business process (the move of the employee, with its
effects and its checks against the current assignment) is the p3 slice.

## 2. What the platform already has for this (paths, two modules compared, Reused / Deviates because)

### 2.1 The paths that exist on the trunk (read on 18 Dec 2026, `6529b731d`)

| Need | Where it lives now | Reused or new |
|---|---|---|
| The order as a record, its states, its series, its register rows | the order engine `lib/letflow/modules/hr/orders.ex` — create , update , delete , approve , print , close , cancel , the cancellation ; the type `hr_order` (`priv/modules/hr/entity_definitions/hr_order.json` — `kind` , `basis` , `body` , `employees` ) | **REUSED** as they are: the transfer order is an `hr_order` of a new kind |
| The closed list of the kinds, the series of a kind, the print form of a kind | `lib/letflow/modules/hr/order_kinds.ex` (the map of the kinds; eight kinds today), `lib/letflow/modules/hr/order_kinds.ex` (`printable_kinds/0`), `lib/letflow/modules/hr/order_kinds.ex` (`print_form/2`), `lib/letflow/modules/hr/order_kinds.ex` (`series/2`) | **REUSED** with one new row (`transfer`) |
| What a kind does at its approval, and what a cancellation reverses | `lib/letflow/modules/hr/order_kinds.ex` (`post/3`), `lib/letflow/modules/hr/order_kinds.ex` (the refusal `kind_not_postable`), `lib/letflow/modules/hr/order_kinds.ex` (`reverse/3`), `lib/letflow/modules/hr/order_kinds.ex` (the refusal `order_not_cancellable`) | **REUSED** with two new clauses (`post` and `reverse` of the kind `transfer`) |
| The data checks of a kind | `lib/letflow/modules/hr/orders.ex` (`validate/2`), `lib/letflow/modules/hr/orders.ex` (the basis), `lib/letflow/modules/hr/orders.ex` (the order date), `lib/letflow/modules/hr/orders.ex` (the employees), `lib/letflow/modules/hr/orders.ex` (`card_ok?/3`), `lib/letflow/modules/hr/orders.ex` (the body of `bonus`), `lib/letflow/modules/hr/orders.ex` (the body of `cancellation`), `lib/letflow/modules/hr/orders.ex` (the refusal `field_invalid`) | **REUSED** with one new clause (the body of `transfer`) and one new clause of `card_ok?/3` (the status `working`) |
| The routes of the orders | `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders` (the list), `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders` (the create), `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders/print-empty` (the empty form), `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders/print-register` (the register), `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/orders/:id` (one order), `lib/letflow/modules/hr/router.ex::PATCH /api/v1/modules/hr/orders/:id` (the edit), `lib/letflow/modules/hr/router.ex::DELETE /api/v1/modules/hr/orders/:id` (the delete), `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders/:id/approve` (the approval), `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders/:id/cancel` (the cancel), `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders/:id/print` (the print), `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders/:id/close` (the close); the module is mounted at `/api/v1/modules/hr` (`lib/letflow/modules/hr/router.ex`) | **REUSED** as they are: no new route |
| The routes and the permissions of the module | `priv/modules/hr/access.json` (the `HrAccess` and `HrOrdersSignRead` permissions of the module, the route policies of every route above) | **REUSED** as they are: no new route, no new permission (D-277) |
| The refusal codes of the HR module | `lib/letflow/modules/hr/router.ex` (the not-found list, with `unit_not_found` and `position_not_found` already in it) — but the **order** routes answer through their own mapping `order_error/2` (`lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/registers/assignments`), which knows `:not_found` alone and answers **500** for any other reason (`lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/registers/assignments`) | **REUSED**, plus the codes of the org module that the order mapping must learn (section 3.3) |
| The printed form of an order (the data the layout names) | `lib/letflow/modules/hr/order_print.ex` (the empty form), `lib/letflow/modules/hr/order_print.ex` (the filled form; the data map `lib/letflow/modules/hr/order_print.ex`), `lib/letflow/modules/hr/order_print.ex` (the company of the order), `lib/letflow/modules/hr/order_print.ex` (the signer), `lib/letflow/modules/hr/order_print.ex` (the lines of a bonus order) | **REUSED** with one new kind clause (the unit, the position, the date) |
| The print templates of the country | `priv/print_forms/hr_order_bonus.json` and `hr_order_cancel.json` (the layouts), `priv/print_forms/messages.json` (the wording), the list of the forms of the country `priv/country_pack/KZ/pack.json` (the key `print_forms`); the tenant's own copy: `lib/letflow/documents/official_form_templates.ex` (`copy_default/5`), `lib/letflow/documents/official_form_templates.ex` (`active_for_print/3`) | **REUSED** with one new layout, its wording and its entry in the KZ list |
| The list of the forms in the web (the Official forms screen of the tenant administrator) | `web/src/modules/hr/hrPrintForms.ts` (the forms of the HR module, with the code and the name of each); the screen derives its list from it (`web/src/pages/admin/official-forms/officialFormsModel.ts`) and its texts too (`web/src/pages/admin/official-forms/officialFormsMessages.ts`) | **REUSED** with one new row (the form of the transfer) |
| The units and the positions of the company | the org records (`priv/modules/org/entity_definitions/org_unit.json`, `org_position.json`); the web already reads them for the card form (`web/src/hooks/useHrOrgOptions.ts`) | **REUSED** as they are |
| The move of an employee to another unit and position | the **org module**: `POST /api/v1/modules/org/employees/:id/transfer` (`lib/letflow/modules/org/router.ex::POST /api/v1/modules/org/employees/:id/transfer`) → `Letflow.Modules.Org.People.transfer_employee/5` (`lib/letflow/modules/org/people.ex`): ONE record version, at once, with no document, no number, no print, no cancel | **NOT reused for the write** — see 2.2 |
| The permission of the slice | `:HrAccess` (`priv/modules/hr/access.json`), granted to a ROLE through the tenant overlay (`lib/letflow/api/tenant_grants.ex`; the grant key of the module is `role_grants`); the same settings map holds the module's `unlinked_kinds` setting (`lib/letflow/modules/hr/settings.ex`) | **REUSED**: no new permission, no new grant, no flag (D-277) |

### 2.2 The two modules compared: `hr` (the order engine) and `org` (the org structure and its own transfer)

The platform already has a **transfer**: the org module moves an employee to another unit and position in one call
(`lib/letflow/modules/org/people.ex`). It is a **direct write**, not a document. The slice at hand needs a **document**. The two are
compared here, so that nobody builds the same thing twice and nobody moves the employee twice.

| | Module `org`: `POST /employees/:id/transfer` | Module `hr`: the order engine | The transfer order of H8 |
|---|---|---|---|
| What it is | a write of the org employee record | a document with states, a series, a register and a print | a **document of the `hr` module** (a new kind) |
| When the change happens | at once, in the call | at the approval of the order | **at the approval** (the engine's behaviour) |
| What the employee gets | a new unit and position on the record | nothing (the kind's `post/3` writes what the kind writes) | **nothing**: the move is the workflow slice p3 |
| Number, register, print | none | the number at the approval, a register line, the printed form | **all of them** (the engine's own) |
| Can it be undone | the record version is kept; there is no cancelling document | a cancelling order (`lib/letflow/modules/hr/orders.ex`) | **a cancelling order** (the engine's own) |
| Its rules | the unit and the position must exist and be active, the position must be in the unit (`lib/letflow/modules/org/people.ex` `check_unit/3`, `lib/letflow/modules/org/people.ex` `check_position/4` and its refusals `unit_not_found`, `unit_inactive`, `position_not_found`, `position_inactive`, `position_not_in_unit` at `lib/letflow/modules/org/people.ex` and `lib/letflow/modules/hr/orders.ex`); the same unit and position write nothing (`lib/letflow/modules/org/people.ex`) | the checks of the kind (`lib/letflow/modules/hr/orders.ex`) | **the org rules, reused** (D3) |

**Reused:** the order engine (the type, the states, the series, the register, the print, the cancel) and the org
structure (the units, the positions, their rules).
**Deviates, and why:** the transfer ORDER is not the org module's transfer. The org module's transfer is an immediate
write with no document; the order is a document with a number, a print and a cancellation, and it is written by the
Chief HR Officer, while the org module's write is the org module's own right (`OrgEmployeesWrite`). Two reasons for
the split: (1) a company needs the **paper** of the transfer (the signed order on file — `entities.md` 1.3 and the
examples of the other kinds), and the org module's write leaves no paper; (2) a transfer must be **correctable by a
cancelling order** (`processes.md` 2.6, A-23), and a direct write has no such document. The two must not both move the
employee: the workflow slice p3 writes the assignment rows and moves the employee **once**, and it must go through the
org module's rule (the unit, the position, the active flags), not around it.

## 3. The design of the slice

### 3.1 The kind `transfer` in the registry (D1, D2)

| Property | Value | Source |
|---|---|---|
| The kind key | `transfer` | the task text; the naming of the other kinds (`bonus`, `hiring`, `cancellation`) |
| The series | **К** (a yearly series) | D1 |
| The employees | exactly one (`{1, 1}`), as the other one-employee kinds | the kind registry's rule (`lib/letflow/modules/hr/order_kinds.ex`) |
| The print form | `hr_order_transfer` | the rule of a kind (`lib/letflow/modules/hr/order_kinds.ex`); the naming of the other forms |
| The body | `new_unit_id`, `new_position_id` (may be empty), `from_date` | D2 |
| The ground | the engine's common field `basis` (free text, required) | `entities.md` 1.5 (the basis of an order), the engine's check (`lib/letflow/modules/hr/orders.ex`) |
| The posting at the approval | **nothing** (D4) | `lib/letflow/modules/hr/order_kinds.ex` |
| The reversal at a cancellation | **nothing** (D4) | `lib/letflow/modules/hr/order_kinds.ex` |

**D1. The series is К (a yearly series), not the personnel series Л/С.** The module's own series table
(`entities.md` 1.5, "Numbering and registers", the table at `docs/bp/hr/entities.md`) says: К = "other personnel
orders (leave, weekend work, overtime, bonus)", restarted every calendar year; Л/С = "hiring, dismissal", **never**
restarted, the last used number 20 and the next one 21, a counter the officer may edit with an audit line
(`README.md` scope and A-23/V3). The transfer is not hiring and not dismissal, so it belongs to the catch-all of the
other personnel orders, the К series. Two further reasons: (a) the Л/С counter keeps its meaning — the number of the
company's staff documents — if the yearly operational orders stay out of it; (b) a transfer is a yearly event of a
working company, like the leave and the bonus orders, and it reads naturally next to them in the К register. The
series of a kind is **code**, not a tenant setting (`lib/letflow/modules/hr/order_kinds.ex`; the definitions of the three series are
created at the install, `lib/letflow/modules/hr/hr.ex` and `lib/letflow/modules/hr/hr.ex`), so a tenant cannot move the transfer to another series.
**The owner's example orders could not decide this** (the folder is not on this host, and there is no transfer order
among the fifteen examples — see the header). **UAT assumption, to be confirmed by the process owner:** if the owner
wants the transfer in the personnel series, the change is one line — the `series` of the kind's row in the registry
(`lib/letflow/modules/hr/order_kinds.ex`) — and nothing else in this page changes. The register tab of the screen and the print follow the
series.

**D2. The fields.** The employee is the order's own field `employees` (one card id), because the register row of the
series carries the short names of the employees of the order (`lib/letflow/modules/hr/orders.ex`) and the print of the form carries them
(`lib/letflow/modules/hr/order_print.ex`). The fields of the transfer itself are in the body of the order:

| Field | Meaning | Notes |
|---|---|---|
| `new_unit_id` | the unit the employee moves to | the record id of an `org_unit` of this company; the screen offers the active units |
| `new_position_id` | the position the employee moves to | the record id of an `org_position`; **may be empty** (the employee takes no position); when it is given it must be a position **of the new unit** (the org module's own rule) |
| `from_date` | the date the move begins | the date the order takes effect; the officer may back-date it (a transfer is signed after it began) |

The order carries no field of its own for the ground: the **basis** of the engine (free text, required, at most 500
bytes) is the ground of the transfer, and the printed form prints it under "Основание" (`hr_order.basis`). The common
fields of every order (`order_date`, `title`, `place`, `legal_basis`) stay as they are: the printed title of the
transfer is the **template's** title ("ПРИКАЗ о переводе работника"), like the bonus order's title is the template's
(`priv/print_forms/hr_order_bonus.json`, the block `title`), so the `title` field stays free text and is not printed.

### 3.2 The states (the engine's, unchanged)

`draft` (written, fully editable) → `executed` (the engine writes the two facts of the approval one after the other:
`lib/letflow/modules/hr/orders.ex` and `lib/letflow/modules/hr/orders.ex`) → `approved` ("Execute and approve": the К number, the register line, the two history
facts) → `printed` (the prefilled print; the number is fixed) → `closed` (signed on paper). `cancelled`: only through
a cancelling order. A draft can be deleted. These are the engine's states (`lib/letflow/modules/hr/orders.ex`, `h2-order-engine.md` 5.1);
**the transfer adds none**.

### 3.3 The data checks (D3) — data checks only, no workflow

The task's rule for this slice: **the checks are data checks only**. A data check compares the values the officer
typed with the values the company holds; a workflow check would look at the state of other records (an open transfer,
the current assignment). The workflow checks belong to the p3 slice (section 6).

| # | Check | Refusal (the answer of the route) | Source of the rule |
|---|---|---|---|
| C1 | the employee is a card of this company whose status is **working** (not a candidate, not dismissed) | 422 `employees_invalid` (the code the engine already uses, `lib/letflow/modules/hr/orders.ex`, mapped at `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/registers/assignments`) | the statuses of the card (`entities.md` 1.2); the check itself is `card_ok?/3` (`lib/letflow/modules/hr/orders.ex`), which today accepts a card that is not a `candidate` for every kind but `hiring` — the transfer needs the clause that refuses a **dismissed** card as well |
| C2 | the new unit is a unit of this company and is not retired | 404 `unit_not_found` (the code is already in the module's not-found list, `lib/letflow/modules/hr/router.ex`); 422 `unit_inactive` (**new** in the order mapping) | the org module's own refusals (`lib/letflow/modules/org/people.ex`) |
| C3 | the new position (when it is given) is a position of this company, is not retired, and belongs to the new unit | 404 `position_not_found` (already in the not-found list, `lib/letflow/modules/hr/router.ex`); 422 `position_inactive`, 422 `position_not_in_unit` (**both new** in the order mapping) | the org module's own refusals (`lib/letflow/modules/org/people.ex` and `lib/letflow/modules/org/people.ex`) |
| C4 | the date of the move is a date | 422 `field_invalid` (the key inside the body is `from_date`; the answer of the order routes carries the code only, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/registers/assignments`) | the engine's date check (`lib/letflow/modules/hr/orders.ex`) |
| C5 | the transfer **changes** something: the new unit differs from the employee's current unit, or the new position differs from the employee's current position | 422 `transfer_no_change` (**new** in the order mapping) | the org module's rule "the same unit and position write nothing" (`lib/letflow/modules/org/people.ex`), turned into a refusal: a document that changes nothing has no meaning in the register |
| C6 | the ground (`basis`) is not empty and is at most 500 bytes | 422 `field_invalid` | the engine's own check (`lib/letflow/modules/hr/orders.ex`) — it applies to every kind already |

**C1 reads the card**; **C5 reads the current unit and position of the employee**, which live on the org employee
record (the card carries `org_employee_id`, `priv/modules/hr/entity_definitions/hr_employee_card.json`). Both are
reads of the records of this company through the module's own authority; the refusal of a foreign id is the same 404
as for an unknown id (INV-5, INV-10).

**How the org rules are reused (the fit question of this slice).** The org module's checks (`check_unit/3`,
`check_position/4`) are **private** in `lib/letflow/modules/org/people.ex`, so the HR module cannot ask them "does
this placement fit?" without moving the employee. Three ways; the BA recommends the first:
- **A (recommended):** the org module exposes one public read-only check
  (`Letflow.Modules.Org.People.check_placement/3`: the prefix, the unit id and the position id →
  `{:ok, unit_id, position_id}` or the org's own refusal), and `transfer_employee/5` uses it too. One place holds the
  org rules; the HR module asks. It is a small addition to the org module (a public function, no new route, no new
  permission). The two private checks take a `replay?` flag (`lib/letflow/modules/org/people.ex`, `lib/letflow/modules/org/people.ex`), so the public one
  calls them with `replay? = false`.
- **B:** the HR module reads the org records itself and repeats the rules (`unit_inactive`, `position_not_in_unit`) in
  a second place. Rejected: the same rule in two modules drifts.
- **C:** the HR module calls the org module's transfer to validate. Rejected: it writes the move, which this slice
  must not do.

**D8. The checks run again at the approval.** The checks C1 to C5 run at the create and at the edit (`lib/letflow/modules/hr/orders.ex`,
called from `lib/letflow/modules/hr/orders.ex` and `lib/letflow/modules/hr/orders.ex`); the approve (`lib/letflow/modules/hr/orders.ex`) does not run them again, so a draft
written before a unit or a position was retired can still be approved — and the approval takes a number of the series
(`lib/letflow/modules/hr/orders.ex`). The kind's `post/3` of the transfer therefore **re-runs the placement check** (C1 to C3, C5) at
the approval, before the number is written; a refusal rolls the whole approval back, so no number is used
(`lib/letflow/modules/hr/orders.ex`). This is a **data check**, not an effect on another record, so it belongs to this slice and not to
the workflow slice p3. **UAT assumption, to be confirmed by the process owner:** the p3 slice may take the re-check
over, if it prefers the check to live with the effects.

### 3.4 The form in the panel of the ONE ListDetail (D5)

The orders live on one screen: the register of the company (`web/src/modules/hr/HrOrdersPage.tsx` renders the order
in the detail pane of the shared `ListDetail`; the "New order" menu is at `web/src/modules/hr/HrOrdersPage.tsx`). **No new screen is built for the
transfer.** The three things the panel offers for an order of a kind are already built for the other kinds; the
transfer adds the fifth kind to them.

- **The kind is chosen on "New order".** The menu lists the kinds the officer may start there
  (`web/src/modules/hr/HrOrdersPage.tsx`, `DRAFT_KINDS`: `bonus`, `weekend_work`, `overtime`, `business_trip`; the
  label of each is `hr.orders.kind.<kind>` in `web/src/modules/hr/hrMessages.ts`). The transfer is added to that list.
  The kind of a new draft travels in the address (`admin/hr/orders/new?kind=transfer`): the page reads it
  (`web/src/modules/hr/HrOrderPage.tsx`, `const newKind = kind ?? 'bonus'`) and the create call carries it
  (`web/src/modules/hr/HrOrderPage.tsx`). A link names the kind and a reload keeps it (the shape the H7 page
  planned for the card's "New document", `h7-bonus-director-open-processes.md` D1).
- **The form of the kind `transfer`** in the panel: the date of the order, the ground, the title and the place (the
  common fields, as today), the **employee** (the card of the company), the **new unit** and the **new position** (the
  pickers of the units and of the positions of the chosen unit — the same read the employee card form uses,
  `web/src/hooks/useHrOrgOptions.ts`), and the **date the move begins**. The body of the order is the branch of the
  kind: the screen builds it at `web/src/modules/hr/HrOrderPage.tsx` (the chain of the kinds: the cancellation,
  the three time kinds, the leave, the dismissal, and the bonus lines) and the transfer is one more branch of that
  chain (`new_unit_id`, `new_position_id`, `from_date`). The lines of the bonus form (the employee and the amount) do
  not appear for a transfer: a transfer names one employee.
- **The print buttons** in the panel are already there: the filled print of the order on its card
  (`web/src/modules/hr/HrOrderPage.tsx`, the menu `hr-order-print`) and the empty forms of the kinds on the
  register (`web/src/modules/hr/HrOrdersPage.tsx`, the menu `hr-orders-print-empty`, its list
  `web/src/modules/hr/hrPrint.ts`). The transfer adds its form to the list of the empty forms
  (`web/src/modules/hr/hrPrint.ts`, `PRINTABLE_KINDS`, which mirrors the server's `printable_kinds/0`).
- The employee of a transfer can also be picked from the card: the officer opens the card of the employee, the
  Documents tab, and sees the transfer among the orders of that employee (BP-HR-71, **implemented** on the trunk:
  the tab `web/src/modules/hr/HrEmployeeCardPage.tsx`, the list the route
  `GET /employees/:id/documents` answers). **Starting** a transfer from the card is not in this slice: the card's
  "New document" button offers the **unlinked** kinds only (the setting `unlinked_kinds`, its default is
  `["bonus"]`, `lib/letflow/modules/hr/settings.ex`; `processes.md` 2.5), and the transfer is not an unlinked
  document: it has a number in a series.

### 3.5 Delete a draft, cancel by a cancelling order (D6)

Both are the engine's own paths and are **reused unchanged**:
- **Delete a draft:** `DELETE /api/v1/modules/hr/orders/:id` (`lib/letflow/modules/hr/router.ex::DELETE /api/v1/modules/hr/orders/:id` → `lib/letflow/modules/hr/orders.ex`); only a draft can be
  deleted (`order_not_draft`, `lib/letflow/modules/hr/orders.ex`), and the delete event stays in the history of the record.
- **Cancel by a cancelling order:** the button "Cancel by order" of the order (`lib/letflow/modules/hr/orders.ex`, `lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/orders/:id/cancel`)
  creates a cancelling draft that cites the transfer order; approving that cancelling order marks the transfer order
  `cancelled` and writes its number in the gap log (the cancelling order is numbered in the same К series just
  before, so the number of the cancelled order stays used and is logged as a gap — `h2-order-engine.md` 5.3 step 3).
  **The transfer's `reverse/3` reverses nothing** (D4), so the cancellation works: the kind's reversal clause must
  exist (`lib/letflow/modules/hr/order_kinds.ex` refuses the cancellation of a kind without one).
- The cancelling order of a transfer carries the reason and the basis (the engine's fields) and the employee of the
  cited order; the transfer's own fields are not copied into it.

### 3.6 The print template (D7): `hr_order_transfer`, Russian, a KZ default

A print form is a **template** the company edits; the module ships a default per country (KZ now) per kind
(`entities.md` 1.12, D-268). The new form is:

| Piece | What it is |
|---|---|
| `priv/print_forms/hr_order_transfer.json` | the layout (the model of `hr_order_cancel.json`): the boxed pairs (the company, the BIN, the number, the date), the title, the ground, the employee, the new unit, the new position, the date the move begins, the signature block |
| `priv/print_forms/messages.json` | the wording: `hr_order_transfer.title` ("ПРИКАЗ о переводе работника"), `hr_order_transfer.new_unit`, `hr_order_transfer.new_position`, `hr_order_transfer.from_date` (ru and kk, like the other HR forms) |
| `priv/country_pack/KZ/pack.json` (the key `print_forms`) | the form joins the list of the KZ defaults (after `hr_order_cancel`) |
| `web/src/modules/hr/hrPrintForms.ts` | the row of the form in the list the web keeps: its id, its code and its name in en/ru/kk. The Official forms screen of the tenant administrator derives its list and its texts from this file (`web/src/pages/admin/official-forms/officialFormsModel.ts`, `web/src/pages/admin/official-forms/officialFormsMessages.ts`), so the row is what puts the form on that screen and offers the tenant its own copy |
| `test/fixtures/form_fingerprints/hr_order_transfer.json` | the structural fingerprint of the form (the fixture every form has, `test/letflow/documents/form_fingerprint_test.exs`) |
| the print data | `lib/letflow/modules/hr/order_print.ex`: a clause of the kind `transfer` that puts the **names** of the unit and of the position (never their ids) and the date of the move into the data of the layout (the data map of the filled print is `lib/letflow/modules/hr/order_print.ex`; the clause of a kind is the shape of `time_data/1` at `lib/letflow/modules/hr/order_print.ex`) |

The printed number is the number of the К series, padded as the binding of the series says, and then the letter of the
series ("№ NN-К"), as the other orders print it (`lib/letflow/modules/hr/order_print.ex`). The empty form carries no employee data and no
number (A-4). The printed signer is the Director of the Company record (В8, `lib/letflow/modules/hr/order_print.ex`). The company of the
order is the legal entity of the unit of the employee (`lib/letflow/modules/hr/order_print.ex`) — for a transfer the unit of the employee
is the **old** unit (the order names the new one; the move has not happened yet), which is the company of the
employee today.

### 3.7 Access

Everything of this slice is behind `:HrAccess`. No new permission, no new grant, no flag (D-277): the `org` module's
`OrgEmployeesWrite` is **not** needed in this slice (the slice writes no org record; the pickers only **read** the org
records, through the entity query of the web, which is the same read the card form does).

**The Chief HR Officer is a role, not a list of people.** The list of the Chief HR Officers is **gone** with the
permissions it carried (T-4555, owner D-276 point 1, 14 Dec 2026): `:HrAccess` is a **restricted** permission of the
module (`priv/modules/hr/access.json`), granted to a **role** through the tenant overlay
(`Letflow.Api.TenantGrants`), and every user who holds that role gets the HR routes and the HR screens. The grant is
read by the request edge (`lib/letflow/plugs/authorize.ex`) and the same overlay is read by the list the web shows
(`lib/letflow/routers/me.ex::GET /api/v1/me/problem-reports`), so the menu, the route guard and the server agree: the web's `can/2`
(`web/src/auth/access/access.ts`) reads the `/me/access` list, which carries the grant of the role.

**The refusal of a caller without `:HrAccess` is 403 on every route of the orders** (the list and an order id alike):
the policy check of the route runs before the handler, and `:HrAccess` is not a concealed permission
(`priv/modules/hr/access.json` marks only `HrOrdersSignRead` as concealed; the concealed keys of the plug are
`lib/letflow/plugs/authorize.ex`), so the answer is the plain forbidden one, not the not-found one. `:HrAccess` is
held by **no built-in role** — the tenant administrator may grant it through the overlay — so a tenant administrator
whose role does not carry it is refused like anybody else. **Nothing changes on the refusal**: the screen shows its
permission-denied state. Which one depends on where the refusal happens: the route of the orders is wrapped in
`<RequirePermission permission={HR_ACCESS}>` (`web/src/modules/hr/hrRoutes.tsx::orders -> HrOrdersPage`), and the guard renders the
denied page (`web/src/auth/access/RequirePermission.tsx`, the test id `permission-denied`) **before** the screen
mounts; the screen carries the same state for a refusal that the server answers (`web/src/modules/hr/HrOrdersPage.tsx`
and `web/src/modules/hr/HrOrdersPage.tsx`).

## 4. Common practice and sources (D-251, D-252)

**Practice followed:** a change of the job is an **act of the employer**: it is written as an order with a number in a
register, it takes effect on a date, it is not altered afterwards (a correction is another document that cites it), and
the file of the person keeps both.

| # | Source | What it gives | Mark |
|---|---|---|---|
| S1 | Labour Code of the Republic of Kazakhstan of 23 Nov 2015 (the acts of the employer on the personnel of a company) | that a change of the unit or the position is made by an order of the employer | **UNVERIFIED**: no article was read (adilet.zan.kz returned only its header on 7 Dec 2026, `README.md` "Legal claims"); **no article number is invented** here |
| S6 | A handbook of HR practice (for example Armstrong, *Handbook of Human Resource Management Practice*; the edition is not fixed, as in the README sources table) | the employee-transfer practice: the change is a written act, the employee's file keeps the history, the old post and the new post are both visible | **UNVERIFIED**: the book was not opened in this task |
| S9 | ISO 15489-1:2016 Records management, clause 9 (records processes: capture, registration with a unique identifier) | a document that took effect is registered with a number and is not altered after its capture | **UNVERIFIED**: the clause text was not opened in this task |
| S8 | ISO 9001:2015 clause 7.5.3 control of documented information (identification, change control) | a correction is a new document that cites the old one; the history is kept | **UNVERIFIED**: the clause text was not opened |
| P | the product's own definitions (`entities.md` 1.3 and 1.5, `processes.md` 2.6 and 2.9, `controls.md` 3 to 5) | the assignment row (employee, unit, position, from, to), the series of the kinds, the states, the cancel by a cancelling order | read on the trunk on 18 Dec 2026 |

| CORE (as in the books) | TENANT CUSTOMIZATION |
|---|---|
| the change of the job is a written act of the employer, with a number in a register and a date it takes effect | the print template of the kind: the company's own copy of the KZ default, uploaded and activated on the Official forms screen (`lib/letflow/documents/official_form_templates.ex`, `lib/letflow/documents/official_form_templates.ex`) |
| the order that took effect is not edited; a mistake is corrected by a cancelling order that cites it (`processes.md` 2.6) | the counter of the series: the officer may set the last used number of a series with a reason (`PUT /api/v1/number-sequences/:key/counter`, `lib/letflow/routers/number_sequences.ex`; `:HrAccess`); the **letters** of the series are code (`lib/letflow/modules/hr/hr.ex`), not a setting |
| the employee's file keeps the history of the posts (the assignment rows) — the effect is the p3 slice | the kinds the card offers as an unlinked document (`unlinked_kinds`, `lib/letflow/modules/hr/settings.ex`); the transfer is **not** one of them (D9) |
| the order is guarded by one permission (the Chief HR Officer); the tenant administrator has no HR data rights | the wording of the printed form of the kind (the company's own template above) |

**No deviation that needs the core is flagged by this slice.** The engine, the number sequences, the print-template
mechanism and the org structure are reused as they are. The one fit question (the org's placement check) is section
3.3, option A.

## 5. The process rows (the JSON entries come with the `hr` area)

Ids follow the convention of the H2, H3 and H7 pages (slice Hn uses BP-HR-n1 to BP-HR-n9): **BP-HR-81 to BP-HR-83**.
The scan for a free id: `git grep -n "BP-HR-8" origin/main -- docs test` returned nothing on 15 Dec 2026, and no
branch of the repository (remote `origin/team/*`) and no sibling worktree of this host holds one. All three rows are
`planned`: no code of the transfer exists on the trunk; the lines named below are the lines of the engine the build
tasks will carry the kind in.

| Id | Title | Actor (permission) | Entry | Tasks: screen, route, function | Result |
|---|---|---|---|---|---|
| BP-HR-81 | Make a transfer order (an employee to another unit or position) | Chief HR Officer (a user whose role carries the HR permission) | the order register, "New order" → the kind `transfer` | the draft form in the panel of the ONE ListDetail (`admin/hr/orders/new?kind=transfer`); save (`POST /api/v1/modules/hr/orders`: the kind's body check, the data checks C1 to C6); edit (`PATCH /orders/:id`); "Execute and approve" (`POST /orders/:id/approve`: the К number at approval, the register row, the kind's `post/3` — the re-check of the placement, nothing else); delete a draft (`DELETE /orders/:id`) | the transfer order with its К number; a line in the К register; a row in the Documents tab of the employee's card (that tab is BP-HR-71, implemented) |
| BP-HR-82 | Print a transfer order (filled and empty) | Chief HR Officer (a user whose role carries the HR permission) | the order, "Print" / "Print the empty form" | `POST /orders/:id/print` (the filled form; the state becomes `printed`, the number is fixed); `GET /orders/print-empty?kind=transfer` (the empty form; nothing changes); the KZ default template `hr_order_transfer` and the print data of the kind | the printed form (Russian); the state `printed` |
| BP-HR-83 | Cancel a transfer order by a cancelling order | Chief HR Officer (a user whose role carries the HR permission) | the order, "Cancel by order" | `POST /orders/:id/cancel` (the cancelling draft, the reason and the basis); approve it (`POST /orders/:cid/approve`: the transfer order becomes `cancelled`, the kind's `reverse/3` — nothing is reversed, the number is logged as a gap) | the transfer order `cancelled`; its number stays used |

The refusals of the three rows (one unauthorized-access step per browser file, section 7): a caller whose role does
not carry `:HrAccess` gets **403** on every route of the orders — the list and an order id alike (section 3.7) — and
nothing changes; the data checks C1 to C6 refuse with their plain codes (section 3.3); an edit of an order that is not
a draft is refused (`order_not_draft`).

## 6. What the p3 workflow slice (the effects) must decide — NOT in this page's build tasks

The effects of a transfer are the assignment register closing one row and opening the next (`entities.md` 1.3), the
move of the employee on the org record, and the checks that belong to a workflow. The p3 slice decides:
1. **who** writes the effect (the kind's `post/3` of the transfer kind, which in this slice writes nothing but re-runs
   the placement check), and **when** (at the approval of the order, as the hiring order opens the assignment row at
   its approval).
2. **which** rows of the assignment register are closed and opened (the row of the current post closes with the last
   day, a new row opens with the date of the move), and whether the move of the employee on the org record goes
   through the org module's own `transfer_employee/5` (the write of the org module) or through the assignment rows
   alone — **not both** (section 2.2).
3. the **workflow checks** that this slice does not have: the date of the move against the current assignment (a move
   that begins before the current post began is refused), one open transfer per employee, and what happens to a
   cancelled transfer (the rows it opened are closed again and the rows it closed are reopened — the reversal of the
   posting, as H4's dismissal does).
4. whether the cancellation of a transfer is allowed **after** it has been executed on the org record (the reversal must
   be possible).

## 7. The browser scenario outline (D-275; format `docs/bp/uat-browser-scenario-format.md`)

One file, written by the web build task (the labels do not exist yet, so the outline is in business words; rule 4 of
the format page ("the names are checked against the catalogue") applies when the file is written). Language `ru` (the
HR screens are Russian first, README scope); viewport 1440x900; invented data only (D-261). **The tenant is the HR
acceptance tenant `sss-co`, which does not exist yet** (created when H1 is ready, D-265): the file is
**BLOCKED-by-environment** until that tenant exists. **The actor is a Chief HR Officer login of `sss-co`, which is NOT
in the actor roster** (`test/fixtures/uat/actors.yaml` has no `sss-co` tenant; the other HR browser files of the area
take the login as an input of the run the same way, `test/uat/browser/BP-HR-21-orders-ui.json`): a precondition that
the H1 environment task must add; no step is written for an actor that does not exist. **The precondition of the run is
the GRANT, not a list of people**: the role of the Chief HR Officer of `sss-co` carries the `:HrAccess` grant
(BP-HR-02: the tenant administrator grants it to a role through the tenant overlay; the officer list of the earlier
build is gone), and the refusal actor is a user of the same tenant whose role does **not** carry it. **Numbers are never
hard-coded**: the run reads the last number of the К series at the start and expects the next one, and it compares only
the orders it made.

| File (planned) | Actor | Steps (business words) | Expected | Cleanup |
|---|---|---|---|---|
| `test/uat/browser/BP-HR-81-transfer-order-ui.json` | Chief HR Officer; a user whose role does not carry `:HrAccess` (refusal) | setup (API): an invented working employee (the card id is an input of the run), an invented unit and position of the company (their ids are inputs), the last number of the К series read at the start. U1 open the register, the К tab. U2 "New order", choose the kind "Перевод": the transfer form opens in the panel (the employee, the new unit, the new position, the date of the move, the ground). U3 fill the fields, save the draft. U4 "Execute and approve": the order shows the next К number (compared, never an absolute number) and the state "approved". U5 open the register: the order is a row with its kind and its state. U6 print the filled form: the state becomes "printed"; print the empty form: it carries no employee data and no number. U7 (refusal) a draft that names the unit and the position the employee already has: a readable refusal under the field. U8 (refusal) the user whose role does not carry `:HrAccess` opens the register by address | U4: the number is the one after the number read at the start; the two history facts (executed by, approved by). U5: the row is there with the kind and the state. U6: the state "printed"; the empty form has no number. U7: a plain sentence under the field, nothing written. U8: the permission-denied page (the web's own state: the route guard of the orders, `web/src/auth/access/RequirePermission.tsx`, the test id `permission-denied`); nothing changed | the order is cancelled by a cancelling order (BP-HR-83); its К number stays used as a logged gap (`h2-order-engine.md` 5.3 step 3): the cleanup reads the gap log, not the number. The invented employee, unit and position stay (no erase function, В9) |

## 8. Build tasks of the slice (the ENTITY slice; in order; each under about 500 lines and 15 files)

Every backend task adds a tenant data path: it goes through the security review and moves the route-count and the scope
pins (`length(snapshot) ==`). Every web task carries its browser scenario file and the screenshot matrix. The paths
below exist on the trunk; the lines they will carry are named.

| # | Task (title proposal) | Files | Needs | Size |
|---|---|---|---|---|
| H8-1 | `feat(hr): the transfer order as a kind (the К series, the fields, the data checks) and its KZ print template` | `lib/letflow/modules/hr/order_kinds.ex` (the kind row , the `post/3` , the `reverse/3` ), `lib/letflow/modules/hr/orders.ex` (the body check of the kind, next to ; the employee's working check, next to ; the re-check at the approval, next to ), `lib/letflow/modules/hr/order_print.ex` (the data map of the filled print ; the clause of the kind, next to the time clauses ), `lib/letflow/modules/hr/router.ex` (the new refusal codes, next to the error mapping ), `lib/letflow/modules/hr/hr.ex` (the module version), `lib/letflow/modules/org/people.ex` (the public placement check of option A, next to ), `priv/print_forms/hr_order_transfer.json`, `priv/print_forms/messages.json`, `priv/country_pack/KZ/pack.json` (the key `print_forms`), `test/fixtures/form_fingerprints/hr_order_transfer.json`, the tests | the org placement check (option A) is in the same task; the engine (H2) is merged | ~500 lines, ~13 files |
| H8-2 | `feat(hr): the transfer form in the panel of the orders (the kind in the New order menu, the pickers, the form of the kind)` + the browser scenario `BP-HR-81-transfer-order-ui.json` | `web/src/modules/hr/HrOrdersPage.tsx` (the kind in `DRAFT_KINDS`), `web/src/modules/hr/HrOrderPage.tsx` (the branch of the body; the form of the kind, next to the time kinds ), `web/src/modules/hr/hrPrint.ts` (the kind in `PRINTABLE_KINDS`), `web/src/modules/hr/hrPrintForms.ts` (the row of the form: the id, the code and the name in en/ru/kk), `web/src/modules/hr/hrMessages.ts` (the labels en/ru/kk: `hr.orders.kind.transfer` and the fields of the form), `web/src/modules/hr/hr.api.ts` (unchanged: the routes of the orders are the same), `web/src/hooks/useHrOrgOptions.ts` (reused as it is), the harness fixture, the shots, `test/uat/browser/BP-HR-81-transfer-order-ui.json` | H8-1 | ~450 lines, ~10 files |

**The pins the two tasks move** (found on the trunk, so the implementer does not find them the hard way):

- the list of the kinds of the registry (`test/letflow/modules/hr/order_kinds_test.exs`, the `@forms` of the print
  forms,, the exact list `OrderKinds.kinds() == [...]`) — the new kind moves both;
- the list of the shipped layouts (`test/letflow/documents/form_print_wide_test.exs`, the `@our_forms`, and the exact
  list of every form at ) — the new layout moves both;
- the fingerprint fixture of every form (`test/fixtures/form_fingerprints/`) — one more file;
- the print-form list of the KZ pack (`priv/country_pack/KZ/pack.json`, the key `print_forms`);
- **the list of the forms in the web** (`web/src/pages/admin/official-forms/__tests__/officialFormsModel.test.ts`,
  the test M1: the registry of the screen must hold exactly the `*.json` files of `priv/print_forms`, and every form
  must carry a code and a name in en/ru/kk) and its HR part (, the test M1b: the forms of the HR module are
  exactly the shipped `hr_` forms). The registry itself is derived (`web/src/pages/admin/official-forms/officialFormsModel.ts`),
  so the row of the new form goes into the **module's own list**, `web/src/modules/hr/hrPrintForms.ts` — and the texts
  of the screen are derived from the same file (`web/src/pages/admin/official-forms/officialFormsMessages.ts`);
- the module version of the `hr` module (`lib/letflow/modules/hr/hr.ex`, `0.10.0` today) with the G1 pin that
  follows it (`test/letflow/module_upgrade/previous_pack_test.exs`, `"hr" => "0.10.0"`): a new kind and a new print
  form are a module change, so the version moves to the next free number and the pin moves with it.

**Order:** H8-1 before H8-2. H8-2 needs the labels of the kind in the catalogue of the module (`hr.orders.kind.transfer`),
which H8-1 does not create — the web catalogue is the web task's own file (`web/src/modules/hr/hrMessages.ts`), so the
two tasks do not collide.

## 9. Decisions taken here (for the PM; no question to the owner)

1. **D1 — The series is К**: a yearly series, like the other personnel orders that are not hiring and not dismissal. The
   examples could not decide it (no transfer example among the fifteen documents); the module's own series table does.
   **UAT assumption, to be confirmed by the process owner**; a one-line change if not.
2. **D2 — The fields**: the employee in the order's own `employees` field; the body carries the new unit, the new
   position (may be empty) and the date the move begins; the ground is the engine's common `basis`; **no field of its
   own for a reason**.
3. **D3 — The checks are data checks only**: the employee works, the unit and the position exist and are active, the
   position is in the unit, the date is a date, the ground is written, and the transfer changes something. No workflow
   check is added here.
4. **D4 — The kind posts nothing and reverses nothing**: the effects on the assignment register and on the org record
   are the p3 workflow slice. The two clauses (`post/3`, `reverse/3`) exist in this slice, because without them the
   order cannot be approved (`kind_not_postable`) and cannot be cancelled (`order_not_cancellable`).
5. **D5 — The form is in the panel of the ONE ListDetail**: no new screen; the kind joins the "New order" menu that
   exists, the URL carries the kind, and the print buttons of the panel exist for the other kinds.
6. **D6 — Delete a draft and cancel by a cancelling order are the engine's own paths**, reused unchanged (section
   3.5).
7. **D7 — The print template is `hr_order_transfer`**, Russian, a KZ default, like the other HR forms; the tenant edits
   its own copy, and the web lists the form through the module's own list (`web/src/modules/hr/hrPrintForms.ts`).
8. **D8 — The checks run again at the approval**: the kind's `post/3` re-runs the placement check, so a draft written
   before a retirement is refused and uses no number. A data check, not an effect.
9. **D9 — The transfer is not an unlinked document**: it is made in the orders register, not from the card's "New document"
   (which offers the unlinked kinds only, `processes.md` 2.5); it will appear on the card of its employee in the
   Documents tab like every order that names the employee (that tab is BP-HR-71, implemented on the trunk).
10. **The org's placement rules are reused through one public check in the org module** (section 3.3, option A), not
    copied into the HR module.
11. **No flag, no permission change** (D-277): `:HrAccess` guards everything; the `org` module's `OrgEmployeesWrite` is
    not needed.

## 10. Assumptions and open points (none blocks the build)

1. **UAT assumption, to be confirmed by the process owner:** the series of the transfer (К, D1). The owner's example
   folder is not on this host, and it holds no transfer order in any case (the header).
2. **UAT assumption, to be confirmed by the process owner:** the officer may back-date the move (`from_date`): the order
   is signed after the move began. No check against today is added.
3. **UAT assumption, to be confirmed by the process owner:** a transfer that names no position is allowed (the employee
   takes no position), as the org module's own transfer allows (`lib/letflow/modules/org/people.ex`).
4. **UAT assumption, to be confirmed by the process owner:** the re-check of the placement at the approval (D8) stays in
   this slice; the p3 slice may take it over if it prefers the check to live with the effects.
5. **A precondition of the screen, not of the slice:** the pickers of the units and of the positions are read through
   the entity query of the web (`web/src/hooks/useHrOrgOptions.ts`), which needs the `EntitiesQuery` permission; a Chief
   HR Officer without it sees no unit to choose and the screen says so. The same constraint holds for the employee create
   form (H1 row W2); it is not settled by this slice and the PM should know it before the walk on QA.
6. **The new refusal codes** (`unit_inactive`, `position_inactive`, `position_not_in_unit`, `transfer_no_change`) are
   codes of the API contract: the error mapping of the **order** routes (`order_error/2`, `lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/registers/assignments`) has to learn
   them, and it has to route `unit_not_found` and `position_not_found` to 404 (they are in the module's not-found list,
   `lib/letflow/modules/hr/router.ex`, but the order mapping does not know them today and would answer 500 for them).
7. **UNVERIFIED:** every source of section 4 that is not the product's own definition (S1, S6, S8, S9); no article
   number is invented and the printed form carries no article of the Code.
8. **The p3 workflow slice** owns the effects and the workflow checks (section 6). This page does not design them and no
   build task of this page builds them.
