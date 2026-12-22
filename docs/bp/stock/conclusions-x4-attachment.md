# X4: the scan of a conclusion kept with its record

**The design of slice X4; all four slices (P1, X1, X2, X3) are built (22 Dec 2026).** The owner answered O-8 on
19 Dec 2026: *"Keep the scan of the
conclusion with the record? Yes, later (slice X4)."* Owner decision D-285 stays: the application registers and
tracks the conclusions issued by others; it does not print or issue them.

Read with [conclusions.md](conclusions.md) (the register itself: sections 4, 5, 7, 8, 9 and 10). Code pointers were
read on the product trunk at commit `72bb3e279` (19 Dec 2026).

## 1. What the user sees

The conclusion panel (the right side of `admin/stock/conclusions`) gets a fourth tab: **Documents** (ru «Документы»,
kk with the catalog). The tab holds the files kept with the conclusion: the scan of the paper the authority gave.

- **The list.** One row per file: the file name (the name of the uploaded file), the kind (PDF or picture), the size,
  the day it was added, who added it. The first row is the main file (the scan of the conclusion itself); the other
  rows are its annexes.
- **The actions.** Add (choose a file), Open (the file opens in a new tab), Replace (choose another file for the
  same row), Delete (the row is removed after a confirm).
- **Who may.** The people who may read and write the conclusion (section 3). A reader sees the list and opens a
  file; a writer adds, replaces and deletes.
- **The empty state.** A new conclusion has no file: the tab says "no file yet" and shows the Add button.

### 1.1 The states

| State | What the user sees |
|---|---|
| loading | the skeleton of the list |
| empty | "no file yet" and the Add button |
| error (the list does not load) | the error banner and the Retry button (the shared `QueryStateBoundary`) |
| the file is too big | the refusal at the Add button: "the file is bigger than 10 MB" (the server's own answer, in the user's language) |
| the wrong kind of file | the refusal at the Add button: "this is not a PDF or a picture" |

### 1.2 The rule of the state of the conclusion

| The conclusion is | Add | Replace | Delete |
|---|---|---|---|
| draft | yes | yes | yes |
| registered | yes | refused | refused |
| cancelled | refused | refused | refused |

Why: a registered conclusion is not changed (EEC Collegium Decision No. 45 of 16 May 2012, item 3: an issued
conclusion is not changed; it is cancelled and entered again). The scan of the issued document is part of that
document, so it is not replaced and not deleted. Adding is still allowed, because the paper may arrive after the
registration; the file that is added then belongs to the issued document and stays with it.

**Replace** is one action for the user: the old file is removed and the new one is added. Two history lines are
written (the old file removed, the new file added). The same bytes twice are not an error: the file that is already
there is kept.

**The download header.** The file is sent with its own type, `nosniff`, `inline` (a PDF opens in the browser) and
`cache-control: private, max-age=86400` — the same header the platform's photo gallery sends
(`lib/letflow/modules/assets/card_photos.ex`, lines 91 to 94).

## 2. The platform gap

### 2.1 What the platform already has for this

| Problem | Existing piece | Verdict |
|---|---|---|
| a file kept with a record | the generic record attachment path: `POST`, `GET`, `DELETE /api/v1/entities/records/:entity_type/:record_id/attachments` (`lib/letflow/routers/entities.ex`, lines 107 to 110), the table `entity_record_attachments` and the content store `repository_artifacts` (`lib/letflow/repository/entity_attachments.ex`) | **Reused in part.** The storage, the size limit, the scan and the header are there and take a PDF today; the header of that path is a download (`attachment; filename="..."`, `lib/letflow/routers/entities/record_attachments.ex`, line 393). **Deviates because** the generic write route refuses a module-owned type (403 `entity_type_managed`, the same file, lines 104 and 409) and its permissions (`EntitiesAttachmentsManage`, `EntitiesAttachmentsRead`) are not the conclusion's |
| a file kept with a record, under the module's own rules | the core attachment service `Letflow.Attachments` (`lib/letflow/attachments.ex`) with the owner registry (`lib/letflow/attachments/owners.ex`); the users of the service today are the assets (the card photos, `lib/letflow/modules/assets/card_photos.ex`), the maintenance (the photos of a work request, `lib/letflow/modules/maintenance/photos.ex`) and the platform (the screenshot of a problem report, `lib/letflow/problem_reports.ex`); the registry holds three more owner kinds for the master module (the photo of a catalog item, of a lot and of a place) | **Reused.** The service has the owner registry, the caps, the rate limit, the storage quota, the replay, the audit and the download header. **Deviates because** it takes pictures only: `Letflow.Attachments.Image.check/2` decides the type by the first bytes and accepts only JPEG, PNG and WebP (`lib/letflow/attachments/image.ex`, lines 56 to 59); anything else is refused as `:photo_type_not_allowed` |
| the file type | the allow-list of the platform: `@allowed_content_types` of `Letflow.Repository.Attachments` (line 142) — `application/pdf` is already in it | **Reused** |
| the size limit | `@max_upload_bytes` 26 214 400 (25 MiB) of `Letflow.Repository.Attachments` (line 130); the procurement module pins the same number (`lib/letflow/modules/procurement/attachments.ex`, `@max_bytes`) | **Reused as the outer limit.** The slice sets its own smaller cap (section 5) |
| the virus and content scan | `Letflow.Repository.Attachments.scan_content/2` (line 286) with the default adapter `Letflow.Repository.AttachmentScanner.SignatureHeuristic` (an EICAR signature check); the core service calls the same function (`lib/letflow/attachments.ex`, lines 106 to 114) | **Reused** |
| the bytes at rest | the generic path keeps them in `repository_artifacts`, one row per sha256 inside the tenant's own schema (INV-1); the core service keeps its own blob table `attachment_blobs` | **Reused in part** — the platform has two byte stores today |
| a file on a purchase request | the procurement module (`lib/letflow/modules/procurement/attachments.ex`): its own link table, the platform's allow-list, the platform's scan, the platform's content store | **Reused as the pattern** — a module may use the platform's primitives from its own module |

