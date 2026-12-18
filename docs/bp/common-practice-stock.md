# Stock: common practice and sources, CORE and TENANT CUSTOMIZATION (T-3894, D-251/D-252)

Companion of `docs/bp/stock.md`. That file is GENERATED from `docs/bp/stock.json` by `scripts/bp/bp_doc.py`, and its
gate (`bp_doc.py --check`) fails any hand edit; the entry schema has no field for this section. So the section lives
here, next to it, and changes no status. A render field for it is a tooling task (named in the findings, not done here).
Docs only: nothing was run on QA. Every code claim carries `file:line` read on the trunk at the time of writing;
a claim without one is marked ASSUMPTION.

## 1. Common practice and sources

The stock area follows the ordinary practice of a stores / inventory ledger with physical counting:

- **Perpetual inventory ledger by movement documents**: receipt, issue, write-off, transfer, return; each posts quantity
  legs to a balance key (item, place, org unit, responsible); balances are derived from the movements, as of any day.
- **Periodic and cycle counting** with a commission, a frozen cut-off, a differences sheet and a signed posting.
- **Segregation of duties (four eyes)**: the person who prepares a stock-changing document is not the person who posts it.
- **Reversal, never deletion**: a posted document is corrected by a reversal with a reason (record keeping).
- **Negative stock is a policy**, not a fact: allowed or refused per ledger.
- **Official stores forms** of the jurisdiction (the Z-forms and the count forms the code prints).

Sources (at least two; none fetched in this step, so none is marked verified):

1. IAS 2 *Inventories* (IASB; the same standard in IFRS Accounting Standards). Used for: the inventory is measured and
   recorded per movement, a count and a perpetual system are both accepted evidence of quantity. Paragraph numbers
   NOT quoted: UNVERIFIED (not opened in this step).
2. ISO 9001:2015, clause 7.5 *Documented information* (control of records: identification, retention, protection).
   Used for: a posted document is a record, corrected by a traceable reversal. Clause number from memory:
   UNVERIFIED.
3. COSO *Internal Control - Integrated Framework* (2013), control-activity principles on segregation of duties.
   Used for: the four-eyes rule. Principle number NOT quoted: UNVERIFIED.
4. Frazelle, E., *World-Class Warehousing and Material Handling* (McGraw-Hill; edition and chapter UNVERIFIED).
   Used for: cycle counting and count differences.
5. GS1 General Specifications (edition UNVERIFIED). Used for: item and place codes by standard barcode (only if the
   tenant uses them; ASSUMPTION that the code fields hold GS1 values, not checked).
6. The jurisdiction's own forms (Z-1, Z-3, count forms INV-10 and INV-18): their texts are the ones the product prints
   (`lib/letflow/modules/stock/form_z3.ex`, `form_count_inv10.ex`, `form_count_inv18.ex`); the source
   regulation is cited in those modules, not re-read here: UNVERIFIED.

Gaps against the books (honest, from the code, not from the sources): valuation (FIFO / weighted average cost,
IAS 2 cost formulas) is NOT done: grep `FIFO|average|valuation|cost` in `lib/letflow/modules/stock/stock.ex` found no
hit; the area keeps quantity only. Whether that is a gap or the intended scope is the owner's call (flagged below).

## 2. CORE and TENANT CUSTOMIZATION per process group

Three options for anything a tenant cannot reasonably change today: (A) a customization point (a template, a
definition, a rule row a tenant owns), (B) a module setting (a per-tenant switch), (C) a core change. Each "cannot"
below names the options and a recommendation; items for the owner are marked FLAG.

