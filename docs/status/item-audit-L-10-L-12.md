# Item audit L-10 and L-12: what of the item outcome is not built

Written 2 Jan 2027 (T-5703) for the PM's question of 2 Jan 2027: the dashboard items look out of
date. Each item was checked against the **code of the product's trunk**, not against task counts
and not against the dashboard status. This page changes no code and no status.

**Revision read:** the product's trunk at `d5af685ab` (origin/main; this branch was cut from it
and merged with it before the audit — `git rev-list --count HEAD..origin/main` is 0). Every
`path::NAME` below is a name that file defines at that revision.

**Method.** For each item the outcome sentence was split into its parts; each part was read in the
code (the route, the context behind it, the screen behind it), in `docs/requirements.yaml`, in the
area map under `docs/bp/` and in the UAT scenarios that would exercise it. A part counts as
**built** only when a code path exists that a user can reach; a part that exists in a requirement
entry, in a decision record or in a map row without a code path behind it is **NOT built**. The
status vocabulary is the dashboard's: idea, designed, building, on_qa, accepted, in_production —
and `on_qa` only when a user can use the outcome on the QA environment.

Commands a reader can re-run are named in the last section.

## Summary

| Item | Dashboard status now | True status | Why in one line |
|---|---|---|---|
| L-10 WMS purchase requests and procurement | building | **building** | The module, its 16 routes, its screens and its three requirement entries are merged and every entry reads `status: done` — but only the tenant administrator may take part (the module grants its four atoms to nobody), there is no approval process, nothing records the delivery of a line, and every scenario of the area carries the marker `module-not-installed-on-active-tenant`, so the area has never been walked on QA. |
| L-12 WMS stock ledger: the stock itself | building | **on_qa** | Every part of the outcome is in the code: the movement is a ledger posting (the core ledger is the only writer of a balance), the balance is readable as of any day, the negative-balance rule is a per-tenant switch with two modes, a posted movement is reversed by a posting of its own, a count posts its differences as one entry, and the ledger reconciles. A user does this on QA: the smoke `BP-STOCK-18` on the tenant `qoimeks-qa2` read a balance, raised a receipt and posted it, verdict **PASS** on 2 Jan 2027. |

Neither item is `accepted` or `in_production`: no item carries a recorded owner sign-off, and the
stock module still stands inside the pilot gate of decision 0073, while the negative-balance
switch of decision 0090 reads "QA only; production is not approved by this record".

---

## L-10 — WMS purchase requests and procurement

