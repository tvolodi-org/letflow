# Item audit: L-16 and L-26 — what of the item outcome is not built

Written 2027-01-02 for the owner's item list (the dashboard items L-00..L-27 of the owner's order of
work). The item rows were read from the engine's own table (`state/team.db`, table `items`); the
status written there is the dashboard's, not the truth. Every part of an outcome was checked against
the CODE of the product's `origin/main` = `d5af685abd53861e79fe11e7a6d49217be844ccf`, not against a
task count or a document. Nothing in the product was changed by this audit.

The status vocabulary is the owner's: `idea`, `designed`, `building`, `on_qa`, `accepted`,
`in_production`. `on_qa` is used only when a user can really use the thing on QA.

---

## L-16 — WMS item tracking by lot and serial number

**Outcome (the engine's row):** "Stock can be tracked by lot, serial number and expiry"
**Dashboard status now:** `idea`
**True status: `building`** — the lot and the expiry are built and usable on QA; the serial is
refused by the code, so the outcome as a whole is not delivered and the item is not accepted.

| Part of the outcome | Built? | Evidence on `origin/main` |
|---|---|---|
| The item master says HOW an item is tracked | **built** | the field `tracking_policy` of `priv/modules/catalog_items/entity_definitions/catalog_item.json` — the enum `none`, `lot`, `serial`, `expiry`; the requirement entry REQ-641 is `status: done`; the web item form offers the four values (`web/src/modules/catalog_items/items/itemsModel.ts::TRACKING_POLICIES`) and writes the field (`web/src/modules/catalog_items/items/itemsModel.ts`) |
| A lot (batch) master with an expiry date | **built** | `lib/letflow/modules/catalog_items/lots.ex::create_lot` — code, producer, mark, expiry date, quality status; the field `expiry_date` of `priv/modules/catalog_items/entity_definitions/catalog_lot.json`; the quality change is one writer (`lib/letflow/modules/catalog_items/lots.ex::set_lot_quality`); REQ-647 and REQ-664 are `status: done`; the screen is `web/src/modules/catalog_items/LotsPage.tsx::LotsPage` |
| A stock document line carries the lot | **built** | the field `catalog_lot_id` of `priv/modules/stock/entity_definitions/stock_receipt_line.json`, and the same field on the issue, transfer, write-off, return and opening lines |
| The lot is enforced at issue against the item's policy | **built** | `lib/letflow/modules/stock/documents/checks.ex::tracking_result` — `lot_required`, `lot_not_allowed`, `lot_expiry_missing`; `lib/letflow/modules/catalog_items/catalog_items.ex::validate_capture`; the lot must belong to the item (`lib/letflow/modules/catalog_items/catalog_items.ex::item_lot_valid?`); the tests hold it (`test/letflow/modules/stock/issue_writeoff_test.exs`, `test/letflow/modules/stock/opening_check_test.exs`) |
| The expiry date is enforced for an expiry-tracked item | **built** | `lib/letflow/modules/stock/documents/checks.ex::tracking_result` — the capture of the policy `expiry` carries the lot AND its expiry date, so a lot without an expiry is refused with `lot_expiry_missing` |
| The lot is a dimension of the stock ledger and of the balances | **built** | the slots of the stock registration are `sku location org_unit responsible lot` (`lib/letflow/modules/stock/stock.ex`), the key of a posting carries the lot (`lib/letflow/modules/stock/ledger_policy/declare.ex::declare`), the balances route filters by it (`lib/letflow/modules/stock/router.ex::slots`) and the web balances screen has the column and the filter (`web/src/modules/stock/register/BalancesPage.tsx::BalancesPage`) |
| The lot is visible where the stock is read | **built** | the document form carries the lot as the field `lotId` of `web/src/modules/stock/documents/documentsModel.ts`; the count sheet has the lot column and the lot picker (`web/src/modules/stock/counts/CountSheet.tsx::CountSheet`); the balances screen has the column and the filter (`web/src/modules/stock/register/BalancesPage.tsx::BalancesPage`) |
| **Stock by SERIAL number** | **NOT built** | `lib/letflow/modules/stock/documents/checks.ex::tracking_result` refuses a serial-tracked item with `tracking_policy_not_supported`; the refusal is held by the tests `test/letflow/modules/stock/issue_writeoff_test.exs` (a write-off of a serial item) and `test/letflow/modules/stock/quick_count_test.exs` (QC-9c); the message is in the catalogue `web/src/modules/stock/documents/documentsMessages.ts::docEn` |
| A serial as a master record or as a ledger dimension | **NOT built** | there is no serial entity definition under `priv/modules/catalog_items/entity_definitions/` (the only one is `priv/modules/catalog_items/entity_definitions/catalog_lot.json`); the slots of the stock registration hold no serial (`lib/letflow/modules/stock/stock.ex`); the five stock line entities have no serial field, only `catalog_lot_id` (`priv/modules/stock/entity_definitions/stock_receipt_line.json`) |
| The Excel balances load of a tracked item | **NOT built** | `lib/letflow/modules/stock/stock_workbook_import.ex::remark` — the remark `:r9` leaves the row out: "the item is tracked by lots or serial numbers; the balances of this item are not changed in the system". The load rule is `lib/letflow/modules/stock/stock_workbook_import.ex` |

Two things the table above says plainly, because they are the trap of this item:

- The item master **offers** `serial` as a policy and the web form writes it
  (`web/src/modules/catalog_items/items/itemsModel.ts::TRACKING_POLICIES`), while the stock path
  **refuses** every document of such an item. A tenant that sets the policy to `serial` in the item
  form cannot receive that item at all.
- The expiry date is a property of the **lot**, not of the balance. The ledger has no expiry slot,
  so a balance carries the lot code and the expiry follows from it. That is enough to know when a
  lot expires; it is not an expiry-dimension of the stock.

### Why the status is `building` and not `idea`

Two of the three ways of tracking named by the outcome are built, merged into `main` and usable on
QA: a tenant creates lots, receives by lot, sees the lot in the balances and is stopped
(`lot_required`, `lot_expiry_missing`) when the lot does not fit the item's policy. The third way,
the serial number, is refused by the code — nothing of it is started, and the design of the ledger
side is still an open question (slice L-16-S2). The item is therefore not `idea` (two thirds of it
shipped) and not `accepted` (a third of it is refused).

### Slices for the parts that are not built

#### L-16-S1 — Stock documents carry a serial number (buildable)

- **Title:** `Stock documents carry a serial number: a serial on the line, a serial slot in the stock ledger, and the checks that accept the policy 'serial'`
- **Acceptance criteria**
  1. A receipt, issue, transfer, write-off, return and opening line carries the serial of the unit; the check of the issue step accepts a serial-tracked item — the refusal `tracking_policy_not_supported` is gone.
  2. The stock registration has a sixth slot `serial` after `lot` (append-only, rule 12), and the key of the posting carries it: two units of one item with different serials are two balances, and the sign rule per sku still conserves the quantity.
  3. A serial-tracked item without a serial is refused with `serial_required`; a serial on an item whose policy is not `serial` is refused with `serial_not_allowed`; every new refusal text exists in en, ru and kk.
  4. The balances route filters by serial, and the web balances screen shows the serial column and the serial filter.
  5. The web document form picks the serial of a serial-tracked item and sends it in the line.
  6. The tests: a red proof on the unmodified tree (the serial item is refused today — `test/letflow/modules/stock/issue_writeoff_test.exs` and `test/letflow/modules/stock/quick_count_test.exs`), then the unit tests of the checks, of the posting policy, of the route and of the web form.
- **What it needs:** a migration for the new column of the five stock line tables; the registration of the sixth slot in the stock ledger; the entity definitions of the five line types; `lib/letflow/modules/stock/documents/checks.ex::tracking_result` and `lib/letflow/modules/catalog_items/catalog_items.ex::validate_capture` (the capture map grows a `serial` key); `lib/letflow/modules/stock/ledger_policy/declare.ex::declare` and `lib/letflow/modules/stock/router.ex::slots`; the web screens (document form, balances, counts) with their en/ru/kk catalogues; the rows of `docs/bp/stock.json` for the new field, the new filter and the new screen, and the route inventory of `scripts/uat/check_routes.py`.

Left over: L-16-S1 — Stock documents carry a serial number (buildable)

#### L-16-S2 — The uniqueness rule of a serial number (needs the owner)

- **Title:** `Decide the uniqueness rule of a serial number and the rule for a serial that arrives at a second place`
- **Why it is not buildable:** the balance key of the ledger includes the place, so the same serial received at two places is two balances and neither is refused. The ledger design records the company-wide uniqueness as an open question — OQ-23 of `lib/letflow/design/gh2657-wms-stock-ledger-core.md` — with a pilot gate ("serial-tracked goods stay out of the pilot until OQ-23 is resolved"). The owner's own answers on the electronics side (Q7 and Q14 of `docs/bp/mes-questionnaire-2026-12.md`) are still open, and they decide the shape of the serial record itself. This is a business rule: only the owner can say whether a serial is unique in the company and what the system does when the same serial arrives twice.
- **Acceptance criteria (for the owner to settle, then to build)**
  1. The rule is written into a decision record of `docs/migration/decisions/` with the date and the owner, and into the stock ledger registration.
  2. A test pins the rule: the same serial at two places is refused (or allowed and merged), and the audit entry says which rule was applied.
  3. The pilot gate of the ledger design is lifted in writing, or the serial stays out of the pilot and the item says so.

#### L-16-S3 — The Excel balances load carries a tracked item (buildable)

- **Title:** `The Excel balances workbook load applies a row whose item is tracked by lot`
- **Acceptance criteria**
  1. A workbook row whose item carries the policy `lot` is applied to the balance of that lot; the remark `:r9` of `lib/letflow/modules/stock/stock_workbook_import.ex::remark` is no longer produced for it.
  2. A serial-tracked item keeps the remark until L-16-S1 lands, and the remark text says so.
  3. The layout of the workbook carries the lot, and the loaded row is keyed by the lot: two lots of one item are two balances.
  4. The tests: the load test of the workbook (the remark of a tracked row, the balance of the lot), with the red proof on the unmodified tree.
- **What it needs:** the workbook layout of the Qoimeks pilot file (the team decides the layout; if the owner wants another file format, that is an owner answer), the balance key of the load, the tests of the load.

Left over: L-16-S3 — The Excel balances workbook load applies a row whose item is tracked by lot (buildable)

---

## L-26 — Design system and styled assets screens (style part of Gate A)

**Outcome (the engine's row):** "The platform web app has the Letflow design system: tokens, shared
components, a style guide page, and the six phase A screens are styled and checked with screenshots"
**Dashboard status now:** `designed`
**True status: `accepted`** — the owner checked the screens and passed GATE A on his word on
2026-11-04 (owner decision D-085 of 2026-11-04, recorded in the portfolio's
`ai-dala-portfolio/DECISIONS.md`, a file outside this repository: "the owner checked the screens
and passes GATE A (T-1128) on his word"). The gate task T-1047 closed `done` with that evidence, and
the style task T-1177 (the item's own task) closed `done` with `docs/design-system/gate-a-style-check.md`
as its deliverable.

| Part of the outcome | Built? | Evidence on `origin/main` |
|---|---|---|
| Tokens | **built** | `web/src/styles/tokens.css` — "GENERATED from tokens.json by tools/build_tokens.py. Do not edit"; the component CSS beside it; the design repo is the source and the product only receives generated files (`docs/design-system/README.md`, decision D-080/D-081) |
| Shared components | **built** | `web/src/components/ui/` — 162 component files: `Button`, `Field`, `Select`, `DataTable`, `StatusPill`, `ListDetail`, `PageHeader`, `Dialog`, `ConfirmDialog`, `FilterBar`, `EmptyState`, `Skeleton` and the rest; the inventory is in `docs/design-system/README.md` |
| A style guide page | **built** | `web/public/design-system/index.html` — the style guide is copied out of the design repo by `scripts/sync-design-system.sh` and the web build ships it at `/design-system/` with no sign-in and no tenant; the three example pages and `MANIFEST.sha256` sit beside it; the guard `web/tests/unit/designSystemCopy.test.ts` fails on a hand edit |
| The six phase A screens are styled | **built** | the check of 2026-11-03 in `docs/design-system/gate-a-style-check.md` names all six with their harness screens; all six are in the product today and draw the shared components: S1 legal companies, sites and org unit tree — `web/src/modules/org/OrgScreen.tsx::OrgScreen`; S2 positions and employees — the same screen; S3 the location tree — `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage`; S4 codes — `web/src/modules/codes/CodesPage.tsx::CodesPage`; S5 lots — `web/src/modules/catalog_items/LotsPage.tsx::LotsPage`; S6 the Excel import — `web/src/pages/admin/import/MasterDataImportPage.tsx::MasterDataImportPage` |
| Checked with screenshots | **built** | the check names the screenshot file of every screen and every variant; the 120 pictures (ten harness screens × twelve variants: 1440 and 390 wide, light and dark, en, ru and kk) are in the team's task folder of T-1177, not in the product repo: `state/tasks/T-1177/shots/` |
| The owner has seen the result | **built** | owner decision D-085 of 2026-11-04 (the owner checked the screens and passes GATE A); the gate task T-1047 closed `done` on 2026-11-04 with that evidence |

### The two honest caveats of this item

- **The check is two months of design-system drift old.** `docs/design-system/gate-a-style-check.md`
  was written on 2026-11-03 against the design system of that day; it names `MasterDetail` as the
  shell of every list+record screen, and that shell is gone — `ListDetail` replaced it
  (`docs/design-system/README.md`, the decision and the slice plan in
  `docs/design-system/master-detail-verdict.md`). The six screens were restyled with the new shell
  and the layout of all of them is on record in `docs/design-system/list-screen-layout-audit.md`. The
  check itself is a record of a check, not a description of today's screens.
- **The check left ten open items, and not all of them are closed.** The page itself marks items 1
  and 2 as fixed in T-1185 and item 4 as fixed in T-1183. Items 3, 8, 9 and 10 are covered by what
  the code holds today: the org screens have their search filter
  (`docs/design-system/list-screen-layout-audit.md`), the codes placeholder is the short word of each
  language (`web/src/modules/codes/codesMessages.ts::codesMessages`), the lots screen types the expiry day in
  the shared date field (`web/src/modules/catalog_items/LotsPage.tsx::LotsPage`) with the guard
  `web/src/__tests__/noRawDateInput.test.ts`, and the harness draws a screen inside the real frame of
  the product (`docs/design-system/screenshots.md`). Items 5, 6 and 7 (the table column cut at the
  narrow width, the truncated names in the master list, the scroll track in the dark theme) have no
  closing record in the product's documents; the check says of all ten that none of them breaks a
  screen, and they are cosmetic.

### Why the status is `accepted` and not `on_qa`

The design system and the six styled screens ship with the product and are on QA with every merge of
`main`, so `on_qa` is true of them. The item itself goes further: the owner looked at the result
and passed the gate on his word (D-085, 2026-11-04), and the item's own task T-1177 is closed with
the check as its deliverable. `accepted` is the state the owner put it in. `in_production` is not
true: the production Letflow does not exist yet (owner list O-009 and O-015 of the dashboard are
still open).

### Slices for the parts that are not built

None: every part of the outcome is built, and the owner has accepted the result.

---

## Left over

- **L-16-S1** — Stock documents carry a serial number (buildable): a serial on the stock line, a
  serial slot in the stock ledger, the checks that accept the policy `serial`, the route filter and
  the web screens.
- **L-16-S3** — The Excel balances workbook load applies a row whose item is tracked by lot
  (buildable): the remark `:r9` of the load goes away for a lot-tracked item.
- **L-16-S2** — the uniqueness rule of a serial number (needs the owner): the open question OQ-23 of
  the ledger design and the pilot gate that goes with it; the owner's word settles it, then it is
  built.
- **L-26** — nothing: every part of the outcome is built and the owner has accepted the result.
