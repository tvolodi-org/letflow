# Stock: customization audit, per process (T-3985, follow-up of T-3894, D-251/D-252)

Companion of `docs/bp/stock.md` (generated; do not edit) and `docs/bp/common-practice-stock.md` (sources, first
core/tenant table). Docs only: nothing was run on QA, no product code changed. Every code claim is read on
`origin/main` at the time of writing and carries `file:line`; a claim without one is marked ASSUMPTION.
Rule applied: the CORE is the function as in the books; a tenant customization is the PREFERRED place for a
difference (not absolute: what cannot live in a tenant is stated with the reason and flagged FLAG-OWNER).

## 1. Sources (none fetched in this step: every clause number is left out, all UNVERIFIED)

- S1 IAS 2 *Inventories* (IASB): quantity and cost recorded per movement; cost formulas (FIFO, weighted average). UNVERIFIED paragraphs.
- S2 ISO 9001:2015, "documented information" (control of records): UNVERIFIED clause number.
- S3 COSO *Internal Control - Integrated Framework* (2013): segregation of duties. UNVERIFIED principle number.
- S4 Frazelle, *World-Class Warehousing and Material Handling*: cycle counting, count accuracy tolerance. UNVERIFIED edition and chapter.
- S5 ASCM/APICS *Dictionary* (lot control, shelf life, cycle count tolerance). UNVERIFIED edition.
- S6 The jurisdiction's official stores forms (Z-forms, count forms INV-10/INV-18) as printed by `lib/letflow/modules/stock/form_z3.ex`, `form_count_inv10.ex`, `form_count_inv18.ex`: regulation text not re-read, UNVERIFIED.

## 2. The customization points a tenant has TODAY (the whole list, found by reading the stock area and the core it calls)

| # | Point | Where (file:line) | Who may change | What it cannot change |
|---|---|---|---|---|
| C1 | Negative balance switch of the `stock` ledger (per tenant, audited, needs a reason) | declared `negative_balance: :tenant_setting` `lib/letflow/modules/stock/stock.ex` (moduledoc), read `lib/letflow/modules/stock/posting_rules.ex::Letflow.Modules.Stock.PostingRules.negative_allowed?`, written by `PUT /ledger-settings/:registration` `lib/letflow/routers/ledger_settings.ex`, `lib/letflow/ledger_settings.ex` | TENANT_ADMIN (`LedgerSettingsManage` true; STOREKEEPER false: `priv/permission_matrix/effective.golden`) | per item, per place or per kind; one switch for the whole ledger. No row means refuse |
| C2 | Four-eyes switch of the quick count approval step (and any step that carries `distinct_from`) | `lib/letflow/approval_rules.ex::Letflow.ApprovalRules.self_approval_allowed?`, route `lib/letflow/routers/approval_rules.ex`; read at `lib/letflow/modules/stock/documents.ex` | TENANT_ADMIN (`ApprovalRulesManage`), interactive login only, with a reason, audited as `approval_rule.changed` | Only a step the definition marks with `distinct_from` is switchable (`approval_rules.ex`). Receipt, issue, transfer posting steps carry `distinct_from` in the pack (`priv/modules/stock/generate_pack.exs`), so they are switchable too: ASSUMPTION that the screen lists them, not walked |
| C3 | The stock process definitions (`stock_receipt`, `stock_issue`, `stock_writeoff`, `stock_transfer`, `stock_handover`, `stock_return`, `stock_reversal`, quick count) are tenant-owned stamped drafts after install and are activated lazily | `lib/letflow/modules/stock/stock.ex`, `lib/letflow/modules/stock/documents/posting.ex` (internal activator) | TENANT_ADMIN holds `DefinitionsWrite` (golden); STOREKEEPER does not | The post step must stay the one that calls `post_document`: the engine refuses a crafted completion (BP-STOCK-19, 44). A tenant edit that drops the HUMAN_TASK or `distinct_from` is NOT guarded by the module: ASSUMPTION, not walked; FLAG-OWNER (see G9) |
| C4 | Catalog masters the document lines check against: items, units of measure per item, lots, lot expiry, tracking policy | `lib/letflow/modules/stock/documents/checks.ex`; lots writable with `CatalogLotsWrite` (golden, TENANT_ADMIN true) | TENANT_ADMIN (lots); catalog roles for items/units | Tracking policy `serial` is refused: `tracking_policy_not_supported` (`checks.ex`) |
| C5 | Places, org units, employees (responsible person), counterparties, and the location-to-org-unit link a line must satisfy | `lib/letflow/modules/stock/documents/opening_checks.ex`, `checks.ex` (master checks at issue only, `lib/letflow/modules/stock/stock.ex`) | tenant admin through the master screens | Document number rules, see G1 |
| C6 | Module access: which role holds which stock permission (`StockRead/Post/Reverse/QuickCount/Inspect/WorkbookApply/Approve/Withdraw`) | `lib/letflow/modules/stock/access.ex`; roles in `docs/roles.md`, golden | TENANT_ADMIN assigns existing roles; a role's permission set is core | The list of permissions and the rule "the poster is not the preparer" |
| C7 | Count paperwork content typed per run: commission members, signatures, scope of a count order, freeze places | entity definitions `priv/modules/stock/entity_definitions/count_commission_member.json`, `count_order_scope.json`, `count_freeze_location.json`; `lib/letflow/modules/stock/freeze_guard.ex` | the people on the count order | The 96 hour window is a constant (G3) |
| C8 | Old-address shared access value (phone app) | BP-STOCK-28 `docs/bp/stock.md` | TENANT_ADMIN only | the old app's closed call list (BP-STOCK-30) |
| C9 | Free text on documents (`note`, `reason_text` 1..500 chars) | `lib/letflow/modules/stock/documents/kinds.ex`, `shape.ex` | the document author | not a structured field |

