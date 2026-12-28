# Production readiness of Letflow for a customer company (REQ-785)

What a customer company needs from a production Letflow, and which Letflow pieces already serve it, on one page, so
that infra and the owner can decide from it. The settings table is kept in step with `config/runtime.exs` by
`test/letflow/production_readiness_runbook_test.exs`.

## Status

Production is not approved. The owner has approved the build on QA only (portfolio decision D-019 item 3 and
D-019 item 9, "build approved on QA only") and D-086 states "not lifted: production". This page changes no setting
and creates no environment: it builds nothing in infra and enables nothing. Every infra step it mentions is an owner
or infra item (see "Open owner questions").

### Go condition: the per-tenant admission limit (T-3472)

The production build must contain **T-3472** (the work-conserving per-tenant admission: a tenant may use the
global cap minus what the other tenants hold, with a floor kept for every active one). Without it the per-tenant
limit is an equal share of the cap between the tenants counted since the last restart, and the go plan counts three
of them: the platform company, the owner's own company and the customer company. At a pool of 30 (cap 28) an equal
share gives each tenant 9 requests at once, and the stock register's own screen sends 7 to 10 at once (counted from
the web app's code, 30 November 2026), so one user alone can be refused with
`503 tenant at capacity, retry shortly`. With T-3472 in the build the cap is shared and the floor (4 on production)
is what every active tenant keeps while the cap has room. The floor on its own does not make the old code
work-conserving: the build that goes live must carry T-3472.

## Sign-in per company

Each customer company signs in through its own tenant and realm. Each statement names its source.

1. Each customer company is its own tenant with its own Keycloak realm (portfolio decision D-016, one realm per tenant).
2. The realm is made from the versioned template `priv/keycloak/provisioner/v2/tenant-realm.json` (v3, current: `priv/keycloak/provisioner/v3/tenant-realm.json`, adds the `letflow-mobile` client).
3. The company URL is `https://<company>.ai-letflow.com` (owner decision, 2026-11-18). The SPA's
   `GET /api/tenant-config?host=<company>.ai-letflow.com` resolves the hostname stored at onboarding
   to that company's active tenant, returning its realm and allowlisted pre-authentication branding.
   An unknown or unservable host falls back to the default configuration. The hostname never selects
   a tenant-data prefix; authenticated access still comes from the verified token issuer (T-1359).
4. Until a production provisioner is approved, the tenant gets its realm by the manual steps of
   `docs/runbooks/onboarding-new-tenant-realm.md` (the QA-only provisioner of
   `docs/runbooks/tenant-provisioner-credential.md` is not used for production, D-019 item 9). The ordered procedure is `docs/runbooks/production-tenant-onboarding.md`.
5. The tenant is then set to `tenant_type` production, as the section "Tenant type (REQ-469)" of
   `docs/runbooks/onboarding-new-tenant-realm.md` says.
6. D-019 item 7 settles the Keycloak admin rights of the first administrator for demo tenants only (no Keycloak admin
   rights). Manage-users rights for the first administrator of a production tenant are decided later, so this page
   states no rule for a production tenant; see "Open owner questions".
7. Gate F pre-go-live CHECK (not an owner question): re-probe the production `bpm-default` realm for the nine realm roles
   (AGENT_RUNNER, CANDIDATE, PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, STOREKEEPER, TASK_WORKER, TENANT_ADMIN,
   TENANT_AUDITOR). STOREKEEPER, TENANT_ADMIN and TENANT_AUDITOR were missing on 2026-10-14; a fix is infra's and only on
   the owner's production go. Nothing is touched on production by this page. Run the same check again when the roles-as-data
   stages 2 and 4 land (`docs/migration/decisions/0088-permission-only-access-tenant-defined-roles.md`,
   `docs/design/roles-stage0-slices.md`), because the IdP claim mapping changes then. The file check is
   `scripts/check_realm_roles.py`.

### Company platform host (D-158)

`app.ai-letflow.com` is needed as a stable non-tenant platform/API/health and administration
host and possible PWA API base; the apex and `www` serve marketing. QA's equivalent is
`qa.ai-letflow.com`. Both are reserved against company assignment. `LETFLOW_PUBLIC_BASE_URL`
remains the no-host mail fallback. Company links use their own registered HTTPS hosts under
the configured suffix list. QA Keycloak remains `auth.qa.bizdala.com`; future production uses
`auth.ai-letflow.com` and `pwa.ai-letflow.com`. This records naming only: production, DNS,
TLS and live Keycloak registration wait for infra and owner token O-016.

## What a backup must hold

Three things, restored together. A restore of one without the others does not give a working company.

1. The PostgreSQL database: the `public` schema and every tenant schema.
2. The Keycloak realm of every tenant.
3. The value of `LETFLOW_SECRETS_MASTER_KEY`, kept apart from the database backup. Stored secrets are encrypted under
   this key (`docs/migration/decisions/0016-secrets-storage-backend.md`, sections A and B), so a database backup
   without it cannot decrypt them.

`docs/runbooks/tenant-provisioner-credential.md` says: "A purge does not erase backups or replicas". Data of a purged
tenant stays in older backups until they expire.

The scripts, targets, the restore test, the backup status line of the readiness answer (`LETFLOW_BACKUP_STATUS_DIR`)
and the off-site proposal are in `docs/runbooks/backup-restore.md`; this page does not repeat them.