So the platform gap is **not** "the platform cannot keep a PDF". It can. Two things are missing:

1. The core attachment service has no kind for a document: the type is decided by the first bytes and only three
   picture types pass.
2. The generic record attachment route refuses a module-owned type, so the conclusion cannot use that route as it
   is; and its permission atoms are the generic ones, not the conclusion's.

### 2.2 The platform slice (area platform)

What the attachment service must change to take a document (a PDF or a picture) as well:

| What | The rule | The file |
|---|---|---|
| the kind of a file | a purpose in the owner registry names the kind: `photo` → picture (as today), `scan` → document | `lib/letflow/attachments/owners.ex` |
| the type check | a document is a PDF when its first bytes are `%PDF-`; a picture is decided as today. The content type the caller declares is never an input | NEW `lib/letflow/attachments/document.ex` (the checker) and `lib/letflow/attachments.ex` (the dispatch on the kind of the purpose) |
| the size limit | 10 MiB for a document (section 8, A-2; an assumption). The caps of a picture stay as they are | `lib/letflow/attachments/document.ex` |
| the picture of a document | there is none: a document has no thumbnail | `lib/letflow/attachments.ex` (the thumbnail stays nil) |
| the stored blob | a document blob has no width and no height. The table allows it: the columns are nullable (`priv/repo/migrations/20261116200001_create_attachments.exs`, lines 26 and 27) | no change |
| the virus and content scan | unchanged: the same `scan_content/2` on the bytes, before the bytes are written | no change |
| the file name | the link of the service has no name today (`lib/letflow/attachments/link.ex`: caption, position, main flag — no file name). A document keeps its name: the name of the uploaded part, at most 255 characters, the path part of it dropped. The name is a label only; it is never a path and never a name of a file on disk | `lib/letflow/attachments/link.ex` and a tenant migration for the column |
| the download header | the type of the stored blob, `nosniff`, `inline` with the file name in it, `cache-control: private, max-age=86400` | the route of the stock module (section 5, X1) and `lib/letflow/attachments.ex` (the content answer) |
| the audit | unchanged: `attachment.added`, `attachment.removed`, `attachment.changed` in the company's own schema, without the bytes and without the file name | no change |

The files the platform slice touches (about 9):

1. NEW `lib/letflow/attachments/document.ex` — the checker of a document: the first bytes, the size cap, no pixels.
2. `lib/letflow/attachments.ex` — the dispatch on the kind of the purpose; a document has no thumbnail; the file name
   is taken, cut and kept; the content answer carries the name.
3. `lib/letflow/attachments/owners.ex` — the kind of a purpose (`photo` → picture, `scan` → document). The owner line
   of the conclusion comes with the stock slice (X1), as the assets slice added its own line.
4. `lib/letflow/attachments/link.ex` and a new tenant migration — the file name on the link. The migration moves the
   pins of the tenant migrations (`test/support/tenant_fixture.ex` and its count), so the slice re-derives them.
5. NEW `test/letflow/attachments/document_test.exs` — the checker on its own.
6. `test/letflow/attachments_test.exs` — the service with a document: add, list, content, delete, the refusals.
7. the map row of the platform area and the route inventory.

The change touches a service that the assets, the maintenance and the problem-report slices use today, and
that the registry holds three more owner kinds for, so it gets its own security review. The pictures must behave
exactly as before: the existing tests of the attachments pass unchanged.

### 2.3 The other way (a note for the owner)

