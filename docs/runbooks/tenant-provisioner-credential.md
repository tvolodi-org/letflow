# Tenant provisioner credential (QA only)

REQ-572 / GH #3252, decision 0072 D6. **QA only. Production is not approved** (portfolio decision D-019).
Code: `Letflow.Plugs.ProvisionerAuth`, `Letflow.Routers.AdminV1`, `Letflow.TenantProvisioner`.

The provisioner credential is not a role and not a user. It is a bearer secret whose SHA-256 is configured on the
server; it opens exactly five routes under `/admin/v1` and nothing else.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `LETFLOW_PROVISIONER_CREDENTIAL_SHA256` | unset: `/admin/v1` answers 404 | SHA-256 of the write credential (64 lowercase hex) |
| `LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256` | unset: no read class | SHA-256 of the read-only credential; it may call `GET /admin/v1/tenants/:id` only (the realm reaper) |
| `LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES` | empty: every hostname refused | comma-separated suffixes; a tenant hostname is one non-reserved label plus the longest matching suffix; also governs mail links (not CORS: see T-2621) |
| `LETFLOW_PROVISIONER_DEMO_LIFETIME_DAYS` | 14 | default `expires_at` of a created tenant |
| `LETFLOW_PROVISIONER_RETENTION_DAYS` | 30 | days a deactivated tenant's data is kept before it is purged (0..3650; REQ-580) |
| `LETFLOW_PROVISIONER_SOURCE_DAILY_BUDGET` | 0 (off) | most NEW demo tenants one create-body `source_key` may make in a rolling 24 h; deleted tenants still count (0..100000; T-1621) |
| `LETFLOW_PROVISIONER_EMAIL_DOMAIN_DAILY_BUDGET` | 0 (off) | the same per owner e-mail domain (0..100000; T-1621) |
| `LETFLOW_PROVISIONER_DEMO_CAP` | 30 | most demo tenants (tier demo, lifecycle not deleted) at once; a create beyond it answers 409 `conflict` with `limit: demo_cap_reached` (0..100000; GH 3292) |
| `LETFLOW_PROVISIONER_DEMO_ALARM` | 25 | when a create leaves the demo count at or above it, one warning log line names the count and the cap (0..100000) |
| `LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES` | 60 | minutes between scheduled sweeps (1..10080) |
| `LETFLOW_PROVISIONER_DEFAULT_MODULES` | org, locations, catalog_items, stock | comma-separated module ids installed (with their dependencies) when a tenant is created; `none` installs nothing (at most 20 ids). The operator route reads the same list (T-4525): a tenant registered from the Register Tenant menu gets the default modules too, and a failed install of ITS row is retried by the next run of the `tenant.install_default_modules` step. If a tenant's install failed, repeat the create call with the same `tenant_id`; find such tenants with `SELECT tenant_id, default_modules_state, default_modules_failure FROM tenant_lifecycles WHERE default_modules_state = 'failed'` |
| `LETFLOW_PUBLIC_BASE_URL` | unset: create answers 500 | the `server_url` of the create answer (the same variable the mail adapter reads) |

Boot stops, naming the variable and never its value, when a hash is not exactly 64 lowercase hex or when the write and read
hashes are equal.

## Generate and configure

1. Generate a secret of at least 256 bits: `openssl rand -hex 32`. A shorter secret is not accepted by this runbook.
2. Compute its hash: `printf '%s' "$SECRET" | openssl dgst -sha256 | awk '{print $NF}'` (lowercase hex).
3. Put only the hash in the deployment environment. Give the secret to the portfolio front door (or, for the read-only
   one, to the realm reaper) through its own secret store. Never commit either value.
4. Restart. Without a configured hash the mount answers 404, byte for byte like an unknown path.

Rotation: replace one hash and restart; the old secret stops working at once. The write and read secrets are separate; rotate
them separately.

## What the credential can and cannot do

- Can: create (idempotent by the caller's `tenant_id`), get, suspend, resume, expire, delete (`DELETE /admin/v1/tenants/:id`: 202 while the
  tenant is deactivated and waiting for its retention, 200 `status: "deleted"` once purged, 409 for a production tenant; QA only). Each answers `{ error, message }` on failure with the
  codes `invalid_request`, `unauthorized`, `rate_limited`, `not_found`, `conflict`, `internal_error`.
- Cannot: call any `/api/v1` route, read tenant data, act as an administrator, create or list credentials, users or tenants, purge before the retention has run out
  (the purge refuses it, 409 `not_eligible`). A read-only credential gets 403 on every route but GET.
- Rate limit: 60 accepted requests per credential class per minute; over it, 429 with `Retry-After`. Bad credentials do not consume the budget.

## Retry after a failed create

Every create step is repeatable. After a 500, repeat the same request with the same `tenant_id`; it completes the missing steps and answers 200.
A create for a suspended or expired tenant answers 409: resume it, then repeat.

## The reaper's rule

