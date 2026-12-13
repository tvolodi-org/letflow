defmodule Letflow.Routers.Tenants do
  @moduledoc """
  PROVENANCE (historical, not current decision authority):
  Tenant-administration sub-router (REQ-075), mounted at `/tenants` directly
  by `Letflow.Plugs.ApiPipeline` (so full paths under `/api/v1` are
  `/api/v1/tenants`, `/api/v1/tenants/:slug`, etc). **Not** nested under
  `Letflow.Routers.Identity`'s own `/identity` mount — `tenants` is a
  top-level resource (`resource == "tenants"`, `src/main.zig:1489`), a
  sibling of
  `users`/`groups`/`identity`, not nested under it, and semantically these
  six handlers operate on the platform's tenant registry, categorically
  different from `Letflow.Routers.Identity`'s per-tenant user/group
  management. Ports `src/api/routes/identity.zig`'s `handleCreateTenant`,
  `handleListTenants`, `handleGetTenant`, `handlePatchTenant`,
  `handleDeactivateTenant`, `handleReactivateTenant`. See
  `lib/letflow/design/req075-tenant-administration-routes.md` for the full
  design.

  | Handler     | Method/path                          | Domain fn(s) called                                                                                    | Auth            | Response                    |
  |-------------|---------------------------------------|---------------------------------------------------------------------------------------------------------|-----------------|-----------------------------|
  | create      | `POST /tenants`                       | `PlatformProcesses.start_register_tenant/2` (T-2704) | `:TenantsManage` | 202, `{instance_id, status, slug}` |
  | list        | `GET /tenants`                        | `Identity.list_tenants/1`                                                                                | `:TenantsManage` | 200, paginated `tenant_map`  |
  | get         | `GET /tenants/:slug`                  | `Identity.get_tenant_by_slug/1`                                                                          | `:TenantsManage` | 200, `tenant_map/1` plus `admin_email` (T-4484) |
  | patch       | `PATCH /tenants/:slug`                | `Identity.get_tenant_by_slug/1` then `Identity.patch_tenant/3`                                           | `:TenantsManage` | 200, `tenant_map/1`         |
  | deactivate  | `POST /tenants/:slug/deactivate`      | `Identity.deactivate_tenant/1`                                                                           | `:TenantsManage` | 200, `tenant_map/1`         |
  | reactivate  | `POST /tenants/:slug/reactivate`      | `Identity.reactivate_tenant/1`                                                                           | `:TenantsManage` | 200, `tenant_map/1`         |
  | purge       | `POST /tenants/:slug/purge`           | `Identity.get_tenant_by_slug/1` then `TenantPurge.purge/3`                                               | `:TenantsManage` | 200 `{tenant_id, status, purged_at}` |

  GH 2534 PR 7b-2a (decision 0053 D7, `lib/letflow/design/gh2534-7b2a-script-policy.md`
  section 9.2) adds two `:TenantsManage` routes: `GET /tenants/:slug/script-policy` and
  `PUT /tenants/:slug/script-policy/kill-switch` (`{on, reason}`, OIDC only), the operator's
  view of a tenant's script policy and its PLATFORM kill-switch latch
  (`Letflow.Scripts.Policy.set_platform_kill_switch/5`; tenant-chain entry with a nil actor,
  platform-chain entry with the operator id, as ISS-1032). Both answer the allowlist
  `platform_policy_map/1`, never the tenant admin's reason or user id.

  GH 2534 PR 7b-2b (decision 0053 D6, `lib/letflow/design/gh2534-7b2b-script-sod.md` 6.3) adds
  `PUT /tenants/:slug/script-policy/solo-audited` (`{allowed, reason}`, OIDC only): the
  platform flag allowing the tenant's `solo_audited` mode
  (`Letflow.Scripts.Policy.set_platform_solo_audited/5`, same audit split). The map gains
  only the platform-owned `solo_audited` object, never the tenant's declared or effective sod.

  ## THIS IS THE HIGHEST-RISK ROUTE GROUP IN S4 (AC6)

  T-2184 adds `PUT/DELETE /:slug/hostname` for an existing tenant's company
  host. These use the same platform-only `:TenantsManage` gate, validate through
  `Letflow.TenantHosts` and atomically audit on the tenant and platform chains.

  These six handlers operate on the global `tenants` table, entirely
  outside REQ-072's per-tenant `:prefix`-scoping mechanism — there is no
  tenant context to scope by, because these handlers decide which tenants
  exist. PLATFORM_ADMIN (via `Authorization.evaluate_access/2`'s
  `:TenantsManage` permission) is the ONLY protection against cross-tenant
  enumeration/reads/writes here. This makes this route group higher-risk
  than every other S4 route: a gating bug elsewhere in S4 leaks at most one
  tenant's own data to that tenant's own misbehaving caller; a gating bug
  here leaks or corrupts every tenant on the platform, because there is no
  second isolation layer (no `:prefix`, no row-level tenant filter) standing
  behind the role check if it fails.

  ## Own-tenant rule (AC3) — no carve-out, ported as-is

  R-Co's `getTenantAdmin`/`patchTenant`/every other handler in this group
  requires `actor.role == PLATFORM_ADMIN` unconditionally, with no
  exception for a caller whose own home tenant happens to be the target —
  reading or patching your own tenant's record through these routes
  requires PLATFORM_ADMIN exactly like reading or patching any other
  tenant's record. This is ported as-is: there is no "manage your own
  tenant" carve-out in this implementation either.

  ## REQ-077 R10 (ENV-03) -- one route contributed by another requirement

  `POST /:test_tenant_id/promote/:process_key` is REQ-077's, placed here
  only because `Letflow.Plugs.ApiPipeline` forwards `/tenants` here and
  `Plug.Router` permits one forward per prefix
  (`lib/letflow/design/req077-promotion-pipeline-routes.md` §2.4). This
  requirement (REQ-075) owns every other route in this module and must not
  treat that one route as precedent for its own design, nor remove it. Its
  handler, validation schema (none — no request body, §8.4) and response
  allowlist are specified in that design doc's §7.7.

  REQ-075's "these six handlers operate on the global `tenants` table,
  entirely outside REQ-072's `:prefix`-scoping" statement (below) applies to
  those six handlers only. `POST /:test_tenant_id/promote/:process_key` is
  **not** one of them: it is `:prefix`-scoped like every other S4 route (the
  target tenant is the caller's own, from
  `conn.assigns.auth_context.tenant_id`).

  `POST /:test_tenant_id/promote/:process_key` is declared with `authz_post`
  and the explicit key `:PromotionsManage` (TENANT scope; ISS-0993 row 34): the
  ONLY non-platform route under the `/tenants` mount. Its source,
  `:test_tenant_id`, is the one caller-supplied tenant: a non-operator may only
  name its OWN tenant there, a platform-tenant operator may name another
  (REQ-446: named `:PromotionsManage`, TENANT scope, because source ownership
  is proven before any read; any other source id is the zero-detail 404).
  `Letflow.Api.TenantTarget.authorize_target_tenant/2` (404 byte-identical to a
  nonexistent source, called BEFORE any read of the source tenant, including
  for a never-provisioned id) implements it in `handle_promote/3`; the
  `permission_checker` is `Letflow.Definitions.PromotionAccess.checker_for/1`.

  ## Scope rule (ISS-0993 / ISS-0994): PLATFORM scope

  The six registry routes (`POST/GET /tenants`, `GET/PATCH /tenants/:slug`,
  `POST /tenants/:slug/deactivate|reactivate`) require `:TenantsManage`, a
  PLATFORM-scope permission: honoured only for a `PLATFORM_ADMIN` whose
  database-resolved tenant is the configured platform tenant
  (`Letflow.PlatformTenant`, `LETFLOW_PLATFORM_TENANT_ID`). A `PLATFORM_ADMIN` of
  any other tenant, including for its own slug, gets 403 (a fixed body, the same
  for matched and unmatched paths under this mount, see
  `Letflow.Api.AuthorizedRouter.authz_unmatched/1`). Every `:slug` handler also
  calls `Letflow.Api.TenantTarget.authorize_target_tenant/2` before any lookup
  (defence in depth). Deactivating the platform tenant itself is refused with
  409 (`Identity.deactivate_tenant/1` returns `:platform_tenant_protected`).

  ## Relationship to REQ-076 (AC7)

  Since T-2704 (pilot gap G17b) neither `POST /tenants` nor REQ-076's `POST /onboarding` creates or
  provisions a tenant itself: both start the `platform.register_tenant` process
  (`Letflow.PlatformProcesses.start_register_tenant/2`) and answer 202 with the instance id. The
  steps of that definition (`tenant.create`, `tenant.provision`, ...) are the one place that writes
  the tenant row and sequences `Letflow.TenantProvisioning.provision_tenant_schema/1`,
  `replay_migrations/2` and the role seeding. `tenant_type` is an input of the v2 process; on a v1 definition a
  `tenant_type` in the create body is refused with 422 instead of being dropped silently.

  ## Deactivation-status statement (AC5)

  PROVENANCE (historical, not current decision authority):
  A tenant with `status: :inactive` rejects a subsequent authenticated
  request from that tenant's own (non-PLATFORM_ADMIN) caller with `403
  tenant_inactive`, checked in `Letflow.Plugs.TenantStatus` before the
  request reaches any sub-router — for every HTTP method, not only writes,
  since a read against a deactivated tenant is exactly as much an
  unauthorized operation as a write is; gating only writes would leave a
  readable hole in the deactivation guarantee (checked historically at
  `src/identity/service.zig:133-151` and
  `src/api/middleware/auth.zig:1663-1674`). PLATFORM_ADMIN callers are
  exempt from this check, consistent with their platform-wide administrative
  scope (`service.zig:138`,
  `auth.zig:1663`).

  ## Ordering guarantee (design §6.1)

  Every handler calls `Letflow.Api.Authorization.evaluate_access/2` against
  the endpoint's `:TenantsManage` policy key **before any `Repo` call of any
  kind** — there is no "Step 1 — scoped prefix" here at all (unlike
  `Letflow.Routers.Identity`), because there is no tenant to `:prefix`-scope
  by. A `Deny403` decision returns immediately; no read or write happens on
  that path.

  ## Response allowlist (design §8)

  `tenant_map/1` is a hand-built map with exactly nine keys (six core fields plus
  REQ-442's PLATFORM_ADMIN-only `login_disclosure_mode`, REQ-469's `tenant_type`, and
  `idp_realm_id`) named in its own @doc — never a `Jason.Encoder` derivation over
  `%Letflow.Identity.Tenant{}`. `idp_realm_id` was deliberately excluded originally
  (design's own OQ-6), but infra found it null in the POST response while the row had
  it set (T-2048); it is now included so callers can confirm the value that was stored.

  The PLATFORM_ADMIN detail read (`GET /tenants/:slug`) carries ONE key more: the
  address of the tenant's first administrator (`admin_email`, value or null), so the
  confirm step of the row action "resend invitation / reset first administrator" can
  name it (T-4484). The list answer does not carry it — one read per row — and the
  other four routes answer with the nine keys of `tenant_map/1` alone.

  ## Judgment calls confirmed here (design §9)

  * **OQ-2** — re-deactivating an already-`:inactive` tenant (or
    reactivating an already-`:active` one) is a no-op success, not an
    `:invalid_transition` error — confirmed; see
    `Letflow.Identity.deactivate_tenant/1`'s @doc.
  * **OQ-3** — `POST .../deactivate` and `.../reactivate` take no request
    body; `conn.body_params` is ignored on both.
  * **OQ-5** — no compensating rollback if `TenantProvisioning.provision_tenant_schema/1`
    or `TenantProvisioning.replay_migrations/2` fails after the tenant row is
    already committed. Left open per the design's own instruction; a
    caller sees a `500` in that case (`Response.internal_error/1`) and a
    `tenants` row with no matching schema — an operationally recoverable
    partial state, not silently retried or rolled back here.
    Followed up as ISS-0230/GH#468, resolved by scoping the recovery path into
    `REQ-076` (tenant onboarding) rather than building it here. The rollback
    stays absent from THIS route deliberately (T-3233 added the compensation of
    the registration chain, `Letflow.PlatformFunctions.CreationCompensation`; this
    route has no chain, and recovery stays `recover_provisioning/1`) — adding one makes the state *worse*, since
    deleting the `tenants` row after `provision_tenant_schema/1` already
    succeeded orphans a real Postgres schema. "Operationally recoverable" is
    now a measured claim rather than an assumption: re-invoking both
    primitives with the same `tenant_id` converges the state, and
    `tenant_schemas.migrations_applied_at IS NULL` identifies affected
    tenants. See `Letflow.TenantProvisioning`'s moduledoc section "No
    reconciliation path for a half-provisioned tenant" for the full
    procedure and the obligation REQ-076 inherits.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Error
  alias Letflow.Api.Pagination
  alias Letflow.Api.Response
  alias Letflow.Api.TenantTarget
  alias Letflow.Api.Validation
  alias Letflow.Api.Validation.FieldConstraint
  alias Letflow.Definitions.Promotion
  alias Letflow.Definitions.PromotionAccess
  alias Letflow.EventStore.PlatformEvents
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformProcesses.RouteStart
  alias Letflow.PlatformTenant
  alias Letflow.Scripts
  alias Letflow.TenantFirstAdminReset
  alias Letflow.TenantProvisioning

  @tenants_cursor_prefix "T:"

  authz_post "/", :TenantsManage do
    handle_create(conn)
  end

  authz_get "/", :TenantsManage do
    handle_list(conn)
  end

  authz_get "/:slug", :TenantsManage do
    handle_get(conn, conn.params["slug"])
  end

  authz_patch "/:slug", :TenantsManage do
    handle_patch(conn, conn.params["slug"])
  end

  authz_post "/:slug/deactivate", :TenantsManage do
    handle_deactivate(conn, conn.params["slug"])
  end

  authz_post "/:slug/purge", :TenantsManage do
    handle_purge(conn, conn.params["slug"])
  end

  authz_post "/:slug/reactivate", :TenantsManage do
    handle_reactivate(conn, conn.params["slug"])
  end

  # GH 2534 PR 7b-2a (decision 0053 D7, design gh2534-7b2a-script-policy.md section 9.2): the
  # operator's view of a tenant's script policy and its PLATFORM kill-switch latch.
  authz_get "/:slug/script-policy", :TenantsManage do
    handle_get_script_policy(conn, conn.params["slug"])
  end

  authz_put "/:slug/script-policy/kill-switch", :TenantsManage do
    handle_put_script_kill_switch(conn, conn.params["slug"])
  end

  # GH 2534 PR 7b-2b (decision 0053 D6, design gh2534-7b2b-script-sod.md 6.3): the PLATFORM flag
  # allowing the tenant's `solo_audited` separation-of-duties mode (default forbidden).
  authz_put "/:slug/script-policy/solo-audited", :TenantsManage do
    handle_put_script_solo_audited(conn, conn.params["slug"])
  end

  # T-2184: platform-only company-host registration for an existing tenant.
  authz_put "/:slug/hostname", :TenantsManage do
    handle_hostname(conn, conn.params["slug"], :set)
  end

  authz_delete "/:slug/hostname", :TenantsManage do
    handle_hostname(conn, conn.params["slug"], :remove)
  end

  # REQ-077 R10 (ENV-03) -- the ONE route this requirement contributes to
  # this router (design §2.4): own-tenant TENANT scope, key :PromotionsManage
  # (ISS-0993 row 34), no longer :Unknown. `:test_tenant_id` is caller-supplied and
  # IS a cross-tenant read (design §7.9); the destination
  # (`conn.assigns.auth_context.tenant_id`, never a path/query/body value)
  # is not. R-Co's path segment is `:definition_name`; Letflow's is
  # `:process_key` -- same value, renamed to match this codebase's own
  # promotion-stack vocabulary (design §2.4).
  authz_post "/:test_tenant_id/promote/:process_key", :PromotionsManage do
    handle_promote(conn, conn.params["test_tenant_id"], conn.params["process_key"])
  end

  # T-4483: PLATFORM_ADMIN re-issues the first administrator's one-time password.
  authz_post "/:slug/first-admin/reset", :TenantsManage do
    handle_first_admin_reset(conn, conn.params["slug"])
  end

  authz_unmatched(:platform_prefix)

  defp handle_hostname(conn, slug, operation) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.get_tenant_by_slug(slug),
         prefix when is_binary(prefix) <- verified_platform_prefix(conn),
         true <-
           match?(
             {:ok, ^prefix},
             TenantProvisioning.registered_schema(conn.assigns.auth_context.tenant_id)
           ) do
      opts = [
        actor_id: conn.assigns.auth_context.user_id,
        platform_prefix: prefix,
        trace_id: conn.assigns[:trace_id]
      ]

      result =
        case operation do
          :set ->
            body = conn.body_params
            raw = if is_map(body), do: Map.get(body, "hostname")
            Letflow.TenantHosts.set_host(tenant.id, raw, opts)

          :remove ->
            Letflow.TenantHosts.remove_host(tenant.id, opts)
        end

      case result do
        {:ok, outcome, record} ->
          Response.ok(conn, %{
            tenant_id: tenant.id,
            slug: tenant.slug,
            hostname: record.hostname,
            onboarding_id: record.id,
            changed: outcome != :unchanged
          })

        {:ok, outcome} ->
          Response.ok(conn, %{
            tenant_id: tenant.id,
            slug: tenant.slug,
            hostname: nil,
            onboarding_id: nil,
            changed: outcome != :unchanged
          })

        {:error, reason} ->
          hostname_error(conn, reason)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
      _unverified_prefix -> Response.internal_error(conn)
    end
  end

  defp hostname_error(conn, reason)
       when reason in [:required, :invalid_hostname, :reserved_hostname] do
    {constraint, message} =
      case reason do
        :required -> {"required", "field is required"}
        :invalid_hostname -> {"format", "must be one label under an allowed company-host suffix"}
        :reserved_hostname -> {"reserved", "is reserved"}
      end

    error = %Letflow.Api.Validation.FieldError{
      field: "hostname",
      constraint: constraint,
      message: message
    }

    Response.send_problem(conn, Validation.problem([error]))
  end

  defp hostname_error(conn, :not_found), do: Response.not_found(conn)
  defp hostname_error(conn, :tenant_purged), do: Response.conflict(conn, "tenant was purged")

  defp hostname_error(conn, :not_provisioned),
    do: Response.conflict(conn, "tenant is not provisioned")

  defp hostname_error(conn, :hostname_taken),
    do: Response.conflict(conn, "hostname already bound")

  defp hostname_error(conn, :ambiguous_host),
    do: Response.conflict(conn, "tenant has more than one host; remove them first")

  defp hostname_error(conn, _audit_failed_or_internal), do: Response.internal_error(conn)

  # ── POST /tenants (design §7.1, AC4, AC7) ───────────────────────────────

  @create_schema [
    %FieldConstraint{
      name: "slug",
      required: true,
      type: :string,
      reject_empty_string: true,
      min_length: 1,
      max_length: 255
    },
    %FieldConstraint{
      name: "display_name",
      required: true,
      type: :string,
      reject_empty_string: true,
      min_length: 1,
      max_length: 255
    },
    %FieldConstraint{
      name: "idp_realm_id",
      required: false,
      type: :string,
      reject_empty_string: true,
      min_length: 1,
      max_length: 255
    },
    %FieldConstraint{
      name: "tenant_type",
      required: false,
      type: :string,
      allowed_values: ["test", "production"]
    }
  ]

  # T-2704 (pilot gap G17b): the route does not create or provision. It starts the active
  # `platform.register_tenant` definition (the ONE start function) and answers 202 with the
  # instance id. A slug that is taken is still a 409 before anything starts.
  defp handle_create(conn) do
    case Validation.validate(@create_schema, conn.body_params) do
      {:errors, field_errors} ->
        Response.send_problem(conn, Validation.problem(field_errors))

      {:ok, attrs} ->
        slug = Map.fetch!(attrs, "slug")

        form = %{
          slug: slug,
          name: Map.fetch!(attrs, "display_name"),
          realm_id: Map.get(attrs, "idp_realm_id"),
          tenant_type: Map.get(attrs, "tenant_type")
        }

        cond do
          # A v1 registration definition has no tenant_type input: a value that would be dropped
          # silently is refused instead, before the replay check. On v2 it reaches the row.
          Map.has_key?(attrs, "tenant_type") and
              not Letflow.PlatformProcesses.register_tenant_accepts_tenant_type?() ->
            Response.unprocessable(
              conn,
              "tenant_type is not supported by the registration process"
            )

          # A replay of an existing start is answered by the engine BEFORE any state precheck.
          RouteStart.started?(form) ->
            RouteStart.respond(conn, form)

          match?({:ok, _tenant}, Identity.get_tenant_by_slug(slug)) ->
            Response.conflict(conn, "slug already exists")

          true ->
            RouteStart.respond(conn, form)
        end
    end
  end

  # ── GET /tenants (design §6.2, AC1) ─────────────────────────────────────

  defp handle_list(conn) do
    conn = fetch_query_params(conn)
    query = conn.query_params

    with {:ok, raw_page_size} <- Pagination.parse_page_size_param(Map.get(query, "page_size")),
         {:ok, page_size} <- Pagination.validate_page_size(raw_page_size),
         {:ok, cursor} <-
           parse_cursor_param(Map.get(query, "cursor"), cursor_prefix(Map.get(query, "sort"))) do
      search = non_empty(Map.get(query, "search"))

      with {:ok, status} <- parse_status_param(Map.get(query, "status")),
           {:ok, sort} <- parse_sort_params(Map.get(query, "sort"), Map.get(query, "direction")) do
        list_page(conn, %{
          search: search,
          cursor: cursor,
          page_size: page_size,
          status: status,
          sort: sort
        })
      else
        {:invalid, field, allowed} -> invalid_list_param(conn, field, allowed)
      end
    else
      {:error, :invalid_page_size} ->
        Response.bad_request(conn, "invalid page_size")

      {:error, :page_size_too_large} ->
        Response.bad_request(conn, "page_size out of range")

      {:error, :invalid_cursor} ->
        Response.bad_request(conn, "invalid cursor")
    end
  end

  @sort_columns %{
    "display_name" => :display_name,
    "slug" => :slug,
    "idp_realm" => :idp_realm_id,
    "status" => :status,
    "created" => :inserted_at
  }

  defp parse_status_param(nil), do: {:ok, nil}

  defp parse_status_param(raw) when is_binary(raw) do
    case String.downcase(raw) do
      "active" -> {:ok, :active}
      "inactive" -> {:ok, :inactive}
      _ -> {:invalid, "status", "active, inactive"}
    end
  end

  defp parse_status_param(_other), do: {:invalid, "status", "active, inactive"}

  defp parse_sort_params(nil, nil), do: {:ok, nil}

  defp parse_sort_params(nil, direction) when is_binary(direction),
    do: {:invalid, "sort", "required with direction"}

  defp parse_sort_params(sort, direction) when is_binary(sort) do
    with {:ok, column} <- Map.fetch(@sort_columns, sort) |> or_invalid("sort"),
         {:ok, dir} <- parse_direction(direction) do
      {:ok, {column, dir}}
    end
  end

  defp parse_sort_params(_other, _direction), do: {:invalid, "sort", sort_allowed()}

  defp or_invalid({:ok, _} = ok, _field), do: ok
  defp or_invalid(:error, "sort"), do: {:invalid, "sort", sort_allowed()}

  defp sort_allowed, do: @sort_columns |> Map.keys() |> Enum.sort() |> Enum.join(", ")

  defp parse_direction(nil), do: {:ok, :asc}

  defp parse_direction(raw) when is_binary(raw) do
    case String.downcase(raw) do
      "asc" -> {:ok, :asc}
      "desc" -> {:ok, :desc}
      _ -> {:invalid, "direction", "asc, desc"}
    end
  end

  defp parse_direction(_other), do: {:invalid, "direction", "asc, desc"}

  defp invalid_list_param(conn, field, allowed) do
    error = %Letflow.Api.Validation.FieldError{
      field: field,
      constraint: "enum",
      message: "must be one of: #{allowed}"
    }

    Response.send_problem(conn, Validation.problem([error]))
  end

  defp list_page(conn, params) do
    # A valid-prefix cursor with a malformed tail is `{:error, :invalid_cursor}`
    # from Identity (GH 2747); mapped to the same 400 as a bad prefix here.
    case Identity.list_tenants(params) do
      {:ok, %{tenants: tenants, next_cursor: next_cursor}} ->
        page =
          tenants
          |> Enum.map(&tenant_map/1)
          |> Pagination.page_response(next_cursor)
          |> Map.from_struct()
          |> Map.put(:applied, applied_map(params))

        Response.ok(conn, page)

      {:error, :invalid_cursor} ->
        Response.bad_request(conn, "invalid cursor")
    end
  end

  defp applied_map(%{status: status, sort: sort}) do
    {col, dir} = sort || {nil, nil}
    name = Enum.find_value(@sort_columns, fn {k, v} -> if v == col, do: k end)

    %{
      status: status && Atom.to_string(status),
      sort: name,
      direction: dir && Atom.to_string(dir)
    }
  end

  # A sorted listing pages by offset ("O:" cursors, see `Identity.list_tenants/1`);
  # the default listing keeps its keyset ("T:") cursors.
  defp cursor_prefix(nil), do: @tenants_cursor_prefix
  defp cursor_prefix(_sort), do: "O:"

  defp parse_cursor_param(nil, _prefix), do: {:ok, nil}

  defp parse_cursor_param(raw, prefix) when is_binary(raw) do
    case Pagination.decode_cursor(raw, prefix, byte_size(prefix)) do
      {:ok, %Pagination.Cursor{} = cursor} ->
        {:ok, cursor}

      {:error, _invalid_base64_or_wrong_endpoint_or_expired_or_invalid_cursor} ->
        {:error, :invalid_cursor}
    end
  end

  defp non_empty(nil), do: nil
  defp non_empty(""), do: nil
  defp non_empty(value) when is_binary(value), do: value

  # ── GET /tenants/:slug (design §6.3) ─────────────────────────────────────

  defp handle_get(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.get_tenant_by_slug(slug) do
      # T-4484: the platform administrator names the administrator address in the confirm step of
      # the row action, so the detail read carries it (the list answer does not: one read per row).
      Response.ok(conn, Map.put(tenant_map(tenant), "admin_email", first_admin_email(tenant.id)))
    else
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # T-4484: the address of the tenant's first administrator, or nil when the tenant has none on
  # record (or was never provisioned). The same read the reset action itself uses.
  defp first_admin_email(tenant_id) do
    case TenantFirstAdminReset.first_admin_email(tenant_id) do
      {:ok, email} -> email
      {:error, :no_first_admin} -> nil
    end
  end

  # ── PATCH /tenants/:slug (design §6.4) ──────────────────────────────────

  @patch_schema [
    %FieldConstraint{
      name: "display_name",
      required: false,
      type: :string,
      reject_empty_string: true,
      min_length: 1,
      max_length: 255
    },
    %FieldConstraint{
      name: "login_disclosure_mode",
      required: false,
      type: :string,
      allowed_values: ["uniform_plus_email", "redirect_single"]
    },
    %FieldConstraint{
      name: "tenant_type",
      required: false,
      type: :string,
      allowed_values: ["test", "production"]
    }
  ]

  defp handle_patch(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, existing} <- Identity.get_tenant_by_slug(slug),
         :ok <- not_purged(existing) do
      case Validation.validate(@patch_schema, conn.body_params) do
        {:errors, field_errors} ->
          Response.send_problem(conn, Validation.problem(field_errors))

        {:ok, attrs} ->
          opts = [
            actor_id: conn.assigns.auth_context.user_id,
            platform_prefix: verified_platform_prefix(conn),
            trace_id: conn.assigns[:trace_id]
          ]

          case Identity.patch_tenant(slug, attrs, opts) do
            {:ok, tenant} -> Response.ok(conn, tenant_map(tenant))
            {:error, %Ecto.Changeset{}} -> Response.unprocessable(conn, "validation failed")
            {:error, :not_found} -> Response.not_found(conn)
            {:error, :audit_failed} -> Response.internal_error(conn)
          end
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, :tenant_purged} -> Response.conflict(conn, "tenant was purged")
    end
  end

  # REQ-580: the kept tenants row of a purged tenant stays as the purge left it.
  defp not_purged(%{id: id}) do
    if Identity.tenant_purged?(id), do: {:error, :tenant_purged}, else: :ok
  end

  # ISS-1032 / GH 2351: the platform chain's schema comes from ONE accessor and must equal the schema
  # of the caller's database-resolved tenant (as Letflow.Routers.Onboarding's realm bind does). A
  # mismatch or an unconfigured platform tenant yields nil: a login_disclosure_mode change then
  # answers the fixed 500 with nothing written (Identity.patch_tenant/3 fails closed); a patch that
  # needs no audit is unaffected.
  defp verified_platform_prefix(conn) do
    with {:ok, platform_prefix} <- PlatformTenant.platform_prefix(),
         {:ok, caller_prefix} <-
           TenantProvisioning.schema_name_for_tenant(conn.assigns.auth_context.tenant_id),
         true <- platform_prefix == caller_prefix do
      platform_prefix
    else
      _error_or_mismatch -> nil
    end
  end

  # ── GET/PUT /tenants/:slug/script-policy (GH 2534 7b-2a section 9.2) ───
  #
  # Order (both): authorize_target_tenant/2, the tenant by slug, then its PROVISIONED schema
  # (any failure: the plain 404). The responses are `platform_policy_map/1` only: never the
  # tenant admin's reason or user id (P10, SEC F2, 0046 D4).

  defp handle_get_script_policy(conn, slug) do
    with {:ok, _tenant, prefix} <- script_policy_target(conn, slug) do
      case Scripts.Policy.get(prefix) do
        {:ok, policy} -> Response.ok(conn, platform_policy_map(policy))
        # A provisioned tenant without its policy row is a provisioning defect (design 6.1).
        {:error, :not_found} -> Response.internal_error(conn)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  defp handle_put_script_kill_switch(conn, slug) do
    case script_policy_target(conn, slug) do
      {:ok, tenant, prefix} ->
        case Scripts.Policy.set_platform_kill_switch(
               prefix,
               tenant.id,
               conn.body_params["on"],
               conn.body_params["reason"],
               script_operator(conn)
             ) do
          {:ok, policy} ->
            Response.ok(conn, platform_policy_map(policy))

          {:error, :api_token_not_allowed} ->
            Response.forbidden(conn, "api_token_not_allowed")

          {:error, code} when code in [:invalid_reason, :invalid_state] ->
            Response.unprocessable(conn, Atom.to_string(code))

          # :policy_missing (a provisioned tenant without its policy row, a provisioning
          # defect, as the GET), :audit_failed or anything unexpected: 500, nothing written.
          {:error, _policy_missing_audit_failed_or_unexpected} ->
            Response.internal_error(conn)
        end

      {:error, :not_found} ->
        Response.not_found(conn)
    end
  end

  # 7b-2b (design 6.3): handler order and error mapping exactly as the kill-switch handler.
  defp handle_put_script_solo_audited(conn, slug) do
    case script_policy_target(conn, slug) do
      {:ok, tenant, prefix} ->
        case Scripts.Policy.set_platform_solo_audited(
               prefix,
               tenant.id,
               conn.body_params["allowed"],
               conn.body_params["reason"],
               script_operator(conn)
             ) do
          {:ok, policy} ->
            Response.ok(conn, platform_policy_map(policy))

          {:error, :api_token_not_allowed} ->
            Response.forbidden(conn, "api_token_not_allowed")

          {:error, code} when code in [:invalid_reason, :invalid_state] ->
            Response.unprocessable(conn, Atom.to_string(code))

          # :policy_missing, :audit_failed or anything unexpected: 500, nothing written.
          {:error, _policy_missing_audit_failed_or_unexpected} ->
            Response.internal_error(conn)
        end

      {:error, :not_found} ->
        Response.not_found(conn)
    end
  end

  defp script_operator(conn) do
    %{
      user_id: conn.assigns.auth_context.user_id,
      credential: Map.get(conn.assigns.auth_context, :credential),
      trace_id: conn.assigns[:trace_id],
      platform_prefix: verified_platform_prefix(conn)
    }
  end

  defp script_policy_target(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.get_tenant_by_slug(slug),
         {:ok, prefix} <- TenantProvisioning.registered_schema(tenant.id) do
      {:ok, tenant, prefix}
    else
      _not_found_or_unprovisioned -> {:error, :not_found}
    end
  end

  # Allowlist (exact key set, SEC F2): the tenant latch's on/off and time only. 7b-2b (S10,
  # SEC F4): plus the PLATFORM-owned solo flag only; never the declared or effective sod.
  defp platform_policy_map(%Scripts.ScriptPolicy{} = policy) do
    %{
      "solo_audited" => %{
        "allowed" => policy.platform_solo_audited_allowed,
        "set_at" => policy.platform_solo_audited_set_at,
        "reason" => policy.platform_solo_audited_reason
      },
      "kill_switch_on" => Scripts.ScriptPolicy.effective?(policy),
      "platform" => %{
        "on" => policy.platform_kill_switch,
        "set_at" => policy.platform_kill_switch_set_at,
        "reason" => policy.platform_kill_switch_reason
      },
      "tenant" => %{
        "on" => policy.tenant_kill_switch,
        "set_at" => policy.tenant_kill_switch_set_at
      }
    }
  end

  # ── POST /tenants/:slug/deactivate and /reactivate (design §6.5) ───────
  #
  # OQ-3: bodyless -- conn.body_params ignored on both.

  defp handle_deactivate(conn, slug) do
    case TenantTarget.authorize_target_tenant(conn, slug) do
      :ok -> deactivate(conn, slug)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  defp deactivate(conn, slug) do
    case Identity.deactivate_tenant(slug) do
      {:ok, tenant} ->
        # ISS-0437 / GH 2534 / GH 3252: evict the tenant from admission and stop its realm provider
        # (one function, shared with the provisioner's suspend/expire; see Letflow.TenantLifecycle).
        :ok = Letflow.TenantLifecycle.release_runtime(tenant)
        Response.ok(conn, tenant_map(tenant))

      {:error, :not_found} ->
        Response.not_found(conn)

      # INV-10: the configured platform tenant can never be deactivated; the
      # guard lives in Identity.set_tenant_status/2 (row unchanged). Fixed
      # message, no ids.
      {:error, :platform_tenant_protected} ->
        Response.conflict(conn, "the platform tenant cannot be deactivated")

      {:error, %Ecto.Changeset{}} ->
        Response.unprocessable(conn, "validation failed")
    end
  end

  defp handle_reactivate(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.reactivate_tenant(slug) do
      Response.ok(conn, tenant_map(tenant))
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, :tenant_purged} -> Response.conflict(conn, "tenant was purged")
      {:error, %Ecto.Changeset{}} -> Response.unprocessable(conn, "validation failed")
    end
  end

  # REQ-580 criterion 7b: PLATFORM_ADMIN purge of a deactivated tenant past its retention. Bodyless;
  # the target is the path slug only (INV-1). Unknown slug, platform tenant and a tenant without a
  # lifecycle row are the one 404.
  defp handle_purge(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.get_tenant_by_slug(slug) do
      case Letflow.TenantPurge.purge(tenant.id, :platform_admin,
             actor_id: conn.assigns.auth_context.user_id
           ) do
        {:ok, _outcome} ->
          Response.ok(conn, %{
            tenant_id: tenant.id,
            status: "deleted",
            purged_at: Letflow.TenantPurge.marker(tenant.id)
          })

        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :not_eligible} ->
          Response.conflict(conn, "not_eligible")

        {:error, :purge_failed} ->
          Response.internal_error(conn)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # PROVENANCE (historical, not current decision authority):
  # ── POST /tenants/:test_tenant_id/promote/:process_key -- REQ-077 R10 ──
  #
  # No request body (R-Co's promotion.zig parses none, design §8.4) --
  # conn.body_params ignored. `target_tenant_id` is
  # conn.assigns.auth_context.tenant_id -- never a path/query/body value
  # (design §7.7, INV-1): the destination of this irreversible write is
  # structurally uninfluenceable by the request.

  defp handle_promote(conn, test_tenant_id, process_key) do
    # ISS-0993 row 34 / design section 8: BEFORE any read of the source tenant
    # (no existence oracle, no schema touched), a non-operator may name only
    # its OWN tenant as the source; anything else (another tenant, a
    # nonexistent or malformed id, a slug) is the same zero-detail 404.
    case TenantTarget.authorize_target_tenant(conn, test_tenant_id) do
      :ok -> do_promote(conn, test_tenant_id, process_key)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  defp do_promote(conn, test_tenant_id, process_key) do
    actor_id = conn.assigns.auth_context.user_id
    target_tenant_id = conn.assigns.auth_context.tenant_id

    result =
      Promotion.promote_active_definition(
        actor_id,
        test_tenant_id,
        target_tenant_id,
        process_key,
        activator: Letflow.Api.Context.activator(conn),
        permission_checker: PromotionAccess.checker_for(conn.assigns.auth_context),
        event_appender: &PlatformEvents.append_definition_promoted/2
      )

    render_promote(conn, result)
  end

  defp render_promote(conn, {:ok, result}), do: Response.created(conn, promote_map(result))

  # T-3014: refused, no state change; the audit row goes to the caller's own tenant schema.
  defp render_promote(conn, {:error, :module_owned_definition}) do
    case Letflow.TenantProvisioning.schema_name_for_tenant(conn.assigns.auth_context.tenant_id) do
      {:ok, prefix} ->
        key = conn.path_params |> Map.get("process_key", "") |> to_string()

        Letflow.Definitions.record_refused_attempt(
          "definition.promote",
          binary_part(key, 0, min(64, byte_size(key))),
          prefix: prefix,
          actor_id: conn.assigns.auth_context.user_id
        )

      _ ->
        :ok
    end

    Response.conflict(conn, "a module-owned definition cannot be changed by a tenant")
  end

  defp render_promote(conn, {:error, :forbidden}),
    do: Response.forbidden(conn, "insufficient permissions")

  defp render_promote(conn, {:error, :invalid_promotion_source}),
    do:
      Response.send_problem(
        conn,
        Error.invalid_promotion_source("source_tenant_id must name a test tenant")
      )

  defp render_promote(conn, {:error, :source_definition_missing}), do: Response.not_found(conn)

  # test_tenant_id is exactly the kind of caller-supplied id INV-5 is about
  # -- 404, not 422, so a prober cannot distinguish "does not exist" from
  # "exists but you cannot promote from it" (design §7.7).
  defp render_promote(conn, {:error, :invalid_tenant_id}), do: Response.not_found(conn)

  defp render_promote(conn, {:error, {:conflicts, details}}),
    do:
      Response.send_problem(
        conn,
        Error.promotion_conflict("target tenant has advanced past base_version", details)
      )

  defp render_promote(conn, {:error, :duplicate_version}),
    do: Response.conflict(conn, "the target version already exists in the target tenant")

  # GH #2587 PR A1b (REVIEWER F1 on the A1b gate): the review-free promotion reaches the same
  # activation checks as the review path (Promotion.do_promote_definition/7 ->
  # write_target_definition/5), so it answers both refusals with the same 422 bodies as
  # POST /promotions/:id/apply instead of a 500.
  defp render_promote(conn, {:error, {:script_binding_invalid, node_id, reason}}),
    do: Response.script_binding_invalid(conn, node_id, reason)

  defp render_promote(conn, {:error, {:expression_references_reserved_variable, references}}),
    do: Response.expression_references_reserved_variable(conn, references)

  # GH #2587 PR B1 (F2): the promoting principal is not a user of the target tenant.
  defp render_promote(conn, {:error, :entity_write_activator_not_in_target_tenant}),
    do: Response.entity_write_activator_not_in_target_tenant(conn)

  # GH #2587 PR B1: the promoted graph's entity_writes were refused in the target tenant.
  defp render_promote(conn, {:error, {:entity_writes_invalid, violations}}),
    do: Response.entity_writes_invalid(conn, violations)

  defp render_promote(conn, {:error, {:platform_calls_invalid, violations}}),
    do: Response.platform_calls_invalid(conn, violations)

  # T-2592 (pilot gap G4; the file channel of T-2596, pilot gap G12): the promoted
  # graph's NOTIFICATION step was refused in the target tenant.
  defp render_promote(conn, {:error, {:notify_calls_invalid, violations}}),
    do: Response.notify_calls_invalid(conn, violations)

  # T-2597 (pilot gap G14): a destination is not on the TARGET tenant's allow-list.
  defp render_promote(conn, {:error, {:outbound_destinations_invalid, violations}}),
    do: Response.outbound_destinations_invalid(conn, violations)

  # T-2594 (pilot gap G13): the promoted graph's TYPED STEP MAPPING was refused in the
  # target tenant (a declared read or write the target definition does not declare).
  defp render_promote(conn, {:error, {:step_mappings_invalid, violations}}),
    do: Response.step_mappings_invalid(conn, violations)

  # G-14 (the refusal-mapping matrix): the review-free promotion reaches the
  # same activation checks as the review path, and every one of them may
  # refuse. The refusals are the tenant's own graph, so they are 422 -- never
  # the catch-all's 500.
  defp render_promote(conn, {:error, {:start_permission_invalid, violation}}),
    do: Response.start_permission_invalid(conn, violation)

  # T-3463: the promoted graph carries a route attribute (`endpoint`, `service_id`,
  # `script_key`) on a SUB_PROCESS node, which it must not carry -- a child is reached
  # by its `definition_name` and routes nothing.
  defp render_promote(conn, {:error, {:sub_process_routes_invalid, violations}}),
    do: Response.sub_process_routes_invalid(conn, violations)

  defp render_promote(conn, {:error, {:definition_entry_invalid, violations}}),
    do: Response.definition_entry_invalid(conn, violations)

  defp render_promote(conn, {:error, {:definition_test_cases_failed, failures}}),
    do: Response.test_cases_failed(conn, failures)

  defp render_promote(conn, {:error, {:definition_test_cases_invalid, reason}}),
    do: Response.test_cases_invalid(conn, reason)

  defp render_promote(conn, {:error, :graph_structure_invalid}),
    do: Response.unprocessable(conn, "definition graph is not well-formed")

  defp render_promote(conn, {:error, _other}), do: Response.internal_error(conn)

  # PROVENANCE (historical, not current decision authority):
  # Exactly 4 keys (design §7.7), ported from promotion.zig:70-91.
  # `warnings` is always `[]` -- R-Co populates it from a semantic gate
  # (runSemanticGateOnSource) this codebase does not port (OQ-6); the key
  # stays so the shape is R-Co-compatible and a later requirement can
  # populate it without a breaking change.
  @doc false
  @spec promote_map(map()) :: map()
  defp promote_map(result) do
    %{
      "definition_id" => result.definition_id,
      "version" => result.version,
      "status" => Atom.to_string(result.status),
      "warnings" => []
    }
  end

  # ── Response allowlist (design §8) ──────────────────────────────────────

  @doc false
  # Exactly 9 keys, hand-built -- never a Jason.Encoder derivation over the
  # full %Tenant{} struct. `idp_realm_id` is included (T-2048: infra found it
  # null in the POST response while the row had it set; see moduledoc for history).
  # `login_disclosure_mode` (REQ-442) is PLATFORM_ADMIN-only here; this is the one
  # shaper allowed to carry it (INV-2). `tenant_type` (REQ-469) is a closed
  # two-value enumeration.
  @spec tenant_map(Tenant.t()) :: map()
  defp tenant_map(%Tenant{} = tenant) do
    %{
      "id" => tenant.id,
      "slug" => tenant.slug,
      "display_name" => tenant.display_name,
      "status" => Atom.to_string(tenant.status),
      "idp_realm_id" => tenant.idp_realm_id,
      "login_disclosure_mode" => tenant.login_disclosure_mode,
      "tenant_type" => tenant.tenant_type,
      "inserted_at" => iso8601(tenant.inserted_at),
      "updated_at" => iso8601(tenant.updated_at)
    }
  end

  # Matches Letflow.Routers.Identity's own user_map/1 convention exactly
  # (ISO 8601 via DateTime.to_iso8601/1 over the NaiveDateTime-as-UTC
  # assumption already established elsewhere in this codebase).
  defp iso8601(%NaiveDateTime{} = naive) do
    naive
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.to_iso8601()
  end

  # T-4483: the answer carries the new one-time password unless it was mailed (never logged, never audited).
  defp handle_first_admin_reset(conn, slug) do
    with :ok <- TenantTarget.authorize_target_tenant(conn, slug),
         {:ok, tenant} <- Identity.get_tenant_by_slug(slug) do
      case TenantFirstAdminReset.run(
             tenant,
             conn.assigns.auth_context.user_id,
             conn.assigns[:trace_id]
           ) do
        {:ok, %{mail: mail, password: password, admin_email: admin_email}} ->
          Response.ok(conn, %{
            tenant_id: tenant.id,
            mail: Atom.to_string(mail),
            one_time_password: password,
            admin_email: admin_email
          })

        {:error, :not_found} ->
          Response.not_found(conn)

        {:error, :no_first_admin} ->
          Response.conflict(conn, "no_first_administrator_on_record")

        {:error, :first_admin_unknown} ->
          Response.conflict(
            conn,
            "no first administrator on record at the provisioner: use infra"
          )

        {:error, :not_configured} ->
          Response.service_unavailable(conn, "the tenant provisioner is not configured")

        {:error, :provisioner_failed} ->
          Response.service_unavailable(
            conn,
            "the tenant provisioner could not reset the password"
          )

        {:error, :audit_failed} ->
          Response.internal_error(conn)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
    end
  end
end