The alternative: the stock module uses the generic record attachment path directly
(`Letflow.Repository.EntityAttachments`), the way the procurement module uses the platform's primitives. Then no
platform file changes at all: the module's own route carries the module's permissions and its own type check.

- **For it:** the smallest build; one set of bytes at rest (`repository_artifacts`); the storage, the limit, the
  scan, the header and the file name are already there (the table has a `file_name` column).
- **Against it:** the shared path does not check the declared content type against the bytes (its own rule INV-a:
  the declared type is caller metadata, never a verified fact), so the module must check the first bytes itself; the
  module writes its own audit lines; the module must delete its file rows before it deletes a draft (the table's
  foreign key to the record has no delete rule); and the platform keeps two byte stores (the pictures in
  `attachment_blobs`, the files in `repository_artifacts`) — which procurement already started.

**This design recommends the platform slice of section 2.2**, so that every module that keeps a file with a record
uses one service and one set of rules. The owner may choose the other way; the stock slice below changes only in
its own files.

### 2.4 Deviations flagged to the owner (D-252)

- The core attachment service knows only pictures today. Adding a document kind is a change to a shared,
  security-sensitive path.
- Option (a) of section 2.2 (the core service) or option (b) of section 2.3 (the generic record path): the owner
  chooses. This design recommends (a).
- The numbers with no source in the standards — five files per conclusion and 10 MiB — are assumptions (section 8).

## 3. Tenant isolation and permissions, in words

- The file belongs to the company of the conclusion. The bytes live in that company's own schema (INV-1).
- No path takes a tenant identifier. The company comes from the sign-in, as in every other route of the stock module
  (`lib/letflow/modules/stock/router.ex`, the conclusion routes).
- The file of a conclusion of another company is not found: the same 404 as an unknown id (INV-5).
- The link is written under the owner `stock_conclusion` and the id of the conclusion. The service reads a link under
  that owner only, so a file id of another conclusion is the same 404.
- **Reading** a file: `StockRead` — the same permission that reads the conclusion.
- **Writing** (add, replace): `StockPost` — the same permission that writes a draft.
- **Deleting** a file: `StockPost` as well. The cancel of a conclusion stays `StockReverse`; a file needs none of it.
- Only the tenant-wide holders may do it: a reader scoped to an org unit gets "not available to you", the same rule
  as the register itself (`lib/letflow/modules/stock/minimums.ex`, its moduledoc).
- The file name of one company never reaches another: the bytes are served under the owner of the conclusion only.

## 4. The audit lines

One line per change, in the company's own schema, without the bytes and without the file name (the rule of the core
service, `lib/letflow/attachments.ex`, the `audit!` function):

| Action | When |
|---|---|
| `attachment.added` | a file is added to a conclusion |
| `attachment.removed` | a file is deleted, or the old file of a replace |
| `attachment.changed` | nothing today: this slice has no caption and no order |

The register's own lines (`stock_conclusion.created`, `stock_conclusion.changed`, ...) are not touched: a file is not
a field of the conclusion. The Documents tab shows its own list with the day and the who; the company's audit trail
holds both kinds of line.

## 5. Build slices, in order

Each is one task of at most 15 files and about 500 lines.

| # | Title | Size | Depends on |
|---|---|---|---|
| P1 | platform: the attachment service takes a document (a PDF) | M, about 9 files | none |
| X1 | stock: the files of a conclusion (the API) | M, about 8 files | P1 |
| X2 | web: the Documents tab of the conclusion panel | M, about 9 files | X1 |
| X3 | UAT: the walkthrough and the browser scenario of the files | S, about 4 files | X2 |

### P1 — the attachment service takes a document

The checker of a document (the first bytes are `%PDF-`, the size cap, no pixels), the dispatch on the kind of the
purpose, and the kind of a purpose in the owner registry.

Acceptance that can be checked:

- a document purpose checks the bytes: a PDF passes; a text file renamed to `.pdf` is refused; the content type the
  caller declares is never an input (the same rule the picture path follows).
- a document over the cap is refused with the size reason of a document.
- the scan runs on the bytes of a document as it runs on the bytes of a picture: an EICAR file is refused and nothing
  is written.
- the file name of the upload is kept on the link (the path part of it dropped, at most 255 characters) and is in the
  content header; it is never used as a path and never as a name of a file on disk.
- the blob of a document has no width and no height; the list of the links answers the type, the byte size and the
  file name.
- a picture behaves exactly as before: the existing tests of the attachments pass unchanged.
- the security review of the shared service passes.

### X1 — the files of a conclusion (the API)

The module `Letflow.Modules.Stock.ConclusionAttachments` and the routes of the stock module:

| Method and path below `/conclusions/:id/attachments` | What | Permission |
|---|---|---|
| `GET` | the list of the files | `StockRead` |
| `POST` | add a file (multipart, the part is named `file`) | `StockPost` |
| `PUT /:attachment_id` | replace the file | `StockPost` |
| `DELETE /:attachment_id` | delete the file | `StockPost` |
| `GET /:attachment_id/content` | the bytes | `StockRead` |

