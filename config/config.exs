import Config

config :letflow, ecto_repos: [Letflow.Repo]

# REQ-352 (design lib/letflow/design/req352-unauthenticated-read-platform.md §8):
# the unauthenticated-read kind registry -- a map of
# %{kind_string => projection_module}, read at request time via
# Application.fetch_env!/2 by Letflow.PublicRead.fetch_kind/1. config/test.exs
# adds the one test-only fixture kind on top of this.
#
# REQ-357 (design lib/letflow/design/req357-certificate-public-projection.md
# §4) registers this stage's first real kind, "certificate" --
# Letflow.Exam.CertificatePublicProjection. Do not add a further vertical
# kind here without its own design/registration entry.
config :letflow, :public_read_kinds, %{
  "certificate" => Letflow.Modules.Exam.CertificatePublicProjection
}

# REQ-154: default instruction budget for tenant-supplied Lua scripts.
# The 2-arity execute_with_manifest/2 reads this value; the 3-arity overload
# accepts :max_instructions per call and does not use this config.
# REQ-860 (decision 0091): the rule `Letflow.Ledger.Authority` applies to the credential kind
# `:shared_access` (the old Qoimeks app's shared access), found by configuration because the ledger
# names no module file. Without it that credential is refused.
config :letflow, :shared_access_authority, {Letflow.SharedStockAccess, :may_post?}

config :letflow, lua_max_instructions: 100_000

# REQ-155: default host-enforced wall-clock timeout (milliseconds) for tenant-supplied
# Lua scripts (LUA-10 layer 2). No existing timeout constant in lib/letflow/ to cite as
# precedent for this specific value (design doc §11 OQ-1); chosen consistent with
# expected Letflow flow-step script latencies -- comfortably above normal script
# execution time, short enough that a hung/looping script cannot stall a workflow
# instance indefinitely. The 2-arity execute_with_manifest/2 reads this value; the
# 3-arity overload requires :timeout_ms per call and does not use this config.
config :letflow, lua_wallclock_timeout_ms: 5_000

# REQ-156: default per-process heap word limit (LUA-09 restated) for tenant-supplied
# Lua scripts. `nil` = unconstrained -- production default, since no operational data
# yet justifies a specific tuned value (design doc req156-lua-memory-limit-impl.md §10
# OQ-1, mirroring REQ-154 §11 OQ-2 / REQ-155 §11 OQ-1's identical open questions about
# their own defaults). The 2-arity execute_with_manifest/2 reads this value; the
# 3-arity overload requires :max_heap_words per call (tests always drive an explicit
# small value there, per AC-1/AC-2) and does not use this config.
config :letflow, lua_max_heap_words: nil

# REQ-152: production/dev default time source for Letflow.Engine.Lua.Platform.now/0 —
# set explicitly here (rather than relying solely on Application.get_env/3's inline
# default) so the configured implementation is legible by reading config, not only by
# reading platform.ex's source. Tests override this per-test via Application.put_env/3
# to inject an exact, pre-set timestamp.
config :letflow, :lua_platform_time_source, Letflow.Engine.Lua.Platform.SystemClock

# REQ-193: Letflow.Obs.Logger is configured as the OTP default-handler formatter
# in config/dev.exs and config/prod.exs. Neither that nor backends: [] is set here
# so ExUnit.CaptureLog keeps working in the test environment (capture_log relies on
# the standard Elixir console formatter to produce [level]-prefixed output).

