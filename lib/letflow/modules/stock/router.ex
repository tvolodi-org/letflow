defmodule Letflow.Modules.Stock.Router do
  @moduledoc """
  Tenant isolation proof (T-1534): `test/letflow/modules/asset_stock_isolation_test.exs` lists every id route of this
  router and of its sibling and proves the uniform cross-tenant 404; `asset_stock_scope_exports_test.exs` proves hidden
  legs stay out of the scoped reader's files.

  REQ-687 / GH #3707: the read routes of module `stock`, mounted by `Letflow.Routers.Modules` at
  `/api/v1/modules/stock`. A thin layer over `Letflow.Ledger.authorize/3`, `balances/4`, `entries/3`
  and `reconcile/2`; no SQL here (boundary Rule 8).

  | Route | Permission | Ledger call | 200 body |
  |---|---|---|---|
  | `GET /balances` | `StockRead` | `authorize(:read)`, `balances/4` | `basis, ledger_id, cutoff_seq, as_of, timezone, filters, ledger_seq, next_cursor, coverage, rows` (+ `as_of_date` when asked) |
  | `GET /posting-rules` (REQ-836, decision 0090; no query key accepted) | `StockRead` | 200 `{"negative_balance": "allowed" \| "refused"}` for the caller's tenant (`PostingRules.negative_allowed?/1`, no SQL here); 404 as the other reads |
  | `GET /movements` | `StockRead` | `authorize(:read)`, `entries/3` | `rows, next_cursor` |
  | `GET /reconcile` | `StockReconcile` | `authorize(:reconcile)`, `reconcile/2` | `ledger_id, checked_through_seq, mismatches, gap_check, chain_check, audit_check, next_cursor` |

  REQ-713 / GH #3748 adds three more (`post` retries a lost posting start, `reverse` starts the reversal
  of a posted document, `cancel` cancels the issued version) and makes `issue` start the posting
  instance; see `Letflow.Modules.Stock.Documents.Posting`.

  T-3459 (stage 1 of D-224) adds `POST /documents/:id/withdraw` (`StockWithdraw`, body `{"reason"}`, at most 500
  characters, 200 document): the AUTHOR of a pending posting request takes it back (`Posting.withdraw/5`). Refusals:
  403 `not_request_author` (everybody else, an administrator included) or `service_principal`; 409 `document_posted`
  (use a reversal), `document_not_issued` (a draft, or already cancelled) or `request_not_pending`; 422
  `reason_required`, `reason_too_long`, `reason_invalid`; 404 outside the caller's tenant or unit and for an API token.

  REQ-712 / GH #3749 adds six document routes over `Letflow.Modules.Stock.Documents` (no SQL here):

  | Route | Permission | Ok |
  |---|---|---|
  | `POST /documents` | `StockPost` | 201 document (header `idempotency-key`: same key + same body replays the existing document, same key + different body is 409 `idempotency_key_reuse`, REQ-846) |
  | `PUT /documents/:id` | `StockPost` | 200 document (replaces the whole draft) |
  | `DELETE /documents/:id` | `StockPost` | 204 |
  | `POST /documents/:id/issue` | `StockPost` | 200 document (header `idempotency-key`: a retry of the same issue replays the document, a key used on another document is 409 `idempotency_key_reuse`, REQ-847) |
  | `POST /documents/:id/check` | `StockPost` | 200 `ok, lines` (opening only, writes nothing) |
  | `POST /documents/:id/post` | `StockPost` | 200 document (starts the posting instance; header `idempotency-key` as on issue: a retry replays the document, REQ-847) |
  | `POST /documents/:id/reverse` | `StockReverse` | 200 document (starts the reversal instance) |
  | `POST /documents/:id/cancel` | `StockReverse` | 200 document (state `cancelled`) |
  | `POST /quick-counts` (REQ-854; flat body: `org_unit_id`, `location_id`, `catalog_item_id`, `catalog_uom_id`, `counted_quantity` (0 allowed), `reason_code`, optional `catalog_lot_id`, `responsible_id`, `reason_text`) | `StockQuickCount` | 201 issued `quick_count` document (`book_quantity`, `counted_quantity`, `difference` on its line); 422 `count_in_progress` with `held_by`, 409 `definition_not_active` (also a missing document type on a pre-0.20 install); with the count rule OFF an interactive caller's own count is approved by the system in the same call and answers `posted` (T-2410) |
  | `POST /inspections` (T-3453; body `receipt_document_id`, optional `note` (500 bytes), `lines` of `line_no` and `damaged_quantity`, every receipt line once) | `StockInspect` (administrators only) | 201 issued `inspection` document (posts nothing itself; its issue starts the composite `stock_receive_inspect`, which posts the inspected receipt, T-3096); 422 shape reasons, `receipt_not_found`, `receipt_not_issued`, `receipt_already_inspected`, `line_not_in_receipt`, `lines_incomplete`, `damaged_exceeds_received`; at most 47 damaged lines, T-3095; 409 `definition_not_active` (the tenant has no `stock_inspection` document type yet) |
  | `GET /documents` (`kind`, `state`, `org_unit_id`, `number`, `limit`, `cursor`) | `StockRead` | 200 `rows, next_cursor`, 422 `invalid_filter` |
  | `GET /documents/:id` | `StockRead` | 200 document |

  `:id` is the id of the versioned document. The guard is `Letflow.Modules.Stock.Access`: an interactive
  tenant-wide principal only; an API token or a scoped principal gets the same 404 as a tenant without the
  module. Refusals: 404 (unknown, malformed or another tenant's id), 409 with a `reason`
  (`document_not_draft`, `definition_not_active`, `document_not_issued`, `document_cancelled`,
  `document_posted`, `posting_pending`, `document_not_posted`, `document_reversed`, `reversal_pending`,
  `posting_inconsistent`, `document_not_postable`: the post route on an inspection, T-3453, or on a `damaged_on_receipt` write-off, T-3095), 422 with a `reason` (shape reasons, `invalid_filter`, the issue checks,
  `reason_invalid`, `reason_required`, `reason_too_long`), 503 `busy`.

  Both read routes take `format=json|xlsx` (REQ-728 / GH #3772; default `json`). `xlsx` renders the same
  body through `Letflow.Modules.Stock.XlsxExport` (one page per file, a `report` sheet with the time basis);
  any other value is 422 `invalid_filter` before the ledger is read.

  The list of documents takes the query key `number` (T-5112, BP-STOCK-14): a part of the number a
  reader sees (`Letflow.Documents.number_label/3`), 1..40 characters after trimming, matched
  case-insensitively. A draft has no number yet and is never found by it. A key that is not one of the
  six above is 422 `invalid_filter`.

  The tenant comes only from `conn.assigns.scoped_opts` (through `authorize/3`); a tenant key in the
  query is refused 422 `invalid_filter` and never read. `authorize/3` runs first: a caller who may not
  read gets the same 404 as an unknown path (INV-5) and never learns which query keys exist.

  Scoped readers (REQ-682, P25): `authorize/3` serves a reader granted on org units; balances and
  movements then hold the rows of those units only (the filter runs inside the core statement).
  The query key `scope_subtree` (one org unit id P) narrows both routes to the subtree of P;
  `/balances` then carries `coverage`: `complete` or `visible_only`. A client shows `visible_only`
  as "your units in P", never as the total of P. A movement leg in a hidden unit is passed through
  as the core returns it: `leg_no, quantity, unit_ref, masked: true` and nothing else
  (`Views.stock_movement_leg/1`). Without a subtree filter `coverage` is `null`. `reconcile` stays
  tenant-wide only.

  `GET /balances?as_of_date=YYYY-MM-DD[&cutoff_seq=N]` (REQ-704) answers the balance at the end of that
  day in the tenant time zone through `Ledger.balances_on_date/5`; without `cutoff_seq` the cutoff is
  the current posting counter, stated in `cutoff_seq`. It is refused with `basis` or `as_of`.

  Refusals: 422 `invalid_filter` / `cutoff_in_future` / `as_of_date_in_future` / `invalid_timezone` / `run_expired`, 409 `reconcile_busy`, 503
  `ledger_read_timeout` (a statement timeout 57014 of the core). Each carries only the extension key
  `reason`. The optional app env `:stock_reconcile_statement_timeout_ms` (1..10000, unset everywhere
  but a test) can only lower the reconcile statement timeout; it is the seam that lets a test force 57014.
  The renderer idioms are copied from `Letflow.Modules.Codes.Router`.

  ## Voice draft (REQ-741, GH #3879; `Letflow.Modules.Stock.VoiceService`)

  | Route | Permission | Ok |
  |---|---|---|
  | `POST /voice/draft` (multipart `audio` m4a or WebM up to 10 MB, `lang` `ru` or `kk`, optional `kind` of the open form) | `StockPost` | 200 `kind, items, location, to_location, quantity, transcript, dropped` |
  | `POST /voice/transcribe` (T-3657; multipart `audio`, `lang` `ru` or `kk`, `target` `location`, `item`, `org_unit`, `responsible`, `supplier` or `note`; no model call, nothing kept) | `StockPost` | 200 `transcript, match` (`code`, `name`, `none`), `candidates` (at most 5: `id, code, name, score`, only records the caller may list) |
  | `POST /voice/documents/:id/post-intent` (T-3580, POST BY VOICE; multipart `audio`, `lang`; saves nothing; needs the company switch ON and `StockApprove`) | `StockPost` | 200 `action`, `summary` (from the stored draft), `spoken`, one-time `token`, `confirmation_id`, `expires_in` 60; 422 `voice_post_off`, `not_a_post_command`, `document_not_draft`, `too_many_lines`, the issue reasons; 403 `post_not_permitted` |
  | `POST /voice/documents/:id/post-direct` (T-4084; typed "Провести", no audio, no token, no company switch; needs `StockApprove`; header `idempotency-key`) | `StockPost` | 200 `outcome` (`posted`, `issued_not_posted` with `reason`, e.g. `waits_for_approval` for a four-eyes document, `refused`), `by` `typed`; 403 `post_not_permitted`; 404; 422 `document_not_draft` |
  | `POST /voice/documents/:id/post-confirm` (T-3580; `token` and audio `audio`+`lang` or JSON `by: "button"`) | `StockPost` | 200 `outcome` (`posted`, `issued_not_posted`, `cancelled`, `refused`), `reason`, `by`; a repeat returns the first outcome; 404 for an unknown, foreign or other user's token; 422 `confirmation_expired` |
  | `POST /voice/draft-text` (JSON `text`, optional `lang`, optional `kind` of the open form) | `StockPost` | 200 the same body |

  Same guard as the document routes (`Access`). Read only: nothing is stored. Refusals carry `reason`
  (and `source` `speech` or `llm` for a provider step): 413 `audio_too_large`, 415 `audio_format`, 422
  `field_invalid` / `field_not_allowed` / `bad_language`, 502/504 provider failures, 503 `speech_off`.
  Model step off answers 200 with `notice: "llm_off"`.

  ## Count orders (REQ-700, GH #3737; `Letflow.Modules.Stock.Counts`)

  | Route | Permission | Ok |
  |---|---|---|
  | `POST /counts` | `StockCountOrder` | 201 order view |
  | `PUT /counts/:id` (whole-document replace of a draft: header, `location_ids`, `member_employee_ids`) | `StockCountOrder` | 200 |
  | `POST /counts/:id/issue`, `POST /counts/:id/cancel` (empty body) | `StockCountOrder` | 200 |
  | `GET /counts` (`status`, `org_unit_id`, `limit`, `cursor`) | `StockRead` | 200 `rows, next_cursor` |
  | `GET /counts/:id` | `StockRead` | 200 order view |
  | `GET /counts/:id/document` | `StockRead` | 200 issued summary, no content bytes |
  | `GET /counts/:id/paperwork/:kind[?lang=ru\|kk\|en]` (`kind` exactly `order`, `sheet` or `differences`) | `StockRead` | 200 `.xlsx` of the issued document (labels and times localized with `lang`, snake_case keys without), 422 `document_not_issued` or `invalid_lang` |
  | `GET /documents/:id/print[?lang=ru\|kk\|en]` (REQ-737; the plain act of an issued receipt, issue or write-off (`DocumentPrint.build/3`, T-4857) and of an issued transfer, hand over or return (`FormPrint.build_marked/5 (tenant:)`, the shipped layout, T-4733); `lang` default `ru`; with `form=z2&format=pdf\|docx&lang=ru\|kk` the official form Z-2 / Q-2 of an issued `issue`, T-1416; `form=z5` the form Z-5 / Q-5 of an issued `transfer`, `hand_over` or `return`, T-1417/T-1959; `form=z1` the form Z-1 / Қ-1 of an issued or posted `receipt`, T-1912; `form=z6` the form Z-6 / Қ-6 of an issued or posted `write_off`, T-1914) | `StockRead` | 200 `application/pdf` (or `.docx`) of the issued version, 404 as `GET /documents/:id`, 422 `invalid_lang`, `invalid_form`, `invalid_format`, `print_not_available`, `document_not_issued`, `pdf_own_template` (every official-form route: a PDF while the company's own template is usable); `print_unsupported_character`; `format=docx` without `form` answers the Word file of a two-sided act; the two headers of REQ-943 (`x-letflow-template-layout`, `x-letflow-own-template`; print: `FormPrint.build_marked/5 (tenant:)`): a docx print of a company copy that no longer passes the check answers 200 with the standard layout and the headers say `standard-fallback`/`outdated` (no 422); a docx print of a copy that cannot be checked (the scanner is unavailable) is a 500 with no bytes, and the PDF of that copy still prints |
  | `GET /stock-card/print?sku&location[&lot]&format=pdf\|docx&lang=ru\|kk` (T-1417; official form Z-3 / Q-3, the stock card of one item at one place, from the ledger movements the caller may read) | `StockRead` | 200 `application/pdf` (or `.docx`), 404 when the caller sees no movement (absent and hidden look the same), 422 `invalid_filter`, `invalid_format`, `invalid_lang`, `card_too_long` (more than 1000 entries), `pdf_own_template`; `print_unsupported_character`; the two headers of REQ-943 (`x-letflow-template-layout`, `x-letflow-own-template`; print: `FormPrint.build_marked/5 (tenant:)`): a docx print of a company copy that no longer passes the check answers 200 with the standard layout and the headers say `standard-fallback`/`outdated` (no 422); a docx print of a copy that cannot be checked (the scanner is unavailable) is a 500 with no bytes, and the PDF of that copy still prints |
  | `GET /stock-sheet/print?location&from&to&format=pdf\|docx&lang=ru\|kk` (T-1925; official form Z-7 / Q-7, the stock balances sheet of one location for one period: opening, income, expense, closing per item, from the ledger movements the caller may read) | `StockRead` | 200 `application/pdf` (or `.docx`), 404 when the caller sees no movement (absent and hidden look the same), 422 `invalid_filter`, `invalid_period`, `period_in_future`, `invalid_format`, `invalid_lang`, `sheet_too_long` (more than 5000 entries or 1000 rows), `pdf_own_template`; `print_unsupported_character`; the two headers of REQ-943 (`x-letflow-template-layout`, `x-letflow-own-template`; print: `FormPrint.build_marked/5 (tenant:)`): a docx print of a company copy that no longer passes the check answers 200 with the standard layout and the headers say `standard-fallback`/`outdated` (no 422); a docx print of a copy that cannot be checked (the scanner is unavailable) is a 500 with no bytes, and the PDF of that copy still prints |
  | `POST /stock-workbook/check?org_unit_id=` (REQ-884; an `.xlsx` body in the Qoimeks layout checked against the stock of one org unit, `StockWorkbookImport.check/3`, writes nothing; `docs/runbooks/stock-workbook-import.md`) | `StockRead` | 200 `sheet, rows_read, remarks, changes, unchanged_count, too_many_changes`, 404 for a scoped reader, 422 `org_unit_required`, `org_unit_not_found`, `invalid_filter`, `xlsx_unreadable`, `header_missing`, `workbook_too_large`, 413 over the 2 MiB body |
  | `GET /approval-access` (decision 0093 F2; writes nothing: does the caller hold the permission that the stock approve, post and reverse task nodes require) | `StockApprove` (administrators only, not the storekeeper) | 200 `can_approve: true`, 403 without the permission, 404 for a scoped caller |
  | `POST /stock-workbook/apply?org_unit_id=` (REQ-885; loads the checked workbook, writes a stock_quick_count document; `StockWorkbookImport.check_for_apply/3`, `Documents.workbook_apply/6`; `docs/runbooks/stock-workbook-import.md`) | `StockWorkbookApply` (T-2239: administrators only, not the storekeeper) | 201 `document_id, number, lines, remarks, approve_task_id`, 200 `applied false, changes 0, remarks` when no change, 404 for a scoped reader, 422 `org_unit_required`, `org_unit_not_found`, `invalid_filter`, `xlsx_unreadable`, `header_missing`, `workbook_too_large`, `too_many_changes`, `count_in_progress`, 409 `definition_not_active` (also a missing document type on a pre-0.20 install), 413 over the 2 MiB body |
  | `GET /stock-workbook/imports` (REQ-886; lists the last 50 workbook loads, `Documents.workbook_imports/2`, no query key) | `StockRead` | 200 `rows` (each `document_id, number, created_at, created_by, created_by_label, file_name, sheet, lines, remarks_count, state, reversal_pending`), 404 for a scoped reader, 422 `invalid_filter` (any query key) |
  | `POST /stock-workbook/imports/:id/cancel` (REQ-886; cancels or starts the reversal of a workbook load, `Documents.workbook_cancel/7`; body `{reason: text}`) | `StockReverse` | 200 `{action: "cancelled", lines: N}` (before approval) or `{action: "reverse_pending", lines: N}` (after posting), 404 for unknown/non-workbook/cross-tenant id, 409 `reversal_pending`, 422 `import_already_cancelled`, `reason_required`, `reason_too_long` |
  | `GET /minimums` (T-4225, BP-STOCK-56, D-269; the minimum per item and place with `on_hand`, `shortfall`, `below`; `?below=true` keeps the pairs under their minimum; `Minimums.list/2`; tenant-wide only) | `StockRead` | 200 `rows, cutoff_seq, count`, 404 for a scoped reader, 422 `invalid_filter` |
  | `PUT /minimums` (T-4225; body `{sku, location, minimum}`, upsert of the pair, `Minimums.put/3`) and `DELETE /minimums/:id` | `StockPost` | 200 the row / 204, 404 for a scoped caller, an unknown id or an item or place of another company, 422 `field_invalid`, `minimum_invalid`, `master_inactive`, `too_many_minimums` |
  | `GET /conclusions` and `GET /conclusions/:id` (T-4600, BP-STOCK-57; `ConclusionReads`; tenant-wide only; query `kind`, `state` (default hides cancelled, `all` shows them), `validity`, `item`, `search`, `sort`, `dir`, `page`, `limit`; validity is computed on the day of the tenant, `ending` = the end date within 30 days) | `StockRead` | 200 `rows, total, page, limit` / the conclusion with `validity`, `items`, `history`, `history_truncated`; 404 for a scoped reader, an unknown or other-company id; 422 `invalid_filter` |
  | `POST /conclusions`, `PUT /conclusions/:id`, `POST /conclusions/:id/register`, `DELETE /conclusions/:id` (T-4599, BP-STOCK-57; the import and export conclusion register, `Conclusions`; tenant-wide only; a draft is replaced and deleted, a registered conclusion changes only `issued_by` and `note`) | `StockPost` | 201 on create, 200 the conclusion, 204 on delete; 404 for a scoped caller, an unknown id and an unknown, inactive or other-company item; 409 `conclusion_duplicate`, `conclusion_registered`, `conclusion_cancelled`, `definition_not_active`; 422 `field_invalid`, `field_not_allowed`, `validity_order`, `item_duplicate`, `no_items` (each with `field`) |
  | `POST /conclusions/:id/cancel` (T-4599; body `{reason}`, at most 500 bytes) | `StockReverse` | 200 the conclusion (state `cancelled`); 409 `conclusion_not_registered`, `conclusion_cancelled`; 422 `reason_required`, `reason_too_long` |
  | `GET /conclusions/:id/attachments`, `POST /conclusions/:id/attachments` (multipart, the part is named `file`), `PUT /conclusions/:id/attachments/:attachment_id`, `DELETE /conclusions/:id/attachments/:attachment_id`, `GET /conclusions/:id/attachments/:attachment_id/content` (T-4908, BP-STOCK-59, X4 slice X1; the files kept with a conclusion -- the scan of the paper the authority gave; `ConclusionAttachments` over the core attachment service; tenant-wide only) | `StockRead` (the list and the bytes), `StockPost` (add, replace, delete) | 200 the list, 201 the file, 200 the file, 204, 200 the bytes; 404 for a scoped caller, an unknown conclusion and a file of another conclusion; 409 `conclusion_registered`, `conclusion_cancelled`, `photo_locked`; 422 `file_required`, `field_not_allowed`, `document_too_large`, `document_type_not_allowed`, `document_malformed`, `file_name_invalid`, `owner_cap_reached`; 429 `upload_rate_exceeded`; 503 `scan_unavailable` |
  | `GET /stock-workbook` (REQ-865; the whole current stock in the Qoimeks import layout, `Letflow.Modules.Stock.StockWorkbook.build/1`; no query key accepted) | `StockRead` | 200 `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet` `stock-YYYY-MM-DD.xlsx`, 404 when the caller is a scoped reader (a full tenant-wide reader is required; a hidden unit's stock would otherwise appear as zero), 422 `invalid_filter` (any query key), `workbook_too_large` (more than 10 000 data rows) |
  | `GET /counts/:id/print/:kind[?lang=ru\|kk\|en]` (REQ-736; `kind` as above, `lang` default `ru`; with `form=inv18` on `differences` or `form=inv10` on `sheet` and `format=pdf\|docx&lang=ru\|kk` the official form Inv-18 / Tug-18 or Inv-10 / Tug-10, T-1418) | `StockRead` | 200 `application/pdf` (or `.docx`) of the issued document, 422 `invalid_lang`, `invalid_form`, `invalid_format`, `document_not_issued`, `print_too_large`, `pdf_own_template` (official forms); `print_unsupported_character`; the two headers of REQ-943 (`x-letflow-template-layout`, `x-letflow-own-template`; print: `FormPrint.build_marked/5 (tenant:)`): a docx print of a company copy that no longer passes the check answers 200 with the standard layout and the headers say `standard-fallback`/`outdated` (no 422); a docx print of a copy that cannot be checked (the scanner is unavailable) is a 500 with no bytes, and the PDF of that copy still prints; T-1905: `kind` `worksheet` (also on `paperwork/:kind`, xlsx) with `expected=0\|1` prints the count worksheet of an `ordered` or `counting` order, 422 `worksheet_not_available`, `invalid_expected`, `ledger_read_not_allowed`, `ledger_read_failed`, `count_too_large` |

  The scope is the caller's allowed org-unit set for the route permission (`Scope.allowed_set/2`),
  so a scoped caller gets the same 404 for an order of another unit as for an unknown id. When the
  tenant's scope enforcement is `on`, the default-class route answers a scoped caller 403 first.
  REQ-701 / GH #3736 adds seven routes over `Letflow.Modules.Stock.CountSheet` (the count sheet):

  | Route | Permission | Ok |
  |---|---|---|
  | `POST /counts/:id/open` (empty body; `Ledger.authorize(:read)` here, a refusal is 404) | `StockCountRecord` | 200 order view |
  | `GET /counts/:id/lines` (`limit`, `cursor`) | `StockRead` | 200 `rows, next_cursor` |
  | `PUT /counts/:id/lines/:line_no/count` (body exactly `counted_quantity`, a decimal string) | `StockCountRecord` | 200 line |
  | `POST /counts/:id/surplus-lines` | `StockCountRecord` | 201 line |
  | `POST /counts/:id/scan` (REQ-716; body `scanned_text`, `location_id`, `scan_id`) | `StockCountRecord` | 200 line with `duplicate`, or `kind: location` |
  | `GET /counts/:id/entries` (`limit`, `cursor`) | `StockRead` | 200 `rows, next_cursor` |
  | `POST /counts/:id/close` (empty body) | `StockCountRecord` | 200 order view |
  | `GET /counts/:id/sheet-document` | `StockRead` | 200 issued summary, no content bytes |

  Extra refusal reasons: `not_commission_member`, `count_not_due`, `line_not_found`, `lines_uncounted`,
  `location_not_in_count`, `item_inactive`, `unit_invalid`, `lot_invalid`, `count_line_exists`,
  `count_too_large`, `ledger_read_failed`. Opening needs a tenant-wide reader: any other principal is 404.

  REQ-717 / GH #3764 adds five routes over `Letflow.Modules.Stock.CountDifferences` (signing and the
  differences sheet; the posting is REQ-718):

  | Route | Permission | OK |
  |---|---|---|
  | `POST /counts/:id/sheet-signatures` (body exactly `signer_employee_ids`) | `StockCountRecord` | 200 order view |
  | `POST /counts/:id/differences` (empty body) | `StockCountRecord` | 200 order view |
  | `POST /counts/:id/differences-signatures` (body exactly `signer_employee_ids`) | `StockCountRecord` | 200 order view |
  | `GET /counts/:id/differences` | `StockRead` | 200 number, version, hash, `lines` |
  | `GET /counts/:id/signatures` | `StockRead` | 200 `rows` |

  REQ-718 / GH #3763 adds four routes over `Letflow.Modules.Stock.CountPosting` (the posting of a signed count,
  built without the count freeze, assumption D-086):

  | Route | Permission | Ok |
  |---|---|---|
  | `POST /counts/:id/post` (empty body) | `StockPost` | 200 order view (starts the posting instance) |
  | `POST /counts/:id/reverse` (`reason_code`, `reason_text`) | `StockReverse` | 200 order view (starts the reversal instance) |
  | `POST /counts/:id/posting-record` (empty body) | `StockCountRecord` | 200 order view, status `posted` |
  | `GET /counts/:id/posting-document` | `StockRead` | 200 issued summary, no content bytes |

  `GET /counts/:id` also carries the posting fields (`posting_state`, `entry_id`, `posting_check` ...) of a `signed` or
  `posted` count. Conflicts (409): `posting_pending`, `count_posted`, `count_not_posted`, `count_reversed`,
  `reversal_pending`, `posting_inconsistent`, `definition_not_active`, `posting_record_exists`; 422: `no_differences`,
  `reason_invalid`, `not_chair`, `count_state_invalid`.

  Extra refusal reasons: `not_chair`, `signers_incomplete`, `sheet_already_signed`, `sheet_not_signed`,
  `differences_already_issued`, `differences_not_issued`, `differences_too_many`, `count_window_expired`.

  A refusal is 422 with `extensions.reason` (`count_state_invalid`, `count_scope_not_linked`,
  `count_scope_overlaps`, `count_scope_incomplete`, `count_too_long`, `org_unit_inactive`,
  `employee_inactive`, `chair_without_user`, `not_chair`, `field_not_allowed`, `field_invalid`,
  `shortage_exceeds_balance`).
  """

  use Letflow.Api.AuthorizedRouter

  require Logger

  alias Letflow.Api.Error
  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Api.Validation
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.PrintHeaders
  alias Letflow.Idempotency
  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Ledger
  alias Letflow.Modules.RouterKit
  alias Letflow.Modules.Stock.Access
  alias Letflow.Modules.Stock.ConclusionAttachments
  alias Letflow.Modules.Stock.ConclusionReads
  alias Letflow.Modules.Stock.Conclusions
  alias Letflow.Modules.Stock.Counts
  alias Letflow.Modules.Stock.CountPaperworkSource
  alias Letflow.Modules.Stock.CountPrint
  alias Letflow.Modules.Stock.CountWorksheet
  alias Letflow.Modules.Stock.DocumentPrint
  alias Letflow.Modules.Stock.DocumentPrintSource
  alias Letflow.Modules.Stock.DocumentNumbers
  alias Letflow.Modules.Stock.Documents
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Modules.Stock.FormAct
  alias Letflow.Modules.Stock.FormCountInv10
  alias Letflow.Modules.Stock.FormCountInv18
  alias Letflow.Modules.Stock.FormZ1
  alias Letflow.Modules.Stock.FormZ2
  alias Letflow.Modules.Stock.FormZ3
  alias Letflow.Modules.Stock.FormZ5
  alias Letflow.Modules.Stock.FormZ6
  alias Letflow.Modules.Stock.FormZ7
  alias Letflow.Modules.Stock.Minimums
  alias Letflow.Modules.Stock.PostingRules
  alias Letflow.Modules.Stock.VoicePost
  alias Letflow.Modules.Stock.StockCardSource
  alias Letflow.Modules.Stock.StockSheetSource
  alias Letflow.Modules.Stock.StockWorkbook
  alias Letflow.Modules.Stock.StockWorkbookImport
  alias Letflow.Modules.Stock.Views
  alias Letflow.Modules.Stock.VoiceService
  alias Letflow.Modules.Stock.XlsxExport
  alias Letflow.TenantProvisioning

  @ledger "stock"
  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
  @slots ~w(sku location org_unit responsible lot)
  @optional_empty ~w(responsible lot)
  @text_filters ~w(cause document_type document_id correlation_id)
  @balance_keys ~w(basis cutoff_seq as_of as_of_date limit cursor format scope_subtree) ++ @slots
  @movement_keys ~w(from_seq to_seq limit cursor format scope_subtree) ++ @slots ++ @text_filters
  @card_keys ~w(sku location lot format lang)
  @sheet_keys ~w(location from to format lang)
  # T-1416/T-1417/T-1912/T-1914/T-1959: the official forms printed from a document: kinds it may print, mapper, file suffix.
  @document_forms %{
    "z1" => {["receipt"], &FormZ1.data/2, "_Z-1"},
    "z2" => {["issue"], &FormZ2.data/2, "_Z-2"},
    "z5" => {["transfer", "hand_over", "return"], &FormZ5.data/2, "_Z-5"},
    "z6" => {["write_off"], &FormZ6.data/3, "_Z-6"}
  }

  authz_get "/balances", :StockRead do
    with_read(conn, fn conn, authorized ->
      with {:ok, params} <- params(conn, @balance_keys),
           {:ok, format} <- format(params),
           {:ok, basis} <- basis(params),
           {:ok, filters} <- slot_filters(params),
           {:ok, filters} <- subtree_filter(params, filters),
           {:ok, page} <- RouterKit.page(params, :text) do
        # Zero-quantity rows stay out of the JSON, the screen and the xlsx (not an HTTP parameter).
        page = Map.put(page, :nonzero, true)

        case read_balances(authorized, basis, filters, page) do
          {:ok, report} ->
            body = balances_body(report)

            respond(conn, format, body, "stock-balances.xlsx", fn -> XlsxExport.balances(body) end)

          {:error, reason} ->
            refuse(conn, reason)
        end
      else
        {:error, reason} -> refuse(conn, reason)
      end
    end)
  end

  # REQ-836: the stock forms learn here whether the tenant allows a balance below zero (the core
  # settings route needs the admin permission). The answer is one word per tenant, never a balance.
  authz_get "/posting-rules", :StockRead do
    with_read(conn, fn conn, authorized ->
      case params(conn, []) do
        {:ok, _params} ->
          answer =
            if PostingRules.negative_allowed?(authorized.prefix), do: "allowed", else: "refused"

          Response.ok(conn, %{negative_balance: answer})

        {:error, reason} ->
          refuse(conn, reason)
      end
    end)
  end

  authz_get "/movements", :StockRead do
    with_read(conn, fn conn, authorized ->
      with {:ok, params} <- params(conn, @movement_keys),
           {:ok, format} <- format(params),
           {:ok, filters} <- entry_filters(params),
           {:ok, filters} <- movement_slot_filter(params, filters),
           {:ok, filters} <- subtree_filter(params, filters),
           {:ok, page} <- RouterKit.page(params, :integer) do
        case Ledger.entries(authorized, filters, page) do
          {:ok, %{rows: rows, next_cursor: next}} ->
            body = %{
              rows:
                DocumentNumbers.put_numbers(
                  authorized.prefix,
                  Enum.map(rows, &Views.stock_movement/1)
                ),
              next_cursor: if(next, do: Integer.to_string(next))
            }

            respond(conn, format, body, "stock-movements.xlsx", fn ->
              XlsxExport.movements(body, filters)
            end)

          {:error, reason} ->
            refuse(conn, reason)
        end
      else
        {:error, reason} -> refuse(conn, reason)
      end
    end)
  end

  # T-1417 (E5c): the stock card (official form Z-3 / Q-3) of one item at one place, built from the
  # ledger movements the caller may read. Same guard as `/movements`.
  authz_get "/stock-card/print", :StockRead do
    with_read(conn, fn conn, authorized ->
      with {:ok, params} <- params(conn, @card_keys),
           {:ok, format} <- form_format(params["format"]),
           {:ok, lang} <- form_lang(params["lang"]),
           {:ok, filters} <- slot_filters(Map.take(params, ["sku", "location", "lot"])),
           true <- Map.has_key?(filters, "sku") and Map.has_key?(filters, "location"),
           {:ok, card} <-
             StockCardSource.read(
               authorized,
               filters["sku"],
               filters["location"],
               non_empty(filters["lot"]),
               lang
             ),
           {:ok, bin, marks} <-
             FormPrint.build_marked("z3", FormZ3.data(card), lang, format,
               tenant: authorized.prefix,
               actor_id: actor_id(conn),
               localize: fn code ->
                 case StockCardSource.read(
                        authorized,
                        filters["sku"],
                        filters["location"],
                        non_empty(filters["lot"]),
                        code
                      ) do
                   {:ok, again} -> FormZ3.data(again)
                   _ -> FormZ3.data(card)
                 end
               end
             ) do
        {type, ext} = form_type(format)
        code = card.header.nom |> to_string()

        send_binary(
          conn,
          bin,
          type,
          CountPaperworkSource.file_name("stock-card_#{code}_Z-3", ext),
          marks
        )
      else
        {:invalid, reason} -> unprocessable(conn, reason)
        false -> refuse(conn, :invalid_filter)
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :card_too_long} -> unprocessable(conn, "card_too_long")
        {:error, reason} -> form_failure(conn, reason)
      end
    end)
  end

  # T-1925: the stock balances sheet (official form Z-7 / Q-7) of one location for one period, built
  # from the ledger movements the caller may read. Same guard as `/movements`.
  authz_get "/stock-sheet/print", :StockRead do
    with_read(conn, fn conn, authorized ->
      with {:ok, params} <- params(conn, @sheet_keys),
           {:ok, format} <- form_format(params["format"]),
           {:ok, lang} <- form_lang(params["lang"]),
           {:ok, filters} <- slot_filters(Map.take(params, ["location"])),
           true <- Map.has_key?(filters, "location"),
           {:ok, from, to} <- sheet_period(params),
           {:ok, sheet} <- StockSheetSource.read(authorized, filters["location"], from, to, lang),
           {:ok, bin, marks} <-
             FormPrint.build_marked("z7", FormZ7.data(sheet), lang, format,
               tenant: authorized.prefix,
               actor_id: actor_id(conn),
               localize: fn code ->
                 case StockSheetSource.read(authorized, filters["location"], from, to, code) do
                   {:ok, again} -> FormZ7.data(again)
                   _ -> FormZ7.data(sheet)
                 end
               end
             ) do
        {type, ext} = form_type(format)
        code = sheet.header.location_code |> to_string()

        send_binary(
          conn,
          bin,
          type,
          CountPaperworkSource.file_name("stock-sheet_#{code}_#{from}_#{to}_Z-7", ext),
          marks
        )
      else
        {:invalid, reason} -> unprocessable(conn, reason)
        false -> refuse(conn, :invalid_filter)
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :sheet_too_long} -> unprocessable(conn, "sheet_too_long")
        {:error, :period_in_future} -> unprocessable(conn, "period_in_future")
        {:error, reason} -> form_failure(conn, reason)
      end
    end)
  end

  # REQ-886 / GH #4605: the list of workbook loads.
  authz_get "/stock-workbook/imports", :StockRead do
    with_read(conn, fn conn, authorized ->
      with :ok <- full_reader(authorized),
           {:ok, _} <- no_params(conn),
           {:ok, rows} <- Documents.workbook_imports(authorized.prefix, authorized) do
        Response.ok(conn, %{"rows" => rows})
      else
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :invalid_filter} -> refuse(conn, :invalid_filter)
      end
    end)
  end

  # REQ-886 / GH #4605: cancel or start the reversal of a workbook load. Tenant-wide only
  # (scoped principals get the same 404 as an unknown path via `with_access`).
  authz_post "/stock-workbook/imports/:id/cancel", :StockReverse do
    with_access(conn, :reverse, fn conn, access ->
      authorized = read_authorized(conn)
      fetch = fn prefix, id -> Documents.fetch(prefix, id, authorized) end
      activator = Letflow.Api.Context.activator(conn)

      result =
        Documents.workbook_cancel(
          access.prefix,
          conn.params["id"],
          body(conn),
          access.actor_id,
          authorized,
          activator,
          fetch
        )

      case result do
        {:ok, answer} ->
          Response.ok(conn, answer)

        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :reversal_pending} ->
          problem(conn, Error.conflict("request refused"), "reversal_pending")

        {:error, :import_already_cancelled} ->
          unprocessable(conn, "import_already_cancelled")

        {:error, {:unprocessable, reason}} when is_atom(reason) ->
          unprocessable(conn, Atom.to_string(reason))

        {:error, reason} ->
          refuse_document(conn, reason)
      end
    end)
  end

  # T-4225 / BP-STOCK-56 / D-269: the minimum quantity per item and place, and the low-stock list.
  # Tenant-wide holders only (the rows carry no org-unit scope): a scoped caller gets the uniform 404.
  authz_get "/minimums", :StockRead do
    with_read(conn, fn conn, authorized ->
      with :ok <- full_reader(authorized),
           {:ok, below?} <- minimums_filter(conn),
           {:ok, answer} <- Minimums.list(authorized, below?) do
        Response.ok(conn, answer)
      else
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :invalid_filter} -> refuse(conn, :invalid_filter)
        {:error, :ledger_read_failed} -> unprocessable(conn, "ledger_read_failed")
        {:error, _} -> Response.internal_error(conn)
      end
    end)
  end

  authz_put "/minimums", :StockPost do
    with_access(conn, :post, fn conn, access ->
      case Minimums.put(access.prefix, body(conn), access.actor_id) do
        {:ok, row} -> Response.ok(conn, row)
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :field_invalid} -> unprocessable(conn, "field_invalid")
        {:error, :minimum_invalid} -> unprocessable(conn, "minimum_invalid")
        {:error, :master_inactive} -> unprocessable(conn, "master_inactive")
        {:error, :too_many_minimums} -> unprocessable(conn, "too_many_minimums")
        {:error, _} -> Response.internal_error(conn)
      end
    end)
  end

  authz_delete "/minimums/:id", :StockPost do
    with_access(conn, :post, fn conn, access ->
      case Minimums.delete(access.prefix, conn.params["id"]) do
        :ok -> Response.no_content(conn)
        {:error, :not_found} -> Response.not_found(conn)
      end
    end)
  end

  # T-4600 / BP-STOCK-57: the import and export conclusion register, read side. Tenant-wide holders only.
  authz_get "/conclusions", :StockRead do
    with_read(conn, fn conn, authorized ->
      with :ok <- full_reader(authorized),
           %{} = query <- list_params(conn),
           {:ok, answer} <-
             ConclusionReads.list(authorized.prefix, query, tenant_today(authorized.prefix)) do
        Response.ok(conn, answer)
      else
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :invalid_filter} -> refuse(conn, :invalid_filter)
      end
    end)
  end

  authz_get "/conclusions/:id", :StockRead do
    with_read(conn, fn conn, authorized ->
      with :ok <- full_reader(authorized),
           {:ok, _} <- no_params(conn),
           {:ok, view} <-
             ConclusionReads.get(
               authorized.prefix,
               conn.params["id"],
               tenant_today(authorized.prefix)
             ) do
        Response.ok(conn, view)
      else
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :invalid_filter} -> refuse(conn, :invalid_filter)
      end
    end)
  end

  # T-4599 / BP-STOCK-57: the import and export conclusion register, write side. Tenant-wide holders only.
  authz_post "/conclusions", :StockPost do
    with_access(conn, :post, fn conn, access ->
      access.prefix
      |> Conclusions.create(body(conn), access.actor_id)
      |> conclusion_answer(conn, 201)
    end)
  end

  authz_put "/conclusions/:id", :StockPost do
    with_access(conn, :post, fn conn, access ->
      access.prefix
      |> Conclusions.update(conn.params["id"], body(conn), access.actor_id)
      |> conclusion_answer(conn, 200)
    end)
  end

  authz_post "/conclusions/:id/register", :StockPost do
    with_access(conn, :post, fn conn, access ->
      access.prefix
      |> Conclusions.register(conn.params["id"], body(conn), access.actor_id)
      |> conclusion_answer(conn, 200)
    end)
  end

  authz_post "/conclusions/:id/cancel", :StockReverse do
    with_access(conn, :reverse, fn conn, access ->
      access.prefix
      |> Conclusions.cancel(conn.params["id"], body(conn), access.actor_id)
      |> conclusion_answer(conn, 200)
    end)
  end

  authz_delete "/conclusions/:id", :StockPost do
    with_access(conn, :post, fn conn, access ->
      access.prefix
      |> Conclusions.delete(conn.params["id"], access.actor_id)
      |> conclusion_answer(conn, 204)
    end)
  end

  # T-4908 / BP-STOCK-59 (X4 slice X1): the files kept with a conclusion. Tenant-wide holders only,
  # the same rules as the register itself (design docs/bp/stock/conclusions-x4-attachment.md).
  authz_get "/conclusions/:id/attachments", :StockRead do
    with_access(conn, :read, fn conn, access ->
      ConclusionAttachments.list(conn, access)
    end)
  end

  authz_post "/conclusions/:id/attachments", :StockPost do
    with_access(conn, :post, fn conn, access ->
      ConclusionAttachments.upload(conn, access)
    end)
  end

  authz_put "/conclusions/:id/attachments/:attachment_id", :StockPost do
    with_access(conn, :post, fn conn, access ->
      ConclusionAttachments.replace(conn, access, conn.params["attachment_id"])
    end)
  end

  authz_delete "/conclusions/:id/attachments/:attachment_id", :StockPost do
    with_access(conn, :post, fn conn, access ->
      ConclusionAttachments.delete(conn, access, conn.params["attachment_id"])
    end)
  end

  authz_get "/conclusions/:id/attachments/:attachment_id/content", :StockRead do
    with_access(conn, :read, fn conn, access ->
      ConclusionAttachments.content(conn, access, conn.params["attachment_id"])
    end)
  end

  authz_get "/stock-workbook", :StockRead do
    with_read(conn, fn conn, authorized ->
      with {:ok, _} <- no_params(conn),
           {:ok, {file_name, binary}} <- StockWorkbook.build(authorized) do
        send_xlsx(conn, binary, file_name)
      else
        {:error, :invalid_filter} -> refuse(conn, :invalid_filter)
        {:error, :not_found} -> Response.not_found(conn)
        {:error, :workbook_too_large} -> unprocessable(conn, "workbook_too_large")
        {:error, _} -> Response.internal_error(conn)
      end
    end)
  end

  @workbook_check_reasons [
    :org_unit_required,
    :org_unit_not_found,
    :xlsx_unreadable,
    :header_missing,
    :workbook_too_large
  ]

  # REQ-884 / GH #4607: the check of a Qoimeks-layout balances workbook; writes nothing.
  authz_post "/stock-workbook/check", :StockRead do
    with_read(conn, fn conn, authorized ->
      with :ok <- full_reader(authorized),
           {:ok, params} <- params(conn, ["org_unit_id"]),
           {:ok, unit} <- check_org_unit(authorized, params),
           {:ok, bytes} <- check_body(conn),
           {:ok, answer} <- StockWorkbookImport.check(authorized, unit, bytes) do
        Response.ok(conn, answer)
      else
        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :invalid_filter} ->
          refuse(conn, :invalid_filter)

        {:error, reason} when reason in @workbook_check_reasons ->
          unprocessable(conn, Atom.to_string(reason))

        {:error, _} ->
          Response.internal_error(conn)
      end
    end)
  end

  @workbook_apply_reasons [
    :org_unit_required,
    :org_unit_not_found,
    :xlsx_unreadable,
    :header_missing,
    :workbook_too_large
  ]

  # Decision 0093 F2: "may I approve, post or reverse what another person prepared?". Writes nothing; it is the
  # route that names `StockApprove` (the permission the stock approve, post and reverse task nodes require).
  authz_get "/approval-access", :StockApprove do
    with_access(conn, :approve, fn conn, _access ->
      Response.ok(conn, %{"can_approve" => true})
    end)
  end

  # REQ-885 / GH #4606: the apply (load) of a Qoimeks-layout balances workbook as a quick count.
  authz_post "/stock-workbook/apply", :StockWorkbookApply do
    with_access(conn, :workbook_apply, fn conn, access ->
      authorized = read_authorized(conn)

      if is_nil(authorized) do
        Response.not_found(conn)
      else
        with :ok <- full_reader(authorized),
             {:ok, params} <- params(conn, ["org_unit_id", "file_name"]),
             {:ok, unit} <- check_org_unit(authorized, params),
             {:ok, bytes} <- check_body(conn) do
          file_name = Map.get(params, "file_name", "workbook.xlsx")

          file_name_result =
            cond do
              file_name == "" -> {:error, :invalid_filter}
              String.length(file_name) > 255 -> {:error, :invalid_filter}
              true -> {:ok, file_name}
            end

          case file_name_result do
            {:error, reason} ->
              unprocessable(conn, Atom.to_string(reason))

            {:ok, file_name} ->
              opts = [activator: Letflow.Api.Context.activator(conn)]

              case Documents.workbook_apply(
                     authorized,
                     unit,
                     bytes,
                     file_name,
                     access.actor_id,
                     opts
                   ) do
                {:ok, %{"applied" => false} = answer} ->
                  Response.ok(conn, answer)

                {:ok, answer} ->
                  Response.send_json(conn, 201, answer)

                {:error, :not_found} ->
                  Response.not_found(conn)

                {:error, :definition_not_active} ->
                  Response.send_json(conn, 409, %{"reason" => "definition_not_active"})

                {:error, :busy} ->
                  Response.service_unavailable(conn, "busy")

                {:error, {reason, extras}} ->
                  refuse_document(conn, {reason, extras})

                {:error, reason} when reason in @workbook_apply_reasons ->
                  unprocessable(conn, Atom.to_string(reason))

                {:error, _} ->
                  Response.internal_error(conn)
              end
          end
        else
          {:error, :not_found} ->
            Response.not_found(conn)

          {:error, :invalid_filter} ->
            refuse(conn, :invalid_filter)

          {:error, reason} when reason in @workbook_apply_reasons ->
            unprocessable(conn, Atom.to_string(reason))
        end
      end
    end)
  end

  authz_get "/reconcile", :StockReconcile do
    case Ledger.authorize(conn, @ledger, :reconcile) do
      :error ->
        Response.not_found(conn)

      {:ok, authorized} ->
        with {:ok, params} <- params(conn, ["cursor"]),
             {:ok, opts} <- reconcile_opts(params) do
          reconcile(conn, authorized, opts)
        else
          {:error, reason} -> refuse(conn, reason)
        end
    end
  end

  authz_post "/documents", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :create, fn conn, access ->
      with {:ok, idem_key} <- Idempotency.from_header(conn, :stock_create, access.actor_id, nil) do
        access.prefix
        |> Documents.save(body(conn), access.actor_id, idem_key)
        |> replay_in_scope(access)
        |> then(&render_document(conn, &1, 201))
      else
        {:error, :idempotency_key_too_long} -> idempotency_key_too_long(conn)
        {:error, :idempotency_key_invalid} -> idempotency_key_invalid(conn)
      end
    end)
  end

  authz_put "/documents/:id", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :replace, fn conn, access ->
      result = Documents.replace(access.prefix, conn.params["id"], body(conn), access.actor_id)
      render_document(conn, result, 200)
    end)
  end

  authz_delete "/documents/:id", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      case Documents.discard(access.prefix, conn.params["id"], access.actor_id) do
        :ok -> Response.no_content(conn)
        {:error, reason} -> refuse_document(conn, reason)
      end
    end)
  end

  authz_post "/documents/:id/issue", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      with {:ok, idem_key} <- action_key(conn, :stock_issue, access) do
        opts = [
          activator: Letflow.Api.Context.activator(conn),
          authorized: read_authorized(conn),
          idempotency_key: idem_key
        ]

        render_document(
          conn,
          Documents.issue(access.prefix, conn.params["id"], access.actor_id, opts),
          200
        )
      else
        {:error, reason} -> refuse_action_key(conn, reason)
      end
    end)
  end

  authz_post "/documents/:id/check", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      case Documents.check(access.prefix, conn.params["id"]) do
        {:ok, result} -> Response.ok(conn, result)
        {:error, reason} -> refuse_document(conn, reason)
      end
    end)
  end

  authz_post "/documents/:id/post", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      with {:ok, idem_key} <- action_key(conn, :stock_post, access) do
        who = %{
          actor_id: access.actor_id,
          activator: Letflow.Api.Context.activator(conn),
          idempotency_key: idem_key
        }

        authorized = read_authorized(conn)
        fetch = fn prefix, id -> Documents.fetch(prefix, id, authorized) end
        render_document(conn, Posting.post(access.prefix, conn.params["id"], who, fetch), 200)
      else
        {:error, reason} -> refuse_action_key(conn, reason)
      end
    end)
  end

  authz_post "/documents/:id/reverse", :StockReverse,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :reverse, :stored, fn conn, access ->
      who = %{actor_id: access.actor_id, activator: Letflow.Api.Context.activator(conn)}
      authorized = read_authorized(conn)
      fetch = fn prefix, id -> Documents.fetch(prefix, id, authorized) end

      result =
        Posting.reverse(access.prefix, conn.params["id"], body(conn), who, authorized, fetch)

      render_document(conn, result, 200)
    end)
  end

  # REQ-854: the quick count. Tenant-wide callers only (`Access.check/2` with `:quick_count`); the ledger
  # read authorization is the book-quantity read, a refusal of it is the unknown-document 404.
  authz_post "/quick-counts", :StockQuickCount do
    with_access(conn, :quick_count, fn conn, access ->
      opts = [
        activator: Letflow.Api.Context.activator(conn),
        authorized: read_authorized(conn),
        self_approve: self_approve_credential(conn)
      ]

      render_document(
        conn,
        Documents.quick_count(access.prefix, body(conn), access.actor_id, opts),
        201
      )
    end)
  end

  # T-3453: the inspection of one issued receipt. Tenant-wide callers only; the unit is the receipt's.
  authz_post "/inspections", :StockInspect do
    with_access(conn, :inspection, fn conn, access ->
      result = Documents.inspection(access.prefix, body(conn), access.actor_id)
      render_document(conn, result, 201)
    end)
  end

  # T-2410 (D-164): only an interactive caller (`:oidc`) can have its own count approved by the system
  # when the count switch is OFF; an API token, or a context without a credential, never.
  defp self_approve_credential(conn) do
    case conn.assigns[:auth_context] do
      %{credential: :oidc} -> :oidc
      _other -> nil
    end
  end

  authz_post "/documents/:id/cancel", :StockReverse,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :reverse, :stored, fn conn, access ->
      authorized = read_authorized(conn)
      fetch = fn prefix, id -> Documents.fetch(prefix, id, authorized) end

      result =
        Posting.cancel(access.prefix, conn.params["id"], body(conn), access.actor_id, fetch)

      render_document(conn, result, 200)
    end)
  end

  # T-3459 (stage 1 of D-224): the author takes back their own pending posting request. Who the
  # author is comes from the instance, never from the body; see `Posting.withdraw/5`.
  authz_post "/documents/:id/withdraw", :StockWithdraw,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :withdraw, :stored, fn conn, access ->
      authorized = read_authorized(conn)
      fetch = fn prefix, id -> Documents.fetch(prefix, id, authorized) end

      result =
        Posting.withdraw(access.prefix, conn.params["id"], body(conn), access.actor_id, fetch)

      case result do
        {:error, :document_posted} ->
          detail = "the document is already posted: use a reversal"
          problem(conn, Error.conflict(detail), "document_posted")

        other ->
          render_document(conn, other, 200)
      end
    end)
  end

  authz_get "/documents", :StockRead do
    with_access(conn, :read, fn conn, access ->
      case Documents.list(access.prefix, list_params(conn)) do
        {:ok, page} -> Response.ok(conn, page)
        {:error, reason} -> refuse_document(conn, reason)
      end
    end)
  end

  authz_get "/documents/:id", :StockRead do
    with_access(conn, :read, fn conn, access ->
      authorized = read_authorized(conn)

      case Documents.fetch(access.prefix, conn.params["id"], authorized) do
        {:ok, view} ->
          caps = VoicePost.capabilities(access.prefix, view, voice_post_ctx(conn, access))
          render_document(conn, {:ok, Map.merge(view, caps)}, 200)

        other ->
          render_document(conn, other, 200)
      end
    end)
  end

  # -- voice draft (REQ-741) ----------------------------------------------------------------------

  authz_post "/voice/draft", :StockPost do
    with_access(conn, :post, fn conn, access ->
      voice_render(conn, VoiceService.draft_audio(access.prefix, voice_params(conn)))
    end)
  end

  authz_post "/voice/transcribe", :StockPost do
    with_access(conn, :post, fn conn, access ->
      scope = Map.get(access, :scope, :all)
      voice_render(conn, VoiceService.transcribe_audio(access.prefix, voice_params(conn), scope))
    end)
  end

  authz_post "/voice/draft-text", :StockPost do
    with_access(conn, :post, fn conn, access ->
      voice_render(conn, VoiceService.draft_text(access.prefix, voice_params(conn)))
    end)
  end

  # T-3580 (POST BY VOICE, D-232/D-234): the intent saves nothing; the confirmation takes the one-time token.
  # Same guard as the issue route (`StockPost`, the document's unit scope); `VoicePost` also needs `StockApprove`.
  authz_post "/voice/documents/:id/post-intent", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      voice_render(
        conn,
        VoicePost.intent(
          access.prefix,
          conn.params["id"],
          voice_post_ctx(conn, access),
          voice_params(conn)
        )
      )
    end)
  end

  authz_post "/voice/documents/:id/post-confirm", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      voice_render(
        conn,
        VoicePost.confirm(
          access.prefix,
          conn.params["id"],
          voice_post_ctx(conn, access),
          voice_params(conn)
        )
      )
    end)
  end

  # T-4084: the typed "Провести" of the mobile form; the same action and refusals as the confirmed voice
  # command, no audio, no token, no company switch (`VoicePost.direct/4`).
  authz_post "/voice/documents/:id/post-direct", :StockPost,
    scope: {:resolver, {Letflow.Modules.Stock.Access, :document_scope}} do
    doc_write(conn, :post, :stored, fn conn, access ->
      with {:ok, idem_key} <- action_key(conn, :stock_post, access) do
        voice_render(
          conn,
          VoicePost.direct(
            access.prefix,
            conn.params["id"],
            voice_post_ctx(conn, access),
            idem_key
          )
        )
      else
        {:error, reason} -> refuse_action_key(conn, reason)
      end
    end)
  end

  # REQ-737: the printed act of an issued transfer, hand over or return (T-4733); same guard as the read.
  authz_get "/documents/:id/print", :StockRead do
    with_access(conn, :read, fn conn, access ->
      query = query_params(conn)

      if Map.has_key?(query, "form") do
        print_form(conn, access.prefix, query)
      else
        case print_lang(query["lang"]) do
          {:ok, lang} -> print_document(conn, access.prefix, lang, act_format(query["format"]))
          :invalid_lang -> unprocessable(conn, "invalid_lang")
        end
      end
    end)
  end

  # -- count orders (REQ-700) ---------------------------------------------------------------------

  authz_post "/counts", :StockCountOrder do
    count_write(conn, :StockCountOrder, 201, fn prefix, opts ->
      Counts.create(prefix, conn.body_params, opts)
    end)
  end

  authz_put "/counts/:id", :StockCountOrder do
    count_write(conn, :StockCountOrder, 200, fn prefix, opts ->
      Counts.update(prefix, conn.params["id"], conn.body_params, opts)
    end)
  end

  authz_post "/counts/:id/issue", :StockCountOrder do
    count_write(conn, :StockCountOrder, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.issue(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_post "/counts/:id/cancel", :StockCountOrder do
    count_write(conn, :StockCountOrder, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.cancel(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_get "/counts", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.list(prefix, Plug.Conn.fetch_query_params(conn).query_params, opts)
    end)
  end

  authz_get "/frozen-locations", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.frozen_locations(prefix, Plug.Conn.fetch_query_params(conn).query_params, opts)
    end)
  end

  authz_get "/counts/:id", :StockRead do
    count_posting_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.get(prefix, conn.params["id"], opts)
    end)
  end

  authz_get "/counts/:id/document", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.document(prefix, conn.params["id"], opts)
    end)
  end

  # -- count sheet (REQ-701) ----------------------------------------------------------------------

  # `Ledger.authorize/3` is done here; a refusal reaches the module as `authorized: nil` and answers 404.
  authz_post "/counts/:id/open", :StockCountRecord do
    authorized =
      case Ledger.authorize(conn, @ledger, :read) do
        {:ok, authorized} -> authorized
        :error -> nil
      end

    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.open(prefix, conn.params["id"], Map.put(opts, :authorized, authorized)),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_get "/counts/:id/lines", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.lines(prefix, conn.params["id"], query_params(conn), opts)
    end)
  end

  authz_put "/counts/:id/lines/:line_no/count", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      case conn.body_params do
        %{"_json" => _} ->
          {:error, {:field_invalid, "body"}}

        %{"counted_quantity" => quantity} = body when map_size(body) == 1 ->
          Counts.record_count(prefix, conn.params["id"], conn.params["line_no"], quantity, opts)

        %{} = body when map_size(body) == 0 ->
          {:error, {:field_invalid, "counted_quantity"}}

        %{} = body ->
          {:error, {:field_not_allowed, body |> Map.delete("counted_quantity") |> first_key()}}
      end
    end)
  end

  authz_post "/counts/:id/scan", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      case conn.body_params do
        %{"_json" => _} -> {:error, {:field_invalid, "body"}}
        body -> Counts.scan(prefix, conn.params["id"], body, opts)
      end
    end)
  end

  authz_post "/counts/:id/surplus-lines", :StockCountRecord do
    count_write(conn, :StockCountRecord, 201, fn prefix, opts ->
      case conn.body_params do
        %{"_json" => _} -> {:error, {:field_invalid, "body"}}
        body -> Counts.add_surplus_line(prefix, conn.params["id"], body, opts)
      end
    end)
  end

  authz_get "/counts/:id/entries", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.entries(prefix, conn.params["id"], query_params(conn), opts)
    end)
  end

  authz_post "/counts/:id/close", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.close_counting(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_get "/counts/:id/sheet-document", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.sheet_document(prefix, conn.params["id"], opts)
    end)
  end

  # -- signing and the differences sheet (REQ-717) -------------------------------------------------

  authz_post "/counts/:id/sheet-signatures", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      with {:ok, ids} <- signer_body(conn.body_params) do
        Counts.mark_sheet_signed(prefix, conn.params["id"], ids, opts)
      end
    end)
  end

  authz_post "/counts/:id/differences", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.issue_differences(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_post "/counts/:id/differences-signatures", :StockCountRecord do
    count_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      with {:ok, ids} <- signer_body(conn.body_params) do
        Counts.mark_differences_signed(prefix, conn.params["id"], ids, opts)
      end
    end)
  end

  authz_get "/counts/:id/differences", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.differences(prefix, conn.params["id"], opts)
    end)
  end

  # -- posting and reversal of a signed count (REQ-718) --------------------------------------------

  authz_post "/counts/:id/post", :StockPost do
    count_posting_write(conn, :StockPost, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.post(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_post "/counts/:id/reverse", :StockReverse do
    count_posting_write(conn, :StockReverse, 200, fn prefix, opts ->
      Counts.reverse(prefix, conn.params["id"], body(conn), opts)
    end)
  end

  authz_post "/counts/:id/posting-record", :StockCountRecord do
    count_posting_write(conn, :StockCountRecord, 200, fn prefix, opts ->
      if empty_body?(conn),
        do: Counts.issue_posting_record(prefix, conn.params["id"], opts),
        else: {:error, {:field_not_allowed, first_key(conn.body_params)}}
    end)
  end

  authz_get "/counts/:id/posting-document", :StockRead do
    count_posting_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.posting_document(prefix, conn.params["id"], opts)
    end)
  end

  authz_get "/counts/:id/signatures", :StockRead do
    count_write(conn, :StockRead, 200, fn prefix, opts ->
      Counts.signatures(prefix, conn.params["id"], opts)
    end)
  end

  # REQ-719: the count paperwork as xlsx, rendered from the issued document version.
  @paperwork_kinds %{
    "order" => :order,
    "sheet" => :sheet,
    "differences" => :differences,
    "worksheet" => :worksheet
  }

  authz_get "/counts/:id/paperwork/:kind", :StockRead do
    # T-1435: a missing `lang` keeps the old English snake_case workbook; only an explicit one localizes.
    query = query_params(conn)

    with {:ok, kind} <- Map.fetch(@paperwork_kinds, conn.params["kind"]),
         {:ok, lang} <- paperwork_lang(query["lang"]) do
      if kind == :worksheet,
        do: worksheet(conn, :xlsx, query),
        else: paperwork(conn, kind, lang)
    else
      :error -> Response.not_found(conn)
      :invalid_lang -> unprocessable(conn, "invalid_lang")
    end
  end

  # REQ-736: the same three documents as an A4 PDF, same read path as the xlsx.
  @print_langs %{"ru" => :ru, "kk" => :kk, "en" => :en}

  authz_get "/counts/:id/print/:kind", :StockRead do
    query = query_params(conn)

    with {:ok, kind} <- Map.fetch(@paperwork_kinds, conn.params["kind"]) do
      cond do
        Map.has_key?(query, "form") ->
          print_count_form(conn, kind, query)

        kind == :worksheet ->
          worksheet(conn, :pdf, query)

        true ->
          case print_lang(query["lang"]) do
            {:ok, lang} -> print(conn, kind, lang)
            :invalid_lang -> unprocessable(conn, "invalid_lang")
          end
      end
    else
      :error -> Response.not_found(conn)
    end
  end

  authz_unmatched(:ordinary)

  # -- document handlers ---------------------------------------------------------------------------

  # REQ-831: a document write route. `ScopeGate.scope_set/2` first (it sets the marker the before-send
  # backstop needs, and it must run before the first read); then `Access` (scoped callers accepted)
  # and the unit check: every org unit of the document must be in the caller's set, else the
  # not-found answer of an unknown document, before any write.
  defp doc_write(conn, purpose, mode, fun) do
    {conn, _set} = Letflow.Api.ScopeGate.scope_set(conn, Access.permission(purpose))

    with_scoped_access(conn, purpose, fn conn, access ->
      if Access.units_allowed?(access, mode, conn.params["id"], body(conn)),
        do: fun.(conn, access),
        else: Response.not_found(conn)
    end)
  end

  # REQ-847: the idempotency key of the issue and post routes. A malformed key (over-long, invalid)
  # is a 422 only for a document the caller can read: `doc_write/4` lets an unknown id through to the
  # handler (INV-5), so the caller's own fetch of the requested id runs FIRST and its refusal (the
  # unknown-document 404) wins. The answer then does not depend on whether a document outside the
  # caller's scope exists (decision 0051 D7: no 422 that reveals existence).
  defp action_key(conn, family, access) do
    case Idempotency.from_header(conn, family, access.actor_id, nil) do
      {:ok, key} ->
        {:ok, key}

      {:error, reason} ->
        authorized = read_authorized(conn)

        case Documents.fetch(access.prefix, conn.params["id"], authorized) do
          {:ok, _document} -> {:error, reason}
          {:error, not_readable} -> {:error, {:fetch, not_readable}}
        end
    end
  end

  defp refuse_action_key(conn, {:fetch, reason}), do: refuse_document(conn, reason)
  defp refuse_action_key(conn, :idempotency_key_too_long), do: idempotency_key_too_long(conn)
  defp refuse_action_key(conn, :idempotency_key_invalid), do: idempotency_key_invalid(conn)

  # REQ-846 / REQ-831 (decision 0051 M9): a replayed create returns the STORED document, whose units
  # a tenant-wide replace may have moved out of a scoped creator's set after the first create. The
  # body check of `doc_write/4` saw only the request body, so the stored units are checked here:
  # outside the set the answer is the not-found one of an unknown document (INV-5), nothing
  # written. A first create always passes (its stored units are the body's, already checked).
  defp replay_in_scope({:ok, %{id: id}} = saved, access) do
    if Access.units_allowed?(access, :stored, id, nil), do: saved, else: {:error, :not_found}
  end

  defp replay_in_scope(other, _access), do: other

  # Tenant-wide callers only: a scoped answer of `Access.check/2` (REQ-831, :post and :reverse) is
  # refused with the same 404 as before, so a route with no unit check (the voice drafts read the
  # whole tenant's catalog) never serves a scoped principal.
  defp with_access(conn, purpose, fun) do
    with_scoped_access(conn, purpose, fn conn, access ->
      case access do
        %{scope: {:nodes, _ids}} -> Response.not_found(conn)
        _tenant_wide -> fun.(conn, access)
      end
    end)
  end

  # Also serves a scoped caller; the handler must check the units itself (`doc_write/4`).
  defp with_scoped_access(conn, purpose, fun) do
    case Access.check(conn, purpose) do
      {:ok, access} -> fun.(conn, access)
      :error -> Response.not_found(conn)
    end
  end

  # The ledger read authorization of the caller (tenant-wide: `Access` has proved it) for
  # `posting_check`; `nil` when the ledger refuses, and the check is then `nil` too.
  defp read_authorized(conn) do
    case Ledger.authorize(conn, @ledger, :read) do
      {:ok, authorized} -> authorized
      :error -> nil
    end
  end

  # A repeated query key is refused: the parsed map would keep only the last value.
  defp list_params(conn) do
    pairs = URI.query_decoder(conn.query_string) |> Enum.to_list()
    keys = Enum.map(pairs, &elem(&1, 0))

    if keys == Enum.uniq(keys),
      do: Plug.Conn.fetch_query_params(conn).query_params,
      else: %{"limit" => "repeated"}
  end

  # A body that is not a JSON object arrives as `%{"_json" => ...}`; the shape check refuses it.
  defp body(conn) do
    case conn.body_params do
      %{"_json" => _} -> :not_an_object
      %Plug.Conn.Unfetched{} -> :not_an_object
      params -> params
    end
  end

  defp voice_params(conn) do
    case body(conn) do
      %{} = params when not is_struct(params) -> params
      _ -> :not_an_object
    end
  end

  # The caller's own sign-in credential reaches the task completion; the approve right is proved by `Access`.
  defp voice_post_ctx(conn, access) do
    %{
      actor_id: access.actor_id,
      activator: Letflow.Api.Context.activator(conn),
      authorized: read_authorized(conn),
      credential: Map.get(conn.assigns.auth_context, :credential),
      can_approve: match?({:ok, _}, Access.check(conn, :approve))
    }
  end

  defp voice_render(conn, {:ok, body}), do: Response.ok(conn, body)
  defp voice_render(conn, {:error, :not_found}), do: Response.not_found(conn)

  defp voice_render(conn, {:error, {:refuse, status, reason, extras}}) do
    problem = voice_problem(status)
    Response.send_problem(conn, %{problem | extensions: Map.put(extras, "reason", reason)})
  end

  defp voice_render(conn, {:error, _internal}), do: Response.internal_error(conn)

  defp voice_problem(403), do: Error.forbidden("request refused")
  defp voice_problem(409), do: Error.conflict("request refused")
  defp voice_problem(413), do: Error.payload_too_large("request refused")
  defp voice_problem(415), do: Error.unsupported_media_type("request refused")
  defp voice_problem(422), do: Error.unprocessable("request refused")
  defp voice_problem(502), do: Error.bad_gateway("upstream provider failed")
  defp voice_problem(503), do: Error.service_unavailable("request refused")
  defp voice_problem(504), do: Error.gateway_timeout("upstream provider timed out")

  defp render_document(conn, {:ok, document}, status),
    do: Response.send_json(conn, status, document)

  defp render_document(conn, {:error, reason}, _status), do: refuse_document(conn, reason)

  defp refuse_document(conn, :not_found), do: Response.not_found(conn)

  # REQ-846: same key with a different body is 409 with reason idempotency_key_reuse.
  # 409 is intentional (deviates from the 422 of generic record routes, design D6):
  # the Qoimeks rule says 409, and the stock routes already use 409 for state conflicts.
  defp refuse_document(conn, :idempotency_key_reuse),
    do: problem(conn, Error.conflict("request refused"), "idempotency_key_reuse")

  defp refuse_document(conn, :document_not_draft),
    do: problem(conn, Error.conflict("request refused"), "document_not_draft")

  @conflicts ~w(document_not_issued document_cancelled document_posted posting_pending
                document_not_posted document_reversed reversal_pending posting_inconsistent
                definition_not_active external_ref_taken document_not_postable)a

  defp refuse_document(conn, reason) when reason in @conflicts,
    do: problem(conn, Error.conflict("request refused"), Atom.to_string(reason))

  defp refuse_document(conn, :reason_invalid), do: unprocessable(conn, "reason_invalid")

  # T-3459: the refusals of the withdraw route. The posted case says what to do instead.
  defp refuse_document(conn, :request_not_pending),
    do: problem(conn, Error.conflict("request refused"), "request_not_pending")

  defp refuse_document(conn, reason) when reason in [:not_request_author, :service_principal],
    do: problem(conn, Error.forbidden("not permitted"), Atom.to_string(reason))

  defp refuse_document(conn, {:unprocessable, reason}) when is_atom(reason),
    do: unprocessable(conn, Atom.to_string(reason))

  defp refuse_document(conn, :busy),
    do: problem(conn, Error.service_unavailable("request refused"), "busy")

  defp refuse_document(conn, :invalid_filter), do: unprocessable(conn, "invalid_filter")

  defp refuse_document(conn, {reason, extras}) when is_binary(reason) and is_map(extras) do
    problem = Error.unprocessable("request refused")
    Response.send_problem(conn, %{problem | extensions: Map.put(extras, "reason", reason)})
  end

  defp refuse_document(conn, _internal), do: Response.internal_error(conn)

  # -- count order handlers (REQ-700) -------------------------------------------------------------

  # The tenant is `scoped_opts`, the actor `auth_context.user_id`, the scope is the caller's allowed
  # set for `permission`, computed here and not through ScopeGate (which answers :all when the
  # tenant's enforcement mode is not `on`). A scope that cannot be computed fails closed as 404.
  defp count_write(conn, permission, status, fun) do
    prefix = Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

    with {:ok, actor} <- Ecto.UUID.cast(conn.assigns.auth_context.user_id),
         {:ok, conn, principal} <- Scope.principal_from_conn(conn),
         {:ok, scope} <- allowed_set(principal, permission) do
      render(conn, fun.(prefix, %{actor_id: actor, scope: scope}), status)
    else
      :none -> Response.not_found(conn)
      _ -> Response.send_problem(conn, Error.forbidden("not permitted"))
    end
  end

  # REQ-718: `count_write/4` plus the request's activator and ledger read authorization, which the
  # posting, the reversal and the posting check on the count view need.
  defp count_posting_write(conn, permission, status, fun) do
    extra = %{activator: Letflow.Api.Context.activator(conn), authorized: read_authorized(conn)}

    count_write(conn, permission, status, fn prefix, opts ->
      fun.(prefix, Map.merge(opts, extra))
    end)
  end

  # REQ-719: the same prologue as `count_write/4`, answering a workbook instead of JSON.
  defp paperwork(conn, kind, lang) do
    with_paperwork_ctx(conn, fn prefix, ctx ->
      case CountPaperworkSource.fetch(prefix, conn.params["id"], kind, ctx, lang) do
        {:ok, binary, name} ->
          send_xlsx(conn, binary, name)

        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :document_not_issued} ->
          unprocessable(conn, "document_not_issued")

        {:error, :xlsx_write_failed} ->
          Logger.error("stock paperwork xlsx write failed")
          Response.internal_error(conn)
      end
    end)
  end

  # T-1905: the count worksheet (a print of the order, not a document of record), pdf or xlsx.
  # `expected=1` adds the book quantities; blank (`0` or missing) has none. No blind mark exists on
  # an order yet, so `expected=1` is allowed for every order the caller may read (it reads
  # `book_quantity` through `GET /counts/:id/lines` anyway).
  defp worksheet(conn, format, query) do
    with {:ok, lang} <- paperwork_lang(query["lang"] || "ru"),
         {:ok, expected?} <- worksheet_expected(query["expected"]) do
      with_paperwork_ctx(conn, fn prefix, ctx ->
        with {:ok, input} <-
               CountPaperworkSource.read_worksheet(
                 prefix,
                 conn.params["id"],
                 ctx,
                 read_authorized(conn)
               ),
             {:ok, bin} <- build_worksheet(format, input, lang, expected?) do
          number = input.order[:number_label]

          case format do
            :pdf ->
              send_pdf(conn, bin, CountPaperworkSource.file_name("#{number}_worksheet", "pdf"))

            :xlsx ->
              send_xlsx(conn, bin, CountPaperworkSource.file_name("#{number}_worksheet", "xlsx"))
          end
        else
          {:error, :not_found} ->
            Response.not_found(conn)

          {:error, reason}
          when reason in [
                 :worksheet_not_available,
                 :document_not_issued,
                 :ledger_read_not_allowed,
                 :ledger_read_failed,
                 :count_too_large
               ] ->
            unprocessable(conn, Atom.to_string(reason))

          {:error, :unsupported_glyph} ->
            unprocessable(conn, "print_unsupported_character")

          {:error, {:render_failed, rules}} ->
            Logger.error(
              "stock count worksheet render failed: " <> Enum.map_join(rules, ",", &inspect/1)
            )

            Response.internal_error(conn)

          {:error, :xlsx_write_failed} ->
            Logger.error("stock count worksheet xlsx write failed")
            Response.internal_error(conn)
        end
      end)
    else
      :invalid_lang -> unprocessable(conn, "invalid_lang")
      :invalid_expected -> unprocessable(conn, "invalid_expected")
    end
  end

  defp build_worksheet(:pdf, input, lang, expected?),
    do: CountWorksheet.build_pdf(input, lang, expected?)

  defp build_worksheet(:xlsx, input, lang, expected?),
    do: CountWorksheet.build_xlsx(input, lang, expected?)

  defp worksheet_expected(nil), do: {:ok, false}
  defp worksheet_expected("0"), do: {:ok, false}
  defp worksheet_expected("1"), do: {:ok, true}
  defp worksheet_expected(_), do: :invalid_expected

  # REQ-736: the PDF of the same issued document; `read/4` is the one scope and name path.
  defp print(conn, kind, lang) do
    with_paperwork_ctx(conn, fn prefix, ctx ->
      with {:ok, %{issued: issued, names: names}} <-
             CountPaperworkSource.read(prefix, conn.params["id"], kind, ctx),
           {:ok, pdf} <- CountPrint.build(kind, issued, names, lang) do
        send_pdf(conn, pdf, CountPaperworkSource.file_name(issued.number_label, "pdf"))
      else
        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :document_not_issued} ->
          unprocessable(conn, "document_not_issued")

        {:error, :unsupported_glyph} ->
          unprocessable(conn, "print_unsupported_character")

        {:error, {:render_failed, rules}} ->
          Logger.error(
            "stock count print render failed: " <> Enum.map_join(rules, ",", &inspect/1)
          )

          Response.internal_error(conn)
      end
    end)
  end

  # The printed act of an issued stock document, without an official form.
  #
  # The one-sided acts (a receipt, an issue, a write-off) print their plain act with the code-built
  # layout of `Letflow.Modules.Stock.DocumentPrint` (T-4857 restored it: before T-4733 the route
  # answered the plain act of these three kinds as well). The two-sided acts (a transfer, a hand
  # over, a return) print through the platform print engine (`Letflow.Documents.FormPrint`) and the
  # shipped layout of the act (`priv/print_forms/stock_act_<kind>.json`, T-4733).
  # A plain act is a PDF unless `format=docx` asks for the Word file of a two-sided act: the one way
  # to print it once the company has its own template (the PDF is then refused).
  defp act_format("docx"), do: :docx
  defp act_format(_), do: :pdf

  defp print_document(conn, prefix, lang, format) do
    tenant_id = conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:tenant_id)

    with {:ok, %{issued: issued, names: names}} <-
           DocumentPrintSource.read(prefix, conn.params["id"], tenant_id,
             kinds: DocumentPrint.kinds() ++ FormAct.kinds()
           ),
         kind = issued.content["kind"],
         {:ok, bin, marks} <-
           plain_act(kind, issued, names, lang, format, prefix, actor_id(conn)) do
      # A one-sided act is code-built (no marks): it has no Word file and stays a PDF.
      {type, ext} = form_type(if(marks, do: format, else: :pdf))
      name = CountPaperworkSource.file_name(issued.number_label, ext)
      send_binary(conn, bin, type, name, marks)
    else
      {:error, :not_found} ->
        Response.not_found(conn)

      {:error, reason}
      when reason in [:print_not_available, :document_not_issued, :pdf_own_template] ->
        unprocessable(conn, Atom.to_string(reason))

      {:error, reason} when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible] ->
        unprocessable(conn, Atom.to_string(reason))

      {:error, :pdf_converter_fault} ->
        Response.internal_error(conn)

      {:error, :unsupported_glyph} ->
        unprocessable(conn, "print_unsupported_character")

      {:error, :lang_not_supported} ->
        unprocessable(conn, "invalid_lang")

      {:error, {:render_failed, rules}} ->
        Logger.error(
          "stock document print render failed: " <> Enum.map_join(rules, ",", &inspect/1)
        )

        Response.internal_error(conn)
    end
  end

  # The plain act of one kind: the code-built layout for the three one-sided acts, the shipped
  # layout of the platform print engine for the two-sided ones. The engine call names the tenant,
  # so a company template of the tenant is used (0089 S3, T-1985). The marks of the answer are the
  # marks of the print (REQ-943): the one-sided acts carry none (a code-built act is not an
  # official form), the two-sided ones carry the layout and the state of the company's copy.
  defp plain_act(kind, issued, names, lang, _format, _prefix, _actor_id)
       when kind in ~w(receipt issue write_off) do
    case DocumentPrint.build(issued, names, lang) do
      {:ok, pdf} -> {:ok, pdf, nil}
      {:error, _reason} = error -> error
    end
  end

  defp plain_act(kind, issued, names, lang, format, prefix, actor_id),
    do:
      FormPrint.build_marked(
        FormAct.form(kind),
        FormAct.data(issued, names, kind, lang),
        Atom.to_string(lang),
        format,
        tenant: prefix,
        actor_id: actor_id
      )

  # The caller of the print: the actor of the fallback row of an outdated company copy (REQ-943).
  defp actor_id(conn), do: conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:user_id)

  # T-1416/T-1417/T-1912/T-1914: `?form=z1|z2|z5|z6&format=pdf|docx&lang=ru|kk`, the official form Z-1 / Қ-1 of an
  # issued `receipt`, Z-2 / Q-2 of an issued `issue`, Z-5 / Q-5 of an issued `transfer`, `hand_over` or `return`, or Z-6 / Қ-6 of an issued
  # `write_off`. A mapper of arity 3 also takes the language (Z-6 prints a translated reason).
  defp print_form(conn, prefix, query) do
    with {:ok, form} <- form_param(query["form"]),
         {:ok, format} <- form_format(query["format"]),
         {:ok, lang} <- form_lang(query["lang"]) do
      {kinds, mapper, suffix} = Map.fetch!(@document_forms, form)
      tenant_id = conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:tenant_id)

      with {:ok, %{issued: issued, names: names}} <-
             DocumentPrintSource.read(prefix, conn.params["id"], tenant_id,
               kinds: kinds,
               legal_entities: true
             ),
           {:ok, bin, marks} <-
             FormPrint.build_marked(form, form_data(mapper, issued, names, lang), lang, format,
               tenant: prefix,
               actor_id: actor_id(conn),
               localize: &form_data(mapper, issued, names, &1)
             ) do
        {type, ext} = form_type(format)
        name = CountPaperworkSource.file_name(to_string(issued.number_label) <> suffix, ext)
        send_binary(conn, bin, type, name, marks)
      else
        {:error, :not_found} -> Response.not_found(conn)
        {:error, reason} -> form_failure(conn, reason)
      end
    else
      {:invalid, reason} -> unprocessable(conn, reason)
    end
  end

  defp form_data(mapper, issued, names, lang) when is_function(mapper, 3),
    do: mapper.(issued, names, lang)

  defp form_data(mapper, issued, names, _lang), do: mapper.(issued, names)

  defp form_failure(conn, reason) when reason in [:print_not_available, :document_not_issued],
    do: unprocessable(conn, Atom.to_string(reason))

  defp form_failure(conn, :unsupported_glyph),
    do: unprocessable(conn, "print_unsupported_character")

  defp form_failure(conn, :pdf_own_template), do: unprocessable(conn, "pdf_own_template")

  defp form_failure(conn, reason)
       when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible],
       do: unprocessable(conn, Atom.to_string(reason))

  # REQ-943: a company copy that no longer passes the check is NOT a refusal any more: the print
  # answers the standard layout and names the fallback in the headers. Only a copy that cannot be
  # checked at all (the scanner is unavailable) is an error, and it is the catch-all below: a 500
  # with no bytes.
  defp form_failure(conn, {:render_failed, rules}) do
    Logger.error("stock form print render failed: " <> Enum.map_join(rules, ",", &inspect/1))
    Response.internal_error(conn)
  end

  defp form_failure(conn, :invalid_filter), do: refuse(conn, :invalid_filter)
  defp form_failure(conn, _internal), do: Response.internal_error(conn)

  # T-1925: `from` and `to` are required `YYYY-MM-DD` dates, `from <= to`. Plug keeps the last value of
  # a repeated key, so a repeat is not a separate refusal.
  defp sheet_period(params) do
    with {:ok, from} <- iso_date(params["from"]),
         {:ok, to} <- iso_date(params["to"]),
         true <- Date.compare(from, to) != :gt do
      {:ok, from, to}
    else
      _ -> {:invalid, "invalid_period"}
    end
  end

  defp iso_date(raw) when is_binary(raw) do
    if Regex.match?(~r/\A\d{4}-\d{2}-\d{2}\z/, raw), do: Date.from_iso8601(raw), else: :error
  end

  defp iso_date(_), do: :error

  defp non_empty(""), do: nil
  defp non_empty(value), do: value

  defp form_param(form) when form in ["z1", "z2", "z5", "z6"], do: {:ok, form}
  defp form_param(_), do: {:invalid, "invalid_form"}

  # T-1418: the official count forms: `?form=inv18` on the differences document (annex 49, Tug-18)
  # and `?form=inv10` on the sheet (annex 41, Tug-10), `&format=pdf|docx&lang=ru|kk`. Same read path
  # and scope rules as the E1a print (`CountPaperworkSource.read_form/4`).
  @count_forms %{
    "inv18" => {:differences, FormCountInv18, "Inv-18"},
    "inv10" => {:sheet, FormCountInv10, "Inv-10"}
  }

  defp print_count_form(conn, kind, query) do
    with {:ok, {form_kind, mapper, suffix}} <- count_form_param(query["form"], kind),
         {:ok, format} <- form_format(query["format"]),
         {:ok, lang} <- form_lang(query["lang"]) do
      with_paperwork_ctx(conn, fn prefix, ctx ->
        with {:ok, %{issued: issued, names: names}} <-
               CountPaperworkSource.read_form(prefix, conn.params["id"], form_kind, ctx),
             :ok <- count_form_size(format, issued),
             {:ok, bin, marks} <-
               FormPrint.build_marked(
                 query["form"],
                 mapper.data(issued, Map.put(names, :lang, lang)),
                 lang,
                 format,
                 tenant: prefix,
                 actor_id: actor_id(conn),
                 localize: &mapper.data(issued, Map.put(names, :lang, &1))
               ) do
          {type, ext} = form_type(format)

          name =
            CountPaperworkSource.file_name("#{issued.number_label}\u005F#{suffix}", ext)

          send_binary(conn, bin, type, name, marks)
        else
          {:error, :not_found} ->
            Response.not_found(conn)

          {:error, reason}
          when reason in [:document_not_issued, :print_too_large, :pdf_own_template] ->
            unprocessable(conn, Atom.to_string(reason))

          {:error, reason} when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible] ->
            unprocessable(conn, Atom.to_string(reason))

          {:error, :pdf_converter_fault} ->
            Response.internal_error(conn)

          {:error, :unsupported_glyph} ->
            unprocessable(conn, "print_unsupported_character")

          {:error, :form_template_unavailable} ->
            Response.internal_error(conn)

          {:error, {:render_failed, rules}} ->
            Logger.error(
              "stock count form print render failed: " <> Enum.map_join(rules, ",", &inspect/1)
            )

            Response.internal_error(conn)
        end
      end)
    else
      {:invalid, reason} -> unprocessable(conn, reason)
    end
  end

  # `inv18` pairs with the differences document, `inv10` with the sheet; anything else is refused.
  defp count_form_param(form, kind) do
    case Map.fetch(@count_forms, form) do
      {:ok, {^kind, _, _} = entry} -> {:ok, entry}
      _ -> {:invalid, "invalid_form"}
    end
  end

  # The PDF engine takes at most 1000 table rows; the totals row is one of them.
  defp count_form_size(:pdf, issued),
    do: if(CountPaperworkSource.pdf_too_large?(issued), do: {:error, :print_too_large}, else: :ok)

  defp count_form_size(_, _issued), do: :ok

  defp form_format(nil), do: {:ok, :pdf}
  defp form_format("pdf"), do: {:ok, :pdf}
  defp form_format("docx"), do: {:ok, :docx}
  defp form_format(_), do: {:invalid, "invalid_format"}

  defp form_lang(nil), do: {:ok, "ru"}
  defp form_lang(lang) when lang in ["ru", "kk"], do: {:ok, lang}
  defp form_lang(_), do: {:invalid, "invalid_lang"}

  defp form_type(:pdf), do: {"application/pdf", "pdf"}

  defp form_type(:docx),
    do: {"application/vnd.openxmlformats-officedocument.wordprocessingml.document", "docx"}

  defp paperwork_lang(nil), do: {:ok, nil}
  defp paperwork_lang(lang), do: print_lang(lang)

  defp print_lang(nil), do: {:ok, :ru}

  defp print_lang(lang) when is_binary(lang) do
    case Map.fetch(@print_langs, lang) do
      {:ok, l} -> {:ok, l}
      :error -> :invalid_lang
    end
  end

  defp print_lang(_), do: :invalid_lang

  defp with_paperwork_ctx(conn, fun) do
    prefix = Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

    with {:ok, _actor} <- Ecto.UUID.cast(conn.assigns.auth_context.user_id),
         {:ok, conn, principal} <- Scope.principal_from_conn(conn),
         {:ok, scope} <- allowed_set(principal, :StockRead) do
      ctx = %{scope: scope, principal: principal, tenant_id: conn.assigns.auth_context.tenant_id}
      fun.(prefix, ctx)
    else
      :none -> Response.not_found(conn)
      _ -> Response.send_problem(conn, Error.forbidden("not permitted"))
    end
  end

  defp allowed_set(principal, permission) do
    case Scope.allowed_set(principal, permission) do
      {:ok, :none} -> :none
      {:ok, scope} -> {:ok, scope}
    end
  rescue
    Scope.ScopeSetError -> :none
  end

  # The body is exactly `signer_employee_ids`; the shape of the value is checked in the context.
  defp signer_body(%{"signer_employee_ids" => ids} = body) when map_size(body) == 1,
    do: {:ok, ids}

  defp signer_body(%{"signer_employee_ids" => _} = body),
    do: {:error, {:field_not_allowed, body |> Map.delete("signer_employee_ids") |> first_key()}}

  defp signer_body(_), do: {:error, {:field_invalid, "signer_employee_ids"}}

  defp query_params(conn), do: Plug.Conn.fetch_query_params(conn).query_params

  defp empty_body?(conn), do: conn.body_params in [%{}, nil]

  defp first_key(%{} = body), do: body |> Map.keys() |> Enum.sort() |> List.first() |> to_string()
  defp first_key(_), do: "body"

  defp render(conn, {:ok, body}, status), do: Response.send_json(conn, status, body)
  defp render(conn, {:error, :not_found}, _status), do: Response.not_found(conn)

  # REQ-716: an unknown code and a location outside the count look the same as an unknown count id.
  defp render(conn, {:error, :code_unknown}, _status), do: Response.not_found(conn)
  defp render(conn, {:error, :audit_failed}, _status), do: Response.internal_error(conn)
  defp render(conn, {:error, :internal}, _status), do: Response.internal_error(conn)

  defp render(conn, {:error, {:unprocessable, reason}}, _status) when is_atom(reason),
    do: unprocessable(conn, Atom.to_string(reason))

  # REQ-718: the refusals that are a conflict of state, not an invalid request.
  @count_conflicts ~w(posting_pending count_posted count_not_posted count_reversed reversal_pending
                      posting_inconsistent definition_not_active posting_record_exists)a

  defp render(conn, {:error, reason}, _status) when reason in @count_conflicts,
    do: problem(conn, Error.conflict("request refused"), Atom.to_string(reason))

  defp render(conn, {:error, {:field_not_allowed, key}}, _status) when is_binary(key),
    do:
      problem(conn, Error.unprocessable("request refused"), "field_not_allowed", %{"field" => key})

  defp render(conn, {:error, {:shortage_exceeds_balance, details}}, _status) when is_map(details),
    do: problem(conn, Error.unprocessable("request refused"), "shortage_exceeds_balance", details)

  defp render(conn, {:error, {:field_invalid, key}}, _status) when is_binary(key),
    do: problem(conn, Error.unprocessable("request refused"), "field_invalid", %{"field" => key})

  defp render(conn, {:error, reason}, _status) when is_atom(reason),
    do: unprocessable(conn, Atom.to_string(reason))

  defp render(conn, {:error, term}, _status) do
    Logger.warning("stock count request refused: #{inspect(RouterKit.elem_tag(term))}")
    unprocessable(conn, "request_refused")
  end

  # -- handlers -----------------------------------------------------------------------------------

  defp with_read(conn, fun) do
    case Ledger.authorize(conn, @ledger, :read) do
      {:ok, authorized} -> fun.(conn, authorized)
      :error -> Response.not_found(conn)
    end
  end

  defp reconcile(conn, authorized, opts) do
    case Ledger.reconcile(authorized, opts) do
      {:ok, r} ->
        Response.ok(conn, %{
          ledger_id: r.ledger_id,
          checked_through_seq: r.checked_through_seq,
          mismatches: Enum.map(r.mismatches, &Views.mismatch/1),
          gap_check: check(r.gap_check),
          chain_check: check(r.chain_check),
          audit_check: check(r.audit_check),
          next_cursor: r.next_cursor
        })

      {:error, reason} ->
        refuse(conn, reason)
    end
  rescue
    error in Postgrex.Error ->
      case error do
        %Postgrex.Error{postgres: %{code: :query_canceled}} -> refuse(conn, :ledger_read_timeout)
        other -> reraise other, __STACKTRACE__
      end
  end

  defp check(:ok), do: "ok"
  defp check({:gap, seqs}), do: %{gap: seqs}
  defp check({:broken_at, n}), do: %{broken_at: n}
  defp check({:mismatch_at, n}), do: %{mismatch_at: n}

  defp read_balances(authorized, {:date, date, n}, filters, page),
    do: Ledger.balances_on_date(authorized, date, n, filters, page)

  defp read_balances(authorized, basis, filters, page),
    do: Ledger.balances(authorized, basis, filters, page)

  defp respond(conn, :json, body, _name, _render), do: Response.ok(conn, body)

  defp respond(conn, :xlsx, _body, name, render) do
    case render.() do
      {:ok, binary} ->
        send_xlsx(conn, binary, name)

      {:error, :xlsx_write_failed} ->
        Logger.error("stock xlsx write failed")
        Response.internal_error(conn)
    end
  end

  # The calendar day of the tenant, on which the validity of a conclusion is judged (T-5634); a
  # tenant that cannot be read falls back to the UTC day.
  defp tenant_today(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id),
         {:ok, date} <- TenantTimezone.today(TenantTimezone.of(tenant)) do
      date
    else
      _ -> Date.utc_today()
    end
  end

  defp full_reader(%{scope: :all}), do: :ok
  defp full_reader(_other), do: {:error, :not_found}

  defp check_org_unit(authorized, params) do
    case Map.get(params, "org_unit_id") do
      nil ->
        {:error, :org_unit_required}

      raw ->
        with true <- String.trim(raw) != "" or {:error, :org_unit_required},
             {:ok, unit} <- Ecto.UUID.cast(raw),
             {:ok, resolver} <- Letflow.Modules.Catalog.document_org_resolver(),
             true <- resolver.unit_exists?(authorized.prefix, unit) do
          {:ok, unit}
        else
          {:error, :org_unit_required} = e -> e
          _ -> {:error, :org_unit_not_found}
        end
    end
  end

  defp check_body(conn) do
    case conn.body_params do
      %{"_xlsx" => bytes} when is_binary(bytes) -> {:ok, bytes}
      _ -> {:error, :xlsx_unreadable}
    end
  end

  @xlsx_content_type "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  defp send_xlsx(conn, binary, name) do
    conn
    |> Plug.Conn.put_resp_content_type(@xlsx_content_type, nil)
    |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="#{name}"))
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> Plug.Conn.send_resp(200, binary)
  end

  defp send_pdf(conn, binary, name), do: send_binary(conn, binary, "application/pdf", name)

  # The marks of an official form (REQ-943) are the two headers of the answer: the layout it
  # carries and the state of the company's own copy. A binary that is not an official form (a
  # code-built act, a workbook) carries none.
  defp send_binary(conn, binary, type, name), do: send_binary(conn, binary, type, name, nil)

  defp send_binary(conn, binary, type, name, marks) do
    conn =
      conn
      |> Plug.Conn.put_resp_content_type(type, nil)
      |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="#{name}"))
      |> Plug.Conn.put_resp_header("cache-control", "no-store")

    conn = if is_map(marks), do: PrintHeaders.put(conn, marks), else: conn

    Plug.Conn.send_resp(conn, 200, binary)
  end

  defp format(params) do
    case Map.get(params, "format", "json") do
      "json" -> {:ok, :json}
      "xlsx" -> {:ok, :xlsx}
      _other -> {:error, :invalid_filter}
    end
  end

  defp balances_body(report) do
    body = balances_body_base(report)

    if Map.has_key?(report, :as_of_date),
      do: Map.put(body, :as_of_date, report.as_of_date),
      else: body
  end

  defp balances_body_base(report) do
    %{
      basis: report.basis.type,
      ledger_id: report.ledger_id,
      cutoff_seq: report.cutoff_seq,
      as_of: report.as_of,
      timezone: report.timezone,
      filters: report.filters,
      ledger_seq: report.ledger_seq,
      next_cursor: report.next_cursor,
      coverage: if(report.coverage, do: Atom.to_string(report.coverage)),
      rows: Enum.map(report.rows, &Views.stock_balance/1)
    }
  end

  # -- query parsing ------------------------------------------------------------------------------

  defp params(conn, allowed) do
    params = Plug.Conn.fetch_query_params(conn).query_params

    if Enum.all?(params, fn {key, value} -> key in allowed and is_binary(value) end),
      do: {:ok, params},
      else: {:error, :invalid_filter}
  end

  # The only query key of the minimums list is `below=true|false`; anything else is refused.
  defp minimums_filter(conn) do
    case list_params(conn) do
      params when params == %{} -> {:ok, false}
      %{"below" => "true"} = p when map_size(p) == 1 -> {:ok, true}
      %{"below" => "false"} = p when map_size(p) == 1 -> {:ok, false}
      _ -> {:error, :invalid_filter}
    end
  end

  # Refuses any query key: used by routes that take no query parameters.
  defp no_params(conn) do
    if Plug.Conn.fetch_query_params(conn).query_params == %{},
      do: {:ok, %{}},
      else: {:error, :invalid_filter}
  end

  # REQ-704: `as_of_date=YYYY-MM-DD` reads the balance at the end of that day in the tenant time
  # zone; `cutoff_seq` is optional (absent: `:latest`, stated in the answer); it excludes `basis`
  # and `as_of`. Assumption, owner may change at GATE B.
  defp basis(%{"as_of_date" => raw} = params) do
    with true <- Regex.match?(~r/\A\d{4}-\d{2}-\d{2}\z/, raw),
         {:ok, date} <- Date.from_iso8601(raw),
         false <- Map.has_key?(params, "basis") or Map.has_key?(params, "as_of"),
         {:ok, cutoff} <- RouterKit.optional_uint(params, "cutoff_seq") do
      {:ok, {:date, date, cutoff || :latest}}
    else
      _bad -> {:error, :invalid_filter}
    end
  end

  defp basis(params) do
    kind = Map.get(params, "basis", "posting_seq")

    with {:ok, cutoff} <- RouterKit.optional_uint(params, "cutoff_seq") do
      case {kind, cutoff, Map.get(params, "as_of")} do
        {"posting_seq", nil, nil} -> {:ok, {:posting_seq, :latest}}
        {"posting_seq", n, nil} -> {:ok, {:posting_seq, n}}
        {"event_time", n, as_of} when is_integer(n) and is_binary(as_of) -> event_basis(as_of, n)
        _other -> {:error, :invalid_filter}
      end
    end
  end

  defp event_basis(as_of, n) do
    case DateTime.from_iso8601(as_of) do
      {:ok, at, _offset} -> {:ok, {:event_time, at, n}}
      _error -> {:error, :invalid_filter}
    end
  end

  defp slot_filters(params) do
    Enum.reduce_while(@slots, {:ok, %{}}, fn slot, {:ok, acc} ->
      case Map.fetch(params, slot) do
        :error ->
          {:cont, {:ok, acc}}

        {:ok, value} ->
          if Regex.match?(@uuid, value) or (value == "" and slot in @optional_empty),
            do: {:cont, {:ok, Map.put(acc, slot, value)}},
            else: {:halt, {:error, :invalid_filter}}
      end
    end)
  end

  defp entry_filters(params) do
    with {:ok, from} <- RouterKit.optional_uint(params, "from_seq"),
         {:ok, to} <- RouterKit.optional_uint(params, "to_seq"),
         true <- is_nil(from) or is_nil(to) or from <= to,
         {:ok, texts} <- text_filters(params) do
      {:ok,
       texts
       |> put_unless_nil("from_seq", from)
       |> put_unless_nil("to_seq", to)}
    else
      _bad -> {:error, :invalid_filter}
    end
  end

  # The slots (`sku location org_unit responsible lot`, validated like the balances route) narrow the
  # movements to entries with ONE leg carrying all the given pairs (the core `leg_slots` filter); an
  # empty `responsible`/`lot` means "the leg has none". It is how a balance row drills to its history.
  defp movement_slot_filter(params, filters) do
    with {:ok, slots} <- slot_filters(params) do
      if slots == %{},
        do: {:ok, filters},
        else: {:ok, Map.put(filters, "leg_slots", slots)}
    end
  end

  # The core filter key is the atom-free string "scope_subtree"; the id is checked by the core
  # (a bad id answers invalid_filter), the route only bounds the text.
  defp subtree_filter(params, filters) do
    case Map.fetch(params, "scope_subtree") do
      :error ->
        {:ok, filters}

      {:ok, id} ->
        if id != "" and byte_size(id) <= 64 and String.valid?(id),
          do: {:ok, Map.put(filters, "scope_subtree", id)},
          else: {:error, :invalid_filter}
    end
  end

  defp put_unless_nil(map, _key, nil), do: map
  defp put_unless_nil(map, key, value), do: Map.put(map, key, value)

  defp text_filters(params) do
    Enum.reduce_while(@text_filters, {:ok, %{}}, fn key, {:ok, acc} ->
      case Map.fetch(params, key) do
        :error ->
          {:cont, {:ok, acc}}

        {:ok, value} ->
          if value != "" and byte_size(value) <= 200 and String.valid?(value),
            do: {:cont, {:ok, Map.put(acc, key, value)}},
            else: {:halt, {:error, :invalid_filter}}
      end
    end)
  end

  defp reconcile_opts(params) do
    opts =
      case Map.fetch(params, "cursor") do
        {:ok, cursor} -> %{cursor: cursor}
        :error -> %{}
      end

    case Application.get_env(:letflow, :stock_reconcile_statement_timeout_ms) do
      ms when is_integer(ms) and ms in 1..10_000 ->
        {:ok, Map.put(opts, :statement_timeout_ms, ms)}

      _unset ->
        {:ok, opts}
    end
  end

  # -- rendering ----------------------------------------------------------------------------------

  defp refuse(conn, :reconcile_busy),
    do: problem(conn, Error.conflict("request refused"), "reconcile_busy")

  defp refuse(conn, :ledger_read_timeout),
    do: problem(conn, Error.service_unavailable("request refused"), "ledger_read_timeout")

  defp refuse(conn, :cutoff_in_future), do: unprocessable(conn, "cutoff_in_future")
  defp refuse(conn, :as_of_date_in_future), do: unprocessable(conn, "as_of_date_in_future")
  defp refuse(conn, :invalid_timezone), do: unprocessable(conn, "invalid_timezone")
  defp refuse(conn, :run_expired), do: unprocessable(conn, "run_expired")
  defp refuse(conn, _invalid), do: unprocessable(conn, "invalid_filter")

  defp conclusion_answer({:ok, _}, conn, 204), do: Response.no_content(conn)
  defp conclusion_answer({:ok, view}, conn, 201), do: Response.created(conn, view)
  defp conclusion_answer({:ok, view}, conn, 200), do: Response.ok(conn, view)
  defp conclusion_answer({:error, :not_found}, conn, _ok), do: Response.not_found(conn)

  defp conclusion_answer({:error, {:conflict, reason}}, conn, _ok),
    do: problem(conn, Error.conflict("request refused"), reason)

  defp conclusion_answer({:error, {:unprocessable, reason, field}}, conn, _ok),
    do: problem(conn, Error.unprocessable("request refused"), reason, %{"field" => field})

  defp conclusion_answer({:error, _reason}, conn, _ok), do: Response.internal_error(conn)

  defp unprocessable(conn, reason),
    do: problem(conn, Error.unprocessable("request refused"), reason)

  # REQ-846: stable 422 for an over-long or invalid idempotency-key header on the create route.
  defp idempotency_key_too_long(conn),
    do: Response.send_problem(conn, Validation.problem([Idempotency.too_long_error(:header)]))

  defp idempotency_key_invalid(conn),
    do: Response.send_problem(conn, Validation.problem([Idempotency.invalid_error(:header)]))

  defp problem(conn, problem, reason, extra \\ %{}),
    do: Response.send_problem(conn, %{problem | extensions: Map.put(extra, "reason", reason)})
end
