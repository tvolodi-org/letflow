# Assets: customization audit, per process (follow-up of T-3895)

Written 2026-12-03 for T-3986 (standing rule D-251/D-252). Docs only: no product code, no status change.
Hand-written beside `docs/bp/assets.md` (generated; a hand edit of it fails `bp_doc.py --check`).
Code claims cite `file:line` read at product `origin/main` 4c64b8da6 (`git show origin/main:<path>`);
paths are under `lib/letflow/modules/assets/` unless written in full. This file refines
`docs/bp/practice-assets.md` (T-3895): it lists every customization point found, with who may change it and
what it cannot change, then the gaps with three options each.

## Sources of the "books" view (CORE = as in the books; tenant customization preferred)

1. IAS 16 *Property, Plant and Equipment* (IFRS Foundation): recognition, depreciation method and useful life
   reviewed by the entity, derecognition on disposal. Paragraph numbers: UNVERIFIED (text not opened; none cited).
2. ISO 55001:2014 *Asset management -- Requirements*, with ISO 55000:2014: a controlled asset register through
   the life cycle. Clause numbers: UNVERIFIED (none cited).
3. COSO *Internal Control -- Integrated Framework* (2013): segregation of duties, approval of postings.
   Principle numbers: UNVERIFIED (none cited).
4. Weygandt, Kimmel, Kieso, *Financial Accounting* (Wiley): posting by document, correction by reversal.
   Edition and pages: UNVERIFIED.
The count form Inv-8 / Tug-8 is a national form; its legal source is a tenant/owner matter, UNVERIFIED here.

## How a tenant customizes today: the full list of mechanisms found

| # | mechanism | where it lives | who may change it | cannot change |
|---|---|---|---|---|
| M1 | module setting `currency` (3 letters) | schema `lib/letflow/modules/assets/assets.ex`; reader `settings.ex` (`currency/1`, order: directory row, legacy setting, `KZT`) | `ModulesManage` (`PUT /tenant/modules/:module_id/settings`, `lib/letflow/api/authorization.ex`) | the setting is the LEGACY source; the directory `tenant_currencies` row wins (`settings.ex` moduledoc) |
| M2 | `expiry_reminder_days` 1..3650, 30 days when absent (the key before REQ-754, `expiry_reminder_lead_days`, is still read for a tenant that stored it) | `lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/settings.ex`; reader `Reminders` | `ModulesManage` | one lead time for all cards; channel and recipients fixed |
| M3 | `count_enabled` (boolean, default off) | `lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/assets.ex` | `ModulesManage` | off = the six `/counts` routes answer the 404 of a tenant without the module |
| M4 | `count_signer_role` (string 1..128, default `accountant`) | `lib/letflow/modules/assets/assets.ex`; `lib/letflow/modules/assets/count_signer.ex`; default `settings.ex` (`@default_signer_role`) | `ModulesManage` | one role per tenant, not per count; the signer step is not skippable |
| M5 | `count_freeze_limit_minutes` 1..5760 (default 120) | `lib/letflow/modules/assets/assets.ex`; `settings.ex` (`@default_freeze_limit`); `count_freeze.ex` | `ModulesManage` | only the length of the freeze |
| M6 | `storekeeper_grants` subset of `AssetsRead`, `AssetsPost` | `lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/assets.ex`; overlay read by `Letflow.Api.TenantGrants` | `RoleGrantsManage` (`PUT /tenant/role-grants`, `lib/letflow/api/authorization.ex`) | `AssetsApprove`, `AssetsReverse`, `AssetsReconcile`, `AssetsCardWrite` are never grantable (`lib/letflow/modules/assets/assets.ex`) |
| M7 | role assignment of people (who is accountant, storekeeper, tenant administrator) | platform identity; module `role_grants` is empty (`lib/letflow/modules/assets/assets.ex`) | tenant administrator | the permission atoms themselves are core (`lib/letflow/modules/assets/assets.ex`) |
| M8 | the settings schema is closed | `additionalProperties => false`, `lib/letflow/modules/assets/assets.ex` | nobody | any other key is refused: nothing else is a setting |
| M9 | process definitions pinned per tenant (`assets_commission`, `assets_reversal`, `assets_kind_change`, `assets_opening`, change, hand over, write-off) | `lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/assets.ex`, `lib/letflow/modules/assets/assets.ex`; pinned copies `lib/letflow/modules/assets/assets.ex` | whether a tenant may edit its pinned copy in the process designer: UNVERIFIED (not traced in this step; see `docs/bp/designer.md`) | the write handlers `post_document` / `reverse_document` and the `required_permission` of each task are shipped in the pack |
| M10 | docx print template of the official forms (DA-1, DA-2, DA-3, DA-4, Inv-8) | `form_da1.ex`..`form_da4.ex`, `form_count_inv8.ex`; `FormPrint.build/5 (tenant:)` (`router.ex`, `router.ex`, `router.ex`); refusal `form_template_outdated` | whether a tenant uploads its own template: UNVERIFIED (the `tenant:` argument shows a tenant-scoped template lookup; not traced) | the data fed to the form is core (`*_print_source.ex`) |
| M11 | print language per request `lang=ru|kk|en` | `router.ex` | the caller, per request | no tenant default language for the print |
| M12 | org structure, locations, responsibles used by documents | `org_unit`, `location`, `responsible.ex` records of the tenant | users with the directory permissions | the card's holder is read from the register, not set on the card (`assets.ex:` card-holder paragraph, T-1488) |

