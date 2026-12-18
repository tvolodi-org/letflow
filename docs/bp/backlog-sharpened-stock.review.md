# BA cross-check of `backlog-sharpened-stock.md` (T-4010)

Docs only. Read through `git show origin/main:<path>` and `git grep origin/main` on 4 Dec 2026; nothing run on QA.
Compared with the nine sibling pages `docs/bp/backlog-sharpened-{assets,designer,exam,maintenance,master,mes,platform,procurement,tenant-admin}.md`.
Rule D-251/D-252 as in the task. Checks: (1) sources, (2) CORE/TENANT split, (3) code places, (4) verdicts.

## Summary verdict table

| Task | Page verdict | Reviewer verdict | Why |
|---|---|---|---|
| T-3775 BP-STOCK-07 | NEEDS A CHANGE | AGREE | `BP-STOCK-07.json` is on main, in `test/uat/chains/rc-stock-documents.json`; the map entry is `implemented`. |
| T-3776 BP-STOCK-11 | READY | DISAGREE: NEEDS A CHANGE | the file EXISTS on main (see 3.1); correction 2 of the page is wrong. |
| T-3777 BP-STOCK-18 | NEEDS A CHANGE | AGREE | file is on main, chain `test/uat/chains/rc-bp-stock-assets.json`; no `BP-ASSETS-07` file (the page's check holds). |
| T-3808 BP-STOCK-22..25 | READY | DISAGREE: NEEDS A CHANGE | 23 and 25 are already covered by SEC-STOCK-13 / -14 (see 3.2); only 22 and 24 remain. |
| T-3778 BP-STOCK-46b | READY | DISAGREE: NEEDS A CHANGE | the scenario file exists (see 3.3); the task is an amendment, not a new file. |
| T-3809 STOCK-55 | NEEDS A CHANGE | AGREE, with three wrong file paths (see 3.4) | |

## 1. Sources: existence and the way of citing

- The page cites no file as a source that it opened; every standard is "from memory" and marked UNVERIFIED (136 UNVERIFIED marks over the ten pages, one `[row]` mark, only in this page). Consistent with the rule: no clause number is given as read.
- Header line 5-7 says `docs/backlog-candidates-stock.md` (T-3741) and `client1-org-and-places.md` are NOT in this tree. Checked: `git ls-tree -r origin/main` finds no `backlog-candidates-stock*` and no `client1-org*`. The statement holds. The siblings say the same of their own candidates pages (assets, mes, exam, designer, master, platform, tenant-admin). Consistent.
- Inconsistency A (marking): this page marks a claim from the missing pages with `[row]`; no sibling uses that mark (they write "the rows came with the task text"). The mark is clearer; the siblings should adopt it, or this page the sibling wording. Proposed: keep `[row]` and add the same sentence to the siblings (one line each).
- Inconsistency B (a source cited with a clause that the page itself calls unread): the page cites "IAS 2 para. 9-10 and 34", "IAS 16 para. 7", "IAS 2 para. 6", "ISO 9001:2015 cl. 7.5.3", "cl. 8.6", "COSO principle 10" and always marks them UNVERIFIED. The text of the header says "no clause number is given that was not read". Both cannot hold: a number given from memory IS a clause number not read. The assets and procurement pages avoid the clash (procurement S1 cites the clause TITLE only; tenant-admin says "UNVERIFIED clause numbers: not given"). Corrected text for lines 3-7 of the page: "Standards are cited by number and title. A clause or paragraph number written here comes from memory, was not opened, and is marked UNVERIFIED; do not copy it into a requirement before it is read."
- Inconsistency C (same source, different citation): OWASP ASVS is "V4 access control and V12 file upload" here (T-3808) and in tenant-admin ("chapters V4 and V12, chapter level only"): the same. Assets writes "ASVS 4.0 V4" and adds "API1"; this page uses "API2 and API4" for the same kind of rows (shared-access token, upload size). The mapping is defensible (API2 broken authentication; API4 resource consumption), but then the tenant-admin upload rows (BP-38) cite only ASVS V12. Not an error; name it so a reader does not think one of them is wrong.
- Fewer than two sources: T-3777 gives IAS 16 and IAS 2 (two, same body, IFRS) and no book or second practice; T-3778 gives ISO 9001 and "GS1 / APICS CPIM" (the latter without a title: "receiving practice" is not a citable source). Rule asks "at least two recognised sources". Proposed addition for T-3778: "APICS CPIM Learning System, module on receiving and inspection (UNVERIFIED edition)"; for T-3777: "IFRS Foundation, IFRS Standards, IAS 16 and IAS 2 are one body: add a national chart-of-accounts practice for reclassification between inventory and fixed assets, UNVERIFIED".
- T-3809 cites WAI-ARIA APG 1.2, WCAG 2.1 and Nielsen (1993): three, fine. The page writes "Nielsen, Usability Engineering (1993)": a book title and year, consistent with the other pages' habit.

## 2. CORE vs TENANT CUSTOMIZATION: one rule across areas?

The rule used by the siblings (assets, mes, procurement, platform): CORE = what the books fix and the product enforces; TENANT = a setting, a template, a role grant or a process definition; a deviation that cannot live in a tenant is stated with three options and flagged to the owner. Findings:
1. T-3809 (this page) is the only item that follows the rule fully (three options a/b/c and a recommendation). Good; the mes page does the same for its shared `ui/` change.
2. T-3775: names the tenant part as "the approval rule `stock_opening/approve` and the process definition". The page does not say where that rule is stored (a tenant setting, or the pack?). Siblings (assets A3, maintenance) give a `file:line` for the customization point; the task here should, or say "not located". Not checked in this review beyond the scenario's own text: UNVERIFIED.
3. T-3776: the CORE is called "the printed documents render from the issued version; language and form are request values", and `lang`/`form` are listed as TENANT. A request parameter is not tenant customization (the caller chooses it per call). Corrected text: "Core: the issued version, the kinds, the forms inv10/inv18. Tenant: the company docx template, the commission names. Per call (neither core nor tenant): `lang`, `form`, `format`."
4. T-3808: "Core: refusals are fixed. Tenant: the shared-access setting (on/off), the voice provider." Consistent with tenant-admin B-rows. But "the voice provider" is not shown by a `file:line`; siblings give one for each tenant point. Mark it UNVERIFIED or cite (candidates: `lib/letflow/routers/shared_stock_access.ex` `post "/voice"` at :98 and the voice route at `lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/documents/:id/post`; the setting that picks the provider was not read here).
5. T-3778: puts "whether the type exists (`stock_inspection`)" and "the role that inspects (StockInspect)" under TENANT. The existence of the document type is a PACK fact (installed with the module version), not a tenant choice; the page itself says the 409 `definition_not_active` appears "on a pack installed before it". Corrected: "Core: the document kind and its shape. Tenant: who holds `StockInspect` (a role grant). Pack/version: whether the type exists on this tenant."
No page uses the word CORE for something a tenant may change, apart from points 3 and 5 above.

## 3. Code places (file:line) on origin/main

Read for every place in the page. OK = the cited line says what is claimed.

| Place cited | Result |
|---|---|
| `lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/counts/:id/cancel` paperwork route | OK (`authz_get "/counts/:id/paperwork/:kind", :StockRead`) |
| `router.ex` print route | OK |
| `router.ex` docs table | OK (REQ-736 line, `form=inv18`/`inv10`) |
| `router.ex` `/stock-workbook/check` | OK; the error atoms are at :444-446 and :477-479 |
| `router.ex` "`POST /voice/draft`" | MOVED: :763 is a comment line; the route is `router.ex` (`/voice/transcribe` :771, `/voice/draft-text` :778 OK) |
| `router.ex` 413 `audio_too_large` | :1167 is `voice_problem(413)` and says "request refused"; the code `audio_too_large` was not read on that line. Reword: "`voice_problem/1` at :1167 maps 413". |
| `router.ex` `POST /inspections` | OK (`:StockInspect`) |
| `router.ex` / "table line 46-47" | :41 is the docs row of `POST /inspections`: the page calls it "the docs table, not the check" (correct) |
| `lib/letflow/modules/stock/stock.ex::stock.reverse_document` `post_kind_change_out`; `lib/letflow/modules/stock/stock.ex` | OK |
| `ledger_policy/declare.ex` | OK (`def declare(command, _registration)`) |
| `documents/opening_checks.ex` | OK (`check_all`), but it is "check all" for an opening: the page's claim "check of a non-opening" is about the route, not this function. Not a place error. |
| `documents.ex` `inspection/3`;  | OK; the refusal codes sit at `documents.ex` |
| `lib/letflow/modules/stock/documents/inspection_shape.ex` | line is `@quantity_max_bytes 25`: OK as a shape file, not a rule. |
| `checks.ex` `inspection/2`; `lines_incomplete` at :180 | OK |
| `lib/letflow/modules/stock/stock_workbook.ex` `default_location_id` | OK |
| `lib/letflow/modules/stock/old_app_reads.ex` | OK (moduledoc line about `location_id`) |
| `lib/letflow/routers/shared_stock_access.ex::GET /qoimeks/:tenant_slug/catalog` `/catalog` `/voice` `/balances` `/movements` | OK as route lines (the file also has `GET /codes/lookup` and `GET /movements`: the "six calls" of item 24 are NOT six distinct routes; count them in the route table before writing the file, as the page already says) |
| `shared_stock_access.ex` "rate limit `AuthAttemptLimit`" | MOVED: :74 is `require Logger`; the plug is `shared_stock_access.ex` (`plug(AuthAttemptLimit, mode: :failures)`), `plug(:authenticate)` :80, `authenticate/2` :149 |
| `web/src/components/ui/Select.tsx` native select | OK |
| `web/src/modules/stock/documents/LinesEditor.tsx` | MOVED (path): the file is `web/src/modules/stock/documents/LinesEditor.tsx`; the lines :175 (place) and :180 (responsible) are right there |
| `DocumentForm.tsx` | path MOVED: `web/src/modules/stock/documents/DocumentForm.tsx`; every line is a `<Select` |
| `grep default_location web/src/modules/stock` finds nothing | HOLDS (grep over `web/src` finds it only in `catalog_items` and the harness fixture) |

Moved or wrong: `router.ex` (now :765), `shared_stock_access.ex` (now :79), the three web paths (`documents/` missing). The cited lines of the page that are at 5390s-era merges are otherwise stable.

### 3.1 BP-STOCK-11 (T-3776): the file exists
`git ls-tree origin/main` lists `test/uat/processes/BP-STOCK-11.json`, added by "Runner scenario: count paperwork and Inv-10 / Inv-18 print (#5391)". Its description: a read-only walk "checks download availability, not the contents or headers"; status `planned` in the file, `implemented` in `docs/bp/stock.json` with `scenario` set. So page "Correction 2" (the map entry has `scenario: null`, no file) is FALSE, and the verdict READY is wrong.
Corrected text for the note: "VERDICT: NEEDS A CHANGE OF THE ROW. `BP-STOCK-11.json` is on main (#5391) and `stock.json` names it. What is open: the file checks availability only; the acceptance (xlsx content type for order/sheet/differences, `form=inv10|inv18` PDF type, refusals `invalid_lang`/`document_not_issued`/unknown kind 404) must be compared with its steps, and only the missing ones added. The file's own `status` (`planned`) disagrees with the map (`implemented`): fix one. Correction 1 (fixture `BP-10-formal-count-order.json`) stays: that file is on main."

### 3.2 BP-STOCK-22..25 (T-3808)
- 23 → `SEC-STOCK-13-upload-types-and-limits-refused.json` (`bp_entry: BP-STOCK-23`) on main; 25 → `SEC-STOCK-14-typed-draft-is-untrusted-text.json` (`bp_entry: BP-STOCK-25`). Both map entries are `implemented` with `scenario` set.
- 22 and 24 have `scenario: None` in `stock.json` and no file.
Corrected text: "VERDICT: NEEDS A CHANGE OF THE ROW. Only 22 and 24 (the shared-access pair) are open; 23 and 25 are delivered by SEC-STOCK-13 and -14: verify them against the acceptance, do not re-write. The 'runner needs a file-body step' pitfall applies to nothing that remains (22/24 send no file)."

### 3.3 BP-STOCK-46b (T-3778)
`test/uat/processes/BP-STOCK-46-inspection-document.json` is on main (#5395); `stock.json` entry `BP-STOCK-46` is `partial` with that file as `scenario`. The page's closing sentence "set `scenario` and re-run `bp_doc.py stock`" is already done. Corrected: "VERDICT: NEEDS A CHANGE OF THE ROW: the file exists; the task is to compare its steps with acceptance (1)-(4) and the refusals and add only the missing (the entry stays `partial` until they are there)." The refusal codes `receipt_not_found`, `receipt_not_issued`, `receipt_already_inspected`, `lines_incomplete` are in the code (3. above); `damaged_exceeds_received` and the 422 status were not read in this review: UNVERIFIED, read `checks.ex` before the file asserts them.

### 3.4 T-3809
Add the paths from section 3; the two points (shared `Select` is native, no default place in the web) stand. Size: agree that ~450 is low for option (a).

## 4. Verdict-by-verdict, in order of the page

- T-3775: AGREE. Add: the gap named (a storekeeper refusal on `POST /documents/:id/check` of a non-opening) is checked against `BP-STOCK-07.json` has `expect_refused` once (count 1 by grep); whether that one is the check route was not read: the first step of the task stays "read the file".
- T-3776: DISAGREE, text in 3.1.
- T-3777: AGREE. Also say the file is `implemented` in the map and name its dry-run verdict as unread here.
- T-3808: DISAGREE, text in 3.2.
- T-3778: DISAGREE, text in 3.3 (plus the core/pack split of section 2.5).
- T-3809: AGREE.

## 5. Cross-area items found while reading (for the owner, not for this task)
- The designer page says main is red on `check_catalog.py` for uncovered `stock_receive_inspect/*` steps in `priv/modules/stock/pack.json`. The stock page does not mention it, though T-3778 (inspection) is exactly that area. If that is still true, the T-3778 task must cover those steps in `docs/bp/stock.json`; this review did not re-run the checker (read-only, no tool run).
- Three of the ten pages (assets, mes, exam) lack a one-line "already delivered" list at the top; the master and platform pages have it. The stock page found three delivered rows only in the body (07, 18) and missed three more (11, 23/25, 46 scenario); a top list would have made the check visible.