**Outcome:** "Staff create, approve and follow purchase requests".
**Dashboard status now:** building. **True status:** building.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| A requester raises a purchase request with its lines; the totals are the server's, a wrong field is named and nothing is saved | **BUILT** | `lib/letflow/modules/procurement/purchase_requests.ex::Letflow.Modules.Procurement.PurchaseRequests.create/3` and `lib/letflow/modules/procurement/purchase_request.ex::Letflow.Modules.Procurement.PurchaseRequest.build/3`; the route `POST /api/v1/modules/procurement/purchase-requests` of `lib/letflow/modules/procurement/router.ex::Letflow.Modules.Procurement.Router`; the screen `web/src/modules/procurement/PurchaseRequestForm.tsx::PurchaseRequestForm` | Nothing in the code. |
| The request is submitted: one issued version, one number, one content hash | **BUILT** | `lib/letflow/modules/procurement/purchase_requests.ex::Letflow.Modules.Procurement.PurchaseRequests.submit_for_bpm/3`; the route `POST .../purchase-requests/:id/submit` | Nothing in the code. |
| The requester changes the draft and revises the submitted request | **BUILT in the API, NOT BUILT in the screen** | the routes `POST .../purchase-requests/:id/edit` and `POST .../purchase-requests/:id/revise` of `lib/letflow/modules/procurement/router.ex::Letflow.Modules.Procurement.Router`; the contexts `lib/letflow/modules/procurement/purchase_requests.ex::Letflow.Modules.Procurement.PurchaseRequests.update_draft/4` and `::revise/4` | The web client has no call for either: `web/src/modules/procurement/procurement.api.ts::procurementApi` carries `create`, `submit`, `get`, `list`, `decide`, `line` and `lineAction` and nothing else. The form locks itself after the save — `web/src/modules/procurement/PurchaseRequestForm.tsx::PurchaseRequestForm` says "a draft is changed on its own page (BP-PROCUREMENT-19, the draft-edit route)" — and that page does not exist. |
| An approver approves, rejects or returns one exact version | **BUILT** | `lib/letflow/modules/procurement/decisions.ex::Letflow.Modules.Procurement.Decisions.record/3` (the decision binds to the document id, the version number and the 64-hex content hash through `lib/letflow/documents.ex::Letflow.Documents.verify_binding/4`); the route `POST .../purchase-requests/:id/decisions`; the buttons of `web/src/modules/procurement/PurchaseRequestsPage.tsx::PurchaseRequestsPage` (`data-testid="pr-decide-approve"` and its two siblings) | Nothing in the code. A requester who tries to decide their own request is refused (`:self_decision`). |
| Staff other than the tenant administrator may raise, decide or handle a request | **NOT BUILT** | `lib/letflow/modules/procurement/procurement.ex::Letflow.Modules.Procurement` declares `role_grants: %{}`; `priv/permission_matrix/modules/procurement.golden` gives the four atoms (`ProcurementRequestWrite`, `ProcurementRequestRead`, `ProcurementRequestDecide`, `ProcurementLineRecord`) to `TENANT_ADMIN` and `PLATFORM_ADMIN` and to none of the other eleven roles | The module grants its atoms to nobody, so "staff" is one role: the tenant administrator. The product's own gap list says it in its words — "only TENANT_ADMIN holds any permission, so an ordinary employee cannot raise a request and 'the procurement officer' is a tenant administrator" (`docs/bp/procurement.customization.md`, G2). The stock module shows the mechanism this one lacks: `lib/letflow/modules/stock/stock.ex::Letflow.Modules.Stock` grants seven atoms to `STOREKEEPER` in its `role_grants`. |
| The approval is routed: a task for the approver, an amount threshold, a second step | **NOT BUILT** | `lib/letflow/modules/procurement/procurement.ex::Letflow.Modules.Procurement` ships `pack: nil` and no process definition; `lib/letflow/modules/procurement/router.ex::Letflow.Modules.Procurement.Router` says "A process definition's service task calls these routes; no engine-to-module dispatch exists yet"; `lib/letflow/modules/procurement/decisions.ex::Letflow.Modules.Procurement.Decisions` says "The module holds no approval route, threshold, assignee or delegation logic" | The approval is a button in the screen and nothing else: no task is created for the approver, no threshold can be set, a second step cannot be asked for. The product's own customization audit marks the point "Treat C6 as a stated intent, not a working point, until traced" (`docs/bp/procurement.customization.md`, C6), and G1 asks the owner whether thresholds and several steps are wanted at all. |
| The requester follows the request: its state, its versions, the decisions, the officer, the supplier, the order reference, the files | **BUILT** | `lib/letflow/modules/procurement/request_list.ex::Letflow.Modules.Procurement.RequestList.list/4` (the requester sees their own requests, a holder of Decide sees all), `lib/letflow/modules/procurement/decisions.ex::Letflow.Modules.Procurement.Decisions.status/2`, `lib/letflow/modules/procurement/line_events.ex::Letflow.Modules.Procurement.LineEvents.line_view/3`, `lib/letflow/modules/procurement/attachments.ex::Letflow.Modules.Procurement.Attachments.list/4`; the screen `web/src/modules/procurement/PurchaseRequestsPage.tsx::PurchaseRequestsPage` and the line actions `web/src/modules/procurement/PurchaseRequestLines.tsx::PurchaseRequestLines` | Nothing in the code. |
| The requester follows the request to the goods | **NOT BUILT** | `lib/letflow/modules/procurement/line.ex::Letflow.Modules.Procurement.Line` carries the column `fulfilled_quantity`, and `lib/letflow/modules/procurement/line_events.ex::Letflow.Modules.Procurement.LineEvents` only reads it | Nothing ever writes it: "fulfilled_quantity is initialised to 0 and only read here. Receipt-linked fulfilment (WM-01, WM-02), acceptance evidence for work and service lines and the payment-request link are later slices" (`docs/runbooks/procurement-module.md`). So the derived status of a line is always `open` and a request never becomes `partial`, `fulfilled` or `closed` by a delivery (`lib/letflow/modules/procurement/fulfilment.ex::Letflow.Modules.Procurement.Fulfilment.request_status/1`). The supplier is a free-text triple (`source_system`, `identifier`, `display_name`) and is not the tenant's own supplier master (`catalog_counterparty`, REQ-604), and the purchase request is not connected to the stock receipt. |
| The area is exercised on QA | **NOT BUILT** | every one of the twelve files `test/uat/processes/BP-PROCUREMENT-*.json` and `test/uat/processes/SEC-PROCUREMENT-*.json` carries `dry_run.blocked_by: "module-not-installed-on-active-tenant"`; `test/uat/pilot-scenarios.txt` names no procurement id | No tenant of the roster has the module installed, so no scenario of the area can be played while that marker stands. The product says the same of itself: "Every file is `dry_run.blocked_by: module-not-installed-on-active-tenant` … so none of them has been played yet" (`docs/bp/procurement-scenario-review.md`), and the manual walk of the area is written for the day the module is installed (`docs/bp/procurement-manual-walk.md`). |

