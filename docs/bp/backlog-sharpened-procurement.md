# Backlog items of area procurement, sharpened (T-3931, 3 Dec 2026, docs only)

Read against origin/main of 3 Dec 2026. Nothing was run on QA; no product code touched (D-194).
Design rule D-251/D-252: the core follows the books; the tenant customizes. Sources below are cited from
memory of the standards; every clause number marked UNVERIFIED was not opened in this step. No clause is invented:
where I am not sure of a number I give only the standard.

Sources for the area (S1..S4):
- S1 ISO 9001:2015, clause 8.4 "Control of externally provided processes, products and services" (clause title
  confident; sub-clauses UNVERIFIED).
- S2 ISO/IEC 27001:2022, Annex A control 5.3 "Segregation of duties" (confident on the control name; text UNVERIFIED here).
- S3 Monczka, Handfield, Giunipero, Patterson, *Purchasing and Supply Chain Management* (Cengage; edition UNVERIFIED):
  the purchase requisition, approval, sourcing and order sequence.
- S4 WCAG 2.2 (W3C Recommendation) for the screens; ISO 9241-210:2019 human-centred design (clause numbers UNVERIFIED).

Facts of the code common to all items (read in `lib/letflow/modules/procurement/router.ex`, origin/main):
- The router has 14 routes. There is NO list route: the only read of a request is `GET /purchase-requests/:id`
  (router.ex). `grep -rn "def list" lib/letflow/modules/procurement/*.ex` finds only `Attachments.list`
  (attachments.ex). Stock and assets have a list: `authz_get "/documents"` (lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/documents/:id/issue, lib/letflow/modules/assets/router.ex::POST /api/v1/modules/assets/documents/:id/reverse).
- All procurement permissions are held only by TENANT_ADMIN and PLATFORM_ADMIN (`role_grants` empty, router.ex moduledoc
  and procurement.ex). A screen for an ordinary requester needs a role grant: a core/tenant decision, see 3830.
- The web has no procurement module: `web/src/modules/registry.ts` registers exam, org, locations, codes, catalog_items,
  stock, assets, maintenance. A new module needs `index.ts` with a `ModuleDefinition` (types.ts), a registry line, the
  ESLint boundary entry, `navigation-exceptions.md` for detail routes, nav count pins, three message catalogs.
- The four screen items (3830..3833) all edit the same web tree, `registry.ts` and the catalogs: run them one after the
  other (3830 first), never in parallel (same-files lock, sibling merge conflicts).

---

## NOTE FOR T-3830 — BP-PROCUREMENT-14, request list and detail (read)

1. Practice: a requisition register with status and drill-down to line status (S3); access limited to the people who
   may see a request (S2: the requester and a decider, as the route already does at router.ex); readable,
   keyboard-operable lists (S4).
2. Core vs tenant: CORE = the register, the detail with versions and line fulfilment status, the status words. TENANT =
   which roles see it (needs role grants, today none: `role_grants` empty), the columns shown, the priority and line-kind
   lists (read from catalog_items/org by `PurchaseRequests` lookups, lib/letflow/modules/procurement/purchase_requests.ex). One deviation to flag
   for the owner: the list cannot be a tenant customization, it needs a core backend list route. Options: (a) a core
   route `GET /purchase-requests` (preferred, as stock `GET /documents`); (b) a module setting; (c) a customization
   point is not possible without a read API.
