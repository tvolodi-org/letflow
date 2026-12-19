# Procurement: common practice and sources (D-251/D-252)

Written 2026-12-03 by the BA. Companion of `docs/bp/procurement.md` (generated; it carries the
CORE / TENANT CUSTOMIZATION line of every process, from `docs/bp/procurement.json`). Docs only: no status changed.

## Common practice the area follows

Requisition-to-order control as taught in procurement and internal-control practice: a requester raises a
request with lines; an approver other than the requester decides on one exact version (separation of duties);
after approval a buyer records the supplier and the order reference per line; changes after submission are new
versions, never edits (an audit trail); attachments are controlled records. The module stops at the order
reference: the purchase order, goods receipt and invoice (the "three-way match") are NOT in this module (assumption,
read from the route list: `lib/letflow/modules/procurement/procurement.ex` has no receipt or invoice route).

## Sources

1. ISO 9001:2015, clause 8.4 (control of externally provided processes, products and services) and clause 7.5
   (documented information: control of records). UNVERIFIED: the clause numbers are quoted from memory, not
   re-read from the standard in this session.
2. ISO 20400:2017, Sustainable procurement - Guidance (procurement process and governance). UNVERIFIED: no clause cited on purpose.
3. COSO Internal Control - Integrated Framework (2013), control activities, segregation of duties. UNVERIFIED: principle number not cited.
4. Kraljic, P., "Purchasing Must Become Supply Management", Harvard Business Review, Sept-Oct 1983
   (practice reference for category-based buying; not a requirement of this module). UNVERIFIED in this session.

## What the code does today (read from files)

- Separation of duties: decision refused `:self_decision` when the performer is the requester
  (`lib/letflow/modules/procurement/decisions.ex`).
- Versions: revise issues a new version, the department cannot change (`lib/letflow/modules/procurement/purchase_requests.ex`).
- Limits are constants in code, not settings: 200 lines (`lib/letflow/modules/procurement/purchase_request.ex`), 4 decimals (),
  description 500 (), 25 MiB upload (`attachments.ex`).
- The module has no settings schema, no pack, no role grants: `settings_schema: nil` (`lib/letflow/modules/procurement/procurement.ex`),
  `pack: nil` (), `role_grants: %{}` (). No process definition, so no tenant-editable approval route.

## Tenant customization today, and what it cannot do

A tenant CAN today: choose its own departments and units of measure (reference data read by `lookups`,
`lib/letflow/modules/procurement/purchase_requests.ex`), grant the four permissions (`lib/letflow/modules/procurement/procurement.ex`) to roles of its own through the
role administration, and choose who is requester, approver and buyer by user. It CANNOT today: change the
approval route (one decision by one other holder of Decide; no amount thresholds, no second approver), the
limits above, the content-type list of attachments, or the number format (`number_prefix "PR"`, `lib/letflow/modules/procurement/procurement.ex`).

For each deviation from the books that cannot live in a tenant, the three options are:
(a) a customization point (an approval process definition the module starts; the module has none today),
(b) a module setting (`settings_schema` is nil; limits and the number prefix would be the first),
(c) a core change. Flagged for the owner: the approval route (a) is the gap; limits and prefix (b) are minor.