### Why the status is `building`

Not `designed`: the module, its 16 routes, its four permission atoms, its screens and its three
requirement entries are merged and deployed (REQ-544, REQ-558 and REQ-626, all `status: done` in
`docs/requirements.yaml`).

Not `on_qa`: nobody can use it. The module is not installed on an active QA tenant, so every
scenario of the area carries the marker `module-not-installed-on-active-tenant` and the area is
not in the pilot smoke list.

And not more than `building`, because the outcome names three things the code does not do.
**Staff** other than the tenant administrator cannot take part at all — the module grants its
atoms to nobody, while the stock module grants seven to the storekeeper. The **approval** is not
a process: no definition, no task for the approver, no threshold, no second step. And a request
cannot be **followed** past its own state, because nothing records the delivery of a line and the
derived status never leaves `open`.

### The slices

| Slice | Title | Acceptance criteria | What it needs | Who |
|---|---|---|---|---|
| L10-A | The draft and the issued request are changed in the screen | The form of `web/src/modules/procurement/PurchaseRequestForm.tsx::PurchaseRequestForm` can change the fields of an open draft and can raise the revision of an issued request (the client gains the two calls in `web/src/modules/procurement/procurement.api.ts::procurementApi`, against `POST /api/v1/modules/procurement/purchase-requests/:id/edit` and `.../revise`), and it shows the refusal of the server; the strings are in en, ru and kk | The code. Both routes exist; the map row BP-PROCUREMENT-19 already describes the behaviour | **buildable** |
| L10-B | The tenant gives the requester, the approver and the officer its own roles | The module names the tenant roles in its `role_grants` and `priv/permission_matrix/modules/procurement.golden` shows exactly those roles holding the four atoms; a test asserts that set (the `STOREKEEPER` grant of the stock module is the precedent) | A grant. The module's moduledoc says a widening "needs per-tenant grant snapshots", and the permission-matrix check refuses a widening of a baseline role without a signed exception (decision 0055 D7) | **needs the owner** (a new grant) |
| L10-C | The approval is a process: a task for the approver, a threshold, a second step | A process definition of the area starts when the request is submitted and gives the approver a task that calls `POST /api/v1/modules/procurement/purchase-requests/:id/decisions`; the amount threshold and the number of steps are a tenant setting | The owner's answer on thresholds and on the number of steps (`docs/bp/procurement.customization.md`, G1 and C6), and the platform's dispatch from a definition to the module routes | **needs the owner** (a decision) |
| L10-D | The delivery of a line is recorded against the request | A received quantity is written against the line of an approved request, the derived status of the line and of the request follows the definitions of `lib/letflow/modules/procurement/fulfilment.ex::Letflow.Modules.Procurement.Fulfilment`, and the process owner has confirmed those definitions | The process owner's confirmation of the derived-status definitions (the runbook calls them "UAT assumptions until the process owner confirms them"), and the design of the link between the purchase request and the stock receipt | **needs the owner** (a decision) |
| L10-E | The area plays on QA | The twelve files under `test/uat/processes/` that name the area lose their `blocked_by` marker, and BP-PROCUREMENT-01 and BP-PROCUREMENT-02 play green on the tenant of their own `dry_run` block | An operator step (the module install on an active QA tenant) and the second administrator of the roster (`qoimeks-qa2-admin2` is a UAT assumption the scenario file itself names) | **needs the owner** (a QA install and an account) |

