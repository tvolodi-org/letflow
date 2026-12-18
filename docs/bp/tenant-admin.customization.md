# Customization audit: area tenant-admin

Docs only. Read on `origin/main` of the product (`git show origin/main:<path>`), 3 Dec 2026. Every code
claim is `file:line` on that revision. Processes are those of `docs/bp/tenant-admin.md` (BP-TENANT-ADMIN-nn).

**Design rule (D-251/D-252).** The core does what the books describe; a tenant customizes by preference. A
deviation that cannot live in a tenant is stated with its reason and flagged for the owner.

**Sources.** (S1) NIST/ANSI INCITS 359-2004 role-based access control: role-to-permission assignment is an
administrator function; UNVERIFIED clause numbers, none cited. (S2) ISO/IEC 27001:2022 Annex A, control on
segregation of duties (A.5.3); the control number is from memory, UNVERIFIED. (S3) ISO 9001:2015 clause 7.5.3
(control of documented information: identification, unique numbering), as cited in
`docs/bp/backlog-sharpened-tenant-admin.md`; UNVERIFIED. (S4) IAS 21 (functional and presentation currency),
IFRS Foundation; clause numbers not cited, UNVERIFIED. (S5) Hohpe and Woolf, *Enterprise Integration Patterns*
(2003), template and channel split, as cited in `docs/bp/backlog-sharpened-tenant-admin.md`; UNVERIFIED.
No source could be opened in this session (no web read); the gaps below rest on the code facts and on these
general references, and the owner should treat the book side as UNVERIFIED.

## 1. Customization points a tenant has today

Format: name | where it lives | who may change it | what it cannot change.

### Identity and access (BP-03..15)

| Name | Where | Who | Cannot change |
|---|---|---|---|
| Users, profile, activate/deactivate | `lib/letflow/routers/identity.ex::POST /api/v1/identity/users` | TENANT_ADMIN | the last interactive tenant-wide admin cannot be deactivated (BP-06) |
| Groups and members | `lib/letflow/routers/identity.ex::POST /api/v1/identity/groups` | TENANT_ADMIN | a group in use is not deleted (BP-08) |
| Role binding (role name to one group) | `lib/letflow/routers/identity.ex::GET /api/v1/identity/roles` | TENANT_ADMIN, interactive | the set of roles (eight built-in, `docs/roles.md`); no tenant-defined role |
| Storekeeper grant switch | `lib/letflow/routers/tenant_role_grants.ex`; data `lib/letflow/api/tenant_grants.ex` | TENANT_ADMIN tenant-wide, not an API token (`lib/letflow/routers/tenant_role_grants.ex::GET /api/v1/tenant/role-grants`) | only the STOREKEEPER role, only the closed list `Authorization.grantable/0` (`lib/letflow/routers/tenant_role_grants.ex`) |
| Scoped grants and scope enforcement (off/shadow/on) | `lib/letflow/routers/tenant_role_scope_grants.ex::POST /api/v1/tenant/role-scope-grants`; `lib/letflow/routers/tenant_scope_enforcement.ex::GET /api/v1/tenant/scope-enforcement` | TENANT_ADMIN | not an API token or a scoped admin; no off-to-on jump (BP-36) |
| API token, shared stock access value | `lib/letflow/routers/identity.ex::POST /api/v1/identity/tokens` | TENANT_ADMIN | a token cannot carry a role the minter lacks (BP-35) |

### Company configuration (BP-16..19, 26..30)