Not customization points (checked, nothing found): numbering of documents (each kind has a fixed prefix and
year restart, `lib/letflow/modules/assets/assets.ex`, columns `numbering_scope`, `number_prefix`, `number_pad` of
`lib/letflow/documents/document_type.ex` exist per tenant but no assets route or setting writes them:
tenant editing of a document type is UNVERIFIED); units of measure (assets are counted in pieces, no unit
field on the card, `cards.ex`); status lists (card `active` flag only, `cards.ex`); photo types and limits
(`attachments.ex` `limits/0`, `lib/letflow/attachments/image.ex`, `lib/letflow/modules/assets/card_photos.ex`).

## Per process: the points a tenant has today

| process | points today (from the table above) | what the tenant cannot change |
|---|---|---|
| BP-ASSETS-01 card | M1 currency shown on the card; M12 org unit, responsible; a card write needs `AssetsCardWrite` (never grantable, M6) | the three depreciation method codes (`cards.ex`), the kinds fixed / low value / intangible, the card field list (`cards.ex`), a locked `inventory_number` or `kind` after a posting (`card_locks.ex`) |
| BP-ASSETS-02 photos | none (write needs PhotosAdd / PhotosDelete in the handler) | types (JPEG and the others detected in `lib/letflow/attachments/image.ex`), sizes, number of photos, caption length: all in code |
| BP-ASSETS-03 commission | M6 (storekeeper may post), M7, M9, M11 | the ACM series (`lib/letflow/modules/assets/assets.ex`); that one person may complete issue and post; required header fields (`documents/kinds.ex`) |
| BP-ASSETS-04 change of person | M6, M7, M9 | the ACH series; the card-holder rule; zero-sum change |
| BP-ASSETS-05 hand over | M6, M7, M9, M12 | the AHO series; the card follows the hand over in the same transaction (`assets.ex` G2 paragraph, version 0.14.0) |
| BP-ASSETS-06 write off | M6, M7, M9 | the AWO series; `reason_code` is required (`documents/kinds.ex`) and its value list is code: not a tenant list |
| BP-ASSETS-07 change of kind | M7, M9 (needs the stock module) | the AKC series; both legs in one transaction (`lib/letflow/modules/assets/assets.ex`) |
| BP-ASSETS-08 opening | M7: who is the second person (needs `AssetsApprove`: TENANT_ADMIN and PLATFORM_ADMIN only, `lib/letflow/modules/assets/assets.ex` (the paragraph on AssetsApprove)), M9 | the AOP series; the two-person rule (`lib/letflow/modules/assets/assets.ex`) |
| BP-ASSETS-09 reversal | M7 (who holds `AssetsApprove`) | `AssetsReverse` is never grantable; reversal is by negating entry, `assets_reversal` |
| BP-ASSETS-10 drafts / acts | M10, M11 | which documents print, and the act layout code |
| BP-ASSETS-11 count: order, sheet, scan | M3 (on/off), M5 (freeze length), M10 (Inv-8) | the count scope rules, the sheet content, scan resolution through `codes` (`lib/letflow/modules/assets/assets.ex`) |
| BP-ASSETS-12 count: decisions, signing | M4 (signer role), M10 | the proposed decisions per difference (over / short / change, `lib/letflow/modules/assets/count_result.ex`); the number of signers |
| BP-ASSETS-13 reports | none | report columns, the reconcile rule (`AssetsReconcile` never grantable) |
| expiry reminder (not a BP entry) | M2; template `asset_expiry_reminder` (`lib/letflow/modules/assets/reminders.ex`, platform notification template; tenant editing UNVERIFIED) | recipients, channel |
| BP-ASSETS-14..17 security | none, by design | tenant isolation, the role matrix, upload limits, write targets |

## Gaps: hard-coded in core, configurable in the books

Each gap gives the books' view (sources 1-4 above, no clause numbers), then the three options, then a
recommendation. "Core" here means the shipped module; the preference of D-251/D-252 is a tenant point.

**G1. Depreciation calculation and method rules.** Books: IAS 16 (source 1) has the entity choose the method and
review useful life; the module stores the three method codes and values and calculates nothing
(`cards.ex`, `cards.ex`). Options: (a) a customization point: a tenant script or import that supplies
calculated values per period; (b) a module setting listing allowed methods and a default; (c) a core calculation
(run per period, posting to a register). Recommendation: (a) now, because the accounting policy is the tenant's;
(c) only if the owner wants an in-product depreciation register (this would touch a ledger and money:
FOR THE OWNER).