A realm may be deleted only when `GET /admin/v1/tenants/:id` shows `status: "deleted"` **and** a non-null `purged_at`. A purged tenant still answers
that route (200, never 404); `purged_at` is the purge marker and holds no personal data. A purge runs when the tenant is deactivated, its deletion was requested
(`DELETE`) and the retention has run out (`DELETE` on a deactivated tenant, or `POST /api/v1/tenants/:slug/purge` by a PLATFORM_ADMIN of the platform tenant); the
scheduled sweep (below). A purge does not erase backups or replicas, and a purged tenant is never reactivated.

The lifecycle runtime release (admission eviction and the realm key provider stop) is node-local; the QA deployment is one node.

## Scheduled sweep

`Letflow.TenantProvisioner.Sweep` is one timer process (`Letflow.Supervisor.Pollers`, key `:start_provisioner_sweep`, off in the test env) that runs
every `LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES` minutes (default 60); the first run is one interval after boot. Each run:

1. expires a demo tenant whose `expires_at` has passed (the same function as `POST /admin/v1/tenants/:id/expire`);
2. purges a `suspended` or `expired` tenant, not production, whose retention has run out (`expires_at` for an expired tenant, `deletion_requested_at` for a
   suspended one, plus `LETFLOW_PROVISIONER_RETENTION_DAYS`), through `Letflow.TenantPurge.purge/3` with trigger `sweep` (the audit entry says so);
3. closes stale sign-up requests and restarts stuck ones through `Letflow.Signup.Sweep.run/1` (when sign-up is enabled);
4. expires 30-day problem-report screenshots in the platform schema through `Letflow.ProblemReports.expire_screenshots/1`, including the legacy
   `problem_report_images` rows from T-2015. Non-zero counts are logged as `screenshot expiry: expired=N legacy=M`. A missing platform pin is silent;
   a fault is logged as `screenshot expiry failed (reason=...)` without screenshot or report content and does not change the tenant counters.

It never touches an active tenant (other than step 1), a suspended tenant with neither `deletion_requested_at` nor `expires_at`, a production tenant, or a
purged one. One tenant's failure is logged as `provisioner sweep failed for tenant (tenant_id=..., step=..., reason=...)` (no tenant data) and the run goes on.
Find a stuck tenant by that line.

The sweep is on by default outside the test env, and it purges data: any deployment that has provisioner-created demo tenants sweeps them without further
action. There is no environment variable to turn it off; set `config :letflow, start_provisioner_sweep: false` in the deployment's config to stop it.

The cap answers a create beyond `LETFLOW_PROVISIONER_DEMO_CAP` with 409 `{error: "conflict", limit, message}` (REQ-572 criterion 19, amended by T-1621). `limit` is `demo_cap_reached`, `source_budget_reached` or
`email_domain_budget_reached` (checked in that order: source, domain, cap) and `message` is a sentence in the request `language` (en, ru, kk); the
exists-conflict has no `limit`. The body reveals no tenant data or count. The optional create-body field `source_key` (1..128 printable ASCII) is an
opaque visitor-source id the front door chooses (for example its own hash of the IP, /64 for IPv6); Letflow keeps only its SHA-256, and without it no
per-source check runs. The alarm variable is named `LETFLOW_PROVISIONER_DEMO_ALARM`, as in decision 0072.

The demo cap: a create of a new tenant is refused with 409 `conflict` while the demo count (tier `demo`, lifecycle not `deleted`) is at
`LETFLOW_PROVISIONER_DEMO_CAP`. The alarm is the warning `provisioner: demo tenant count reached the alarm threshold (count=N, cap=M)`; raise the cap or
let the sweep purge expired demos when you see it.

## Company-host migration (D-158)

QA keeps old names while enabling both new suffixes:
`LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES=qa.ai-letflow.com,ai-letflow.com,letflow.qa.bizdala.com,qa.bizdala.com`.
Keep every suffix that an existing stored company host uses in this list: login-discovery
mail refuses a message whose stored host is outside the list, so dropping an old suffix
stops those mails for every member of that tenant.
The setting is a list, without leading dots. Invalid members fail boot; unset or malformed
runtime values enable no company hosts. This same policy governs provisioning and
login-directory mail. It grants NO CORS allowance: since T-2621 the CORS decision is taken
PER HOST, so a company origin is allowed on that company's own host and on no other host
(the platform host included), whatever this list says. The app's own origins — the platform
host and the PWA host the SPA is served from — are listed in `CORS_ALLOWED_ORIGINS`; a
listed origin is allowed on every host, so list the app's origins only. Responses echo one
origin, never a wildcard. No DNS, certificates or public access are changed by this setting.

Login-directory mail uses each company's registered host with HTTPS; only companies without
a host fall back to `LETFLOW_PUBLIC_BASE_URL`. A present invalid host refuses the message.
The provisioner response's deployment-level `server_url` continues to use that variable.
Existing onboarding hosts are read as stored, not backfilled or renamed. Imported realms
need infra to register both exact callbacks documented in `onboarding-new-tenant-realm.md`.
