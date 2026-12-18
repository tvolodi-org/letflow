# Backlog items of the area stock, sharpened (T-3924)

Docs only. Read on origin/main at the merge of 3 Dec 2026; `file:line` re-opened and re-checked against the merged tree. Rule D-251/D-252:
the core follows the books; the tenant customizes by setting, template or process definition.
Sources are cited from memory of the standards and are marked UNVERIFIED where no text was opened here
(no clause number is given that was not read). The BA page `docs/backlog-candidates-stock.md` (T-3741) and
`client1-org-and-places.md` are NOT in this tree: claims taken from them are marked [row].

Standing pitfalls for every scenario item: a scenario file is registered in a chain (`test/uat/chains/*.json`,
a process in no chain fails `check_catalog.py`; SEC-* in `rc-sec*`, BP in `rc-sss`/an area chain); id taken by
`git grep` on origin/main and open branches; the `present`/`says` rule: assert a text only where the
catalog has it, otherwise assert the status and the `reason` code; shared QA tenant: find tasks by
`for_document`, never "newest pending"; cleanup restores the start state.

## NOTE FOR T-3775 (BP-STOCK-07, opening balances)
VERDICT: NEEDS A CHANGE OF THE ROW. The scenario already exists: `test/uat/processes/BP-STOCK-07.json`
(merge #5390) and is listed in `test/uat/chains/rc-stock-documents.json`. The row asks for what is on main.
- Practice: segregation of duties between preparer and approver; opening balances posted as a dated
  document (ISO 9001:2015 cl. 7.5.3 control of documented information, UNVERIFIED; COSO Internal Control
  Integrated Framework 2013, principle 10, UNVERIFIED).
- Core: check (writes nothing), issue, Submit task, Approve by another person. Tenant: the approval rule
  `stock_opening/approve` and the process definition (as the scenario's own description says).
- Start: the task becomes "verify the file against main and the last dry-run verdict; close as delivered, or
  amend only a gap" (an open gap would be a missing refusal step for the storekeeper on `POST /documents/:id/check`
  of a non-opening, `lib/letflow/modules/stock/documents/opening_checks.ex::Letflow.Modules.Stock.Documents.OpeningChecks.check_all`). No new file.
- Acceptance: none new; the row is closed on evidence (merge #5390, chain entry line 10).

## NOTE FOR T-3776 (BP-STOCK-11, count paperwork and Inv-10 / Inv-18 print)
VERDICT: READY, with two corrections to the row.
- Practice: inventory count with commission, forms INV-3 style lists (Kazakhstan Inv-10 / Inv-18 forms, UNVERIFIED
  as to the order of the Ministry of Finance; the clause is not cited); IFRS: IAS 2 para. 9-10 and 34
  (stock at the lower of cost and net realizable value, UNVERIFIED clause numbers), count control per
  ISA 501 (attendance at physical inventory counting, UNVERIFIED).
- Core: the printed documents render from the issued version; the language and the form are request values.
  Tenant: the company docx template (`form_template_outdated` is its refusal), the commission names, `lang`.
- Place: `lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/counts/:id/cancel` (`GET /counts/:id/paperwork/:kind`, kinds order, sheet,
  differences, worksheet; unknown kind is 404), `:1027` (`/counts/:id/print/:kind`; `form=inv10` on `sheet`,
  `form=inv18` on `differences`, `format=pdf|docx`, `lang=ru|kk`); docs table at router.ex.
- Correction 1: the row says "reuse the BP-STOCK-09/10 fixture"; no such process files exist. The only formal
  count fixture on main is `test/uat/processes/BP-10-formal-count-order.json`: reuse that, or the scenario issues
  its own count order (`GET /counts?status=` finds it).
- Correction 2: the scenario BP-STOCK-11 has no file yet (the map entry has `scenario: null`); the map entry
  must get the `scenario` field when the file lands, and `bp_doc.py stock` must be re-run.
- Acceptance: (1) xlsx order/sheet/differences answer 200 with the xlsx content type for an issued count;
  (2) `print/sheet?form=inv10&format=pdf&lang=ru` and `print/differences?form=inv18&format=pdf` answer 200
  `application/pdf` (assert status and type, never the body); (3) cleanup cancels the count.
- Refusals: a draft count `document_not_issued` (422); `kind` unknown 404; `lang=xx` 422 `invalid_lang`;
  `form=zz` 422 `invalid_form`; no credential refused (one refusal step per group).
- Pitfalls: a PDF body must not be put in an assertion message; a printed form needs a glyph the font has
  (`print_unsupported_character`): use plain item names.

## NOTE FOR T-3777 (BP-STOCK-18, stock side of the kind change)
VERDICT: NEEDS A CHANGE OF THE ROW. `test/uat/processes/BP-STOCK-18.json` exists (merge #5392) and is
registered in `test/uat/chains/rc-bp-stock-assets.json`. The row's dependency "BP-ASSETS-07 exists" is also
stale as written: no `BP-ASSETS-07` file is in `test/uat/processes/` on main (`ls | grep ASSETS-0[67]` shows only
SEC-ASSETS-06), so the stock scenario stands alone.
- Practice: reclassification of an item as a fixed asset: IAS 16 para. 7 (recognition) and IAS 2 para. 6
  (UNVERIFIED clause numbers); two-sided posting, stock out and asset in, in one transaction.
- Core: `lib/letflow/modules/stock/stock.ex::stock.reverse_document` (handler `post_kind_change_out`, cause described at lib/letflow/modules/stock/stock.ex) and `ledger_policy/declare.ex` (the generic `declare/2`, which turns any stock command into a declarative posting; it does not name kind_change_out). Tenant: the asset
  categories and the depreciation rules on the asset side.
- Start: verify the file against the code and the last dry-run; if the asset-side half is not asserted, that
  half belongs to the (not yet written) BP-ASSETS-07 task, not here. Do not re-write the stock file.

## NOTE FOR T-3808 (BP-STOCK-22..25, the four security rows)
VERDICT: READY, split as the row says (22+24 shared-access pair; 23+25 upload/voice pair). Needs the old-address
token for 22 and 24 (a token minted by the platform for the shared access; not invented: take it from the
runner's token step).
- Practice: OWASP ASVS v4.0 V4 access control and V12 file upload (UNVERIFIED section numbers); OWASP API
  Security Top 10 2023 API2 (broken authentication) and API4 (resource consumption), UNVERIFIED. Product rule:
  INV-5 (not found and forbidden look the same), INV-8 (no crash), INV-9.
- Core: refusals are fixed. Tenant: the shared-access setting of the tenant (on/off), the voice provider.
- Place: 22 `lib/letflow/routers/shared_stock_access.ex::GET /qoimeks/:tenant_slug/balances` (`GET /balances`, `POST /movements`;
  `plug :authenticate`, rate limit `AuthAttemptLimit` at :74); 24 `shared_stock_access.ex`
  (`/catalog`, `/voice` where only the `/api` form is served: the non-api form of `/voice` answers 404);
  23 `lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/stock-workbook` (`POST /stock-workbook/check`: 2 MiB body 413, `xlsx_unreadable`,
  `header_missing`, `workbook_too_large`) and `POST /voice/draft` at `lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/voice/draft` (413 `audio_too_large`, 415
  `audio_format`, lib/letflow/modules/stock/voice_service.ex); 25 `/voice/draft-text` at `lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/voice/draft-text`.
- Acceptance: (22) no token / wrong token / another tenant slug answer the same body and nothing is written;
  (23) a non-xlsx body 422 `xlsx_unreadable`, an oversize body 413, audio of a wrong type 415; (24) the old
  address without the `/api` form 404 on `/voice`, six calls of the old address each refused or answered as
  the route table says (read the route table first, it is the row's "six calls"); (25) a typed draft with
  instructions inside the text (prompt injection) creates no document: the draft is only a proposal.
- Refusals: each step is ONE request that must be refused (no "then" joining a second request).
- Pitfalls: `uploads` need the runner's file-body step kind; if the runner lacks it, write NO partial file
  and list a runner task (rule of the walkthrough checklist). An auth failure counts toward `AuthAttemptLimit`
  (mode `:failures`): six failing calls from one address can answer 429 on the later calls; order steps so the
  assertion is "refused", not a fixed code. New route: none (no route-count pins move).

## NOTE FOR T-3778 (BP-STOCK-46b, inspection document)
VERDICT: READY, with a change of the row: the gate is code, not only QA state.
- Practice: goods-receipt inspection and quality hold (ISO 9001:2015 cl. 8.6 release of products, UNVERIFIED;
  GS1 / APICS CPIM receiving practice, UNVERIFIED). The document posts nothing (D-222 option B).
- Core: the document kind and its shape. Tenant: whether the type exists (`stock_inspection`), the role that
  inspects (`StockInspect`, administrators only, router.ex table line 46-47).
- Place: `lib/letflow/modules/stock/router.ex::GET /api/v1/modules/stock/reconcile` (`POST /inspections`), `documents.ex`,
  `lib/letflow/modules/stock/documents/inspection_shape.ex`, `documents/checks.ex`; 409 `definition_not_active` is returned by the
  document function when the tenant lacks the type (documents.ex area); the row cites router.ex, which is
  the docs table, not the check.
- Acceptance: (1) admin issues an inspection for an issued receipt: 201, document state issued, no posting task,
  balance unchanged; (2) `damaged_quantity` above the received quantity 422 `damaged_exceeds_received`; (3) a
  second inspection of the same receipt 422 `receipt_already_inspected`; (4) lines missing 422 `lines_incomplete`.
- Refusals: storekeeper has no `StockInspect` (refused); draft receipt 422 `receipt_not_issued`; unknown receipt
  422 `receipt_not_found`. The scenario must read the tenant first: if the type is missing, the file is
  `blocked_by` environment (T-2982 class), never PASS.
- Pitfalls: the receipt must be ISSUED, and a receipt cannot be cancelled with a pending post task
  (`posting_pending`), so the cleanup reverses or leaves the receipt per the BP-01 cleanup rule; an inspected
  receipt cannot be inspected again, so a re-run needs a fresh receipt. Map entry `BP-STOCK-46` is `partial`:
  set `scenario` and re-run `bp_doc.py stock`.

## NOTE FOR T-3809 (STOCK-55, place and org-unit drop-downs)
VERDICT: NEEDS A CHANGE OF THE ROW (two points).
- Practice: type-ahead combobox: WAI-ARIA Authoring Practices 1.2, Combobox pattern (UNVERIFIED section);
  WCAG 2.1 SC 4.1.2 name/role/value and 2.1.1 keyboard (UNVERIFIED wording); Nielsen, Usability Engineering
  (1993) on recognition over recall. Core: the search control. Tenant: which fields the label uses (code, name).
- Point 1: the screen does not use a shared searchable control. `web/src/components/ui/Select.tsx` is a
  native `<select>` with no search, so "search by name or code" means a new shared component or a datalist
  variant, not an edit of `LinesEditor.tsx` alone. That is a core UI change (a shared `ui/` component moves
  every screen's matrix): flag for the owner, with the three options: (a) a new `SearchSelect` in
  `components/ui/` used only by stock (customization point: label template), (b) a module setting that turns it
  on, (c) change `Select` for all. Recommendation: (a). Size ~450 is low for (a) with the 3-language matrix.
- Point 2: "item default place used": the field exists on the server (`catalog_item.default_location_id`,
  `lib/letflow/modules/stock/stock_workbook.ex`, `lib/letflow/modules/stock/old_app_reads.ex`) but `grep default_location web/src/modules/stock` finds
  nothing, so the web has no source for it yet; the item must be read through the entity query first.
- Place: drop-downs at `web/src/modules/stock/documents/LinesEditor.tsx` (place), `:180` (responsible), `DocumentForm.tsx`.
- Acceptance: typing a part of a code or a name narrows the list; keyboard selects; empty result shows a
  message; choosing an item pre-fills its default place when the line place is empty; labels exist in en/ru/kk.
- Pitfalls: web rules apply (matrix 1440/390, light/dark, en/ru/kk shots; `QueryStateBoundary` for new queries;
  nav and guard files untouched; no `#NNNN` in web/src); `client1-org-and-places.md` and D-231 are not in
  this tree: UNVERIFIED, read them before the build starts.
