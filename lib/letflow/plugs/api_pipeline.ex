defmodule Letflow.Plugs.ApiPipeline do
  @moduledoc """
  Single shared middleware chain for all tenant-scoped sub-routers. Mounted by
  `Letflow.Router` via `forward "/api/v1", to: Letflow.Plugs.ApiPipeline`; the
  `/api/v1` prefix is stripped before this module is called.

  All middleware that must NOT run on `GET /health` lives here and here only —
  sub-routers declare no plug chains.

  PROVENANCE (historical, not current decision authority):
  `&Letflow.Api.Context.assign_trace_id/1` (REQ-072) is mounted immediately
  after `Plug.Parsers`, before `Letflow.Plugs.AuthPipeline` — so every
  request, including one that fails authentication, gets a trace id. This is
  `trace.zig`'s port; it no longer needs its own deferred-plug row below.

  ## Admission control (REQ-216/REQ-217, ISS-0431/GH#835)

  `Letflow.Plugs.Admission` is mounted TWICE: once with `pool: :global` as the
  very FIRST plug of this chain that does any work (before `Plug.Parsers`, so a
  request rejected for lack of capacity costs no body-parsing work), and once
  with `pool: :tenant` immediately after `Letflow.Plugs.AuthPipeline` and before
  `Letflow.Plugs.TenantStatus` (tenant identity is not resolved until
  `AuthPipeline` completes). See `Letflow.Plugs.Admission`'s own moduledoc for
  the full rationale, including the disclosed limitation that `AuthPipeline`'s
  own DB work is covered only by the global gate.

  T-3034 moved `plug(:match)` to the FRONT of the chain (it used to be the last
  plug before `plug(:dispatch)`), so that the admission gate can name the route
  class of the request it refuses. The match reads no body and no database; the
  full reasoning is in the comment above the `plug(:match)` call.

  **REQ-217 rework (design doc §10.1):** `:release_global_admission` is
  mounted between `AuthPipeline` and the `pool: :tenant` mount. It releases
  the GLOBAL gate's already-held ref immediately after `AuthPipeline`
  completes, so the tenant gate's own subsequent
  `try_acquire({:tenant, schema})` call — which, per `Letflow.Admission`'s
  composing rule, ALSO consumes a global unit — is the only global unit this
  request holds from that point forward, not a second one stacked on top of
  an already-held first (the original REQ-217 wiring's double-global-
  consumption defect, fixed here). This deliberately means admission at the
  global gate is a re-checked, not reserved, precondition for admission at
  the tenant gate: a request admitted at the global gate can still receive
  `{:error, :capacity}` at the tenant gate. This is intentional (see the
  design doc §10.3) and must not be "fixed" by re-introducing overlap
  between the two gates' held refs. See
  `Letflow.Plugs.Admission.release_global_ref/1` for the mechanics.

  `use Plug.ErrorHandler` + `handle_errors/2` below is Mechanism B of
  `Letflow.Plugs.Admission`'s raise-safety net: it drains and releases whatever
  admission refs this process accumulated before a raise that occurred in a
  plug running before `:dispatch`. It adds no response body of its own for
  ordinary errors: it returns the conn unchanged and `Plug.ErrorHandler`'s
  generated `call/2` unconditionally re-raises afterward, so Bandit's existing
  crash-response path runs as it does today. The ONE exception (REQ-518 SEC C-1)
  is `Letflow.Api.Scope.ScopeSetError`: for it (and only while no response has
  been sent) `handle_errors/2` sends the constant, detail-free 500 of
  `Letflow.Api.Response.internal_error/1`. Do not remove that branch as dead code.

  ## Failed-credential limit (GH T-1558)

  `Letflow.Plugs.AuthAttemptLimit` (`mode: :failures`) is mounted directly after the global
  admission plug and before `Plug.Parsers`: an address with too many failed credentials gets a
  429 with `retry-after` before any body is read.

  ## Unreadable bodies (T-2658, security probe G-13)

  `Plug.Parsers` raises four exceptions this pipeline answers itself (see
  `handle_errors/2`): `RequestTooLargeError` (413, the constant code
  `request_too_large` with the limit in bytes), `ParseError`/`BadEncodingError`
  (400, "request body is not valid JSON") and `UnsupportedMediaTypeError` (415,
  a constant detail). Before T-2658 the last two escaped the pipeline —
  `Plug.ErrorHandler` re-raises whatever `handle_errors/2` returns — so every API
  route answered a bare 500 for a malformed body or for a media type none of the
  parsers claims. INV-8 wants a typed 4xx for a caller's own mistake, and the
  details are constants: nothing from the request is echoed back (the same rule
  the 413 answer of this handler already follows).

  The parser raises before authentication, so these answers say nothing about the
  caller's tenant, its resources or its permissions — the same reason the 413
  above is safe to answer before the tenant is known.

  ## Deferred plugs (not yet declared — added by owning stage)

  PROVENANCE (historical, not current decision authority):
  | Deferred plug                    | R-Co source              | Owning stage                              |
  |----------------------------------|--------------------------|-------------------------------------------|
  | `Letflow.Plugs.ContentType`      | `content_type.zig`       | S4 (no owning REQ assigned yet)           |
  | `Letflow.Plugs.Validate`         | `validate.zig`           | S4 (REQ-068 shape already ported)         |
  | `Letflow.Plugs.RateLimit`        | `rate_limit.zig`         | S4 (to port)                              |
  | `Letflow.Plugs.QuotaEnforcement` | `quota_enforcement.zig`  | S4 (to port)                              |
  | `Letflow.Plugs.OutboxCap`        | `outbox_cap.zig`         | S6 (outbox subsystem)                     |
  | `Letflow.Plugs.AgentAuth`        | `agent_auth.zig`         | post-S6 (runtime-agent subsystem)         |

  ## Mount changes made by REQ-078

    * **`/solution-packs` added** — `Letflow.Routers.SolutionPacks`, a new
      sub-router. R-Co's `{tenant_id}` path segment is deliberately **not**
      carried (INV-1); see that module's moduledoc.
    * **`/validation` removed**, and `Letflow.Routers.Validation` deleted with
      it. R-Co has **no `/validation` URL prefix anywhere** — the endpoint is
      `POST /api/v1/definitions/:id/validate`, which now lives on
      `Letflow.Routers.Definitions`. The stub was an artefact of REQ-070
      grouping by Zig *filename* rather than by URL, and `forward/2` is
      prefix-exclusive so it could never have carried the real path.
    * **`/tenant-config` removed** — `Letflow.Routers.TenantConfig` is now
      forwarded from `Letflow.Router` at `/api/tenant-config`, **outside this
      pipeline**, because it is a public login-bootstrap endpoint and
      `Letflow.Plugs.AuthPipeline` has no bypass: behind auth it is
      unreachable by the only caller that needs it. The module file did not
      move; only its mount did. See its moduledoc.
  """

  use Plug.Router
  use Plug.ErrorHandler

  # T-3034 -- the route match runs FIRST, before the admission gate.
  #
  # `Plug.Router`'s `:match` is a pure path match: it reads `conn.path_info`,
  # decodes it and records the matched route template in
  # `conn.private[:plug_route]` and the path parameters in `conn.path_params`.
  # It reads NO body and touches NO database, so moving it ahead of the
  # admission gate costs nothing -- but it is what lets the admission gate
  # name the ROUTE CLASS of the request it refuses (the route pattern, never
  # the request path). The QA evidence T-3034 answers to is a set of 503s whose
  # refusals could not be attributed to a path; without the route template the
  # refusal line could only say "unmatched".
  #
  # Why this is safe where it stands: the match was ALREADY the last plug of
  # this chain before the dispatch, so the SAME decode of the same path
  # segments ran for every request that reached it. Only the ORDER changed:
  # the decode now happens before authentication instead of after it. The
  # top-level `Letflow.Router` already decodes the same segments for its own
  # match before it forwards here, so a path whose encoding is broken has
  # always been able to raise before the tenant is known; this change makes
  # the DOUBLE-decoded variant behave like the single-decoded one instead of
  # adding a new failure class.
  #
  # `conn.path_params` is now filled before the authentication plugs run
  # instead of after them. No plug of this chain reads it before the dispatch
  # (the three readers in `lib/letflow/` are all route handlers), so the
  # earlier value changes nothing.
  plug(:match)

  # REQ-217 -- global admission gate, first plug of the chain that does any
  # work (before Plug.Parsers). See Letflow.Plugs.Admission's moduledoc.
  plug(Letflow.Plugs.Admission, pool: :global)

  # GH T-1558 -- per-address 429 for repeated failed credentials; peeks before the body is read
  # and spends a token only when AuthPipeline marks the request a failed credential.
  plug(Letflow.Plugs.AuthAttemptLimit, mode: :failures)

  # 2 MB cap — large enough for any single-workflow payload while
  # preventing unbounded reads from a single request. This root
  # `length:` is the shared floor forwarded to every parser in the list
  # below UNLESS a parser overrides it via its own `{parser, opts}` tuple
  # (`Plug.Parsers.init/1`: `Keyword.merge(root_opts, opts)`, per-parser
  # `opts` winning) — so the `:json` branch keeps this 2 MB ceiling
  # unchanged.
  #
  # REQ-212 added `:multipart` so `POST /instances/:id/attachments` can
  # accept a file upload — deliberately NOT via a route-scoped second
  # Plug.Parsers plug (Letflow.Api.AuthorizedRouter's plug chain is fixed to
  # match/Authorize/dispatch for every router using it; changing that would
  # affect every other router) and deliberately NOT by raising the shared
  # root `length:` itself (every other sub-router mounted below would
  # silently start accepting a much larger body of ANY content type, a
  # DoS-surface change no other route asked for). Instead `:multipart` gets
  # its own per-parser `length:` override, `26_214_400` (25 MiB) — MUST stay
  # numerically identical to `Letflow.Repository.Attachments.@max_upload_bytes`
  # (lib/letflow/repository/attachments.ex), REQ-211's own upload-size
  # ceiling and the authoritative check (this Plug.Parsers value is a
  # stronger, earlier DoS defense — rejecting an oversized multipart body
  # before it is fully buffered — not a replacement for that check). Both
  # numbers must change together; flagged for REVIEWER (design
  # lib/letflow/design/req212-instance-attachments-routes.md §2.1/§7).
  #
  # GH #3182 (REQ-557) added `Letflow.Plugs.CsvBodyParser`: it claims `text/csv` for ONE route
  # (POST /entities/records/:entity_type/import) and passes every other request on, so the 415
  # for `text/csv` anywhere else is unchanged. It keeps the root 2 MB `length:`.
  #
  # GH #3603 (REQ-650) added `Letflow.Plugs.XlsxBodyParser`, the same for the `.xlsx` media type on that
  # one route (no `length:` override: the same 2 MB root limit). T-1609 (REQ-791) added a second
  # path for it, `POST /identity/users/import`.
  #
  # GH #3338 (REQ-590) added `Letflow.Plugs.LogoBodyParser`: it claims PUT /tenant/logo for any content
  # type, so the router (not a bare 415) names the allowed image types. Its own `length:` is the logo
  # limit plus one byte (the router measures the limit on the received bytes).
  plug(Plug.Parsers,
    parsers: [
      :json,
      {:multipart, length: 26_214_400},
      Letflow.Plugs.CsvBodyParser,
      Letflow.Plugs.XlsxBodyParser,
      {Letflow.Plugs.LogoBodyParser, length: 524_289}
    ],
    json_decoder: Jason,
    length: 2_097_152
  )

  plug(:assign_trace_id)
  plug(Letflow.Plugs.AuthPipeline)

  # REQ-217 rework (design doc §10.1) -- releases the global gate's
  # already-held ref immediately after AuthPipeline completes, BEFORE the
  # tenant gate's own try_acquire({:tenant, schema}) call runs, so that call
  # (which also consumes a global unit, per Letflow.Admission's composing
  # rule) is the only global unit this request holds from here on, not a
  # second one stacked on an already-held first. See
  # Letflow.Plugs.Admission.release_global_ref/1's own doc.
  plug(:release_global_admission)

  # REQ-217 -- per-tenant admission gate, after AuthPipeline (tenant identity
  # now resolved) and before TenantStatus. See Letflow.Plugs.Admission's
  # moduledoc.
  plug(Letflow.Plugs.Admission, pool: :tenant)

  plug(Letflow.Plugs.TenantStatus)
  plug(:dispatch)

  forward("/identity", to: Letflow.Routers.Identity)
  forward("/tenants", to: Letflow.Routers.Tenants)
  forward("/tenant/settings", to: Letflow.Routers.TenantSettings)
  forward("/tenant/logo", to: Letflow.Routers.TenantLogo)
  forward("/labels", to: Letflow.Routers.Labels)
  forward("/data-export", to: Letflow.Routers.DataExport)
  forward("/currencies", to: Letflow.Routers.Currencies)
  forward("/dictionaries", to: Letflow.Routers.Dictionaries)
  forward("/approval-rules", to: Letflow.Routers.ApprovalRules)
  forward("/approval-routes", to: Letflow.Routers.ApprovalRoutes)
  forward("/time-codes", to: Letflow.Routers.TimeCodes)
  forward("/process-bindings", to: Letflow.Routers.ProcessBindings)
  forward("/ledger-settings", to: Letflow.Routers.LedgerSettings)
  forward("/notification-templates", to: Letflow.Routers.NotificationTemplates)
  forward("/notification-deliveries", to: Letflow.Routers.NotificationDeliveries)
  forward("/outbound-destinations", to: Letflow.Routers.OutboundDestinations)
  forward("/number-sequences", to: Letflow.Routers.NumberSequences)
  forward("/entity-type-extensions", to: Letflow.Routers.EntityTypeExtensions)
  forward("/entity-scope-declarations", to: Letflow.Routers.EntityScopeDeclarations)

  # REQ-552 (GH #3177) -- export/import of the caller's own tenant configuration bundle.
  forward("/tenant/config-bundle", to: Letflow.Routers.TenantConfigBundle)

  # REQ-565 (GH #3201) -- tenant integration mappings (store, validation, CRUD).
  forward("/integration-mappings", to: Letflow.Routers.IntegrationMappings)

  # REQ-403 (design lib/letflow/design/req403-module-install-route.md §4) --
  # the HTTP install path onto 0039 D5. Mounted at /tenant/modules,
  # deliberately NOT under /api/v1/modules/ (REQ-404's future per-module
  # mount) -- so this route can never collide with a future module whose
  # catalog id happens to be literally "install".
  forward("/tenant/modules", to: Letflow.Routers.TenantModules)

  # REQ-496 (design lib/letflow/design/req496-managed-by-and-scope-node-paths.md
  # §6.5) -- read-only scope_node_paths consistency check for the caller's own
  # tenant.
  forward("/tenant/scope-node-paths", to: Letflow.Routers.TenantScopeNodePaths)

  # REQ-497 PR 1b (decision 0051 D12; design req497-1b-allowed-flag-shadow-n1.md 3.4) --
  # the caller's own tenant's scope-enforcement flag, its integrity check and the
  # flip-precondition token listing.
  forward("/tenant/scope-enforcement", to: Letflow.Routers.TenantScopeEnforcement)

  # REQ-517 PR 2a (decision 0051 D1; design req517-scoped-grants-admin-plane.md 3.2) -- the
  # org-scoped role grant admin plane of the caller's own tenant.
  forward("/tenant/role-scope-grants", to: Letflow.Routers.TenantRoleScopeGrants)

  # T-1570 (D-097) -- the per-tenant storekeeper grant overlay (assets read/post).
  forward("/tenant/role-grants", to: Letflow.Routers.TenantRoleGrants)

  # T-4706 -- tenant-defined roles: the tenant's own named permission bundles.
  forward("/tenant/custom-roles", to: Letflow.Routers.TenantCustomRoles)

  # REQ-415 -- solution install: POST /api/v1/tenant/solutions. Mounted at
  # /tenant/solutions (a sibling prefix to /tenant/modules, not a sub-path
  # of it) so the route collision the modules mount guards against doesn't
  # apply here, and both paths stay under the common /tenant/ prefix that
  # communicates "this operates on the authenticated caller's own tenant."
  forward("/tenant/solutions", to: Letflow.Routers.TenantSolutions)

  # GH 2534 PR 7b-1 (decision 0053): the tenant-script registry (draft, publish, retire,
  # revoke, dry-run). Tenant scope; :ScriptsWrite / :ScriptsPublish.
  forward("/script-rules", to: Letflow.Routers.ScriptRules)

  # REQ-567 part 2 (GH #3217, decision 0065 D4, D7): entity pre-write hook bindings (list,
  # bind or rebind, unbind). Tenant scope; :ScriptsWrite / :ScriptsPublish.
  forward("/entity-type-hooks", to: Letflow.Routers.EntityTypeHooks)

  # REQ-570 part 2 (GH #3248, decision 0067 D9): record trigger bindings (list, bind or rebind,
  # unbind). Tenant scope; :ScriptsWrite / :ScriptsPublish; behind the record-triggers flag (see the router).
  forward("/record-trigger-bindings", to: Letflow.Routers.RecordTriggerBindings)

  # REQ-638 part B (GH #3561): the tenant's dead record-trigger rows (list, count, requeue).
  # Tenant scope; :ScriptsPublish; behind the record-triggers flag (see the router).
  forward("/record-trigger-outbox", to: Letflow.Routers.RecordTriggerOutbox)

  # REQ-561 part 2 (GH #3194): tenant-defined scheduled jobs. Tenant scope; :ScheduledJobsManage,
  # TENANT_ADMIN only. Behind the :scheduled_jobs flag (404 while it is off).
  forward("/scheduled-jobs", to: Letflow.Routers.ScheduledJobs)

  # GH 2534 PR 7b-2a (decision 0053 D5, D7): the tenant's script policy (kill switch tenant
  # latch, readable masters). Tenant scope; :ScriptPolicyRead / :ScriptPolicyManage.
  forward("/script-policy", to: Letflow.Routers.ScriptPolicy)

  # REQ-404 (design lib/letflow/design/req404-module-router-mount.md) -- the
  # per-module dispatch mount 0039 D4/D5 and REQ-403's own comment above
  # named as "REQ-404's future per-module mount". Distinct prefix from
  # /tenant/modules, no collision. Letflow.Routers.Modules is a plain Plug
  # (NOT AuthorizedRouter-based) -- it runs the D5 install-gate 404 check
  # BEFORE any permission evaluation, then forwards to the module's own
  # router/0, which performs the real Authorize-driven permission check.
  forward("/modules", to: Letflow.Routers.Modules)

  forward("/instances", to: Letflow.Routers.Instances)
  forward("/definitions", to: Letflow.Routers.Definitions)
  # T-2588 (pilot gap G2): the COMPILED platform function catalogue, read only.
  # There is no write route: an entry exists only if it is compiled into the build.
  forward("/platform-functions", to: Letflow.Routers.PlatformFunctions)
  forward("/tasks", to: Letflow.Routers.Tasks)
  forward("/documents", to: Letflow.Routers.Documents)
  forward("/promotions", to: Letflow.Routers.Promotions)
  forward("/onboarding", to: Letflow.Routers.Onboarding)
  forward("/solution-packs", to: Letflow.Routers.SolutionPacks)
  forward("/audit", to: Letflow.Routers.Audit)
  forward("/process-metrics", to: Letflow.Routers.ProcessMetrics)
  forward("/dlq", to: Letflow.Routers.Dlq)
  forward("/webhooks", to: Letflow.Routers.Webhooks)
  forward("/services", to: Letflow.Routers.Services)
  forward("/admin/services", to: Letflow.Routers.AdminServices)
  forward("/entities", to: Letflow.Routers.Entities)
  # REQ-555 (decision 0066): saved list view definitions; no route returns record data.
  forward("/entity-views", to: Letflow.Routers.EntityViews)

  # REQ-335 -- the candidate-facing exam-session HTTP surface is now served
  # via REQ-404's Letflow.Routers.Modules D4/D5 gate at
  # /api/v1/modules/exam/exam-sessions (REQ-410 moved Letflow.Modules.Exam.Router
  # here). The direct core-mount was removed by REQ-410.

  # REQ-352 -- the generic, kind-agnostic authenticated issue path for
  # Letflow.PublicRead.issue_handle/4 (design §13.2). Mounted the same way
  # as every other authenticated tenant-scoped sub-router above -- NOT the
  # public /api/public mount (decision 0028's capability-handle pattern is
  # the READ side; this is the ordinary authenticated WRITE side that mints
  # a handle). See Letflow.Routers.PublicReadHandles' own moduledoc.
  forward("/public-read-handles", to: Letflow.Routers.PublicReadHandles)

  # REQ-366 §1 -- the HTTP read route REQ-364 itself deferred
  # (Letflow.Help's own moduledoc). Mounted the same way as every other
  # authenticated tenant-scoped sub-router above. See
  # Letflow.Routers.Help's own moduledoc for the route table and the
  # design (lib/letflow/design/req366-help-display-panel.md) this
  # implements.
  forward("/help", to: Letflow.Routers.Help)

  # REQ-374 -- the platform-wide tenant-migration fanout runner. Mounted
  # the same way as `/tenants`/`/onboarding` above: a top-level,
  # non-tenant-scoped sub-router (no single tenant context to scope by),
  # gated purely by role via `:TenantsManage`. See
  # Letflow.Routers.PlatformMigrations' own moduledoc for the route table.
  forward("/platform-migrations", to: Letflow.Routers.PlatformMigrations)

  # T-1607 -- the platform operator's backup-status line. Same structural reason as
  # /platform-migrations: platform scope, gated by :TenantsManage. See
  # Letflow.Routers.PlatformStatus' own moduledoc.
  forward("/platform-status", to: Letflow.Routers.PlatformStatus)
  # RU-S6 -- the platform fleet driver (module version rolled out tenant by tenant). Same mount
  # reason as /platform-migrations; gated by the PLATFORM-scope :ModuleRolloutsManage. See
  # Letflow.Routers.PlatformModuleRollouts.
  forward("/platform-module-rollouts", to: Letflow.Routers.PlatformModuleRollouts)

  # T-1949: owner inbox, gated by the platform-scope ProblemReportsManage permission.
  forward("/platform-problem-reports", to: Letflow.Routers.PlatformProblemReports)

  # REQ-377 -- the operator-facing platform-wide event-history retirement
  # screen's backend HTTP surface. Mounted here for the same structural
  # reason /platform-migrations is: a platform-wide, cross-tenant fanout
  # with no single tenant :prefix to scope by, gated purely by role via
  # :TenantsManage. See Letflow.Routers.EventRetention's own moduledoc for
  # the route table.
  forward("/event-retention", to: Letflow.Routers.EventRetention)

  # REQ-384 Part A -- the tenant switcher's own membership-listing route.
  # Mounted at /me (full path /api/v1/me/memberships, design §2.2's own
  # explicit choice), not /identity -- a deliberately distinct top-level
  # mount, since this is a "my own account" concept, not an
  # identity-administration one. See Letflow.Routers.Me's own moduledoc.
  forward("/me", to: Letflow.Routers.Me)

  match _ do
    Letflow.Api.Response.not_found(conn)
  end

  # `Plug.Router`'s `plug` DSL (via `Plug.Builder`) only accepts an atom
  # naming a local 2-arity function, or a module — not a remote function
  # capture — so this thin 2-arity wrapper is the mount point; the real
  # implementation stays in `Letflow.Api.Context`, per REQ-072's design.
  defp assign_trace_id(conn, _opts), do: Letflow.Api.Context.assign_trace_id(conn)

  # REQ-217 rework (design doc §10.1) -- same "Plug.Router's plug DSL only
  # accepts a local 2-arity function atom, never a remote function capture"
  # constraint as :assign_trace_id above. Delegates straight to
  # Letflow.Plugs.Admission.release_global_ref/1, ignoring opts.
  defp release_global_admission(conn, _opts), do: Letflow.Plugs.Admission.release_global_ref(conn)

  # REQ-217 Mechanism B (see Letflow.Plugs.Admission's moduledoc "Ref storage
  # and release" section) -- covers a raise inside a plug running BEFORE
  # :dispatch (AuthPipeline, TenantStatus, or Letflow.Plugs.Admission's own
  # believed-unreachable branches), where conn.assigns carries neither
  # admission-ref assign. Process-dictionary state survives that raise
  # regardless of which conn binding is in scope at crash time.
  #
  # Cleanup plumbing: returns conn unchanged for every error EXCEPT
  # Letflow.Api.Scope.ScopeSetError (REQ-518 SEC C-1), which gets the constant
  # detail-free 500 (respond_unhandled_error/2 below). Plug.ErrorHandler's own
  # generated call/2 unconditionally re-raises after this returns, so Bandit's
  # existing crash-response path is unaffected.
  @impl Plug.ErrorHandler
  def handle_errors(conn, %{kind: kind, reason: reason, stack: stack}) do
    # T-1951: an unhandled raise (status 5xx only) is grouped; the marker stops the before_send path of
    # `Letflow.Plugs.ErrorCapture` from counting the 500 sent below a second time. Never raises.
    conn =
      if is_integer(conn.status) and conn.status >= 500 do
        Letflow.ErrorCapture.record_exception(conn, kind, reason, stack)
        Plug.Conn.put_private(conn, :letflow_error_captured, true)
      else
        conn
      end

    Letflow.Plugs.Admission.release_pending_refs()

    case reason do
      %Plug.Parsers.RequestTooLargeError{} -> respond_request_too_large(conn)
      %Plug.Parsers.ParseError{} -> respond_parse_error(conn)
      %Plug.Parsers.BadEncodingError{} -> respond_parse_error(conn)
      %Plug.Parsers.UnsupportedMediaTypeError{} -> respond_unsupported_media_type(conn)
      _ -> respond_unhandled_error(conn, kind)
    end
  end

  # T-2658 (security probe G-13): a body the parser cannot read is a CALLER error, not a crash.
  # `Plug.Parsers` raises `Plug.Parsers.ParseError` for a malformed body (and
  # `Plug.Parsers.BadEncodingError` for a body that is not valid UTF-8) and
  # `Plug.Parsers.UnsupportedMediaTypeError` for a media type none of the parsers above claims;
  # all three used to escape this pipeline (Plug.ErrorHandler re-raises whatever this handler
  # returns), so the adapter answered a bare 500 for every API route — INV-8 wants a typed 4xx.
  # The two answers are the ones the parser's own exception carries (`Plug.Exception.status/1`:
  # 400 for a parse error, 415 for an unsupported media type) and their detail is a CONSTANT:
  # nothing from the request is echoed back (the same rule the 413 answer below follows).
  defp respond_parse_error(%Plug.Conn{state: state} = conn) when state in [:unset, :set] do
    Letflow.Api.Response.bad_request(conn, "request body is not valid JSON")
  end

  defp respond_parse_error(conn), do: conn

  defp respond_unsupported_media_type(%Plug.Conn{state: state} = conn)
       when state in [:unset, :set] do
    Letflow.Api.Response.unsupported_media_type(
      conn,
      "the request content type is not supported by this endpoint"
    )
  end

  defp respond_unsupported_media_type(conn), do: conn

  # T-2328: the parser's own 413 (Plug.Parsers above) carries no body. Answer it once, here, for
  # every API route with the problem document and the constant code `request_too_large` plus the
  # limit in bytes of the parser that refused it (constants only; nothing from the request).
  # The multipart limit and the logo limit mirror the per-parser `length:` options above.
  @request_too_large_json_bytes 2_097_152
  @request_too_large_multipart_bytes 26_214_400
  @request_too_large_logo_bytes 524_288

  defp respond_request_too_large(%Plug.Conn{state: state} = conn) when state in [:unset, :set] do
    problem =
      Letflow.Api.Error.payload_too_large("the request body is too large")
      |> Map.put(:extensions, %{
        "code" => "request_too_large",
        "limit_bytes" => request_limit_bytes(conn)
      })

    Letflow.Api.Response.send_problem(conn, problem)
  end

  defp respond_request_too_large(conn), do: conn

  defp request_limit_bytes(%Plug.Conn{request_path: "/tenant/logo"}),
    do: @request_too_large_logo_bytes

  defp request_limit_bytes(conn) do
    case Plug.Conn.get_req_header(conn, "content-type") do
      ["multipart/" <> _ | _] -> @request_too_large_multipart_bytes
      _ -> @request_too_large_json_bytes
    end
  end

  # REQ-518 SEC C-1 / T-2890 (INV-8): ANY unhandled exception answers the same constant, detail-free
  # typed 500 problem document (code + trace_id from the conn), never Bandit's empty-body crash
  # response (QA saw a bare 500 for DELETE /definitions/:id). Only while no response has been sent;
  # the exception still propagates (Plug.ErrorHandler re-raises), so logging and capture are unchanged.
  defp respond_unhandled_error(%Plug.Conn{state: state} = conn, :error)
       when state in [:unset, :set] do
    Letflow.Api.Response.internal_error(conn)
  end

  defp respond_unhandled_error(conn, _kind), do: conn
end
