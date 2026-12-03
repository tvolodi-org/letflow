# Tenant administration: common practice, sources, CORE and TENANT CUSTOMIZATION

Companion of `docs/bp/tenant-admin.md` (T-3901, standing design rule D-251/D-252). It is hand-written and
NOT generated: `tenant-admin.md` is rendered from `tenant-admin.json` by `scripts/bp/bp_doc.py`, and the
JSON has no field for this section, so editing the generated file would fail `bp_doc.py --check`.
Docs only; no status is changed. Code references are read on this branch (merged with origin/main, up to date at start).

## Common practice and sources

The area follows the usual practice of identity and access administration for a multi-tenant business
application: role-based access control, least privilege, separation of duties (four-eyes), a tamper-evident
audit trail, and per-company configuration kept apart from the shared product.

Sources (none was opened in this session; all are UNVERIFIED as to clause text, cited from knowledge):

1. ANSI/INCITS 359-2004, "Role Based Access Control" (the NIST RBAC model of Ferraiolo, Sandhu and others):
   roles bound to permissions, users bound to roles, constraints such as separation of duties. UNVERIFIED (no clause cited).
2. ISO/IEC 27001:2022, Annex A: the controls on access control (5.15), segregation of duties (5.3) and logging (8.15).
   UNVERIFIED: control numbers are from memory, check against the purchased text.
3. NIST SP 800-53 Rev. 5: families AC (AC-5 separation of duties, AC-6 least privilege) and AU (audit records and their
   protection). UNVERIFIED: control numbers from memory.
4. ISO 4217 (currency codes) for the currency list of BP-TENANT-ADMIN-27. UNVERIFIED that the list in the code is complete.

Where the product goes beyond the sources: a per-process-step four-eyes switch with a written reason, and a
tenant-wide scope-enforcement mode (off, shadow, on). Those are product design (decision records), not a standard.

## CORE and TENANT CUSTOMIZATION per process

CORE = what is as in the books and the same for every company. TENANT CUSTOMIZATION = what a company changes today
without a code change. "Cannot" lists are the three options of D-251: (a) a customization point, (b) a module setting,
(c) a core change; each is flagged FOR THE OWNER.

| Process | CORE (as in the books) | TENANT CUSTOMIZATION today (file:line) | Cannot today: option |
|---|---|---|---|
| 03 users, 08 groups, 09 role binding (identity.ex:202-312) | users, groups, a role bound to a group; the last tenant-wide administrator is protected | the company's own users, groups and bindings (`routers/identity.ex:219`, `:249`, `:304`) | a new built-in ROLE is not creatable by a company; (c) core change, for the owner |
| 10 role grants | permission sets of the built-in roles | the company writes its role grants: `routers/tenant_role_grants.ex:23` (read), `:30` (write) | a new permission atom: (c) core change |
| 11 scoped grants, 12 enforcement mode | least privilege on a node of the organisation tree; off, shadow, on | grants on nodes `routers/tenant_role_scope_grants.ex:32-44`; mode `routers/tenant_scope_enforcement.ex:50-62` | off to on directly is refused by design (BP-36); no customization wanted |
| 14 API tokens | a token carries at most the minter's own role | mint and revoke `routers/identity.ex:278-286` | none |
| 16 settings, 17 logo, 18 bundle | company branding, language, formats | `routers/tenant_settings.ex:42,46`; bundle export and import `routers/tenant_config_bundle.ex:28,32` | a setting key the product does not know: (b) module setting |
| 19 modules and solutions | a module is installed, set up, upgraded, removed | `routers/tenant_modules.ex:63,67`, `routers/tenant_solutions.ex:30` | a company-written module: (a) customization point or (c) core change, owner decides |
| 20 four-eyes per step, 21 separation of duties | no one approves what they posted (ISO 27001 5.3, NIST AC-5, UNVERIFIED) | switch per step with a reason: `routers/approval_rules.ex:32`, `approval_rules.ex:78`, `engine/approval_rule_setting.ex:128`; the claim check is `engine/separation_of_duties.ex:82,184` | which steps CARRY the rule is fixed by the definitions; a company cannot add a new step: (a) customization point (process definition), owner decides |
| 22 negative stock | ledger posting rules | per ledger switch `routers/ledger_settings.ex:30,36` | none |
| 23 audit log | hash-chained, read-only, filtered list | none: a company reads it (`routers/audit.ex:155`) and does not change it, by design | none wanted |
| 26 notification templates | the product's template catalogue | override, preview, remove `routers/notification_templates.ex:26-52` | a new template KIND needs an emitter: (c) core change |
| 27 currencies | ISO 4217 list (UNVERIFIED) | switch on or off, tenant currency `routers/currencies.ex:28,32` | a currency outside the list: (c) core change |
| 28 labels | catalog of screen wording | override per language `routers/labels.ex:29-37` | none |
| 29 number sequences | prefix, padding, period per entity type | define `routers/number_sequences.ex:30,40` | none |

Processes not listed (01, 02, 04-07, 13, 15, 24, 25, 30-32, 33-48) are sign-in, self-service, reading or
SECURITY refusal checks: they have no tenant customization and are CORE only.

## Flagged for the owner

- No role can be added by a company (row 03/09). If the owner wants company-defined roles, that is a core change
  or a customization point; today it is not decided.
- A company cannot add a step that carries four-eyes (row 20); it can only switch existing steps.

## Verification

Each cited `file:line` is a route-table or handler line taken from `docs/bp/tenant-admin.json` `code_refs` of the
process named; they were not re-opened one by one in this session beyond that map. Re-check after the trunk moves.