## Settings

Every environment variable the backend code reads: the boot settings of `config/runtime.exs` and the reads in the other
files of `config/` and in `lib/`. The groups below hold what a production release can use; the last two groups hold
names that have no effect on a production release. No value is shown for a secret (INV-4).

How to read the tables:

* "Required in :prod": "yes" means the release cannot do its job without it. "When unset" says whether the boot stops.
* "Secret": "yes" means the value is a secret and belongs only in the host env file (mode 0600). "hash" means a SHA-256
  of a credential: not the credential itself, still kept in the host env file.
* "Read at": `file:line` of the read, as of this page's last change; the lines move, the variable name is the anchor.
* A name in `code` has its read or a mention in `config/runtime.exs`, and the test above keeps that set exact. A name in
  **bold** is not named in `config/runtime.exs`; no test covers those rows (see "How to re-check this list").
* "Blank" means set to an empty value, as in a `NAME=` line of an env file. It is NOT the same as unset for every
  variable: the rows say where blank stops the boot or replaces the default with an empty text.
  `deploy/.env.example` has blank lines, so delete the blank lines that the rows below warn about.

### Production values of the switches

| Switch | Production | QA | Why |
|---|---|---|---|
| `LETFLOW_MODULE_UPGRADE_ON_BOOT` | unset (false) | the operator's choice | The module upgrade is an explicit, logged deploy step, not a boot side effect (PM decision, 27 November 2026; go-plan open item). |
| `LETFLOW_SEED_PLATFORM_DEFINITIONS` | **never set** | not set: the CD deploy runs a forced seed | Production must never seed at boot. Seeding production is an owner step: the explicit forced seed at the go, logged (see "How the platform definitions are seeded"). |
| `LETFLOW_SEED_REGISTER_TENANT_V4` | off (unset) until the PM's word | off until the same word | The switch-on is the owner's word (T-3302): nothing may reach QA with it on before that. |
| `LETFLOW_SIGNUP_ENABLED` | off (unset or `false`) | off | Public sign-up is not approved for production. |

### Production values of the admission limits

