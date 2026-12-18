# Platform area: customization audit (what a tenant can change today, and the gaps)

Task T-3991. Docs only; nothing was run on QA. Read on `origin/main` of the product (`git show` / `git grep`, no clone).
Processes are those of `docs/bp/platform.json` (BP-PLATFORM-01..30). Line numbers are `origin/main` at the time of writing.

Rule applied (D-251/D-252): the CORE is the functionality as in the books; tenant customization is the PREFERRED way, not absolute.
A deviation that cannot live in a tenant is stated with the reason and flagged "OWNER" below.

## 0. Who is "the tenant" in this area

The platform area is the platform owner's own area: its routes are guarded by permissions granted only on the platform tenant
(`:TenantsManage`, `:AdminServicesManage`, `:ModuleRolloutsManage`; permission union `lib/letflow/api/authorization.ex`).
A company tenant (TENANT_ADMIN) therefore changes almost nothing of the platform area itself; its customization is in the
company's own processes, roles and modules. The table in section 1 says, per process, what is configurable and by whom.
"Platform owner" = PLATFORM_ADMIN on the platform tenant. "Process owner" = the platform owner as the owner of a platform process definition.

## 1. Customization points today, per process

| Process | Customization point (name) | Where it lives | Who may change it | What it cannot change |
|---|---|---|---|---|
| BP-01 Register a tenant | Registration process definition `platform.register_tenant` (steps, order; versions) | seeded by `lib/letflow/platform_processes/boot_seed.ex`; document of v5 in `lib/letflow/platform_processes/definition_v5.ex`; new versions via `POST /api/v1/definitions` (`lib/letflow/routers/definitions.ex::POST /api/v1/definitions`) and activate () | platform owner | A company cannot save or start it (BP-27/28); platform-only functions stay in the closed catalogue |
| BP-01/05 | Notification template of the registration mail (`tenant_registered`) and every other template key | key must exist in the code registry `lib/letflow/notification_templates/registry.ex` (checked at save by `lib/letflow/definitions/notify_calls.ex`); a tenant stores its own text per key and locale via `PUT /notification-templates/:template_key` (`lib/letflow/routers/notification_templates.ex::PUT /api/v1/notification-templates/:template_key`, `:NotificationTemplatesManage`) | TENANT_ADMIN for the tenant's own text; the platform owner for the platform tenant's rows | The set of keys and their placeholders are code (registry); a tenant cannot add a key |
| BP-01/06 | Default modules installed on a new tenant (`org, locations, catalog_items, stock`) | provisioner setting `default_modules` read from the application config (`lib/letflow/tenant_provisioner/config.ex`, reader ), fed from env `LETFLOW_PROVISIONER_DEFAULT_MODULES` (`config/runtime.exs`); used by `lib/letflow/platform_functions/impl/tenant_install_default_modules.ex` | deployment operator (config/env), not a screen | Per-tenant module sets at registration time (one list for all tenants); max 20 ids |
| BP-02/06 | Demo cap and data retention after expiry (starting values 30 and 30 days) | application-config settings of `Letflow.TenantProvisioner`, fed from env `LETFLOW_PROVISIONER_DEMO_CAP` and `..._RETENTION_DAYS` (`config.ex`; `config/runtime.exs`) | operator (config/env) | Not per tenant, not changeable at run time without a restart |
| BP-02 | Suspend / reactivate / purge of one tenant | `lib/letflow/routers/tenants.ex::GET /api/v1/tenants/:slug` | platform owner | Purge refuses an active tenant; the order is fixed by the provisioning contract |
| BP-03 | Company host name (set, remove) | `lib/letflow/routers/tenants.ex::PUT /api/v1/tenants/:slug/script-policy/kill-switch` | platform owner (`:TenantsManage`) | One host per tenant; a tenant admin cannot set its own host |
| BP-04 | Script policy: kill switch and the `solo_audited` flag | `lib/letflow/routers/tenants.ex::POST /api/v1/tenants/:slug/reactivate` | platform owner only | The tenant's own declared separation-of-duties mode is not touched (`lib/letflow/routers/tenants.ex`) |
| BP-05 | Onboarding fields: realm id, first administrators | `lib/letflow/routers/onboarding.ex`, bind-realm  | platform owner | Realms are never created by Letflow (decision 0072) |
| BP-07 | Module version rollout to a set of tenants | `lib/letflow/routers/platform_module_rollouts.ex::POST /api/v1/platform-module-rollouts` | platform owner (`:ModuleRolloutsManage`) | A tenant cannot decline or pin a module version through this route |
| BP-08 | Tenant-schema migration fan-out and resume | `lib/letflow/routers/platform_migrations.ex::POST /api/v1/platform-migrations/rollouts` | platform owner | Fan-out is all tenants; no per-tenant exclusion field found |
| BP-09 | Event-history retirement (oldest eligible month) | `lib/letflow/routers/event_retention.ex::GET /api/v1/event-retention/summary` | platform owner (`:TenantsManage`) | Eligibility is a code rule; no per-tenant retention period route found |
| BP-11 | Global service catalogue (register, rescope, version, retire, delete) | `lib/letflow/routers/admin_services.ex::GET /api/v1/admin/services` | platform owner (`:AdminServicesManage`) | Tenants consume services; they cannot add to the global catalogue |
| BP-12 | Problem-report handling: decision, comments | `lib/letflow/routers/platform_problem_reports.ex::POST /api/v1/platform-problem-reports/:id/decision`; process `lib/letflow/platform_processes/problem_report_definition.ex` | platform owner; the process definition is versioned like any other | Report kinds and status values are code |
| BP-13 | Public sign-up switch, captcha mode, base URL | env `LETFLOW_SIGNUP_ENABLED`, `..._CAPTCHA` (only `off` is accepted), `..._BASE_URL`; `config/runtime.exs` | operator | No captcha vendor; sign-up fields are fixed |
| BP-14 | Promote a tested definition into the production tenant | `lib/letflow/routers/tenants.ex::DELETE /api/v1/tenants/:slug/hostname` (`:PromotionsManage`, `lib/letflow/api/authorization.ex`) | TENANT_ADMIN of the target tenant, for a source named by the platform side | Promotes one definition at a time; cross-tenant source naming is refused with a uniform 404 (BP-17) |
| BP-24/25/30 | Process definitions of the platform (create, validate, activate, export/import, rollback to a previous version) | `lib/letflow/routers/definitions.ex::POST /api/v1/definitions/import` (import) (create) (activate) (validate) (rollback) | platform owner for platform processes; TENANT_ADMIN for the company's own processes | Platform calls are a closed catalogue (`lib/letflow/definitions/platform_calls.ex`); a company cannot use them |
| BP-16..22, 27..29 (security) | Role grants: custom roles and the per-tenant add-only grant overlay (STOREKEEPER may get `AssetsRead`, `AssetsPost` through the assets module setting `storekeeper_grants`) | roles: `lib/letflow/api/authorization.ex` (`:RolesManage`), `lib/letflow/routers/identity.ex::POST /api/v1/identity/roles`; overlay: `lib/letflow/api/tenant_grants.ex`, closed list `lib/letflow/api/authorization.ex` (`grantable/0`) | TENANT_ADMIN edits company roles and the overlay | The overlay is closed to two atoms of one role (`grantable/0`); platform atoms are not grantable to a tenant role; PLATFORM_ADMIN is never given to a tenant user (`docs/roles.md`) |
| BP-10, 15, 23 | none found (health, readiness, metrics, runtime ping, public certificate check) | `lib/letflow/router.ex`; `lib/letflow/routers/metrics_exposition.ex::GET /metrics`; `lib/letflow/routers/public_read.ex::GET /api/public/:kind/:handle` | n/a | These are read-only probes; no setting found by `git grep` of the three files |
| Tenant settings (any BP, tenant side) | Closed key list: `app_name`, `logo_url`, `brand_colors`, `locales`, `default_locale`, signatory name/title, `timezone` (default `Asia/Almaty`), `ui.document_layout_default`, `notifications.email_copy`, `module_upgrade.window`, outbound send caps (may only LOWER the platform ceiling) | `GET`/`PATCH /api/v1/tenant/settings`: `lib/letflow/routers/tenant_settings.ex`; keys `lib/letflow/identity/tenant_settings.ex`; zone `lib/letflow/identity/tenant_timezone.ex`; policy `lib/letflow/api/authorization.ex` | TENANT_ADMIN of the tenant (own tenant only) and the platform tenant's PLATFORM_ADMIN (`tenant_settings.ex`) | Keys outside the closed list are rejected and audited; no currency, quota, plan or tariff key |