# REQ-400 (docs/migration/decisions/0039-platform-module-solution-layering.md
# D4; design lib/letflow/design/req400-module-behaviour-catalog.md §5):
# the compiled list of registered platform modules, read once via
# Application.compile_env/3 by Letflow.Modules.Catalog. The first real
# module shipped in P2 is Letflow.Modules.Exam; GH #2661 (REQ-473) adds the foundation
# module Letflow.Modules.Org; GH #2663 (REQ-474) adds Letflow.Modules.CatalogItems;
# GH #3162 (REQ-544) adds Letflow.Modules.Procurement;
# GH #3501 (REQ-625) adds Letflow.Modules.Locations;
# GH #3588 (REQ-648) adds Letflow.Modules.Codes; GH #3707 (REQ-687) adds Letflow.Modules.Stock;
# GH #3894 (REQ-748) adds Letflow.Modules.Assets;
# T-1841 (MES M1) adds Letflow.Modules.MesCore;
# REQ-893 (CMMS slice 1) adds Letflow.Modules.Maintenance (behind :maintenance_enabled, below);
# config/test.exs appends the test-only fixture modules on top.
config :letflow, :modules, [
  Letflow.Modules.Exam,
  Letflow.Modules.Org,
  Letflow.Modules.CatalogItems,
  Letflow.Modules.Procurement,
  Letflow.Modules.Locations,
  Letflow.Modules.Codes,
  Letflow.Modules.Stock,
  Letflow.Modules.Assets,
  Letflow.Modules.MesCore,
  Letflow.Modules.Maintenance,
  Letflow.Modules.Hr
]

# T-1641 (UAT decision B5#10): the QA-only demo module `runtime_demo`. A SEPARATE key from :modules, filled only
# when the build runs with LETFLOW_INCLUDE_RUNTIME_DEMO=true (a Docker build argument that only
# deploy/redeploy-qa.sh passes). Unset, as in CI, dev and production, it is [] and the catalogue is :modules alone.
# T-2588 (pilot gap G2; decision record docs/migration/decisions/0094-platform-call-authority.md
# decision (a)): the compiled list of platform function entries, read once via
# Application.compile_env/3 by Letflow.PlatformFunctions.Catalog. An entry exists only if it is
# compiled into the build: there is no write route and no run-time registration, so who may add
# an entry is whoever may merge code (review, tests, CI). The core declares the platform family.
# T-2589 (pilot gap G1a) adds the registration family: the harmless `platform.validate_registration`
# entry that proves the path of a platform step end to end.
# T-3021 (BP-PLATFORM-14 PROMOTE-1) adds the definition family: the promotion of a tested
# process definition into another tenant (`definition.promote_check`, `definition.promote`).
# T-3022 (BP-PLATFORM-12 G1) adds the problem report family: the platform owner reads the
# report of the owner inbox and checks that it is closed (`problem_report.read`,
# `problem_report.require_closed`).
# T-3048 (D-204 P4) adds the CORE approval family: the two calls of the four-eyes gateway
# (`approval.four_eyes_required`, `approval.record_self_approval`), called by `module_call`.
config :letflow, :platform_functions, [
  Letflow.PlatformFunctions.TenantFamily,
  Letflow.PlatformFunctions.RegistrationFamily,
  Letflow.PlatformFunctions.DefinitionFamily,
  Letflow.PlatformFunctions.ProblemReportFamily,
  Letflow.PlatformFunctions.ApprovalFamily
]

config :letflow,
       :demo_modules,
       if(System.get_env("LETFLOW_INCLUDE_RUNTIME_DEMO") == "true",
         do: [Letflow.Modules.RuntimeDemo],
         else: []
       )

# GH #2682 / REQ-511 (design lib/letflow/design/req511-exam-content-snapshot.md section 10 and
# 18.3): gate for the exam managed-type stamp. While this is not `true`, a real
# `Letflow.Entities.ManagedTypes.Stamp` run is refused (dry runs are not). Set ONLY here and in
# config/test.exs (`true`); never from the environment or runtime.exs. PR (b) is the single flip to
# `true`: the code that scores and issues certificates from the per-session snapshot, with the
# in-flight (late snapshot) policy, has shipped. Opening the flag does not by itself allow a stamp:
# the Stamp still requires, per tenant, the rolled-out `session.exam_snapshot` definition and the
# answer-key restriction rows (`snapshot_prerequisite_missing` otherwise).
config :letflow, :exam_snapshot_complete, true