| Limit | Production | QA | Why |
|---|---|---|---|
| `POOL_SIZE` | 30 | unchanged by this page (the QA pool is infra's order; `docs/runbooks/capacity-limits.md` carries the QA numbers) | The Ecto pool size and the base of the global admission cap (`POOL_SIZE - RESERVED_HEADROOM`, so 28 on production). The PM's decision of 30 November 2026 keeps 30 on production (not 20): with 20 the cap is 18 and an equal share between the three tenants of the go plan is 6. Infra re-checks the production database limit against 30 backends at the memory measured with 37 tenant schemas. |
| `LETFLOW_ADMISSION_TENANT_FLOOR` | 4 | 2 (the default) | The requests an active tenant is sure of while the global cap has room (T-3472). The PM's decision of 30 November 2026: 4 on production with a pool of 30, 2 on QA. At a cap of 28 a floor of 4 still lets one tenant hold 16 requests, and it doubles what every other tenant is sure of under a flood. |

### Database

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `DATABASE_URL` | yes | raises at boot (prod block) | the database pool cannot connect | yes (holds the password) | `config/runtime.exs` |
| `POOL_SIZE` | no; **production sets it to 30** | default value 30 (prod block): the Ecto pool size and the base of the global admission cap (`POOL_SIZE - RESERVED_HEADROOM`). The PM's decision of 30 November 2026 keeps 30 on production (not 20); infra re-checks the production database limit against 30 backends at the memory measured with 37 tenant schemas | not an integer, or blank: boot stops | no | `config/runtime.exs` (ISS-0908) |
| **`RELEASE_NAME`** | set by the release itself, never by hand | the boot script of the release exports it | without it the boot runs no database migration | no | `lib/letflow/supervisor/infrastructure.ex` |

### Identity and OIDC

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `OIDC_KEYCLOAK_BASE_URL` | yes in practice | falls back to `OIDC_ISSUER`, then to a placeholder `.invalid` URL: sign-in cannot work (prod block). Not read by the mobile tenant-config answer (see `BPM_IDP_BASE_URL`) | blank counts as set (no fallback); a wrong URL: sign-in fails | no | `config/runtime.exs` (REQ-370) |
| `OIDC_ISSUER` | no | legacy fallback only: used to derive the Keycloak base URL when `OIDC_KEYCLOAK_BASE_URL` is unset; never decides trust (REQ-370) | a value that does not end in `/realms/<name>` is ignored | no | `config/runtime.exs` (REQ-370) |
| `OIDC_CLIENT_ID` | yes in practice | the backend uses a placeholder client id (prod block), the web tenant-config answer says `letflow-web`; set it for a real Keycloak | blank counts as set; a wrong id: sign-in fails | no | `config/runtime.exs`, `lib/letflow/routers/tenant_config.ex::GET /api/tenant-config/logo` |
| **`BPM_IDP_BASE_URL`** | yes when the mobile app is used; otherwise no | web tenant-config: `KEYCLOAK_BASE_URL`, then the base URL of `OIDC_KEYCLOAK_BASE_URL`. Mobile tenant-config: `KEYCLOAK_BASE_URL`, then `http://localhost:8081`, also in :prod | the browser or the phone is sent to the wrong Keycloak; blank counts as set | no | `lib/letflow/routers/tenant_config.ex::GET /api/tenant-config/logo`, `lib/letflow/routers/mobile_tenant_config.ex::GET /api/mobile/tenant-config` |
| **`KEYCLOAK_BASE_URL`** | no (second choice after `BPM_IDP_BASE_URL`) | see `BPM_IDP_BASE_URL` | as `BPM_IDP_BASE_URL` | no | `lib/letflow/routers/tenant_config.ex::GET /api/tenant-config/logo`, `lib/letflow/routers/mobile_tenant_config.ex::GET /api/mobile/tenant-config` |
| **`MOBILE_OIDC_CLIENT_ID`** | no | `letflow-mobile` | blank counts as set; a wrong id: the mobile sign-in fails | no | `lib/letflow/routers/mobile_tenant_config.ex::GET /api/mobile/tenant-config` |
| **`LETFLOW_ENVIRONMENT_KIND`** | no; set it for production | the mobile tenant-config answers `development`, also in :prod | any text is passed on unchecked | no | `lib/letflow/routers/mobile_tenant_config.ex::GET /api/mobile/tenant-config` |
| **`LETFLOW_DEFAULT_TENANT_SLUG`** | no | a visit that names no company gets the realm `bpm-default` | a slug of no active tenant with a realm: same as unset | no | `lib/letflow/routers/tenant_config.ex::GET /api/tenant-config/logo` |
| **`LETFLOW_ENV_LABEL`** | no | no label is sent: the web app shows its own test-environment banner for a test-type tenant | any text is shown (first 40 characters); blank turns the banner off | no | `lib/letflow/routers/tenant_config.ex::GET /api/tenant-config/logo` |
| `LETFLOW_PLATFORM_TENANT_ID` | no for boot; yes for any platform-scope operation | nothing written; a warning goes to standard error and platform-scope operations are denied for every caller | a malformed value (not a UUID) raises at boot | no | `config/runtime.exs`, `Letflow.PlatformTenant` |
| `LETFLOW_OIDC_ADMIN_BIND_UNVERIFIED_REALMS` | no | default value: empty list (off) | a name outside the realm alphabet raises | no | `config/runtime.exs` (ISS-1030) |

### Keys and secrets

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_SECRETS_MASTER_KEY` | yes (every environment) | raises at boot; no default exists | must be a secret of 64 lowercase hex characters, not all zeros or all ones, otherwise boot stops; another valid key than the one that encrypted the stored secrets: they cannot be decrypted | yes | `config/runtime.exs`, `docs/migration/decisions/0016-secrets-storage-backend.md` |
| `LETFLOW_LOGIN_DIRECTORY_PEPPER` | yes (every environment) | raises at boot (blank counts as unset) | must be a secret of 64 lowercase hex characters, distinct from the master key, otherwise boot stops | yes | `config/runtime.exs` (REQ-435) |
| `LETFLOW_LOGIN_DIRECTORY_PEPPER_ID` | yes (every environment) | raises at boot | not 1 to 32 characters of `a-z 0-9 _ -`: boot stops | no | `config/runtime.exs` (REQ-435) |
| `LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS` | no (rotation only) | no previous pepper; set together with its id or not at all, otherwise raises | malformed, or equal to the current pepper: boot stops | yes | `config/runtime.exs` (REQ-435) |
| `LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS_ID` | no (rotation only) | no previous pepper; set together with the pepper or not at all, otherwise raises | malformed, or equal to the current id: boot stops | no | `config/runtime.exs` (REQ-435) |

### Mail and e-mail-first sign-in

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_LOGIN_DISCOVERY_ENABLED` | no | default value: off in :prod (on in dev and test) | a value other than true or false raises | no | `config/runtime.exs`, `Letflow.Plugs.ClientIp` |
| `LETFLOW_LOGIN_DIRECTORY_LEGAL_CONFIRMATION` | only when the login discovery mount is enabled | nil; with the mount enabled outside dev and test a missing or too short marker raises | shorter than 8 characters counts as missing | no (never logged) | `config/runtime.exs`, `Letflow.LoginDiscovery.BootCheck` |
| `LETFLOW_LOGIN_DISCOVERY_MODE` | no | nothing written; the default of `config/config.exs` (redirect_single) stands | a value other than `uniform_plus_email` or `redirect_single` raises | no | `config/runtime.exs` (REQ-437) |
| `LETFLOW_MAIL_ADAPTER` | no (needed to enable email-first login in :prod) | nothing written; the no-op mail adapter stands, nothing is delivered | a value other than `noop` or `smtp` raises | no | `config/runtime.exs` (REQ-441) |
| `LETFLOW_SMTP_HOST` | only with the smtp adapter | nothing written; with the smtp adapter a missing value raises | not a host name, or an IP address while TLS is on: boot stops | no | `config/runtime.exs` (REQ-441) |
| `LETFLOW_SMTP_PORT` | only with the smtp adapter | nothing written; with the smtp adapter a missing value raises | not 1 to 65535: boot stops (smtp adapter) | no | `config/runtime.exs` (REQ-441) |
| `LETFLOW_SMTP_TLS` | no | default value `starttls` | other than `starttls`, `tls` or `none` raises; the value none is refused in :prod | no | `config/runtime.exs`, `Letflow.LoginDiscovery.Notifier.Smtp.Config` |
| `LETFLOW_SMTP_USERNAME` | only with the smtp adapter | counted as absent; with the smtp adapter a missing value raises; never written to app config | a wrong value: the relay refuses the delivery | yes | `config/runtime.exs`, `lib/letflow/login_discovery/notifier/smtp.ex` (REQ-441) |
| `LETFLOW_SMTP_PASSWORD` | only with the smtp adapter | counted as absent; with the smtp adapter a missing value raises; never written to app config | a wrong value: the relay refuses the delivery | yes | `config/runtime.exs`, `lib/letflow/login_discovery/notifier/smtp.ex` (REQ-441) |
| `LETFLOW_MAIL_FROM` | only with the smtp adapter | nothing written; with `LETFLOW_MAIL_ADAPTER` set to smtp a missing value raises | not a mail address: boot stops (smtp adapter) | no | `config/runtime.exs` (REQ-441) |
| `LETFLOW_MAIL_TIMEOUT_MS` | no | default value 15000 | not 2000 to 30000: boot stops (smtp adapter) | no | `config/runtime.exs`, `Letflow.LoginDiscovery.Notifier.Smtp.Config` |
| `LETFLOW_PUBLIC_BASE_URL` | only with the smtp adapter or the provisioner; mail fallback only for companies without a host | nothing written; with the smtp adapter a missing value raises; without it a provisioner create answers 500 | in :prod anything but a plain https URL (at most 200 bytes, no query, no user part) stops the boot, also without the smtp adapter | no | `config/runtime.exs`, `config/runtime.exs` (REQ-441) |

### Voice

All nine are optional; blank counts as unset. A voice step is on only when its provider, model, base URL and API key
are all set, so typed and scanned entry work with none of them.

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_VOICE_STT_PROVIDER` | no | nil: that voice step is off | other than `openai_transcriptions` or `elevenlabs`: that voice step is off | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_STT_MODEL` | no | nil: that voice step is off | a wrong name: the provider call fails | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_STT_BASE_URL` | no | nil: that voice step is off | a wrong URL: the provider call fails | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_STT_API_KEY` | no | nil: that voice step is off; the value is never logged | a wrong key: the provider call fails | yes | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_LLM_PROVIDER` | no | nil: that voice step is off | other than `openai_chat`: that voice step is off | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_LLM_MODEL` | no | nil: that voice step is off | a wrong name: the provider call fails | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_LLM_BASE_URL` | no | nil: that voice step is off | a wrong URL: the provider call fails | no | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_LLM_API_KEY` | no | nil: that voice step is off; the value is never logged | a wrong key: the provider call fails | yes | `config/runtime.exs` (REQ-740) |
| `LETFLOW_VOICE_LLM_JSON_MODE` | no | nil: the mode `prompt` | other than `schema`, `object` or `prompt`: the language-model step is off | no | `config/runtime.exs` (REQ-740) |

### Provisioner and sign-up

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_PROVISIONER_CREDENTIAL_SHA256` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | nothing written; the `/admin/v1` provisioner routes answer 404 | not 64 lowercase hex characters: boot stops | hash | `config/runtime.exs`, `docs/runbooks/tenant-provisioner-credential.md` |
| `LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | nothing written (no read-only credential) | not 64 lowercase hex characters, or equal to the write hash: boot stops | hash | `config/runtime.exs`, `docs/runbooks/tenant-provisioner-credential.md` |
| `LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES` | no; stays unset in production until the owner approves production provisioning (D-019 item 9); this suffix list alone opens no provisioner route and is set to `ai-letflow.com` at the production go for the company host (D-158: `PUT /api/v1/tenants/:slug/hostname`, login mail) | nothing written; every hostname is refused; the list grants no CORS allowance (T-2621: the CORS decision is per host) | not a comma list of DNS suffixes: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config`, `docs/runbooks/tenant-provisioner-credential.md` |
| `LETFLOW_PROVISIONER_DEMO_LIFETIME_DAYS` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 14 (a starting value, not a rule) | not 1 to 3650: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_RETENTION_DAYS` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 30 | not 0 to 3650: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_DEMO_CAP` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 30 | not 0 to 100000: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_DEMO_ALARM` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 25 | not 0 to 100000: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 60 | not 1 to 10080: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_RESTORE_ASIDE_KEEP_DAYS` | no; the default is the production value (QA sets 7) | default value 14 | not 1 to 3650: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_DEFAULT_MODULES` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value: org, locations, catalog_items, stock | not `none` or at most 20 module ids: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_CREATE_VIA_PROCESS` | no; stays unset in production until the owner approves production provisioning (D-019 item 9). Switching it on outside QA/runner tenants is the owner's step after T-2610 is green twice, never a task's | default false: the old synchronous create path; with it on and the platform step runner off the old path is used | other than `true` or `false`: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_PROVISIONER_CREATE_WAIT_SECONDS` | no; stays unset in production until the owner approves production provisioning (D-019 item 9) | default value 30: seconds a process create holds the request before it answers 202 | not 0 to 55: boot stops | no | `config/runtime.exs`, `Letflow.TenantProvisioner.Config` |
| `LETFLOW_SIGNUP_ENABLED` | no | default value: off | only true or false is accepted; enabled outside dev and test it also needs trusted proxies and an https base URL, otherwise boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_BASE_URL` | only when sign-up is enabled | nil | with sign-up enabled outside dev and test a missing value or one that is not an https URL raises | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_CAPTCHA` | no | nothing written | only off is accepted, anything else raises | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_PROVISIONER_URL` | no | nil; set together with the token and the hostname domain or not at all, otherwise raises | not `http://` on a loopback or private address with a port: boot stops | no | `config/runtime.exs` (decision 0085) |
| `LETFLOW_SIGNUP_PROVISIONER_TOKEN` | no | nothing written; set together with the URL and the hostname domain or not at all, otherwise raises | a wrong token: the provisioner refuses the call | yes | `config/runtime.exs`, `lib/letflow/signup/realm_provisioner.ex`, `lib/letflow/signup/provisioning.ex` (decision 0085) |
| `LETFLOW_SIGNUP_HOSTNAME_DOMAIN` | no | nil; set together with the provisioner URL and token or not at all, otherwise raises | not a lower-case DNS domain: boot stops | no | `config/runtime.exs` (decision 0085) |
| `LETFLOW_SIGNUP_PENDING_CAP` | no | default value 50 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_IP_HOURLY_CAP` | no | default value 5 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_RESEND_INTERVAL_SECONDS` | no | default value 60 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_TOKEN_TTL_HOURS` | no | default value 24 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_ABANDON_DAYS` | no | default value 7 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_DOMAIN_HOURLY_CAP` | no | default value 20 | not a positive integer: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_DOMAIN_CAP_EXEMPT` | no | default value: a built-in list of public mail domains | not a comma list of lower-case DNS names: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_DISPOSABLE_DOMAINS` | no | default value: empty list | not a comma list of lower-case DNS names: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_SIGNUP_ALLOW_DOMAINS` | no | default value: empty list | not a comma list of lower-case DNS names: boot stops | no | `config/runtime.exs` (decision 0084) |
| `LETFLOW_REALM_USERS_ENABLED` | no | default value: off | only true or unset (or blank) is accepted, anything else, `false` included, raises | no | `config/runtime.exs` (REQ-807) |
| `LETFLOW_REALM_USERS_PROVISIONER_URL` | only when realm users are enabled | nothing written; set together with the flag and the token or not at all, otherwise raises | not `http://` on a loopback or private address with a port: boot stops | no | `config/runtime.exs` (REQ-807) |
| `LETFLOW_REALM_USERS_PROVISIONER_TOKEN` | only when realm users are enabled | nothing written; set together with the flag and the URL or not at all, otherwise raises | a wrong token: the provisioner refuses the call | yes | `config/runtime.exs`, `lib/letflow/signup/realm_users.ex` (REQ-807) |

### Platform seeds and the platform step runner

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_START_PLATFORM_STEP_RUNNER` | no | default false; exactly `true` turns the platform step runner on (T-2703). With it off, an instance that reaches a platform step STARTS and NEVER RUNS: it waits at the node with no error and no DLQ entry (T-2707) | any other word leaves it off, with no message | no | `config/runtime.exs` |
| `LETFLOW_SEED_PLATFORM_DEFINITIONS` | no; **production must never set it** | default false; exactly `true` runs the platform definition seed at EVERY boot (T-2739): it writes platform.register_tenant, platform.tenant_lifecycle and platform.set_script_policy where the seed's version is missing, and switches it on. QA does not set it either: the CD deploy runs a forced seed (see "How the platform definitions are seeded" below) | any other word leaves it off, with no message | no | `config/runtime.exs` |
| `LETFLOW_SEED_REGISTER_TENANT_V4` | no; off until the PM's word | default false; exactly `true` makes the platform seed write v6 of platform.register_tenant (the newest version: the start form, the menu entry of the process and a description of every step) instead of v3 (T-3302, T-3448; a v4 the seed wrote earlier is deprecated by it). While it is off the seed writes v3, the menu carries no entry of the process and the process has no start form. Read at the app's BOOT from the container environment; v6 is written by a forced seed run AFTER that boot. Unsetting it never puts v3 back (see "How the platform definitions are seeded" below). The switch-on is the owner's word: nothing may reach QA with it on | any other word leaves it off, with no message | no | `config/runtime.exs`, `Letflow.PlatformProcesses.Seed` |

#### How the platform definitions are seeded

* **QA** is seeded by the CD deploy's FORCED seed (`deploy/redeploy-qa.sh`, step 9b): `BootSeed.run(force: true)`
  through the running app, then the read-only `BootSeed.check()`, which fails the deploy when
  platform.register_tenant has no active version. The QA deploy `.env` carries no `LETFLOW_SEED_*` variable. A plain
  recreate of the app (without the deploy script) seeds nothing.
* **Production must never set `LETFLOW_SEED_PLATFORM_DEFINITIONS`.** With it on, every boot runs the seed for every
  platform definition (platform.register_tenant, platform.tenant_lifecycle, platform.set_script_policy), so a restart
  could write and switch on a definition version without anyone deciding it.
* **How a production definition is seeded** is an owner step: at the go, one explicit forced seed through the running
  app, then the check, with the command, its output and the application's `platform definitions seed` log lines kept:
  `bin/letflow rpc 'IO.inspect(Letflow.PlatformProcesses.BootSeed.run(force: true))'`, then
  `bin/letflow rpc 'IO.inspect(Letflow.PlatformProcesses.BootSeed.check())'`. The printed result of the first command
  and the check cover platform.register_tenant only; read the outcome of the two other definitions in the log.
* **`LETFLOW_SEED_REGISTER_TENANT_V4`** is read at the app's BOOT from the container environment. Setting it writes
  nothing by itself: the seed that writes v6 is a forced seed run AFTER that boot.
* **Unsetting it never puts v3 back:** the seed never replaces a newer active version. The way back is the definition
  rollback, `POST /api/v1/definitions/platform.register_tenant/rollback` with the body `{"target_version": "3"}`,
  allowed for the platform administrator (it needs a v3 that was active before on that environment).

### Module upgrade

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LETFLOW_MODULE_UPGRADE_ON_BOOT` | no; production unset (false) | default value false (blank counts as unset) | other than true or false: boot stops | no | `config/runtime.exs` (REQ-772) |
| `LETFLOW_MODULE_UPGRADE_ONE_TX_MAX_RECORDS` | no | default value 1000 | not 1 to 100000, or blank: boot stops | no | `config/runtime.exs`, `Letflow.ModuleUpgrade.Settings` (REQ-773) |
| `LETFLOW_MODULE_ROLLOUT_HALT_AFTER` | no | default value 3 | not 1 to 1000, or blank: boot stops | no | `config/runtime.exs`, `Letflow.ModuleUpgrade.Settings` |

### Limits and HTTP

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `PORT` | no | default value 4000 (prod block) | not an integer, or blank: boot stops; another port than 4000 needs the container port mapping changed too | no | `config/runtime.exs` (ISS-0015) |
| `CORS_ALLOWED_ORIGINS` | no (the app's own origins; a company's own host needs no entry since T-2621 — a LISTED origin is allowed on EVERY host, so list the app's own origins only) | the exact list is empty; only a company origin on its OWN host is allowed (the CORS decision is per host) | an origin that does not match exactly is not allowed by the list | no | `config/runtime.exs` (REQ-118, T-2621) |
| `LETFLOW_TRUSTED_PROXIES` | yes when login discovery or sign-up is enabled | default value: empty list; with either enabled in :prod an empty list raises | an invalid CIDR entry raises; a `/0` entry only warns and makes the client address spoofable | no | `config/runtime.exs`, `Letflow.Plugs.ClientIp` (REQ-439) |
| `LETFLOW_AUTH_FAILURES_PER_MIN` | no | nothing written; the limiter keeps its built-in default of 10 failures per address and minute | a non-positive-integer value raises | no | `config/runtime.exs`, `Letflow.Plugs.AuthAttemptLimit` |
| `LETFLOW_ADMISSION_TENANT_FLOOR` | no; **production sets it to 4** | default value 2 (prod block; blank counts as unset): the requests an active tenant may always run at once while the global cap has room, lowered to cap / active tenants (at least 1). QA keeps the default 2 | not a positive integer: boot stops, naming the variable | no | `config/runtime.exs` (T-3472) |
| `RESERVED_HEADROOM` | no | default value 2 (prod block) | not an integer, or blank: boot stops | no | `config/runtime.exs` (ISS-0908) |
| `MAX_INFLIGHT_AGE_MS` | no | default value 120000 (prod block): an admission held longer than this is logged once with its route class and its age; it is never released. 0 switches the sweep off | not an integer, or blank: boot stops | no | `config/runtime.exs` (T-3034) |
| `STALE_SWEEP_INTERVAL_MS` | no | default value 1000 (prod block): how often the node looks for an over-age in-flight admission | not an integer, or blank: boot stops | no | `config/runtime.exs` (T-3034) |
| `LETFLOW_OUTBOUND_CAP_PER_HOUR` | no | 60 sends per hour per channel (same rule as the day value) | a non-positive-integer value raises at boot, naming the variable | no | `config/runtime.exs`, `Letflow.Identity.Tenant.outbound_cap_ceiling/0` (T-3259) |
| `LETFLOW_OUTBOUND_CAP_PER_DAY` | no | 500 sends per day per channel (the platform value; a tenant may only lower its own cap) | a non-positive-integer value raises at boot, naming the variable | no | `config/runtime.exs`, `Letflow.Identity.Tenant.outbound_cap_ceiling/0` (T-3259) |

### Operations, maintenance and modules

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| `LOG_LEVEL` | no | default value info outside test | an unrecognised or blank value raises | no | `config/runtime.exs` (REQ-193) |
| `LETFLOW_BUILD_SHA` | no (the image build sets it) | nil: `GET /health` reports `sha` as null | not 7 to 40 lowercase hex characters: same as unset | no | `config/runtime.exs`, `deploy/Dockerfile` |
| `LETFLOW_BACKUP_STATUS_DIR` | no | nil: the readiness answer says backup status is "not configured here" | a wrong directory: the answer cannot report the backups | no | `config/runtime.exs`, `docs/runbooks/backup-restore.md` |
| `LETFLOW_ERROR_CAPTURE_ENABLED` | no | off: no server error is captured or grouped | any word but `true` leaves it off | no | `config/runtime.exs`, `docs/runbooks/problem-report-handoff.md` |
| `LETFLOW_ERROR_GROWTH_ALERT_PER_HOUR` | no | 20 per hour per group | a non-positive-integer value is ignored | no | `config/runtime.exs`, `docs/runbooks/problem-report-handoff.md` |
| `LETFLOW_PROBLEM_REPORT_EXPORT_SHA256` | no; QA only for the problem-report handoff (T-1948) | nothing written; the `/maintenance/v1` export answers 404 | not 64 lowercase hex characters: boot stops | hash | `config/runtime.exs`, `Letflow.Plugs.ReportExportAuth`, `docs/runbooks/problem-report-handoff.md` |
| `LETFLOW_PDF_CONVERTER_ENABLED` | no; QA proof only (T-5384), not set in production | false: the converter client is off | other than `true` or `false`: boot stops | no | `config/runtime.exs`, `Letflow.Documents.PdfConverter`, decision 0096 |
| `LETFLOW_PDF_CONVERTER_URL` | no; QA proof only (T-5384), not set in production | `http://converter-relay:3000` | not an http(s) URL without user info, query or fragment: boot stops | no | `config/runtime.exs`, `Letflow.Documents.PdfConverter`, decision 0096 |
| `LETFLOW_PDF_CONVERTER_TIMEOUT_MS` | no; QA proof only (T-5384), not set in production | 70000 | not a positive integer: boot stops | no | `config/runtime.exs`, `Letflow.Documents.PdfConverter`, decision 0096 |
| `LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES` | no; QA proof only (T-5384), not set in production | 5242880 | not a positive integer: boot stops | no | `config/runtime.exs`, `Letflow.Documents.PdfConverter`, decision 0096 |
| `LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES` | no; QA proof only (T-5384), not set in production | 20971520 | not a positive integer: boot stops | no | `config/runtime.exs`, `Letflow.Documents.PdfConverter`, decision 0096 |
| `LETFLOW_OWNER_LIST_SHA256` | no; QA only for the owner list import (T-1963) | nothing written; the `/maintenance/v1` owner-list import answers 404 | not 64 lowercase hex characters, or equal to the export hash: boot stops | hash | `config/runtime.exs`, `Letflow.Routers.MaintenanceOwnerListV1`, `docs/runbooks/problem-report-handoff.md` |
| `LETFLOW_SHARED_STOCK_ACCESS_TENANTS` | no | default value: empty list, so no tenant may hold a shared stock access; a comma-separated list of tenant slugs, read at every call (QA only) | a name that is no tenant slug allows nobody | no | `config/runtime.exs`, `Letflow.SharedStockAccess` (REQ-858) |
| **`CERTIFICATE_VERIFY_BASE_URL`** | yes when the exam module issues certificates | `http://localhost:4000`, also in :prod: the printed verify link and QR code lead nowhere | any text goes into the certificate; blank counts as set | no | `lib/letflow/modules/exam/router.ex::POST /api/v1/modules/exam/grading-queue/:session_id/:question_id/grade` |
| `LETFLOW_RUNTIME_DEMO_RELEASE` | no; leave unset in production | default value 0.1.0 (no effect unless the build included the QA-only demo module) | other than 0.1.0, 0.2.0 or 0.3.0 (or blank) raises | no | `config/runtime.exs`, `Letflow.Modules.RuntimeDemo` |
| `LETFLOW_INCLUDE_RUNTIME_DEMO` | no; never `true` for a production image | a build-time setting, not read at run time: the QA-only demo module is not in the catalogue. `config/runtime.exs` only names it in a comment | any word but `true` leaves the module out | no | `config/config.exs`, `deploy/Dockerfile` (build argument) |

### Named in the code, no effect on a production release

| Setting | Required in :prod | When unset (default) | When wrong | Secret | Read at (source) |
|---|---|---|---|---|---|
| **`LETFLOW_PROVISIONER_SOURCE_DAILY_BUDGET`** | no | 0 (no limit) | NO EFFECT when set: the parser knows the name, but `config/runtime.exs` does not hand it to the parser, so the limit stays 0 | no | `lib/letflow/tenant_provisioner/config.ex` |
| **`LETFLOW_PROVISIONER_EMAIL_DOMAIN_DAILY_BUDGET`** | no | 0 (no limit) | NO EFFECT when set, for the same reason | no | `lib/letflow/tenant_provisioner/config.ex` |
| **`LETFLOW_PLATFORM_ACTIVATOR_USER_ID`** | no | read only by the Mix task `letflow.seed.platform_definitions`, which a release does not carry; the boot seed and the deploy seed do not read it and take the first platform administrator | no effect on a release | no | `lib/mix/tasks/letflow.seed.platform_definitions.ex` |

### Development, test and CI only

Never set these on a production host. Each is read by a dev or test config file, by `mix.exs`, by a Mix task or by a
script.

| Name | Read at | Use |
|---|---|---|
| **`LETFLOW_DB_PORT`** | `config/db_port.exs` | local PostgreSQL port (dev, test) |
| **`LETFLOW_KEYCLOAK_PORT`** | `config/keycloak_port.exs` | local Keycloak port (dev, test) |
| **`LETFLOW_DEV_DB_CONFIRMED`** | `lib/letflow/repo.ex` | confirms use of the shared dev database (only the dev config asks for it) |
| **`MIX_TEST_PARTITION`** | `config/dev.exs`, `config/test.exs`, `lib/letflow/repo.ex` | test database suffix |
| **`TEST_POOL_SIZE`** | `config/test.exs` | test pool size |
| **`TEST_PARALLEL_GROUP`** | `config/test.exs` | tags the connections of parallel test partitions |
| **`LETFLOW_SKIP_ECTO_SETUP`** | `mix.exs` | skips database set-up in `mix test` |
| **`TEST_TAIL_OUTPUT_TIMEOUT_S`** | `lib/mix/tasks/letflow.check.test.ex` | test runner timeout |
| **`GITHUB_STEP_SUMMARY`** | `lib/mix/tasks/letflow.permission_matrix.ex` | CI summary file |
| **`LETFLOW_XREF_OUT`** | `scripts/bp/xref_calls.exs` | output file of the dead-code cross-reference script |
| **`PROBE_OUT`** | `scripts/print_probe.exs` | output path of a print probe script |

`config/test.exs` also gives test values to `LETFLOW_SECRETS_MASTER_KEY` and the two login-directory pepper settings
when they are unset, and the CI risk-tier tool (`lib/letflow/risk_tier.ex`) copies the whole environment for its
`git` calls.

Not in these tables, because the backend code does not read them: the variables of the release start script itself
(for example `RELEASE_COOKIE`), `POSTGRES_PASSWORD` (read by the database container; `deploy/.env.example`) and the
`VITE_*` settings of the web app, which are fixed when the bundle is built (`web/src`; the QA deploy script passes
`VITE_OIDC_AUTHORITY` and `VITE_OIDC_CLIENT_ID`, and -- QA only -- `VITE_MODULES_UNINSTALL_ENABLED`, the build flag
that shows the module lifecycle screen; every other build, the CI one included, leaves it off).

### How to re-check this list

`test/letflow/production_readiness_runbook_test.exs` compares the `code` rows with `config/runtime.exs`. For everything
else, run these from the repository root and compare the names with the tables:

1. `git grep -nE 'System\.(get_env|fetch_env!?)|:os\.getenv' -- config lib mix.exs rel scripts ':!lib/letflow/design'`
2. Reads whose name is held in a helper, a list or a module attribute (the line above shows only the variable):
   `git grep -nE '"(LETFLOW|OIDC)_[A-Z0-9_]+"|@[a-z_]*env[a-z_]* "' -- config lib ':!lib/letflow/design'`
3. A parser that takes a map of variables reads a name only when `config/runtime.exs` puts it into that map: compare
   the lists `mail_env` and `provisioner_env` there with the names in the two parser modules.

### QA deploy wiring

| Wiring | What | Why | Owner | Rollback |
|---|---|---|---|---|
| Network join (T-2780) | `deploy/docker-compose.qa.yml`: service `app` is on `default` and `provisioner_callers`, the external network `tenant-provisioner-qa_callers` | `platform.register_tenant` must reach the tenant-provisioner (`http://10.203.118.2:8080`); inside the app container 127.0.0.1 is the container itself. No port is published, no host network; sign-up stays off | the external network belongs to infra (tenant-provisioner-qa); the compose lines belong to the product | remove the `networks:` lines of `app` and the top-level `provisioner_callers` block, then redeploy (`deploy/redeploy-qa.sh`) |

### Dead-newest stock definition: repair (T-3125)

A module-owned process definition (for example `stock_receipt`) can be left with no ACTIVE row and a newest row that is
not a DRAFT ("dead-newest"); the stock routes then answer 409 `definition_not_active`. The path, by the tenant admin:

1. Definition-health report of the tenant: `python3 -B scripts/uat/runner.py definition-report --tenant <slug> --admin <admin user>`
   (read-only; one verdict per name; `dead-newest` is the case).
2. If a name is `dead-newest`: `POST /api/v1/tenant/modules/stock/ensure-seeds` as the tenant admin of THAT tenant
   (permission `ModulesManage`; optional body `{"rationale": "..."}`). The answer lists the repaired process in
   `process_drafts` / `process_activated`.
3. Run the report again: the name must be `ok`. If it is dead-newest again later, something archives it again: that
   is a product defect, not a repair case.

Production: `LETFLOW_MODULE_UPGRADE_ON_BOOT` stays unset (false). The module upgrade is an explicit, logged deploy step,
not a boot side effect; step 2 is the repair path when it did not run or did not reach the tenant. On the QA tenants
named in `REPAIR_TENANTS` of `scripts/uat/runner.py` the UAT runner does step 2 itself, once, only when the report
after a deploy still shows dead-newest, and prints `fixture repair: ensure-seeds applied: ...`.

## Open owner questions

No number is given here; each is the owner's to answer.

1. What is the largest acceptable data loss for a customer company?
2. What is the longest acceptable restore time?
3. How long are backups kept, including the data of a purged tenant that still sits in a backup?
4. The production Keycloak (D-019 item 3): where it runs, who runs it, and who holds its admin access.
5. Production provisioning (D-019 item 9): whether and when a production provisioner is approved; until then realms are made by hand.
6. Does the first administrator of a production tenant get Keycloak manage-users rights? D-019 item 7 leaves it to be decided later.

Infra items behind these answers, listed for the PM and done by nobody here: the production host (VPS), DNS, the
off-site copy of the backups and its restore drill (`docs/runbooks/backup-restore.md`), custody of
`LETFLOW_SECRETS_MASTER_KEY`, and delivery of alerts from the backup status files.