**G2. Approval ("four eyes") for documents other than the opening.** Books: COSO (source 3) asks for approval by
a different person for postings above a risk threshold. Today the two-person rule is built into the opening only
(`lib/letflow/modules/assets/assets.ex`); commission, change, hand over, write-off and kind change are posted by the one who holds
`AssetsApprove` or, via the storekeeper overlay, the poster. Options: (a) per-kind process definition with an
approve task (needs M9 to be tenant-editable, UNVERIFIED); (b) a setting `approval_required_kinds`; (c) core:
every kind runs the two-task process. Recommendation: (b), default off, because a control that can be
switched off in a setting must be an owner decision: FOR THE OWNER.

**G3. Write-off reasons.** Books: IAS 16 derecognition (source 1) distinguishes disposal, retirement and loss,
and the entity's own policy names the reasons. `reason_code` is required (`documents/kinds.ex`) with a fixed
code list in core. Options: (a) a tenant directory of reasons; (b) a setting with a list of codes; (c) extend the
core list. Recommendation: (a), a directory like locations, since the list is business vocabulary.

**G4. Document numbering.** Books: sources 3 and 4 require unique, sequential, traceable numbers; the prefix and
padding are an entity choice. Core fixes prefix, `year` scope and padding 6 per kind (`lib/letflow/modules/assets/assets.ex`);
the columns exist in `lib/letflow/documents/document_type.ex` but no assets path edits them. Options: (a) a tenant-editable
document-type row (prefix, padding, scope); (b) a setting per kind; (c) keep core. Recommendation: (a) if the
platform already lets a tenant edit a document type (UNVERIFIED: trace it first); the uniqueness index
(`documents/preconditions.ex`) stays core. FOR THE OWNER: numbering touches the audit trail.

**G5. Card fields and classifications (category, group, location types, custom fields).** Books: ISO 55001
(source 2) expects the register to carry the attributes the organisation needs. The card field list and the three
kinds are closed (`cards.ex`). Options: (a) tenant-defined extra fields on the card (declared fields, as
`document_type.declared_fields` does for documents); (b) a setting listing extra keys; (c) core adds fields on
request. Recommendation: (a). A change of the `kind` set (fixed / low value / intangible) follows the standards
(IAS 16 / IAS 38) and stays core: it cannot live in a tenant, FOR THE OWNER only if a tenant needs a fourth kind.

**G6. Print forms and act layouts.** Books: not a standards matter; the forms are national. The tenant can
neither choose forms nor change the layout of the plain act (`priv/print_forms/asset_act_*.json`). Options: (a) tenant template
upload (see M10, UNVERIFIED whether it exists); (b) setting for default language and form; (c) core. Recommendation:
(a) after M10 is traced; (b) default print language is a small, safe setting.

**G7. Count rules.** Books: ISO 55001 (source 2) and the national count practice: tolerance, frequency, who
counts. Core fixes the decision set and one signer role (M4); no tolerance, no frequency, no second signer.
Options: (a) a count process definition the tenant edits (M9, UNVERIFIED); (b) settings `count_tolerance`,
`count_signers_min`; (c) core. Recommendation: (b) for the two numbers; the decision set stays core.

**G8. Reminders.** One lead time (M2) and a fixed template. Options: (a) tenant editing of the template
`asset_expiry_reminder` (UNVERIFIED if allowed); (b) a list of lead times (e.g. 90, 30, 7 days); (c) core. Recommendation: (b).

**G9. Tenant-wide default for the posting task assignee.** Task addressing is to the role label
`required_permission` of the pack (`lib/letflow/modules/assets/assets.ex` (the paragraph on AssetsApprove)); a tenant cannot route a posting to a named group.
Options: (a) an edit of the pinned process (M9); (b) a setting `posting_role_label`; (c) core. Recommendation: (a) once M9 is
confirmed editable; otherwise (b).

## What cannot live in a tenant (flag for the owner)

- Tenant isolation, uniform 404 for foreign tenants, upload checks, write targets (BP-ASSETS-14..17): INV-1, INV-5, INV-8.
- The negating-entry reversal and the never-grantable `AssetsReverse` / `AssetsApprove` / `AssetsCardWrite` (`lib/letflow/modules/assets/assets.ex`):
  moving them to a tenant would let a tenant loosen the control that the books (sources 3 and 4) require.
- The ledger cause set and the zero-sum rules of posting (`ledger_policy/declare.ex`): money and balances.
- Any option above that switches off a control (G2) or edits numbering (G4): decision of the owner, not of the BA.

## Open items (UNVERIFIED, to trace before building anything)

1. Whether the process designer lets a tenant edit the pinned assets definitions (M9) and what then happens to
   the `required_permission` of a task.
2. Whether a tenant can upload its own docx print template (M10) and edit the notification template (G8).
3. Whether a tenant can edit a `document_types` row (G4).
4. The clause numbers of IAS 16, ISO 55001 and COSO 2013: not opened here.

UAT assumption, to be confirmed by the process owner: the tenant-customization lists above cover what the settings
schema (`lib/letflow/modules/assets/assets.ex`), the role grants and the pack show; mechanisms of the platform outside the assets
module (designer, templates, document types) are named only as UNVERIFIED.