---

## L-12 — WMS stock ledger: the stock itself

**Outcome:** "Stock moves are recorded and balances can be trusted".
**Dashboard status now:** building. **True status:** on_qa.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| A movement is recorded: a receipt, an issue, a write-off, a transfer, a hand-over, a return, an opening balance, a count, a quick count, an Excel load, the old address | **BUILT** | the routes of `lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router` (`POST /api/v1/modules/stock/documents`, `.../issue`, `.../post`, `POST .../counts`, `POST .../quick-counts`, `POST .../stock-workbook/apply`); the old address `lib/letflow/routers/shared_stock_access.ex::Letflow.Routers.SharedStockAccess` (`POST /qoimeks/:tenant_slug/movements`); the screens `web/src/modules/stock/documents/DocumentsPage.tsx::DocumentsPage` and `web/src/modules/stock/counts/CountsPage.tsx::CountsPage` | Nothing in the code. |
| The recording is a ledger posting — an entry, its legs and the balance — and the ledger tables are the only place a balance lives | **BUILT** | the write handlers `lib/letflow/modules/stock/handlers.ex::Letflow.Modules.Stock.Handlers.post_document/3`, `::post_count/3`, `::reverse_document/3`, `::post_kind_change_out/3`, `::post_batch_consume/3` and `::post_batch_produce/3`, each declared `posts_ledger: "stock"` in `lib/letflow/modules/stock/stock.ex::Letflow.Modules.Stock`; the core `lib/letflow/ledger.ex::Letflow.Ledger.post/1` and `::write_legs_and_balances/3`; the four tables `ledger_counter`, `ledger_entry`, `ledger_leg` and `ledger_balance` of `priv/repo/migrations/20261031100001_create_ledger_tables.exs` | Nothing. The module keeps no balance table of its own: the only row it writes at posting is the bookkeeping mark `stock_posting_mark`, and every write of a balance in `lib/` is in the core ledger. |
| The posting is atomic with the document, and the same document is never posted twice | **BUILT** | `lib/letflow/modules/stock/handlers.ex::Letflow.Modules.Stock.Handlers.run/7` writes the mark and the posting in one transaction; the constraint `uq_stock_posting_mark_doc_mark` of `priv/modules/stock/entity_definitions/stock_posting_mark.json` allows one posted and one reversed mark per document, so a second completion of a posting for the same document rolls the whole transaction back before any ledger write | Nothing in the code. |
| The ledger cannot be rewritten: the entries are append-only and the sequence is gap-free | **BUILT** | the triggers of `priv/repo/migrations/20261031200001_create_ledger_triggers.exs` refuse an update, a delete and a truncate of `ledger_entry` and `ledger_leg`; the counter is gap-free (`lib/letflow/ledger.ex::Letflow.Ledger.write_posting/2`); every entry carries a digest and a chain hash (`lib/letflow/ledger/digest.ex::Letflow.Ledger.Digest.entry_digest/2`) | Nothing in the code. |
| The balance and the movements are readable: the current balance, the balance as of a day, the movement journal, the stock card, the xlsx | **BUILT** | the routes `GET /api/v1/modules/stock/balances` and `GET /api/v1/modules/stock/movements` of `lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router`; the core `lib/letflow/ledger/read.ex::Letflow.Ledger.Read.balances/4` and `::balances_on_date/5`; the screens `web/src/modules/stock/register/BalancesPage.tsx::BalancesPage` and `web/src/modules/stock/register/MovementsPage.tsx::MovementsPage` | Nothing in the code. The stock card is a print of one item at one place, built from the movements the caller may read (`GET /api/v1/modules/stock/stock-card/print`, opened by the `stockCard` call of `web/src/modules/stock/register/stock.api.ts::stockApi`), not a page of its own. |
| A balance cannot go below zero unless the tenant's own switch allows it | **BUILT** | the registration declares `negative_balance: :tenant_setting` (`lib/letflow/modules/stock/stock.ex::Letflow.Modules.Stock`); the core reads the tenant's row in `lib/letflow/ledger.ex::Letflow.Ledger.negative_balances_allowed?/3` from `ledger_balance_settings` (`lib/letflow/ledger/negative_balance_settings.ex::Letflow.Ledger.NegativeBalanceSettings`); the module reads it in `lib/letflow/modules/stock/posting_rules.ex::Letflow.Modules.Stock.PostingRules.negative_allowed?/1` and the screen shows it (`GET .../posting-rules`); the admin page is `web/src/pages/admin/ledger-settings/` | Nothing in the code. The two modes are the two map rows BP-STOCK-40 and BP-STOCK-41, both `implemented`. |
| A posted movement is reversed by a posting of its own, so the history is never erased | **BUILT** | `lib/letflow/modules/stock/documents/posting.ex::Letflow.Modules.Stock.Documents.Posting.reverse/6` starts the `stock_reversal` instance whose posting carries the cause `reversal`; the handler `lib/letflow/modules/stock/handlers.ex::Letflow.Modules.Stock.Handlers.reverse_document/3`; the core `lib/letflow/ledger/validate.ex::Letflow.Ledger.Validate.reversal_posting/3` | Nothing in the code. |
| A count replaces the book with the counted truth | **BUILT** | the handler `lib/letflow/modules/stock/handlers.ex::Letflow.Modules.Stock.Handlers.post_count/3` (cause `count_difference`), the route `POST /api/v1/modules/stock/counts/:id/post`, the screen `web/src/modules/stock/counts/CountPostingPanel.tsx::CountPostingPanel` | Nothing in the code. The quick count posts the same way (cause `count_set`, `lib/letflow/modules/stock/ledger_policy/declare.ex::Letflow.Modules.Stock.LedgerPolicy`), so it is a posting and not an overwrite of the balance. |
| The ledger can be checked against itself | **BUILT** | `lib/letflow/ledger/reconcile.ex::Letflow.Ledger.Reconcile.reconcile/2` and the route `GET /api/v1/modules/stock/reconcile` | Nothing in the code. The route is tenant-wide: a reader scoped to org units gets 404 (`docs/runbooks/wms-foundation.md`). |

