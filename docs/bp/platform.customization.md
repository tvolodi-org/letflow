# Platform area: customization audit (what a tenant can change today, and the gaps)

Task T-3991. Docs only; nothing was run on QA. Read on `origin/main` of the product (`git show` / `git grep`, no clone).
Processes are those of `docs/bp/platform.json` (BP-PLATFORM-01..30). Line numbers are `origin/main` at the time of writing.

Rule applied (D-251/D-252): the CORE is the functionality as in the books; tenant customization is the PREFERRED way, not absolute.
A deviation that cannot live in a tenant is stated with the reason and flagged "OWNER" below.

## 0. Who is "the tenant" in this area

The platform area is the platform owner's own area: its routes are guarded by permissions granted only on the platform tenant
(`:TenantsManage`, `:AdminServicesManage`, `:ModuleRolloutsManage`, `lib/letflow/api/authorization.ex:380-404,466`).
A company tenant (TENANT_ADMIN) therefore changes almost nothing of the platform area itself; its customization is in the
company's own processes, roles and modules. The table in section 1 says, per process, what is configurable and by whom.
"Platform owner" = PLATFORM_ADMIN on the platform tenant. "Process owner" = the platform owner as the owner of a platform process definition.

## 1. Customization points today, per process

| Process | Customization point (name) | Where it lives | Who may change it | What it cannot change |
|---|---|---|---|---|
| BP-01 Register a tenant | Registration process definition `platform.register_tenant` (steps, order; versions) | `lib/letflow/platform_processes/definition_v5.ex:59` (seeded), versions via `POST /api/v1/definitions` `lib/letflow/routers/definitions.ex:271` | platform owner | A company cannot save or start it (BP-27/28); platform-only functions stay in the closed catalogue |
| BP-01/05 | Notification template key of the registration mail (`tenant_registered`) | `lib/letflow/definitions/notify_calls.ex:17,27` | platform owner (by a new process version) | Template catalogue is code; no screen edits template text (grep `template` under `lib/letflow` found the exam mails and `notify_calls.ex` only) |
| BP-01/06 | Default modules installed on a new tenant (`org, locations, catalog_items, stock`) | env `LETFLOW_PROVISIONER_DEFAULT_MODULES`, `lib/letflow/tenant_provisioner/config.ex:19,49,53,240`; used by `lib/letflow/platform_functions/impl/tenant_install_default_modules.ex:56` | deployment operator (environment variable), not a screen | Per-tenant module sets at registration time (one list for all tenants); max 20 ids |
| BP-02/06 | Demo cap and data retention after expiry (starting values 30 and 30 days) | env `LETFLOW_PROVISIONER_DEMO_CAP`, `..._RETENTION_DAYS`; `lib/letflow/tenant_provisioner/config.ex:37-43,68,83-84`, `config/runtime.exs:655` | operator (environment) | Not per tenant, not changeable at run time without a restart |
| BP-02 | Suspend / reactivate / purge of one tenant | `lib/letflow/routers/tenants.ex:223,227,231` | platform owner | Purge refuses an active tenant; the order is fixed by the provisioning contract |
| BP-03 | Company host name (set, remove) | `lib/letflow/routers/tenants.ex:253-258,275` | platform owner (`:TenantsManage`) | One host per tenant; a tenant admin cannot set its own host |
| BP-04 | Script policy: kill switch and the `solo_audited` flag | `lib/letflow/routers/tenants.ex:243,249,620-672` | platform owner only | The tenant's own declared separation-of-duties mode is not touched (`tenants.ex:41`) |
| BP-05 | Onboarding fields: realm id, first administrators | `lib/letflow/routers/onboarding.ex:187-207`, bind-realm `:195` | platform owner | Realms are never created by Letflow (decision 0072) |
| BP-07 | Module version rollout to a set of tenants | `lib/letflow/routers/platform_module_rollouts.ex:40` | platform owner (`:ModuleRolloutsManage`) | A tenant cannot decline or pin a module version through this route |
| BP-08 | Tenant-schema migration fan-out and resume | `lib/letflow/routers/platform_migrations.ex:84-92` | platform owner | Fan-out is all tenants; no per-tenant exclusion field found |
| BP-09 | Event-history retirement (oldest eligible month) | `lib/letflow/routers/event_retention.ex:67-75` | platform owner (`:TenantsManage`) | Eligibility is a code rule; no per-tenant retention period route found |
| BP-11 | Global service catalogue (register, rescope, version, retire, delete) | `lib/letflow/routers/admin_services.ex:147-163` | platform owner (`:AdminServicesManage`) | Tenants consume services; they cannot add to the global catalogue |
| BP-12 | Problem-report handling: decision, comments | `lib/letflow/routers/platform_problem_reports.ex:26-45`; process `lib/letflow/platform_processes/problem_report_definition.ex` | platform owner; the process definition is versioned like any other | Report kinds and status values are code |
| BP-13 | Public sign-up switch, captcha mode, base URL | env `LETFLOW_SIGNUP_ENABLED`, `..._CAPTCHA` (only `off` is accepted), `..._BASE_URL`; `config/runtime.exs:356,414-434` | operator | No captcha vendor; sign-up fields are fixed |
| BP-14 | Promote a tested definition into the production tenant | `lib/letflow/routers/tenants.ex:270,766` | TENANT_ADMIN of the target tenant, for a source named by the platform side | Promotes one definition at a time; cross-tenant source naming is refused with a uniform 404 (BP-17) |
| BP-24/25/30 | Process definitions of the platform (create, validate, activate, export/import, rollback to a previous version) | `lib/letflow/routers/definitions.ex:271,357,627`, `lib/letflow/definitions.ex:1189,2859` | platform owner for platform processes; TENANT_ADMIN for the company's own processes | Platform calls are a closed catalogue (`lib/letflow/definitions/platform_calls.ex:163`); a company cannot use them |
| BP-16..22, 27..29 (security) | Role grants: who holds each permission | `lib/letflow/api/authorization.ex:287-297,380-404`; roles managed by `lib/letflow/routers/identity.ex:308,312` | TENANT_ADMIN edits company roles; the platform atoms are not grantable to a tenant role | PLATFORM_ADMIN is never granted to a tenant user (project rule, `docs/roles.md`) |
| BP-10, 15, 23 | none found (health, readiness, metrics, runtime ping, public certificate check) | `lib/letflow/router.ex:129,134`; `lib/letflow/routers/metrics_exposition.ex:97`; `lib/letflow/routers/public_read.ex:59` | n/a | These are read-only probes; no setting found by `git grep` of the three files |