| Name | Where | Who | Cannot change |
|---|---|---|---|
| Company settings (closed keys: app_name, logo_url, brand_colors, locales, default_locale, signatory_name, signatory_title, timezone, ui.document_layout_default, notifications.email_copy, module_upgrade.window, notifications.outbound_cap_per_hour/day) | `lib/letflow/identity/tenant_settings.ex`; route `lib/letflow/routers/tenant_settings.ex` | TENANT_ADMIN | any key outside the list (dropped on PATCH, refused on bundle import: `tenant_config_bundle.ex`); brand colours only `primary`, `secondary` (`lib/letflow/identity/tenant.ex`) |
| Logo | `lib/letflow/routers/tenant_logo.ex::PUT /api/v1/tenant/logo` | TENANT_ADMIN | type png/jpeg/webp only (BP-17) |
| Configuration bundle export/import (v1, v2) | `tenant_config_bundle.ex`; format v2  | TENANT_ADMIN; label and template parts only with their manage permission () | no process definitions, no role grants, no number sequences in the bundle ( lists settings and module settings; v2 adds labels and templates) |
| Modules and solutions: install, settings, upgrade, uninstall | `lib/letflow/routers/tenant_modules.ex`; `lib/letflow/modules/installs.ex`; uninstall behind `lib/letflow/modules/installs.ex` | TENANT_ADMIN | a module's manifest schema validates settings (`tenant_config_bundle.ex`); module content is the pack's, not the tenant's |
| Four-eyes switch per process step | `approval_rules.ex` (moduledoc); route `lib/letflow/routers/approval_rules.ex::GET /api/v1/approval-rules` | TENANT_ADMIN, reason mandatory, audited | only steps that carry `distinct_from`; boolean only; defaults: ON on old tenants, OFF on new (D-165, moduledoc) |
| Negative-balance switch per ledger | `ledger_settings.ex`; route `lib/letflow/routers/ledger_settings.ex` | TENANT_ADMIN, reason mandatory | only registrations the tenant may switch (`:not_switchable`) |
| Notification templates (per key and locale) | `notification_templates.ex`; locale pattern  | TENANT_ADMIN | only registered template keys, with `{name}` placeholders from the key () |
| Label overrides (screen wording) | `labels.ex`; route `lib/letflow/routers/labels.ex::GET /api/v1/labels` | TENANT_ADMIN; read for all | text longer than 500 chars (`labels.ex`); only existing message ids |
| Currencies on/off, tenant currency | `currencies.ex`; route `lib/letflow/routers/currencies.ex::GET /api/v1/currencies` | TENANT_ADMIN; read for all | exactly one tenant currency; KZT is the default and active without a row |
| Number sequences (key, entity type, prefix 1..8, padding 1..12, period) | `number_sequences.ex`; route `lib/letflow/routers/number_sequences.ex` | TENANT_ADMIN | period only `year` or `none`; managed, append-only or unknown types refused (`lib/letflow/routers/number_sequences.ex::PUT /api/v1/number-sequences/:key/counter`); no update or delete route in the router |
| Data export (dataset list, download) | `lib/letflow/routers/data_export.ex::GET /api/v1/data-export/datasets` | TENANT_ADMIN | each dataset keeps its own read scope |
| Own preferences (language, layout) | BP-25 | every user | company-wide values |

### Not in this area

Units of measure, statuses, document types and item/location master data are stock-area and designer-area
points; BP-31 (help, print templates, official forms, master-data import) is `partial` and is not audited line
by line here. Process definitions are customized in the designer area (`docs/bp/designer.md`), not in this one.

## 2. Gaps: hard-coded in core, configurable in the books

Each gap: the fact, the books (S1..S5, UNVERIFIED), three options (A customization point, B module setting,
C core change), recommendation.

**G1. Number series period is only year or none.** Fact: `number_sequences.ex` accepts `["year","none"]`;
the year is the UTC year of the server clock (, and the moduledoc at  names the zone of a
period as an open point of decision 0056). Books (S3): unique numbering per document type and per accounting
period; a financial year need not be the calendar year and a series is often per branch. Options: A, a tenant
setting "financial year start month" read by `period_for/2`; B, a module setting per entity type; C, add
`month` and `fiscal` values to the enum. Recommend A for the start month plus the tenant `timezone` (already a
key, `tenant_settings.ex`) feeding `period_for/2`; it is one function. Owner: a change of period key
rolls the counter, so existing series need a rule (continue or restart): owner decision.

**G2. Role-to-permission assignment is configurable for one role only.** Fact: `lib/letflow/routers/tenant_role_grants.ex`
(storekeeper, closed list). TENANT_AUDITOR, PROCESS_DESIGNER, TASK_WORKER have no switch. Books (S1): RBAC lets
the administrator assign permissions to roles. Options: A, extend `TenantGrants` to more roles over the same
overlay; B, a per-module role-grant setting; C, keep fixed. Recommend C for security roles (auditor,
platform) and A for operational roles, each atom added to the closed list by a security-reviewed change.
Flag for the owner: this is access, so each added role is a production decision, not a BA one.