# REQ-439 (design lib/letflow/design/req439-trusted-proxy-client-ip.md s4): keys
# exist in every environment before config/runtime.exs overrides them from
# LETFLOW_TRUSTED_PROXIES / LETFLOW_LOGIN_DISCOVERY_ENABLED. The mount switch
# defaults to off in prod and on in dev/test; the trust list defaults to empty
# (no forwarded header is ever honoured).
config :letflow, Letflow.Plugs.ClientIp, trusted_proxies: []
config :letflow, Letflow.Routers.LoginDiscovery, enabled: config_env() != :prod

# REQ-437 (design lib/letflow/design/req434-email-first-login-directory.md s7, s13,
# D21): login-discovery disclosure mode and body bound live under a key DISTINCT from
# the mount switch above (REQ-439's runtime-config test asserts the whole
# Letflow.Routers.LoginDiscovery env is exactly [enabled: boolean]). The optional env
# LETFLOW_LOGIN_DISCOVERY_MODE overrides `mode` in config/runtime.exs. The notifier
# adapter key is the one REQ-441 (mail adapter) and REQ-444 (enablement gate) read.
config :letflow, Letflow.LoginDiscovery, mode: :redirect_single, max_body_bytes: 2048

# ISS-0993 / ISS-0994 (design lib/letflow/design/iss0993-platform-scope-separation.md
# section 3): the single configuration-pinned platform tenant id. nil in every
# environment (test included) = nobody holds platform scope (fail closed).
# config/runtime.exs fills it from the optional LETFLOW_PLATFORM_TENANT_ID.
config :letflow, Letflow.PlatformTenant, tenant_id: nil

config :letflow, Letflow.LoginDiscovery.Notifier,
  adapter: Letflow.LoginDiscovery.Notifier.Noop,
  timeout_ms: 5_000,
  max_concurrent: 100

# REQ-441: LETFLOW_MAIL_ADAPTER=smtp (config/runtime.exs) switches `adapter:` to
# Letflow.LoginDiscovery.Notifier.Smtp, sets `timeout_ms:` from LETFLOW_MAIL_TIMEOUT_MS
# (default 15000) and writes the non-secret settings under
# `config :letflow, Letflow.LoginDiscovery.Notifier.Smtp`. Defaults here are unchanged.

# GH 2552 (decision 0051 M2, advisor condition 2): a token carrying PLATFORM_ADMIN minted
# over HTTP (Letflow.Identity.mint_token/4) must expire within this many days. Read at
# call time; the code default is also 90.
config :letflow, :platform_admin_token_max_ttl_days, 90

# GH 2534 PR 7c-1 (design lib/letflow/design/gh2534-7c-script-handler.md 5.1): the script
# SERVICE_TASK dispatcher, read fresh per tick. max_dispatches_per_cycle is the PER-TENANT cap
# per tick; tick_budget_ms bounds a tick (checked between rows, round-robin across tenants).
config :letflow, :script_task_dispatcher,
  poll_interval_ms: 1_000,
  tick_budget_ms: 10_000,
  max_dispatches_per_cycle: 16,
  sweep_limit: 64,
  sweep_failure_limit: 5,
  lease_margin_ms: 23_000,
  busy_retry_limit: 10,
  busy_backoff_base_ms: 500,
  busy_backoff_cap_ms: 30_000

# GH 2587 PR A3 (0054 D2, open point 8; subsumes GH 2534 PR 7c-2's :script_read_port): the one
# implementation of the engine-defined Letflow.Engine.EntityPort behaviour. It is resolved
# through Letflow.Engine.EntityPort.impl/0, so no engine file names an entity module
# (mix letflow.check_boundaries Rule 6).
config :letflow, :entity_port, Letflow.Entities.EntityPortImpl

# REQ-561 / GH #3194: tenant-defined scheduled jobs. Default off: a job starts work unattended with
# a user's authority, so a platform operator opts in (see Letflow.ScheduledJobs). Read fresh on
# every Poller tick and every request to the management routes (/scheduled-jobs answers 404 while off).
config :letflow, :scheduled_jobs, enabled: false