Settings the audit looked for and did NOT find on the platform tenant record (grep `locale|timezone|currency|plan|quota|max_users|seat`
over `lib/letflow/tenants/tenant.ex` returned no hit): per-tenant locale, time zone, currency, user or storage quota, plan or tariff.

## 2. Gaps: hard-coded in core, configurable in the books

Sources (two per gap; a clause number is given only where the standard's own title makes it certain, otherwise the standard is cited as a whole and the clause level is UNVERIFIED):

- S1: NIST SP 800-145, "The NIST Definition of Cloud Computing" (2011), characteristics on-demand self-service, resource pooling, measured service. Checked from memory of the public text; UNVERIFIED in this session (no network use).
- S2: ISO/IEC 27017 (code of practice for cloud services; the customer/provider split of responsibilities). Clause level UNVERIFIED.
- S3: ISO/IEC 27001, Annex A control on information backup and on retention of records. Control number UNVERIFIED.
- S4: OMG BPMN 2.0 / ISO/IEC 19510 (a process model is data, versioned; roles and resources are assigned in the model). Clause level UNVERIFIED.
- S5: Regulation (EU) 2016/679 (GDPR) Art. 5(1)(e) storage limitation and Art. 17 erasure, as the general good-practice source for retention periods. Cited at article level.
- S6: WfMC Workflow Reference Model (administration and monitoring interface). UNVERIFIED.

### G1. Demo cap, demo lifetime and retention are one global value, not per tenant or per plan
- State: `lib/letflow/tenant_provisioner/config.ex:37-43,83-84` reads one value per process from the environment.
- Books: S1 (measured service, per-consumer limits) and S5 (retention set per data category and purpose).
- Options: (a) customization point: a per-tenant `lifecycle` record the platform owner edits; (b) module setting: a provisioner setting table read by `config.ex`; (c) core change: per-tenant columns on the tenant record.
- Recommendation: (b) a platform-owner setting table with the environment value as the default, because the value is the platform owner's, not the company's. OWNER: whether a company may ever see or change its own retention (S5 says the controller decides; here the platform is processor and controller at once).

### G2. One default-module list for every new tenant
- State: `config.ex:53,240` (four modules, 20 ids at most).
- Books: S1 (on-demand self-service) and S4 (the process model decides which resources are assigned).
- Options: (a) customization point: the registration process takes a `modules` input from the onboarding form (the step `tenant.install_default_modules` is already a process step, `definition_v5.ex`); (b) setting per signup channel; (c) core change.
- Recommendation: (a). It is a new process version, no code change to the core, and it is traceable by definition version. Not a tenant matter; it is the platform owner's customization of a platform process.

### G3. Notification texts of platform mails are code, not data
- State: only the key `tenant_registered` is named (`notify_calls.ex:17,27`); no template store or edit route was found by grep.
- Books: S4 (a message is part of the model and carries its content) and S2 (customer-facing communications are the provider's documented service).
- Options: (a) customization point: a template catalogue the platform owner edits and a tenant overrides for its own mails (language, wording); (b) module setting: per-tenant sender and signature; (c) core change.
- Recommendation: (a). Tenant override preferred; the platform default stays in core. OWNER: whether a tenant may override the platform's own onboarding mail (it carries platform security text).

### G4. Event-history retention period is a code rule
- State: `lib/letflow/routers/event_retention.ex:67-75` retires the oldest eligible month; the eligibility rule is code (the route takes no period).
- Books: S3 (backups and records are kept as the organisation's policy states) and S5 (storage limitation).
- Options: (a) customization point: a per-tenant retention months value, bounded below by the platform minimum; (b) module setting on the retention module; (c) core change to make eligibility a parameter.
- Recommendation: (c) first, small: make the minimum a parameter, then (a). It cannot live in a tenant alone: the audit trail is the platform's evidence. OWNER: the legal minimum for audit-event history (not decided in the sources read).

### G5. Fan-out of migrations and module rollouts is all-tenants
- State: `platform_migrations.ex:84-92`, `platform_module_rollouts.ex:40` take no exclusion or pin field (read of the router heads only; the handler body was not traced for a filter).
- Books: S6 and S2 (change management with the customer's agreed maintenance window).
- Options: (a) per-tenant "hold" flag the platform owner sets; (b) rollout setting `ring`; (c) core change.
- Recommendation: (a) after a handler read confirms there is no filter. Marked UNVERIFIED until then.

### G6. No per-tenant locale, time zone, currency, quota on the tenant record
- State: grep found none (section 1, last paragraph).
- Books: S1 (resource pooling with per-consumer allocation) and S4 (resources and calendars are model data).
- Options: (a) tenant settings document in the tenant schema; (b) per-module setting; (c) core columns on the tenant record.
- Recommendation: (a) for locale and zone (tenant data, INV-1 safe). Quotas are the platform's: (c). OWNER: whether quotas exist before a paid plan exists.

### G7. Role catalogue for platform tasks
- State: the platform atoms are granted by a closed computed clause (`authorization.ex:287-297`); a platform owner cannot give a single operator a narrower right such as "may suspend, may not purge" without code.
- Books: S2 (separation of duties between roles) and S4 (the lane/role is model data).
- Options: (a) customization point: separate atoms with a role template the platform owner edits; (b) module setting; (c) core change (new atoms, matrix regenerated).
- Recommendation: (c), because a permission atom is core by project rule. OWNER: it touches access; the PM's rule says access changes are never a UAT assumption.

## 3. What cannot live in a tenant (flag for the owner)

1. Every setting in G1, G2, G4, G5, G7: the platform owner's, not the company's; a tenant reaching them would break INV-10 (platform authority bound to the platform tenant).
2. The registration process and its closed catalogue of platform functions: a company-writable copy would be a tenant creating tenants (BP-26/27/28).
3. The minimum retention of audit events (G4): a tenant that shortens it removes the evidence of its own actions.

## 4. Not found / limits of this audit

- Only router heads, config files and moduledocs were read; no handler body was traced for G5. Marked UNVERIFIED there.
- The standards above were not opened in this session; clauses are not numbered on purpose (no invented clause numbers).
- "None found" in section 1 means: the grep patterns named in the row returned nothing in the named files; other directories were not searched.
- No scenario or process file was added; this page is read-only analysis.