Not customization points today (searched; no hit): number series per tenant, reason list, count tolerance, print
layout, valuation, per-kind approval thresholds. Command: `git grep -n -i -E "tolerance|reason_list|number_series|valuation|FIFO" origin/main -- lib/letflow/modules/stock` found only the hits cited as fixed text in `shape.ex`.

## 3. Per process: customization points (C-ids above) and what is fixed

| Process | Points a tenant has | Fixed in core (file:line) |
|---|---|---|
| BP-STOCK-01 Receive | C3 definition, C4 masters, C5 places/people, C2 approval switch, C9 | type RCP, yearly numbering, pad 6, no legal entity (`lib/letflow/modules/stock/stock.ex`); line keys and 1000-line cap (`lib/letflow/modules/stock/stock.ex`); price field optional on receipt lines only (`shape.ex`) |
| BP-STOCK-02 Issue | C1, C2, C3, C4, C5, C9 | negative legs, ledger refuses below zero unless C1 (`lib/letflow/modules/stock/stock.ex`); header keys (`kinds.ex`) |
| BP-STOCK-03 Write off | C1, C2, C3, C9 | reason list `lost, damaged, used_up, other`, `other` needs text (`shape.ex`) |
| BP-STOCK-04 Transfer, 05 Hand over, 06 Return | C2, C3, C4, C5 | document types TRF/HOV/RET, year numbering pad 6 (`lib/letflow/modules/stock/stock.ex`); two legs per line (`lib/letflow/modules/stock/stock.ex`) |
| BP-STOCK-07 Opening balances, 13 Excel workbook | C3, C5; negative opening needs C1 (`lib/letflow/modules/stock/stock.ex`) | OPN numbering (`lib/letflow/modules/stock/stock.ex`); workbook layout is the pilot layout (`lib/letflow/modules/stock/stock_workbook.ex`) |
| BP-STOCK-08 Quick count | C2 (ON/OFF, `documents.ex`), C3 | difference is posted as-is, no tolerance; reason keys `kinds.ex` |
| BP-STOCK-09, 10, 11 Count order, sheet, paperwork | C7, C5, C6 | `@window_seconds 96 * 3600` (`lib/letflow/modules/stock/count_differences.ex`); max 200 lines per document (`lib/letflow/modules/stock/count_differences.ex`); form texts |
| BP-STOCK-12 Reverse / cancel | C2 (reversal task switch), C6 (`StockReverse`, `StockWithdraw`) | withdrawable kinds list `kinds.ex`; reversal needs a reason |
| BP-STOCK-14 Drafts | C9 | draft rules |
| BP-STOCK-15 Balances, stock card, Z-forms | none (reads by permission `StockRead`, C6) | texts of Z-1..Z-7 forms (`form_z*.ex`); no tenant print layout |
| BP-STOCK-16, 17, 47..54 Phone, voice | C8, C6 | voice phrases, help texts, pause setting is per device (BP-STOCK-51), not per tenant |
| BP-STOCK-18 Stock side of kind change | none | follows the assets process |
| BP-STOCK-19..26, 28..45 (security) | C2 and C8 only; the rest is deliberately not customizable | INV-1, INV-2, INV-5, separation of duties, replay safety |
| BP-STOCK-27 New-company defaults | C1 default refuse; C2 default OFF on a new tenant (`approval_rules.ex`) | the defaults themselves are code |
| BP-STOCK-46 Inspection | C3, C4 | the damaged quantity becomes a write-off with the system reason `damaged_on_receipt` (`shape.ex`) |

## 4. Gaps: hard-coded in core, treated as configurable by the books

Option A = a customization point (tenant), B = a module setting, C = a core change. Recommendation first.