3. Start: the row hides that the screen has nothing to call for the list. First add the route in `router.ex` (after
   :69) with `ProcurementRequestRead`, a page cursor, and the same uniform answer rule (requester sees own; decider
   sees all, INV-5). New route pins: `test/fixtures/route_scope/tenant_wide_default_routes.txt`, the three
   `length(snapshot) == 327` pins (test/letflow/api/route_scope_resolver_test.exs, test/letflow/api/route_scope_self_service_test.exs,
   test/letflow/api/tasks_route_classes_test.exs) each +1, the router moduledoc table, `router_test.exs`. Web: new
   `web/src/modules/procurement/` (index.ts, routes, list page with a hook under `web/src/hooks`, not `useQuery` in the
   page), registry line, shots matrix (1440/390, light/dark, en/ru/kk).
   Acceptance: (i) the list shows only requests the caller may read; (ii) a row opens the detail with version and
   per-line status; (iii) empty, loading and error states render; (iv) another tenant's id gives the not-found page;
   (v) nav item is shown only to a holder of `ProcurementRequestRead`.
   Refusals: no permission, no module installed (ModuleGuard), unknown id.
4. Verdict: NEEDS A CHANGE OF THE ROW. The BA wrote "depends: none" and "files: web only"; the list needs a backend
   route first (split: backend list route, then list screen, then detail screen, each under one sitting). The
   role question (who besides the tenant admin may read) is an owner decision, not made here.

## NOTE FOR T-3831 — BP-PROCUREMENT-15, raise, submit, revise form

1. Practice: a requisition raised with line items, a draft that can be amended before release, and a controlled
   revision after release (S3, S1 8.4 on defining needs before ordering).
2. Core vs tenant: CORE = the form, validation with exact totals (`PurchaseRequest`, purchase_request.ex), submit and
   revise. TENANT = the priority and line-kind lists, units and departments (catalog_items, org), the approval path
   (a process definition owns it, procurement.ex moduledoc).
3. Start: `POST /purchase-requests` (router.ex), `/submit` (:86; takes `version_no`, `content_hash`,
   `idempotency_key`, 503 possible), `/revise` (:97). Editing a draft is NOT possible today: `update_draft/4`
   (lib/letflow/modules/procurement/purchase_requests.ex) has no route (see T-3829). Acceptance: (i) a valid form creates a draft and shows its number
   and version; (ii) an invalid line shows the 422 reason in words; (iii) submit sends the shown `version_no` and
   `content_hash` and a stored `idempotency_key` (a retry does not double-issue); (iv) revise on an issued request makes
   a new version; (v) a 503 on submit shows "try again", not a failure.
   Refusals: a request of someone else is not-found; submit of a changed hash is refused.
   Pitfalls: heavy shots matrix; the form needs the same web files as 3830 (after it); do not use full-width fields (`Field` width s/m/l).
4. Verdict: NEEDS A CHANGE OF THE ROW. The row says depends on 14 only; it also depends on T-3829 (edit draft) or the
   form cannot amend a draft. The row is already split in two (form; submit and revise): keep that split.

## NOTE FOR T-3832 — BP-PROCUREMENT-16, approval screen

1. Practice: approval bound to the exact version submitted, and no self-approval (S2 segregation of duties; S3 approval
   stage).
2. Core vs tenant: CORE = approve, reject, return on one `version_no` and `content_hash`, the self-decision rule
   (`:self_decision`, lib/letflow/modules/procurement/decisions.ex). TENANT = who decides and thresholds: a process definition owns them; the
   module has no threshold, assignee or delegation (procurement.ex moduledoc). Note: today only TENANT_ADMIN holds
   `ProcurementRequestDecide`, and the admin who raised the request cannot decide it: a UAT walk needs two admins.
3. Start: `POST /purchase-requests/:id/decisions` (router.ex; 201, 200 replay, 403 self, 409, 422, 503). Acceptance:
   (i) the screen shows the version and hash it will decide; (ii) approve, reject and return each send that version;
   (iii) a stale version gives the 409/422 text in words; (iv) the requester sees the self-decision refusal (403) as a
   sentence, not "forbidden"; (v) a replay shows the first decision. Pitfall: the approver finds requests through the
   list of T-3830 (filter by status); no "pending decisions" route exists.
4. Verdict: READY after T-3830 (note the two-admin precondition and that the approver filter needs the list route to
   carry a status filter: say so in T-3830).

## NOTE FOR T-3833 — BP-PROCUREMENT-17, officer, supplier, reference, cancel on a line