| Processes | CORE (as in the books) | TENANT CUSTOMIZATION today (file:line) | Cannot change today: options |
|---|---|---|---|
| BP-STOCK-01..07, 14 (receive, issue, write off, transfer, hand over, return, opening, drafts) | Movement document with lines, number per year, post creates ledger legs, balance as of a day. Kinds and their keys: `lib/letflow/modules/stock/documents/kinds.ex` | The posting step is a process definition the tenant owns once installed (stamped drafts, `lib/letflow/modules/stock/stock.ex`): a tenant may version it (add an approval step, a notice). ASSUMPTION: the designer allows editing these definitions; not walked here. Negative balance policy per ledger: `lib/letflow/ledger/negative_balance_settings.ex`, read by `lib/letflow/modules/stock/posting_rules.ex::Letflow.Modules.Stock.PostingRules.negative_allowed?`, written by `Letflow.LedgerSettings.put/4` (`lib/letflow/ledger_settings.ex`) | The set of document KINDS and their field keys is fixed in code (`kinds.ex`). A tenant needing another kind (A) cannot: a new document type through the module, or (C) a core change. FLAG: recommend (A) via the tenant's own record types for non-posting forms, (C) for a new posting kind |
| BP-STOCK-08, 09, 10, 11 (quick count, count order, sheet, differences, paperwork) | Counting with book quantity at a cut-off, commission, differences, signed posting; freeze of the counted keys while the count runs (`lib/letflow/modules/stock/freeze_guard.ex`) | Second-person approval of the quick count: per tenant switch, new tenants default OFF (`lib/letflow/approval_rules.ex::Letflow.ApprovalRules.self_approval_allowed?`, route `lib/letflow/routers/approval_rules.ex`, permission ApprovalRulesManage) | The count rows' tolerance (a difference below which no approval is needed) does not exist: grep of `lib/letflow/modules/stock/count_differences.ex` not done in this step: ASSUMPTION it is absent. Options: (A) tenant definition step with a condition, (B) a tolerance setting, (C) core. FLAG for the owner |
| BP-STOCK-12 (reverse, cancel) | Reversal with a reason, never delete a posted record | Cancel works only for kinds in the withdrawable list (`kinds.ex`); the approval of the reversal task is the same switch as above | Which kinds may be withdrawn is code (`kinds.ex`). Options: (B) a setting per kind, (C) core. Recommend leaving it in core: it protects the audit trail |
| BP-STOCK-13 (Excel balances workbook) | Bulk load of balances is a controlled opening/adjustment, checked before applied | Per-run only: administrator exports, edits, checks, applies | Workbook layout is the Qoimeks layout in code (`lib/letflow/modules/stock/stock_workbook.ex`). A tenant with another layout: (A) a mapping template, (C) core. FLAG: this is a pilot-specific layout in core |
| BP-STOCK-15 (balances, movements, stock card, Z-forms) | Balance as of a day, movement journal, stock card per item and place | None found for the printed forms: texts are fixed (`form_z3.ex` and siblings) | A tenant's own print layout: (A) a print template point, (C) core. Official forms must stay core (the regulation owns the layout) |
| BP-STOCK-16, 17, 22..25, 28..36, 47..54 (phone, old address, voice, uploads) | Not in the books: delivery channels of the product | The shared-access value per tenant, managed only by the administrator (BP-STOCK-28) | Voice phrases and example texts are product text; (C) core if a tenant needs its own words |
| BP-STOCK-18 (stock side of kind change) | Item leaves stock when it becomes an asset: one document, two legs | None; follows the assets process | Cross-module rule: a tenant cannot change it without changing the assets process (C) |
| BP-STOCK-19..21, 26, 37..45 (security) | Separation of duties, tenant isolation, replay safety, no bypass by direct start | Four-eyes switch is the only tenant-adjustable item (`approval_rules.ex`; it needs a reason and is audited, `approval_rules.ex`) | Everything else is deliberately NOT customizable: INV-1/INV-2 of the product; option (C) only with the security review |

## 3. Flagged for the owner

1. Valuation (cost formulas of IAS 2) is absent: quantity only. Options: leave out (stock is quantity-only by design),
   or a core change for a cost layer. Not decided here.
2. Count tolerance and the workbook layout are the two places where a pilot detail sits in core; both want a
   customization point rather than a core rule (D-251 preference).
3. Every UNVERIFIED source above must be opened by someone before a clause number is written into a requirement.
