# Stock design: register of import and export conclusions (ТН ВЭД)

Written 15 Dec 2026 by the business analyst (task T-4595, owner order: the customer SSS asks to track import and export
conclusions). **A design page, documentation only:** no code, no tenant, no module install. Code pointers were read on the
product trunk at commit `f8f306406` (15 Dec 2026). No flag and no new permission (D-277).

## 1. The customer's text (translated)

- A conclusion for the import and for the export of goods to Russia. A conclusion is issued for each position by customs
  nomenclature codes (ТН ВЭД). It is issued for a definite period. Order the conclusions by nomenclature (item) and by
  kind (import or export). A warning about the end of a conclusion. Tracking of the issuing of conclusions.
- Preliminary register design: (1) conclusion code; (2) name, filled from the code and the conclusion date; (3) validity
  from and to; (4) the items under the conclusion, a list from the item catalog; (5) kind: import or export; (6) a
  notification to a user address N days before the end, who receives it is set in the system settings.

## 2. Practice followed (two sources)

| Source | What it says | Used here |
|---|---|---|
| EEC Collegium Decision No. 45 of 16 May 2012 (unified form of the conclusion, a permit document), methodical instructions as amended by Decision No. 15 of 7 Feb 2023; text read at alta.ru/tamdoc/12kr0045 on 15 Dec 2026 | item 2: a conclusion is issued for goods under **one** ТН ВЭД code; item 3: an issued conclusion is **not changed**; item 4: if its data must change, a new one is issued and the old one cancelled; item 8: it has its own number; item 11: kind of movement (import, export, temporary import, temporary export, transit); item 23: a "valid until" date | one code per conclusion with a list of items; cancel and re-enter instead of edit; number, kind, end date |
| SAP Global Trade Services, Legal Control, licence master data (SAP Learning, "Defining License Types", <https://learning.sap.com/courses/configuring-the-essential-functions-of-sap-global-trade-services/defining-license-types_eda6f6a6-6926-4c61-80a1-489957f2712f>, read 15 Dec 2026) | a licence has a validity, optional value and quantity fields, and a status from a fixed list, including "applied for" | validity and state in the register; quantity limits and "applied for" are OPEN points |

**UNVERIFIED:** that Decision 45 is the form the customer means. It covers non-tariff measures in trade with third
countries, and Russia is inside the EAEU. The customer's document may be an export-control or another national permit
(open point O-2). Nothing below depends on the answer except optional fields.

### 2.1 CORE and TENANT CUSTOMIZATION (D-251, D-252)

| CORE (as in the books) | TENANT CUSTOMIZATION | Upgrade-safe |
|---|---|---|
| the conclusion record: number, date, kind, one ТН ВЭД code, validity from and to, the items | own extra fields: **not in this delivery** (see below) | not applicable |
| a registered conclusion is not changed; it is cancelled with a reason and entered again | nothing | not applicable |
| a warning before the end date | how many days before (`stock.conclusion_warning_days`, section 6) | yes: a company setting, no upgrade writes it |
| the warning reaches named users of the company | who they are (`stock.conclusion_warning_user_ids`); none = no mail | yes: a company setting |
| the warning mail | its subject and body per language, on the existing screen `admin/notification-templates`, within the listed placeholders | yes: stored per company |
| print of one record and of the register | a company `.docx` copy of either form per language, with versions and rollback, on `admin/official-forms` (the PDF keeps the shipped layout) | yes, with one condition: if a later release makes the copy fail the template check, the `.docx` print is refused (`form_template_outdated`, never a silent switch to the shipped form) until the company uploads a corrected copy |
| the register on one screen: filter, search, sort, history | nothing | not applicable |

**Deviations flagged to the owner (D-252):**
- **Own fields.** A company cannot add a field to the record in this delivery. The platform stores tenant `x_` additions to
  module record types (`lib/letflow/entities/type_extensions.ex`), but that module says it does not change how a record is
  validated or stored, and the slices below do not show such fields. Options: (a) add the field to the module as optional,
  once the customer's sample (O-2) shows it (recommended); (b) support `x_` fields on this record when the platform's
  record handling does; (c) keep it in the note.
- **Kinds.** The customer asks for import and export only. EEC item 11 also names temporary import, temporary export and
  transit. More kinds would be a module change, not a company setting; add them only if the sample needs them.
- **One warning.** A second warning, or a different N per conclusion, is not a company setting either (O-6).

## 3. Rule of thumb (D-223), registers (D-225)

| Flow | Side | Why |
|---|---|---|
| Enter, register, cancel a conclusion | **data form** (not a process) | one record, one person, no routing, no waiting |
| Warning before the end | **script** (scheduled job) | no human on the main path; a mail to people is the result |
| Print | function | no decision |
| Applying to the authority and waiting for the conclusion | not built; if the customer wants people, steps and waiting in the system, it is a **business process** (O-3) | |

The register is **not** a ledger and posts nothing: no approve event writes to any register (D-225).

## 4. The record

`stock_conclusion` (header) and `stock_conclusion_item` (one row per item), two stock-owned entity types declared
`:tenant_wide` (a conclusion belongs to the company, not to an org unit).

| Field | Rule |
|---|---|
| number ("conclusion code") | required text, 1 to 64 characters; unique together with the conclusion date among records that are not cancelled |
| conclusion date | required; the date printed on the document (the customer's point 2 needs it) |
| name | filled by the server: `<number> от <dd.MM.yyyy>`; not typed |
| kind | required: import or export |
| ТН ВЭД code | required; digits only (spaces dropped on input), 4 to 10; one code per conclusion (recommended, O-1) |
| valid from, valid to | both required; to is not before from |
| issued by | optional text (the authority) |
| note | optional text |
| items | at least one to register; active catalog items; each item once per conclusion; an item may be on many conclusions |
| state | draft, registered, cancelled (with a reason and date) |

**Derived validity** (computed, never stored), for registered records: *not yet valid*, *valid*, *ending* (the end date
is within N days), *expired*.

**Edit, delete, cancel.**
- A **draft** is edited freely and may be **deleted**.
- A **registered** conclusion is never deleted and its fields are not edited (EEC item 3): it is **cancelled with a
  reason**. The panel offers "Copy to a new draft" so a typing error or a re-issue is quick to enter. Note and "issued by"
  stay editable (they are not part of the document).
- A cancelled conclusion is read-only and stays in the list behind the state filter.
- A catalog item that is later made inactive stays on its conclusions and is marked.

**Refusals** (nothing written): unknown or inactive item, or an item of another company (the same 404, INV-5); end before
start; no item at registration; a duplicate number and date; edit or delete of a registered record; cancel without a
reason; a caller without the permission (403).

**Permissions (existing stock atoms, no new one):** read `StockRead`; create, edit, delete a draft, register `StockPost`;
cancel `StockReverse`. The storekeeper and the tenant administrator hold all three
(`lib/letflow/modules/stock/stock.ex:475`). Reads and writes follow the minimums routes: tenant-wide callers
(`lib/letflow/modules/stock/minimums.ex`, moduledoc), so an org-scoped reader gets "not available to you". BA decision,
UAT assumption, to be confirmed by the process owner.

## 5. Screens

**One screen**, `admin/stock/conclusions` and `admin/stock/conclusions/:id` (the address follows the selection), menu item
"Conclusions" (ru «Заключения», kk to be written with the catalog), `ListDetail`:

- **List:** name, kind, ТН ВЭД code, valid from and to, state and validity pill, number of items. Default sort: end date,
  nearest first. Sort also by number, conclusion date, kind.
- **Filters:** kind; state (draft, registered, cancelled; default hides cancelled); validity (valid, ending, expired, not
  yet valid); item (item picker: "conclusions of this item" answers "order by nomenclature").
- **Search:** number, ТН ВЭД code prefix, item code or name.
- **Count** shown; a page control when the list is longer than one page, never a silent cap. First-use empty state with
  the New button.
- **Panel:** the form (new and draft) or the read view with tabs Details, Items, History; actions Register, Delete
  (draft), Cancel, Copy, Print. At 390 px the panel replaces the list.
- **Print** (ru default, kk): the **conclusion record card** of one conclusion (header fields and the item table with code,
  name, unit) and the **register** of the filtered list, ordered by item, then kind, then end date (the customer's
  "order by nomenclature and kind" on paper). The card is our record, **not** a copy of the authority's form.

## 6. Expiry warning

- **Settings** (two new keys in `Letflow.Identity.TenantSettings` `@allowed_keys`,
  `lib/letflow/identity/tenant_settings.ex:40`):
  - `stock.conclusion_warning_days`: whole number 1 to 365; absent = 30 (O-6).
  - `stock.conclusion_warning_user_ids`: list of at most 20 user ids; absent or empty = **nobody is warned**. This is the
    off state; there is no flag.
  Set on a card "Conclusion warnings" of the company settings page (`TenantSettingsManage`), with a user picker. Shape is
  validated in `Tenant.settings_changeset/2` (`lib/letflow/identity/tenant.ex:369`); the `GET` answer adds both keys.
  `lib/letflow/tenant_config_bundle.ex:109` exports all settings, so the build slice **leaves the user ids out** of the
  company configuration bundle (they mean nothing in another company).
- **Job:** a per-tenant sweep of the scheduler poller, shaped like the asset expiry reminder
  (`lib/letflow/modules/assets/reminders.ex:68`, `lib/letflow/scheduler/poller.ex:587`), only for a tenant with stock
  installed: every **registered** conclusion whose end date lies between today and today plus N days (UTC dates, as the
  asset reminder) gets **one mail per recipient**. The duplicate guard is a `trigger_ref` derived from conclusion id, end
  date and user id (`reminders.ex:136` derives it from two of these). A cancelled or already expired conclusion sends
  nothing. A recipient without an e-mail, or a failed send, is logged in the delivery log and not repeated (as the asset
  reminder).
- **Channel:** the existing `Letflow.Notifications.deliver/7` (`lib/letflow/notifications.ex:238`) with a new template key
  `stock_conclusion_expiry` in `lib/letflow/notification_templates/registry.ex` (placeholders: conclusion name, kind,
  ТН ВЭД code, end date, tenant name; en, ru, kk texts; a company may override the wording on the existing notification
  templates screen). No second mail path.
- **On screen:** the "ending" and "expired" pills and the validity filter show the same thing without any mail.

## 7. What the platform already has for this

| Problem | Existing piece | Verdict |
|---|---|---|
| Register on one screen | `ListDetail` on catalog items (`web/src/modules/catalog_items/items/ItemsPage.tsx:181`), maintenance orders (`web/src/modules/maintenance/MaintenanceOrdersPage.tsx:219`), HR orders (`web/src/modules/hr/HrOrdersPage.tsx`) | **Reused** |
| Draft, issued, cancelled with a reason | stock documents (`/documents/:id/cancel` in `lib/letflow/modules/stock/stock.ex` route policies), HR orders states (`HrOrdersPage.tsx:37`) | **Reused:** the states and the reason. **Deviates because** no versioned document and no numbering: the number is the authority's and nothing is posted |
| Stock master data with its own routes, tenant-wide | minimums (`lib/letflow/modules/stock/router.ex:436`) | **Reused:** route shape, permissions. **Deviates because** an entity type instead of a plain table: the record has lines and needs a history tab |
| Item picker | catalog item records (`lib/letflow/modules/catalog_items/catalog_items.ex:104`), stock item search of the document forms | **Reused** |
| Expiry before an end date | assets reminder and lead days (`lib/letflow/modules/assets/settings.ex:60`, `reminders.ex`) | **Reused:** sweep, delivery log, template registry. **Deviates because** the flag `:asset_notifications_enabled` (`config/config.exs:233`) is not copied (owner: no flag) and the days sit with the recipients in tenant settings, not in the module setting `expiry_reminder_lead_days` (the order puts the recipients in tenant settings, and one feature keeps its two values in one place; stock has no settings screen) |
| Settings card | company name and time zone card (`web/src/pages/admin/CompanyNameTimezone.tsx`), `lib/letflow/routers/tenant_settings.ex:147` | **Reused** |
| Print | official form layouts `priv/print_forms/*.json`, `lib/letflow/documents/form_print.ex:70` (ru, kk), company templates (`lib/letflow/documents/official_form_templates.ex:77`, screen `admin/official-forms`), KZ default list (`lib/letflow/country_pack.ex:133`); stock Z forms and HR order forms | **Reused** (two new forms) |
| Users to warn | `GET /users` (`lib/letflow/routers/identity.ex:219`, `UsersManage`, held by the tenant administrator) | **Reused** |

Item field for a customs code: `priv/modules/catalog_items/entity_definitions/catalog_item.json` has **none** (fields:
code, name, unit, kind, active, external reference, tracking, default place, density, mass, volume). The `codes` module
holds barcode labels, not customs codes. Stock receipts and issues carry **no** import or export mark and no country.

baseline: 1 (roles and permissions) followed: existing atoms; recipients receive mail only, they get no access by being listed.
baseline: 2 (one screen) followed.
baseline: 3 (approvals) followed: there is no approval.
baseline: 4 (new tenant) followed: empty register with New; 30 days by default; no recipient until one is chosen, and the settings card says so.
baseline: 5 (search, filter, sort, count, empty state) followed (section 5).
baseline: 6 (audit and history) followed: one audit line per create, change, register, cancel, delete; History tab.
baseline: 7 (one way) followed, with the two written deviations above.
baseline: 8 (settings are settings) followed: two fields on a card of an existing admin page.
baseline: 9 (domain words) followed for the fields of section 2; the Russian labels are to be checked against the customer's document (O-2).
baseline: 10 (small company, ru kk en, 390 px, printable) followed.

## 8. CLEAR and OPEN

**CLEAR** (the customer's text and standard practice decide): the register on one screen; number, date, derived name;
validity from and to; kind import or export; a list of catalog items; draft, registered, cancelled; filter, search and
order by item and kind; print of one and of the register; an expiry warning N days before by mail to recipients set in
settings; history.

**OPEN** (owner decisions). Each has a recommended answer; the build slices of section 9 assume the recommendation.

| # | Question | Recommended by standard practice | Owner must decide |
|---|---|---|---|
| O-1 | One conclusion for one item or many, and where is the ТН ВЭД code? | **Many items, one code.** The customer's point 4 asks for a list; EEC item 2 gives one code per conclusion. Code on the conclusion, required. Later extra: an optional code on the item card to prefill and to warn on a mismatch | confirm |
| O-2 | Which official document is this (export control, EEC non-tariff permit, veterinary, other), and does it apply to trade with Russia? | Ask the customer for **one scan with names blacked out**; meanwhile "issued by" and "note" hold what differs | yes: get the sample |
| O-3 | What does "tracking of issuing" mean? | **Register what was issued** (date, number, validity, history). If the customer also wants to follow applications: add a state "requested" before "registered", with application date and number and a "refused" end (slice X1). No approval process unless named people must act in order | yes |
| O-4 | Must a receipt or issue be blocked or warned without a valid conclusion? | **No block, and no warning in the first delivery.** The system cannot tell today which issue is an export or which items need a conclusion. If wanted: a mark "needs a conclusion" on the item and an import or export mark on the document, then a warning, never a silent block (slice X3) | yes |
| O-5 | Channel: e-mail only, or also the bell? | **E-mail** (the customer says "address"); recipients are **users of the company**, not free addresses (no mail to outsiders, one place to remove a leaver) | confirm |
| O-6 | N days, and one global N or one per conclusion? | **30 days, one value for the company, one warning** per conclusion and end date. A second warning closer to the end is a later extra | confirm |
| O-7 | Does a conclusion limit the quantity, and is it used up by shipments? | **Not in the first delivery**; the register holds no quantity. SAP GTS treats the limit as optional | yes |
| O-8 | Keep the scan of the conclusion with the record? | **Yes, later** (slice X4): the platform attachment service today takes images only (`lib/letflow/attachments.ex` moduledoc), a PDF needs its own change | yes |
| O-9 | Are there existing conclusions to load? | If there are more than about 20, an Excel import (slice X5) | yes |

## 9. Build slices, in order

Each is one task of at most 15 files and about 500 lines. A slice that does not fit is split again by its writer.

| # | Title | Size | Depends on |
|---|---|---|---|
| S1 | stock: conclusion record types | S, about 8 files | none |
| S2 | stock: conclusion write API (create, change, register, cancel, delete) | M, about 8 files | S1 |
| S3 | stock: conclusion read API (list with filters, search, sort; one record; history) | M, about 6 files | S2 |
| S4 | web: conclusions register, list side | M, about 12 files | S3 |
| S5 | web: conclusion panel, forms and actions | M, about 10 files | S4 |
| S6 | stock: print of one conclusion (official form, ru and kk) | M, about 12 files | S3 |
| S7 | stock: print of the conclusion register | M, about 10 files | S6 |
| S8 | tenant settings: conclusion warning days and recipients (API and company settings card) | M, about 13 files | S3 |
| S9 | stock: conclusion expiry warning job and mail template | M, about 8 files | S2, S8 |
| S10 | UAT scenarios and help topic for conclusions | S | S5, S7, S9 |

Task texts:

- **S1.** Add the entity types `stock_conclusion` and `stock_conclusion_item` of section 4 to the stock pack
  (`priv/modules/stock/entity_definitions/`, `generate_pack.exs`, `pack.json`), declare both managed and `:tenant_wide` in
  `stock.ex`, raise the module version and its pins (`previous_pack_test.exs`, registration tests). Proof: an installed
  tenant gets the types by module upgrade; the generic record routes refuse writes on them; cross-tenant read fails.
- **S2.** A module `Letflow.Modules.Stock.Conclusions` and the routes `POST /conclusions`, `PUT /conclusions/:id`,
  `POST /conclusions/:id/register`, `POST /conclusions/:id/cancel`, `DELETE /conclusions/:id` with the rules, refusals,
  permissions and audit lines of section 4; route-policy and route-inventory rows; tests per refusal and cross-tenant.
- **S3.** `GET /conclusions` (filters kind, state, validity, item; search; sort; paging with total) and
  `GET /conclusions/:id` with items and history; validity computed with a days value N that is one function of this module
  (fixed at 30 here; S8 makes it read the company setting). Tests for
  the validity borders (today equals start, end, end minus N).
- **S4.** Stock route and menu item `admin/stock/conclusions[/:id]`, `ListDetail` list with filters, search, sort, count,
  empty state, pills; read view in the panel; en, ru, kk; harness screen, shots at 1440 and 390; navigation pins.
- **S5.** New and draft form in the panel with the item picker, actions Register, Delete, Cancel with reason, Copy;
  History tab; server refusals shown at the fields; browser scenario for enter, register, find, cancel.
- **S6.** Print form `stock_conclusion` (`priv/print_forms/`, `messages.json`, KZ country pack list, field catalog, the
  official-forms screen list), route `GET /conclusions/:id/print` (`StockRead`), Print button.
- **S7.** Print form `stock_conclusion_register`: the filtered list ordered by item, kind, end date; route
  `GET /conclusions/print` with the list's filters; Print register button; a stated row limit with a refusal, never a cut.
  The same registrations as S6 (country pack list, field catalog, official-forms list), so a company copy is possible.
- **S8.** The two tenant setting keys of section 6 with validation, `GET`/`PATCH` answer, exclusion of the user ids from
  the configuration bundle, and the "Conclusion warnings" card on the company settings page. The read API of S3 takes N
  from `stock.conclusion_warning_days` (absent = 30), so the "ending" pill and filter agree with the mail; test: with the
  setting at 60, a conclusion that ends in 45 days reads and filters as "ending".
- **S9.** `Letflow.Modules.Stock.ConclusionReminders` sweep, its poller step (through `Letflow.Modules.Catalog`), the
  template `stock_conclusion_expiry` in en, ru, kk; tests with a fake clock: window borders, one mail per recipient, no
  second mail, changed end date, cancelled, empty recipients, no stock install, cross-tenant.
- **S10.** Walkthrough script and browser scenarios for BP-STOCK-57 and BP-STOCK-58, a stock help topic, map entries set
  to the status the code has then.

**Extras, only after the owner's answer:** X1 application tracking (O-3), X2 ТН ВЭД code on the item card (O-1), X3
warning on stock documents (O-4), X4 scan attachment (O-8), X5 Excel import (O-9), X6 quantity limit (O-7). Each is
designed when decided.

## 10. Process-map rows

`BP-STOCK-57` (keep the register) and `BP-STOCK-58` (warn before the end) in `docs/bp/stock.json`, status `planned`.