### Why the status is `on_qa`

Every part of the outcome is in the code and merged, and a user does it on QA. The scenario of the
reads themselves, `test/uat/processes/BP-16-balances-movements-and-reads.json`, carries no
`blocked_by` marker, and the smoke `BP-STOCK-18` played on the QA tenant `qoimeks-qa2` on 2 Jan
2027 with the verdict **PASS**: its first step reads `GET /api/v1/modules/stock/balances` and it
then creates, issues and posts a receipt (the run record is
`state/uat-runs/smoke-T-5680-qoimeks-qa2-BP-STOCK-18/summary.md` of the team's own run store).
The screens are there too: `web/src/modules/stock/register/BalancesPage.tsx::BalancesPage`,
`web/src/modules/stock/register/MovementsPage.tsx::MovementsPage` and
`web/src/modules/stock/documents/DocumentsPage.tsx::DocumentsPage`, with their menu entries in en,
ru and kk (`web/src/modules/stock/stockNavLabels.ts::stockNavLabels`).

Not `accepted` and not `in_production`: the stock module still stands inside the pilot gate of
decision 0073 — "The stock module is NOT enabled for a customer tenant until L6 AND L7 are done"
(`docs/runbooks/wms-foundation.md`) — and the negative-balance switch is a record of its own:
`docs/migration/decisions/0090-negative-balances-per-tenant.md` reads "Status: PROPOSED … QA only;
production is not approved by this record".

The dashboard status `building` is therefore stale for this item: the work is done and in use.

### Two gaps of the stock area that sit outside this outcome

They are named here so that they are not read as parts of L-12, and they are not slices of it:

- The **serial** slot of decision 0073 is not decided (OQ-23): the lot is a slot, the serial is
  not. That belongs to item L-16 ("WMS item tracking by lot and serial number", `idea`).
- The **tenant's own copy** of the receipt process is half built: the binding routes and
  permission, the activation of a copy, the four-eyes switch and the web screen are not built
  (map row BP-STOCK-60, `partial`).

### The slices

None: no part of the outcome of L-12 is unbuilt, so L-12 hands no slice to the queue. The two
gaps above are outside the outcome sentence and belong to other items or to the owner.

---

## What was not checked

- **No click was made in the QA app.** The statements about QA are about code that `main`
  auto-deploys, plus one recorded smoke run (`BP-STOCK-18`, `qoimeks-qa2`, 2 Jan 2027, verdict
  PASS) read from the team's own run store. The procurement area was not walked on QA, because
  the module is not installed anywhere it could be walked.
- **The screens were read, not rendered.** No capture of the procurement or the stock screens was
  taken for this page; the claims about them are claims about their code.
- **The owner questions of the two areas were not answered here.** The derived-status definitions
  of the procurement lines, the approval thresholds and the number of steps, the serial slot and
  the role grants are the owner's; this page names them and stops.
- **The lot and serial tracking was not judged.** It is item L-16, not this outcome.

---

## What the reader can re-run

```
git log origin/main --oneline -1                     # the revision this page was read at
git grep -n "role_grants" lib/letflow/modules/procurement/procurement.ex lib/letflow/modules/stock/stock.ex
grep -n "ProcurementRequest" priv/permission_matrix/modules/procurement.golden
grep -rn "ledger_balance" lib/                        # only the core ledger writes a balance
grep -n "fulfilled_quantity" lib/letflow/modules/procurement/*.ex
grep -rn "blocked_by" test/uat/processes/*PROCUREMENT*.json
grep -c . test/uat/pilot-scenarios.txt               # no procurement id in the list
ls web/src/modules/procurement/ web/src/modules/stock/register/
python3 scripts/uat/check_routes.py --root .         # the routes of both areas
python3 scripts/uat/check_catalog.py --root .        # the map rows of both areas
```

The map rows this page leans on, by file and row id: `docs/bp/procurement.json` — BP-PROCUREMENT-01
(the raise and the submit), BP-PROCUREMENT-02 (the decision), BP-PROCUREMENT-13 (`partial`, the
module has no process to start from outside), BP-PROCUREMENT-15 (`partial`, the raise and the
submit form) and BP-PROCUREMENT-19 (the edit of a draft); `docs/bp/stock.json` — BP-STOCK-15 (the
balances, the movements, the stock card and the official forms), BP-STOCK-40 and BP-STOCK-41 (the
two modes of the negative-balance rule), BP-STOCK-49, BP-STOCK-54 and BP-STOCK-60 (the three
`partial` rows of the area).

## Left over:

- Left over: slice L10-A — the draft and the issued request are changed in the screen: the web client
  gains the `edit` and `revise` calls of the procurement module, so a requester can correct a draft
  and raise a revision before the approver decides (task to be queued).