# REQ-569 / GH #3246 (decision 0067 D9, slice F-1): the `form_validation` script hook kind and the
# HUMAN_TASK validation_script_* attributes. Default off: F-1 alone would let a tenant publish and
# bind a script that no slice runs yet. Read by Letflow.Scripts.form_validation_enabled?/0. Turning it
# off after activation makes the pin lookup of a bound version unresolvable (the flag is the kill switch).
config :letflow, :form_validation_hook_enabled, false

# REQ-578 / GH #3267 (decision 0066 D8, slice 1): the module uninstall and reactivate routes. Default
# off until slice 2 adds the open-work guard; off, both routes answer as an unknown route. Read only
# by Letflow.Modules.Installs.uninstall_enabled?/0. No environment overrides it.
config :letflow, :modules_uninstall_enabled, false

# REQ-893: release flag of module `maintenance` (CMMS). Off here and everywhere but config/test.exs.
config :letflow, :maintenance_enabled, false

# REQ-922 (M-7 C): the daily sweep of the maintenance period plans. Off by default; a deployment turns it on.
config :letflow, :maintenance_plan_sweep, enabled: false

# REQ-922: the maintenance module's flag and plan modules the sweep calls, named here because the
# scheduler may not reference a module subdirectory (boundary rule 5).
config :letflow, :maintenance_plan_ports,
  flag: Letflow.Modules.Maintenance.Flag,
  plans: Letflow.Modules.Maintenance.Plans

# REQ-570 / GH #3248 (decision 0067 D9, slice T-1): record triggers (after-commit scripts bound to a
# record type and event). Default off: the routes of part 2 and every later slice sit behind it. Read
# only by Letflow.RecordTriggers.enabled?/0.
config :letflow, :record_triggers_enabled, false

# REQ-606 / GH #3411 (decision 0067 D4): the deepest trigger chain a write may extend; a trigger whose
# lineage depth + 1 would exceed it is suppressed. Normative default 3. Set only here by operators:
# it is never read from tenant data. Read by Letflow.RecordTriggers.Outbox.
config :letflow, :record_trigger_depth_cap, 3

# REQ-606 / GH #3411 (decision 0067 D6): the most `pending` + `running` rows of record_trigger_outbox a
# tenant may hold; a write that would insert one more is refused with `trigger_backlog_full` (503). It
# bounds the undrained rows before the drain worker exists and when it lags. 10000 is a target to be
# measured (0067 D6). Set only here by operators: never read from tenant data. Read by
# Letflow.RecordTriggers.Outbox.
config :letflow, :record_trigger_backlog_cap, 10_000

# REQ-597 / GH #3363: exam notification mails (the exam_result mail after a scored submit). Default
# off. Read only by Letflow.Modules.Exam.Notifications.enabled?/0.
config :letflow, :exam_notifications_enabled, false
config :letflow, :asset_notifications_enabled, false

# REQ-590 / GH #3338: tenant logo upload (PUT/DELETE /api/v1/tenant/logo). Default off: the routes
# answer the ordinary 404 until a deployment turns it on.
config :letflow, :tenant_logo_upload_enabled, false

# T-5384 (decision 0096): the Word-to-PDF converter client is off unless the runtime turns it on.
config :letflow, Letflow.Documents.PdfConverter, enabled: false

# GH 2534 PR 7c-1 SECURITY note: the build environment, read by Letflow.Application.start/2's
# boot guard (Letflow.Scripts.Runtime.boot_check/2 refuses :scripts_test_hooks in :prod).
config :letflow, :config_env, config_env()

# T-1951 (maintenance slice 3): server error capture, OFF by default (see Letflow.ErrorCapture).
config :letflow, :error_capture,
  enabled: false,
  flush_interval_ms: 60_000,
  growth_alert_per_hour: 20,
  retention_days: 90,
  max_signatures: 1_000

import_config "#{config_env()}.exs"

# Data export providers live in their owner modules (boundary Rule 5).
config :letflow, :data_export_datasets, [
  Letflow.Modules.Stock.DataExport,
  Letflow.Modules.Assets.DataExport
]