Acceptance that can be checked:

- a draft: add, replace and delete work.
- a registered conclusion: add works; replace and delete are refused (409 `conclusion_registered`).
- a cancelled conclusion: every write is refused (409 `conclusion_cancelled`).
- a conclusion of another company is the same 404 as an unknown one; a file id of another conclusion is the same 404.
- a role without `StockRead` is refused 403; a reader scoped to an org unit gets the same "not available to you"
  answer as the register.
- a draft that is deleted takes its files with it: no file is left of a conclusion that is not there.
- the audit lines of section 4 are written.
- the cross-tenant negative test (INV-10): a file of another company is not readable.

### X2 — the Documents tab

The tab with its list, the four actions, the states of section 1.1, the texts in en, ru and kk, the harness screen and
the shots at 1440 and 390, the navigation pins.

Acceptance that can be checked: a file is added from the menu of the panel without a prefill, the list shows it, it
opens, it is replaced and it is deleted; the empty, loading, error, too big and wrong kind states are drawn; a reader
without the write permission sees the list and no Add button.

### X3 — the UAT

The walkthrough `test/uat/processes/BP-STOCK-59-conclusion-scan.json` and the browser scenario; the map row
BP-STOCK-59 is set to `implemented` when the code and the test are both there.

## 6. The process-map rows

`BP-STOCK-59` in `docs/bp/stock.json`: "Keep the scan of the conclusion with the record". Status `implemented` — the
slices P1 (the document kind of the core attachment service, T-4907), X1 (the API of the files of a conclusion,
T-4908), X2 (the Documents tab of the panel, T-4909) and X3 (the walkthrough and the browser scenario, T-4910) are
built; the row is `implemented`. The rows of the register itself (`BP-STOCK-57`
and `BP-STOCK-58`) are `implemented`: the slices S1 to S5 and S8 to S10 of [conclusions.md](conclusions.md) are on
the trunk.

## 7. Practice followed (two sources) and CORE against TENANT CUSTOMIZATION

| Source | What it says | Used here |
|---|---|---|
| ISO 15489-1:2016, *Information and documentation — Records management — Part 1: Concepts and principles* | a record that is registered keeps its evidence with it; the electronic form of a record and its metadata are one record. (The clause numbers are **UNVERIFIED**: the standard was not opened in this round) | the scan stays with the conclusion; the file is a part of the record, not a loose note |
| ISO 32000-1:2008, *Document management — Portable document format — Part 1: File format* | the PDF file starts with the marker `%PDF-`; the format carries the document itself. (The clause numbers are **UNVERIFIED**: the standard was not opened in this round) | the type check of the document by its first bytes |
| EEC Collegium Decision No. 45 of 16 May 2012, item 3 (read at alta.ru/tamdoc/12kr0045 on 15 Dec 2026, cited in [conclusions.md](conclusions.md) section 2) | an issued conclusion is not changed; if its data must change, a new one is issued and the old one cancelled | the scan of a registered conclusion is not replaced and not deleted |

| CORE (as in the books) | TENANT CUSTOMIZATION | Upgrade-safe |
|---|---|---|
| the file kept with the record, its name, its kind, its size, the day and the who | nothing: the cap of the files and the size limit are platform values of the slice, not company settings | not applicable |
| the type of the file is decided by the bytes, never by what the caller says | nothing | not applicable |
| the file is scanned before it is stored and is served with a safe header | nothing | not applicable |
| an issued document is not changed: the scan of a registered conclusion stays as it is | nothing | not applicable |

## 8. CLEAR and OPEN

**CLEAR** (the sources above and the standard practice decide): the tab and its four actions; the four states; the
rule of the state of the conclusion; the file is checked by its bytes; the file is scanned; the file belongs to the
company of the conclusion; the same permissions as the conclusion; the audit lines.

**OPEN** (assumptions and the numbers with no source). Each is marked, not decided.

| # | Question | What this design takes | Who confirms |
|---|---|---|---|
| A-1 | how many files per conclusion | five (the owner registry of the service takes a cap per purpose; the assets card takes ten pictures, the maintenance request five) | UAT assumption, to be confirmed by the process owner |
| A-2 | how big one file may be | 10 MiB (the platform's outer limit is 25 MiB, the cap of a picture is 5 MiB) | UAT assumption, to be confirmed by the process owner |
| A-3 | may a file be added to a registered conclusion | yes, but not replaced and not deleted (section 1.2) | the owner's answer may close this |
| A-4 | which path the files take: the core service (section 2.2) or the generic record path (section 2.3) | the core service | the owner decides; the build slices follow the recommendation |