Not found in `lib/letflow/identity/tenant_settings.ex` (the closed key list): currency, user or storage quota, plan or tariff. Locale, time zone and the upgrade window ARE settable (row above).

## 2. Gaps: hard-coded in core, configurable in the books

Sources (two per gap; a clause number is given only where the standard's own title makes it certain, otherwise the standard is cited as a whole and the clause level is UNVERIFIED):

- S1: NIST SP 800-145, "The NIST Definition of Cloud Computing" (2011), essential characteristics on-demand self-service, resource pooling, measured service. Named from memory; UNVERIFIED in this session.
- S2: ISO/IEC 27017 (code of practice for cloud services; the customer/provider split of responsibilities). Clause level UNVERIFIED.
- S3: ISO/IEC 27001, Annex A control on information backup and on retention of records. Control number UNVERIFIED.
- S4: OMG BPMN 2.0 / ISO/IEC 19510 (a process model is data, versioned; roles and resources are assigned in the model). Clause level UNVERIFIED.
- S5: Regulation (EU) 2016/679 (GDPR) Art. 5(1)(e) storage limitation and Art. 17 erasure, as the general good-practice source for retention periods. Cited at article level.
- S6: WfMC Workflow Reference Model (administration and monitoring interface). UNVERIFIED.

### G1. Demo cap, demo lifetime and retention are one global value, not per tenant or per plan
- State: `lib/letflow/tenant_provisioner/config.ex` reads one value per process from the application config (`setting/2`, `config.ex`), which `config/runtime.exs` fills from the environment.
- Books: S1 (measured service, per-consumer limits) and S5 (retention set per data category and purpose).
- Options: (a) customization point: a per-tenant `lifecycle` record the platform owner edits; (b) module setting: a provisioner setting table read by `config.ex`; (c) core change: per-tenant columns on the tenant record.
- Recommendation: (b) a platform-owner setting table with the environment value as the default, because the value is the platform owner's, not the company's. OWNER: whether a company may ever see or change its own retention (S5 says the controller decides; here the platform is processor and controller at once).

### G2. One default-module list for every new tenant
- State: `config.ex` (four modules, 20 ids at most).
- Books: S1 (on-demand self-service) and S4 (the process model decides which resources are assigned).
- Options: (a) customization point: the registration process takes a `modules` input from the onboarding form (the step `tenant.install_default_modules` is already a process step, `definition_v5.ex`); (b) setting per signup channel; (c) core change.
- Recommendation: (a). It is a new process version, no code change to the core, and it is traceable by definition version. Not a tenant matter; it is the platform owner's customization of a platform process.

### G3. Platform-owned mails: no platform-level default editable without a deploy
- State: a tenant already overrides text per key and locale (`notification_templates.ex`, registry doc `registry.ex`); the platform DEFAULT text and the key set are code (`registry.ex`). The platform owner changes the default of a key only by a code change.
- Books: S4 (a message is part of the model and carries its content) and S2 (customer-facing communications are the provider's documented service).
- Options: (a) customization point: let the platform tenant's stored row act as the default for tenants that have no row; (b) module setting: per-tenant sender and signature; (c) core change: key set editable as data.
- Recommendation: (a). OWNER: whether a tenant may override the platform's own onboarding mail (it carries platform security text).

### G4. Event-history retention period is a code rule
- State: `lib/letflow/routers/event_retention.ex::GET /api/v1/event-retention/summary` retires the oldest eligible month; the eligibility rule is code (the route takes no period).
- Books: S3 (backups and records are kept as the organisation's policy states) and S5 (storage limitation).
- Options: (a) customization point: a per-tenant retention months value, bounded below by the platform minimum; (b) module setting on the retention module; (c) core change to make eligibility a parameter.
- Recommendation: (c) first, small: make the minimum a parameter, then (a). It cannot live in a tenant alone: the audit trail is the platform's evidence. OWNER: the legal minimum for audit-event history (not decided in the sources read).

### G5. Fan-out of migrations is all-tenants; module rollouts already have a tenant window
- State: `module_upgrade.window` is a per-tenant setting (`lib/letflow/identity/tenant_settings.ex`, validated `lib/letflow/identity/tenant.ex`), so the maintenance window of module upgrades IS tenant-configurable. The migration fan-out route (`lib/letflow/routers/platform_migrations.ex::POST /api/v1/platform-migrations/rollouts`) shows no exclusion or hold field in its head (handler body not traced: UNVERIFIED).
- Books: S6 and S2 (change management with the customer's agreed maintenance window).
- Options: (a) a per-tenant "hold" flag the platform owner sets; (b) extend the window to migrations; (c) core change.
- Recommendation: (b) after a handler read confirms the window is not applied to migrations.

### G6. Missing tenant settings: currency, quota, plan
- State: locale, default locale and time zone exist (section 1, tenant settings row); the closed key list has no currency, quota or plan key (`lib/letflow/identity/tenant_settings.ex`).
- Books: S1 (resource pooling with per-consumer allocation, measured service) and S4 (resources and calendars are model data).
- Options: (a) add keys to the closed list (a core edit of a list, tenant-editable value); (b) per-module setting; (c) platform-only columns on the tenant record for quotas.
- Recommendation: (a) for currency (tenant data); (c) for quotas, which are the platform's, not the tenant's. OWNER: whether quotas exist before a paid plan exists.

### G7. Narrower platform rights
- State: tenant roles can be created (`:RolesManage`, `lib/letflow/api/authorization.ex`) and a tenant may switch on two assets atoms for STOREKEEPER (`lib/letflow/api/authorization.ex`), but the overlay is closed to that list. A platform operator holds platform atoms as a whole; I found no way to give one operator "may suspend, may not purge" without a code change (grep of `grantable/0` and the overlay readers: only the assets key). Whether a custom platform-tenant role can hold a subset of platform atoms was NOT traced: UNVERIFIED.
- Books: S2 (separation of duties between roles) and S4 (the lane/role is model data).
- Options: (a) customization point: extend the overlay closed list to platform atoms on the platform tenant; (b) module setting; (c) core change (new atoms, matrix regenerated).
- Recommendation: first trace whether a platform-tenant custom role can carry a subset; if not, (a). OWNER: it touches access; the PM's rule says access changes are never a UAT assumption.

## 3. What cannot live in a tenant (flag for the owner)

1. Every setting in G1, G2, G4, G5, G7: the platform owner's, not the company's; a tenant reaching them would break INV-10 (platform authority bound to the platform tenant).
2. The registration process and its closed catalogue of platform functions: a company-writable copy would be a tenant creating tenants (BP-26/27/28).
3. The minimum retention of audit events (G4): a tenant that shortens it removes the evidence of its own actions.

## 4. Not found / limits of this audit

- Only router heads, config files and moduledocs were read; no handler body was traced for G5/G7. Marked UNVERIFIED there. This rework re-opened every cited line of section 1 on origin/main.
- The standards above were not opened in this session; clauses are not numbered on purpose (no invented clause numbers).
- "None found" in section 1 means: the grep patterns named in the row returned nothing in the named files; other directories were not searched.
- No scenario or process file was added; this page is read-only analysis.