| Gap | Code (file:line) | Books (two sources) | Options and recommendation |
|---|---|---|---|
| G1 Document number series: prefix, pad and yearly reset are fixed per type at install | `lib/letflow/modules/stock/stock.ex` | S2 (records are uniquely identified), S6 (the form carries a number the unit chooses). Both UNVERIFIED | A: the document type row is already tenant data, so expose prefix/pad edit with a guard that never resets an issued series. B: not needed. C: no. Recommend A. Gap-free numbering stays core (audit) |
| G2 Write-off reason list is closed | `shape.ex` | S1 (losses and write-downs are recognised with a cause), S6 (the act names the reason). UNVERIFIED | A: a tenant list of reasons that map to the four codes. Recommend A; the four codes stay as the core meaning for reports |
| G3 Count window 96 h and count line cap 200 are constants | `lib/letflow/modules/stock/count_differences.ex` | S4 (count cut-off to posting should be short), S5. UNVERIFIED | B: a module setting for the window with a hard upper limit in core. Recommend B |
| G4 No count tolerance: every difference is posted; the approval is a yes/no switch | `documents.ex`, `count_differences.ex` (no tolerance symbol) | S4 and S5 (cycle count accuracy tolerance by item class), S3 (approval above a threshold). UNVERIFIED | A: a condition on the approval step in the tenant definition (needs the definition engine to read the difference). B: a tolerance setting. C: no. Recommend B first, A later. FLAG-OWNER: changes who approves what |
| G5 Four-eyes is one switch per step, not per amount, kind or role | `approval_rules.ex` | S3 (limits by value or risk). UNVERIFIED | A: threshold on the step. The line carries no price on issue (`lib/letflow/modules/stock/stock.ex`), so a value threshold has nothing to read: depends on G7. Recommend leave as is until G7 |
| G6 Negative balance is one switch for the whole ledger | `lib/letflow/modules/stock/posting_rules.ex::Letflow.Modules.Stock.PostingRules.negative_allowed?` | S1 (stock cannot be below zero as a fact; a policy may allow a temporary negative), S5. UNVERIFIED | B: per item class or per place group. Recommend keep core, ask the owner if a tenant needs it. FLAG-OWNER |
| G7 No valuation: quantity only; receipt price is stored, issue and write-off carry none | `shape.ex`, `lib/letflow/modules/stock/stock.ex` (grep of `FIFO|average|valuation` finds none) | S1 (cost formulas are part of inventory measurement; FIFO or weighted average, a tenant policy choice). UNVERIFIED | C: a cost layer is a core feature; the formula choice then is A/B (a tenant setting). FLAG-OWNER: scope decision, cannot live in a tenant |
| G8 Print forms (Z-forms, count forms) are fixed texts | `form_z3.ex`, `form_count_inv10.ex`, `form_count_inv18.ex` | S6 (official layout), S2 (a controlled form). UNVERIFIED | Official forms stay core (the regulation owns the layout). A: a print template point only for non-official prints (stock card, movement list). Recommend A for those, none for the official ones |
| G9 A tenant edit of a stock process definition can remove a control (four-eyes step, human task) that C2 and BP-STOCK-37/38 rely on | `lib/letflow/modules/stock/stock.ex`, `approval_rules.ex` | S3 (controls must not be removable by the person they bind), S2. UNVERIFIED | C: a publish check that refuses a stock definition without its posting step and `distinct_from` where the pack has it. Recommend C (security review). FLAG-OWNER; the graph check only validates a `distinct_from` that is present (`lib/letflow/definitions/graph.ex`); no check of its presence on a stock definition was found in `lib/letflow/definitions` (ASSUMPTION: not searched outside that directory) |
| G10 Serial tracking is refused | `checks.ex` | S5 (lot and serial control are standard), S1 (traceability). UNVERIFIED | C: core feature when a tenant needs serials. Recommend wait for a request |
| G11 Workbook layout is the Qoimeks pilot layout | `stock_workbook.ex` | S2 (documented import format). UNVERIFIED | A: a column mapping per tenant. Recommend A; today a pilot detail sits in core |
| G12 Withdrawable kinds list is code | `kinds.ex` | S2 (reversal, not deletion) | Keep in core: protects the audit trail. No change |

## 5. Flagged for the owner (cannot live in a tenant, or changes who decides)

1. G7 valuation: a core feature, or quantity-only by design.
2. G9 removable controls: a core guard on the stock definitions (security review).
3. G4 and G6: both move an approval or a refusal into tenant hands; the owner states whether a tenant may do that.
4. Every UNVERIFIED source must be opened before a clause number goes into a requirement (T-3894 rule 3, unchanged).

## 6. Reproduce

`git -C product grep -n -E "four_eyes_off|@window_seconds|number_prefix|negative_allowed|tracking_policy_not_supported" origin/main -- lib/letflow`
re-lists the cited lines. Matrix rows: `git -C product show origin/main:priv/permission_matrix/effective.golden | grep -E "^(TENANT_ADMIN|STOREKEEPER) (ApprovalRulesManage|LedgerSettingsManage|DefinitionsWrite|CatalogLotsWrite)"`.