**G3. Four-eyes is a boolean, not a rule with conditions.** Fact: the rule is the node attribute
`distinct_from`, switched on or off per definition and step (`approval_rules.ex` moduledoc;
`lib/letflow/definitions/graph.ex` lists its validation reasons). Books (S2, and the general approval-limit
practice of internal control): approval may depend on an amount limit or a role level. Options: A, a tenant
threshold attribute read at claim; B, a module setting per posting kind; C, core support for conditional
`distinct_from`. Recommend B for stock posting kinds, after the owner names the limit unit (money, so owner).

**G4. One company currency, no presentation or foreign-currency layer.** Fact: `currencies.ex`
(D-097: one currency per tenant, KZT default). Books (S4): functional currency versus presentation currency,
with foreign-currency transactions and rates. Option A is not possible (rates and revaluation are
behaviour); B no; C is a core change. Flag for the owner: this touches money and ledgers, and decision D-097
settled one currency. Recommendation: keep as decided, record the gap, revisit only when a pilot needs two
currencies.

**G5. Settings vocabulary is closed and has no number or date format.** Fact: the key list at
`tenant_settings.ex` has `timezone`, `locales`, `default_locale` but no date or number format key, while the
BP-16 text says "branding colours, language, formats". Treat as a documentation discrepancy first (fix the
BP-16 wording or confirm the formats come from the locale). Books: none needed beyond locale conventions (CLDR,
UNVERIFIED). Options: A, derive formats from `default_locale` (no new key); B, a module setting; C, add keys.
Recommend A.

**G6. Notification templates cannot add a key, a channel or a trigger.** Fact: only registered template keys
(`notification_templates.ex`); the delivery log is read-only (BP-26). Books (S5): template, channel and
routing are separate concerns, and routing rules belong to the tenant. Options: A, tenant routing setting per
key (recipient role, on/off); B, module setting; C, new keys by pack release. Recommend C for keys (they need
a producer in code, see the rule for events) and A for on/off, using the existing
`notifications.email_copy` and outbound caps (`tenant_settings.ex`) as the precedent.

**G7. The configuration bundle omits number sequences, role grants, four-eyes switches, ledger switches and
currencies.** Fact: `tenant_config_bundle.ex` lists what it carries. Books (S5, configuration as
code, as cited in `docs/bp/backlog-sharpened-tenant-admin.md`, UNVERIFIED): a configuration moved between
environments should be complete. Options: A, add parts to v3 one by one, each with its manage permission as v2
does (); B no; C no. Recommend A, in the order number sequences, currencies, ledger switches.
Four-eyes and role grants are access: owner first.

**G8. Number sequence definitions cannot be edited or retired.** Fact: the router has only `authz_post "/"` and
`authz_get "/"` (`lib/letflow/routers/number_sequences.ex::POST /api/v1/number-sequences`). Books (S3): a series is closed, not deleted, when it
changes. Options: A, a "retire" flag; B, none; C, new route. Recommend A (C is the delivery), keeping the rule
that issued numbers are never reused.

## 3. What cannot live in a tenant (flag for the owner)

1. Currency model (G4): money and ledgers; D-097.
2. Role and permission atoms (G2): access; the closed list is security-reviewed (INV-2).
3. Conditional approval limits (G3): money and separation of duties.
4. Number period change on a live series (G1): numbers already issued must not repeat or break the sequence.
5. Everything that crosses tenants (platform tenant routes, BP-46): never a tenant setting (INV-10).

## 4. Method and limits

- Closed-list claims come from the files cited; no write route was called.
- Lines of `routers/identity.ex`, `tenant_modules.ex`, `tenant_logo.ex`, `data_export.ex` are the `code_refs`
  of `docs/bp/tenant-admin.json`; not re-opened one by one in this pass.
- No book clause number is cited; all book statements are UNVERIFIED.
- Not checked: costing method of stock (not in this area), print templates and official forms (BP-31).