1. Practice: after approval the buyer assigns the sourcing officer, selects the supplier, and records the order or
   contract reference; a line cancelled with a reason (S3 sourcing and order sequence; S1 8.4 supplier evaluation
   records, sub-clause UNVERIFIED).
2. Core vs tenant: CORE = the four line events and their order. TENANT = the supplier source (catalog or master data) and
   the cancel reasons list. Flag for the owner: the code takes officer id, supplier and reference as given; a tenant list
   of suppliers is a customization point not yet existing (option: a module setting).
3. Start: routes at router.ex (`officer`, `supplier`, `reference`, `cancel`) under `ProcurementLineRecord`;
   read `GET .../lines/:line_no` (router.ex). Acceptance: (i) each action sends `idempotency_key` and shows the line
   history; (ii) before approval the 409 `not_approved` is shown in words; (iii) cancel needs a reason; (iv) after
   Closed or Cancelled the 409 `request_closed` is shown and the buttons are off; (v) a non-holder does not see the
   actions. Pitfall: the line routes read the request via `Decisions.requester_of`; test the not-found for a stranger.
4. Verdict: READY after T-3830. Read the reason field rules in `LineEvents.cancel_line/3` before writing the form.

## NOTE FOR T-3807 — BP-PROCUREMENT-01..05 UAT, runner scenarios

1. Practice: acceptance proven against a running system with real calls, scripts in business language (S4 ISO 9241-210
   style user-test evidence; UNVERIFIED as a citation for this item). 
2. Core vs tenant: none; tests only.
3. Start: the files already exist on main: `test/uat/processes/BP-PROCUREMENT-01..05, 08, 10, 12` and
   `SEC-PROCUREMENT-01..04` (merged by #5396, commit cfb947184). `docs/bp/procurement.md` "Gaps of the area" lists ONE
   process without a runner scenario: BP-PROCUREMENT-11 (scenario `None` in procurement.json), and BP-PROCUREMENT-13
   as partial (it has a file). The chain is `test/uat/chains/rc-bp-procurement.json`.
4. Verdict: NEEDS A CHANGE OF THE ROW. "9 rows without one" is stale: 01..05 are done. What is left is one scenario
   for BP-11 (token and tenant lookup; to be registered in `rc-sec-procurement.json`), about 120 lines, or close the
   task as delivered. Check for sibling ids before writing (`git branch -r`, `gh pr list`).

## NOTE FOR T-3829 — BP-PROCUREMENT-19, expose or remove `update_draft/4`

1. Practice: a requester may amend a requisition until it is released; after release only controlled revision (S3;
   S1 8.4 on controlled changes, sub-clause UNVERIFIED).
2. Core vs tenant: CORE = draft edit by the owner. Nothing to customize; no deviation.
3. Start: `PurchaseRequests.update_draft/4` (lib/letflow/modules/procurement/purchase_requests.ex) calls `owned/3`, `build_for/3`, then
   `Documents.edit_draft/4` (documents.ex). It is the orphan listed in `docs/bp/orphans-procurement.md`. Add
   a route in router.ex, `ProcurementRequestWrite`, body from `request_body(conn)` like `/revise` (router.ex), no
   performer from the body. Acceptance: (i) the owner's draft content is replaced and the version shown; (ii) an
   issued request is refused (read the real atom from `Documents.edit_draft` first); (iii) another user or tenant:
   uniform 404; (iv) invalid content: 422 as on create; (v) the route is in the router moduledoc table.
   Pins: `tenant_wide_default_routes.txt`, three `length(snapshot) == 327` pins +1, `router_test.exs`; map entry
   BP-PROCUREMENT-19 in `docs/bp/procurement.json` (the id is free: the map ends at 13; grep again at write time),
   regenerate with `bp_doc.py procurement`, and remove the orphan line. Same files as the list route of T-3830
   (`router.ex`, the pins): run them one after the other.
4. Verdict: READY. Order: 3829 before 3831.
