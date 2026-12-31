# Assets: common practice and sources, CORE and TENANT CUSTOMIZATION

Written 2026-12-03 for T-3895 (standing rule D-251/D-252). Docs only; no status changed.
This file is hand-written and sits beside `docs/bp/assets.md` because that file is
generated from `docs/bp/assets.json` by `scripts/bp/bp_doc.py` and the gate
(`bp_doc.py --check`) fails any hand edit of it; the JSON has no field for this text.
Code claims cite `file:line` on this branch (merged with origin/main at the start of the step).

## Common practice and sources

The area is a fixed-asset register with documents (commission, change of responsible
person, hand over, write-off, opening, reversal), a physical count (inventory) and
reports. It follows these practices:

1. **Asset register and asset management records.** ISO 55000:2014 (Asset management --
   overview, principles, terminology) and ISO 55001:2014 (requirements): the organisation
   keeps a controlled, traceable record of each asset, its owner and its state through the
   life cycle. Clause numbers: UNVERIFIED (the standards text was not opened in this step;
   no clause is cited).
2. **Property, plant and equipment.** IAS 16 *Property, Plant and Equipment* (IFRS
   Foundation) for recognition, depreciation methods and derecognition on disposal;
   IAS 38 *Intangible Assets* for the intangible kind. Paragraph numbers: UNVERIFIED (not
   cited). The three depreciation method codes of a card, straight line, reducing balance
   and units of production, are the methods IAS 16 names
   (`lib/letflow/modules/assets/cards.ex`); the module stores them and never calculates
   them (`cards.ex`, `cards.ex`).
3. **Double entry, posting by document, reversal not deletion.** Pacioli / the standard
   accounting texts, for example Weygandt, Kimmel, Kieso, *Financial Accounting*
   (Wiley, current edition; edition and pages UNVERIFIED). A posted document is reversed by
   a negating entry (BP-ASSETS-09), never edited.
4. **Segregation of duties and approval of the opening balances.** COSO Internal Control --
   Integrated Framework (2013), control activities; here the opening document is prepared by
   one person and approved by a different one (`lib/letflow/modules/assets/assets.ex`).
   Principle numbers: UNVERIFIED.
5. **Physical inventory with a signed result.** The practice of a commission, a count
   sheet, a decision per difference and signatures, as in the national count forms the module
   prints (`lib/letflow/modules/assets/form_count_inv8.ex`); the legal source of that form is
   an owner or tenant matter and is UNVERIFIED here.
6. **Records and traceability of the management system.** ISO 9001:2015, "documented
   information" (clause 7.5): UNVERIFIED as to the sub-clause; used only as the reason that
   the audit trail and the uniform refusals are kept.

Two recognised sources are therefore given for the registry/life cycle (items 1 and 2) and
two for the control of the documents (items 3 and 4); the verification state of every clause
is stated above and no clause number is invented.

## CORE and TENANT CUSTOMIZATION per process

The module settings of a tenant are the only customization point found in the module
today. Their closed list is the schema at `lib/letflow/modules/assets/assets.ex`:
`currency`, `expiry_reminder_days`, `count_enabled`, `count_signer_role`,
`count_freeze_limit_minutes`, `storekeeper_grants` (and the key before REQ-754,
`expiry_reminder_lead_days`, which the schema still accepts for a tenant that stored it).
`additionalProperties` is false, so nothing else can be set there.

For every "cannot" below the three options are the same set: (a) a customization point
(a new setting or a template), (b) a module setting, (c) a core change. The owner decides;
each item is flagged FOR THE OWNER.

| process | CORE (as in the books) | tenant CAN change today | tenant CANNOT change (options a, b, c; FOR THE OWNER) |
|---|---|---|---|
| BP-ASSETS-01 card | register record with kind fixed / low value / intangible, ДА-2 form | currency of the tenant (`lib/letflow/modules/assets/assets.ex`); the print language ru or kk per request (BP map step 4) | the list of kinds and of depreciation methods is fixed in code (`cards.ex`); a tenant needing another method needs (b) a setting listing methods or (c) a core change |
| BP-ASSETS-02 photos | gallery per card with types and size limits | nothing | photo types and limit are core; (b) setting is the preferred option |
| BP-ASSETS-03/04/05/06 commission, change of person, hand over, write-off | posting by document, one entry per document, zero-sum change, negative write-off | who may post: `storekeeper_grants` subset of AssetsRead, AssetsPost (`lib/letflow/modules/assets/assets.ex`) | whether a second person must approve these documents (it is not required today; only the opening has it, `lib/letflow/modules/assets/assets.ex`); (b) a four-eyes setting is the natural option; the write-off reasons list is core |
| BP-ASSETS-07 change of kind | stock item becomes an asset card, stock leg and asset leg posted together | nothing | needs the stock module; no tenant switch; (c) only if a tenant wants it without stock |
| BP-ASSETS-08 opening | opening balances prepared and approved by two different people | nothing (the approver permission AssetsApprove is a role grant, not a setting) | skipping the second person; (b) a setting would weaken a control, so the preferred answer is no; FOR THE OWNER |
| BP-ASSETS-09 reversal | reverse by negating entry | nothing: AssetsReverse is never grantable (BP-ASSETS-09 description) | delegating reversal to another role; (c) core change and a decision on control |
| BP-ASSETS-10 draft handling | draft listed, replaced, discarded, printed as an act | nothing | print forms are core (`priv/print_forms/asset_act_*.json`); (a) a template point would let a tenant change the act layout |
| BP-ASSETS-11/12 count | order, sheet, scan, close, decisions, signing | `count_enabled` (`lib/letflow/modules/assets/assets.ex`, default off), `count_signer_role` (`lib/letflow/modules/assets/assets.ex`, default accountant), `count_freeze_limit_minutes` (`lib/letflow/modules/assets/assets.ex`) | the count form layout and the decision list are core; (a) template point |
| BP-ASSETS-13 reports | balances, movements, reconcile | nothing | report columns are core; (a) a view definition point |
| expiry reminders (not a separate process entry) | reminder before the end of validity of an intangible card | `expiry_reminder_days` (`lib/letflow/modules/assets/assets.ex`); template `asset_expiry_reminder` (`lib/letflow/modules/assets/reminders.ex`) is a platform notification template; whether a tenant may edit it: UNVERIFIED | channels and recipients are core; (a) |
| BP-ASSETS-14..17 security | uniform 404 across tenants, role matrix, upload limits, write targets | nothing: security rules are never tenant-customizable | by design; no option is offered |

UAT assumption, to be confirmed by the process owner: the tenant-customization column
lists only what the settings schema and the role grants allow; whether the platform
designer lets a tenant change the shipped process definitions of the area
(`assets_opening` and the posting tasks) was not verified in this step.

## Gaps stated plainly

- No setting exists for depreciation calculation; the books (IAS 16) expect it, the module
  stores the values only (`cards.ex`). Options: (a) a customization point that imports
  calculated values, (b) a module setting, (c) a core calculation. FOR THE OWNER.
- Four-eyes approval exists for the opening only. Options as in the table. FOR THE OWNER.
