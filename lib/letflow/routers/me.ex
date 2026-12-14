defmodule Letflow.Routers.Me do
  @moduledoc """
  REQ-384 Part A — implements
  `lib/letflow/design/req384-tenant-switcher-cache-isolation.md` §2.2 exactly
  (a CODE-DESIGN-VALIDATOR-approved design), not a fresh design of its own.
  Mounted at `/me` by `Letflow.Plugs.ApiPipeline` (full path
  `/api/v1/me/memberships`) — the normal authenticated `/api/v1` forward
  chain every other sub-router uses, not an unauthenticated route.

  ## Route

  | Handler | Method/path | Delegates to | Permission | Response |
  |---|---|---|---|---|
  | handle_list_memberships | `GET /me/memberships` | `Letflow.Identity.list_memberships_for_subject/1` | `:MembershipsRead` | 200 |
  | handle_list_modules | `GET /me/modules` | `Letflow.Modules.Installs.list_installed/1` | `:MyModulesRead` | 200 |
  | handle_get_access | `GET /me/access` | `Letflow.Api.Authorization` (pure, per request) | `:MyAccessRead` | 200 |
  | handle_get_preferences | `GET /me/preferences` | `Letflow.UserPreferences.list/2` | `:MyAccessRead` | 200 |
  | handle_put_preferences | `PUT /me/preferences` | `Letflow.UserPreferences.put/3` | `:MyPreferencesSet` | 200 / 422 |
  | handle_list_notifications | `GET /me/notifications` | `Letflow.UserNotifications.list/3` | `:MyAccessRead` | 200 |
  | handle_read_notifications | `POST /me/notifications/read` | `Letflow.UserNotifications.mark_read/3`, `mark_all_read/2` | `:MyPreferencesSet` | 200 / 422 |
  | own report list | `GET /me/problem-reports` | `Letflow.ProblemReports.list_mine/2` | `:MyAccessRead` | 200 / 503 |
  | handle_submit_problem_report | `POST /me/problem-reports` | `Letflow.ProblemReports.submit/4` | `:MyPreferencesSet` | 201 / 422 / 429 / 503 |

  ## `GET /me/modules` (REQ-403)

  Granted to every role, including `CANDIDATE` and `AGENT_RUNNER` — unlike
  `:MembershipsRead` above, this route deliberately does NOT widen
  `CANDIDATE`'s ISS-0646 closed permission set; instead it grows that set
  by exactly one new atom, `:MyModulesRead`, via a role-agnostic
  `role_allows?/2` clause. See `lib/letflow/api/authorization.ex`'s
  `role_allows?/2` and
  `lib/letflow/design/req403-module-install-route.md` §1/§5.2 for the full
  reasoning (decided by ORCH 2026-09-24, not re-opened here). `prefix` is
  resolved only from `conn.assigns.scoped_opts` (INV-1) — no path/query/
  header value is read for tenant selection. Response body:
  `{"installed_modules": [{"module_id", "version"}, ...]}` — exactly those
  two keys per entry, no `installed_at`, no `settings`, no `id`.

  ## `GET /me/access` (REQ-449)

  The caller's own effective roles (as the server resolved them for this
  request, `PLATFORM_ADMIN` already dropped outside the platform tenant),
  every permission those roles hold in this tenant, and whether this is the
  platform tenant. Granted to every role via the role-agnostic
  `:MyAccessRead`. Computed from `conn.assigns.auth_context` on every request
  (no cache); the platform flag is recomputed from the authenticated tenant
  id, never read from the context. Hand-built body (INV-2) with exactly
  four keys, `roles`, `permissions`, `platform_tenant` and the caller's own
  `user_id` (the tenant user record the SPA cannot derive from the token);
  no tenant id, no path/query/header value is read.

  T-4411 (HR slice H1, row W3): the list also carries the caller's PER-USER
  grants (the Chief HR Officer list of the `hr` module, row B2): the SPA
  builds its menu and its page guards from this answer, so a grant that is
  only in the request edge leaves the HR screens unreachable. The caller's own
  list, read with the tenant prefix (INV-1), fail closed.

  ## `/me/preferences` (T-1389)

  The caller's own preferences (a server-side whitelist of keys, see `Letflow.UserPreferences`).
  The user id comes only from `conn.assigns.auth_context`; no route takes a user or tenant id, so
  there is no read of another user's preferences, for a tenant admin either. `PUT` merges the
  listed keys (`null` resets a key) and is all-or-nothing. Errors are 422 with fixed texts; only a
  whitelisted or well-formed key name is echoed. The key `ui.layout` is a JSON string (at most
  8192 bytes) that is stored and returned in its sanitized form.

  `GET` also returns `effective` (user value, else tenant default `ui.document_layout_default`, else
  `"row"`) and `tenant_defaults` (T-1390); the tenant id comes from the auth context only.

  ## `:MembershipsRead` permission — CANDIDATE deliberately excluded

  Design §2.2 states this route is for "any authenticated user, no extra
  role gate." `lib/letflow/api/authorization.ex` implements the same
  deliberate, flagged deviation `:HelpRead` (REQ-366) already established:
  granted to `PLATFORM_ADMIN`, `PROCESS_DESIGNER`, `PROCESS_OPERATOR`,
  `TASK_WORKER`, `AGENT_RUNNER`, `TENANT_ADMIN`, `TENANT_AUDITOR`, but **not** `CANDIDATE` — widening
  `CANDIDATE`'s ISS-0646 closed permission set is a call for
  SECURITY-REVIEWER/REVIEWER, not something silently decided here. See that
  module's moduledoc "MembershipsRead" section.

  ## Response shape (design §2.2 points 4-5)

  `{"memberships": [{"tenant_id", "tenant_slug", "tenant_display_name",
  "display_label"}, ...]}` — **always includes the caller's own current
  tenant as one entry**, prepended by this handler and never itself stored
  as a `tenant_memberships` row (a user is always a "member" of the tenant
  whose JWT authenticated this request). If an admin-granted
  `tenant_memberships` row for the caller's own home tenant also exists
  (not expected, not prevented at the DB layer either), it is de-duplicated
  here rather than rendering the home tenant twice.

  Field selection is server-side only (INV-2) — `tenant_id`/`tenant_slug`/
  `tenant_display_name`/`display_label` only, never `idp_realm_id` or any
  OIDC config. The realm/authority a client needs to silently authenticate
  against a target tenant is resolved through the existing, separate
  `GET /api/tenant-config?slug=` bootstrap route (design §2.2 point 5) —
  not this one.
  """

  use Letflow.Api.AuthorizedRouter

  require Logger

  alias Letflow.Api.Authorization
  alias Letflow.Api.HrOfficers
  alias Letflow.Api.Response
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.TenantMembership
  alias Letflow.Identity.User
  alias Letflow.Modules.Installs
  alias Letflow.Modules.TenantModule
  alias Letflow.PlatformTenant
  alias Letflow.ProblemReports
  alias Letflow.UserNotifications
  alias Letflow.UserPreferences

  # T-2195: the bare `GET /me` (what a QA helper and any client probing "who am I" calls) used to
  # fall through to `authz_unmatched`, which answers 403 for every caller, TENANT_ADMIN included.
  # It is the same answer as `GET /me/access`, under the same permission and ruling.
  authz_get "/", :MyAccessRead, scope: :self_service do
    handle_get_access(conn)
  end

  authz_get "/memberships", :MembershipsRead, scope: :self_service do
    handle_list_memberships(conn)
  end

  authz_get "/modules", :MyModulesRead, scope: :self_service do
    handle_list_modules(conn)
  end

  authz_get "/access", :MyAccessRead, scope: :self_service do
    handle_get_access(conn)
  end

  authz_get "/preferences", :MyAccessRead, scope: :self_service do
    handle_get_preferences(conn)
  end

  authz_put "/preferences", :MyPreferencesSet, scope: :self_service do
    handle_put_preferences(conn)
  end

  authz_get "/notifications", :MyAccessRead, scope: :self_service do
    handle_list_notifications(conn)
  end

  authz_post "/notifications/read", :MyPreferencesSet, scope: :self_service do
    handle_read_notifications(conn)
  end

  authz_post "/problem-reports", :MyPreferencesSet, scope: :self_service do
    handle_submit_problem_report(conn)
  end

  authz_get "/problem-reports", :MyAccessRead, scope: :self_service do
    auth = conn.assigns.auth_context
    conn = put_resp_header(conn, "cache-control", "no-store")

    case ProblemReports.list_mine(auth.tenant_id, auth.user_id) do
      {:ok, result} ->
        Response.ok(conn, result)

      {:error, :unavailable} ->
        Response.service_unavailable(conn, "Problem reports are not available.")

      {:error, _} ->
        Response.internal_error(conn)
    end
  end

  authz_unmatched(:ordinary)

  # ── POST /me/problem-reports (T-1948) ────────────────────────────────────
  # "Report a problem": the caller's own report goes to the platform company's schema, only with
  # `consent: true`. Every reporter fact comes from the auth context; ids in the body are ignored
  # (INV-10). The answer carries only `{id, number, received_at}`; the GET route reads only the caller’s own reports.

  defp handle_submit_problem_report(conn) do
    {prefix, _user_id} = preferences_identity(conn)
    {roles, permissions} = access_lists(conn)

    result =
      ProblemReports.submit(conn.assigns.auth_context, prefix, conn.body_params,
        roles: roles,
        permissions: permissions,
        trace_id: conn.assigns[:trace_id]
      )

    case result do
      {:ok, %{id: id, number: number, received_at: received_at}} ->
        Response.created(conn, %{
          "id" => id,
          "number" => number,
          "received_at" => DateTime.to_iso8601(received_at)
        })

      {:error, :consent_required} ->
        Response.unprocessable(conn, "Tick the consent box to send the report.")

      {:error, {:invalid, field}} when field in ["text", "context", "images"] ->
        Response.unprocessable(conn, "Invalid #{field}.")

      {:error, :throttled} ->
        Response.rate_limited(conn, "Too many reports. Try again later.")

      {:error, :unavailable} ->
        Response.service_unavailable(conn, "Problem reports are not available.")

      {:error, _internal} ->
        Response.internal_error(conn)
    end
  end

  # ── GET /me/notifications, POST /me/notifications/read (T-1561) ──────────
  # The caller's own in-app notification list (the bell). Prefix from scoped_opts, user id from the
  # auth context only; no tenant or user identifier in the path or body (INV-10).

  defp handle_list_notifications(conn) do
    {prefix, user_id} = preferences_identity(conn)

    %{items: items, unread_count: unread} =
      UserNotifications.list(prefix, user_id, conn.params["limit"])

    Response.ok(conn, %{"notifications" => items, "unread_count" => unread})
  end

  defp handle_read_notifications(conn) do
    {prefix, user_id} = preferences_identity(conn)

    result =
      case conn.body_params do
        %{"all" => true} -> UserNotifications.mark_all_read(prefix, user_id)
        %{"ids" => ids} -> UserNotifications.mark_read(prefix, user_id, ids)
        _ -> {:error, :invalid_ids}
      end

    case result do
      {:ok, marked} ->
        Response.ok(conn, %{
          "marked" => marked,
          "unread_count" => UserNotifications.unread_count(prefix, user_id)
        })

      {:error, :invalid_ids} ->
        Response.unprocessable(
          conn,
          "Send {\"ids\": [up to 100 notification ids]} or {\"all\": true}."
        )
    end
  end

  # ── GET/PUT /me/preferences (T-1389) ─────────────────────────────────────

  defp handle_get_preferences(conn) do
    {prefix, user_id} = preferences_identity(conn)

    case Identity.get_tenant(conn.assigns.auth_context.tenant_id) do
      {:ok, tenant} ->
        Response.ok(conn, %{
          "preferences" => UserPreferences.list(prefix, user_id),
          "effective" => UserPreferences.effective(prefix, user_id, tenant.settings),
          "tenant_defaults" => UserPreferences.tenant_defaults(tenant.settings)
        })

      _ ->
        Response.internal_error(conn)
    end
  end

  defp handle_put_preferences(conn) do
    {prefix, user_id} = preferences_identity(conn)

    case UserPreferences.put(prefix, user_id, preferences_body(conn)) do
      {:ok, preferences} -> Response.ok(conn, %{"preferences" => preferences})
      {:error, {:invalid, detail}} -> Response.unprocessable(conn, detail)
      {:error, _other} -> Response.internal_error(conn)
    end
  end

  defp preferences_identity(conn) do
    {Keyword.fetch!(conn.assigns.scoped_opts, :prefix), conn.assigns.auth_context.user_id}
  end

  defp preferences_body(conn) do
    case conn.body_params do
      %{"preferences" => prefs} -> prefs
      _ -> nil
    end
  end

  # ── GET /me/memberships (design §2.2) ───────────────────────────────────

  defp handle_list_memberships(conn) do
    %{user_id: user_id, tenant_id: home_tenant_id} = conn.assigns.auth_context
    prefix = Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

    case resolve_caller(user_id, home_tenant_id, prefix) do
      {:ok, %User{email: email}, %Tenant{} = home_tenant} ->
        # design §2.2 point 2 -- same normalization TenantMembership's own
        # write-side create_changeset/2 applies, load-bearing: a mismatch
        # would silently hide or duplicate memberships.
        subject_key = TenantMembership.normalize_subject_key(email)
        {:ok, memberships} = Identity.list_memberships_for_subject(subject_key)

        other_entries =
          memberships
          |> Enum.reject(fn %{tenant: %Tenant{id: tenant_id}} -> tenant_id == home_tenant.id end)
          |> Enum.map(&membership_json/1)

        Response.ok(conn, %{"memberships" => [home_tenant_json(home_tenant) | other_entries]})

      {:error, :not_found} ->
        Logger.warning(
          "GET /me/memberships: could not resolve the caller's own user or tenant row " <>
            "(user_id=#{user_id}, tenant_id=#{home_tenant_id})"
        )

        Response.internal_error(conn)
    end
  end

  @spec resolve_caller(String.t(), String.t(), String.t()) ::
          {:ok, User.t(), Tenant.t()} | {:error, :not_found}
  defp resolve_caller(user_id, home_tenant_id, prefix) do
    with {:ok, %User{} = user} <- Identity.get_user(user_id, prefix: prefix),
         {:ok, %Tenant{} = home_tenant} <- Identity.get_tenant(home_tenant_id) do
      {:ok, user, home_tenant}
    end
  end

  @spec home_tenant_json(Tenant.t()) :: map()
  defp home_tenant_json(%Tenant{} = tenant) do
    %{
      "tenant_id" => tenant.id,
      "tenant_slug" => tenant.slug,
      "tenant_display_name" => tenant.display_name,
      "display_label" => nil
    }
  end

  @spec membership_json(%{tenant: Tenant.t(), display_label: String.t() | nil}) :: map()
  defp membership_json(%{tenant: %Tenant{} = tenant, display_label: display_label}) do
    %{
      "tenant_id" => tenant.id,
      "tenant_slug" => tenant.slug,
      "tenant_display_name" => tenant.display_name,
      "display_label" => display_label
    }
  end

  # ── GET /me/modules (REQ-403 design §3) ─────────────────────────────────

  @spec handle_list_modules(Plug.Conn.t()) :: Plug.Conn.t()
  defp handle_list_modules(conn) do
    prefix = Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

    installed_modules =
      Installs.list_installed(prefix: prefix)
      |> Enum.map(&installed_module_json/1)

    Response.ok(conn, %{"installed_modules" => installed_modules})
  end

  # ── GET /me/access (REQ-449) ────────────────────────────────────────────

  @spec handle_get_access(Plug.Conn.t()) :: Plug.Conn.t()
  defp handle_get_access(conn) do
    auth_context = conn.assigns.auth_context
    platform_tenant? = PlatformTenant.platform_tenant?(Map.get(auth_context, :tenant_id))
    {roles, permissions} = access_lists(conn)

    Response.ok(conn, %{
      "roles" => roles,
      "permissions" => permissions,
      "platform_tenant" => platform_tenant?,
      # The caller's own tenant user record id (what task assignee refs and actor refs hold);
      # the SPA cannot derive it from the token `sub` (the IdP lookup key, not this id).
      "user_id" => Map.get(auth_context, :user_id)
    })
  end

  # The caller's effective roles and permissions as sorted string lists (shared by GET /me/access and
  # the problem report, T-1948, so the report records exactly what the SPA is shown).
  @spec access_lists(Plug.Conn.t()) :: {[String.t()], [String.t()]}
  defp access_lists(conn) do
    auth_context = conn.assigns.auth_context
    platform_tenant? = PlatformTenant.platform_tenant?(Map.get(auth_context, :tenant_id))
    roles = Authorization.effective_roles(Map.get(auth_context, :roles), platform_tenant?)

    # T-1570 (D-097): the same overlay the gate used (`Plugs.Authorize` assigns it), so this list,
    # and the sidebar built from it, cannot disagree with enforcement.
    overlay = Map.get(conn.assigns, :role_overlay, %{})

    # T-4411 (HR slice H1, row W3): the Chief HR Officer list is a per-USER grant (row B2), and the
    # SPA learns the caller's permissions from this answer alone: without the grant here the HR
    # screens of a named officer are unreachable (the menu entry stays hidden and the page guard
    # refuses). The caller's OWN list, read with the tenant prefix (INV-1); an unreadable row reads
    # as no grant (fail closed, as `Letflow.Api.HrOfficers` does). Read once per request.
    user_grants = user_grants(conn)

    permissions =
      for permission <- Authorization.permissions(),
          Authorization.has_permission_in_scope?(roles, permission, platform_tenant?, overlay) or
            role_agnostic?(permission) or
            permission in user_grants,
          do: Atom.to_string(permission)

    {
      roles |> Enum.map(&Atom.to_string/1) |> Enum.uniq() |> Enum.sort(),
      permissions |> Enum.uniq() |> Enum.sort()
    }
  end

  # The per-user grants of the caller: the Chief HR Officer's own grant (`:HrAccess`, row B2), which
  # the caller's own list of the `hr` module holds. `[]` when the request carries no tenant prefix
  # (the route is tenant-scoped, so it always does) or when the list cannot be read (fail closed).
  # The module's second per-user list (the order signers, `:HrOrdersSignRead`, H7-2) is not reported
  # here: no screen of the SPA reads it yet (the Chief HR Officer's screens are gated on `:HrAccess`).
  @spec user_grants(Plug.Conn.t()) :: [atom()]
  defp user_grants(conn) do
    user_id = get_in(conn.assigns, [:auth_context, :user_id])

    case conn.assigns[:scoped_opts] do
      opts when is_list(opts) -> HrOfficers.grants_for(user_id, Keyword.get(opts, :prefix))
      _other -> []
    end
  end

  # Held by every role (:MyModulesRead, :MyAccessRead): shown even when the caller's effective
  # role list is empty. Derived from the grant matrix, not a list kept here. Tenant scope only,
  # so a platform-scope permission is never reported through it.
  @spec role_agnostic?(atom()) :: boolean()
  defp role_agnostic?(permission) do
    Authorization.permission_scope(permission) == :tenant and
      Enum.all?(Authorization.roles(), &Authorization.role_allows?(&1, permission))
  end

  @spec installed_module_json(TenantModule.t()) :: map()
  defp installed_module_json(%TenantModule{} = tenant_module) do
    %{"module_id" => tenant_module.module_id, "version" => tenant_module.version}
  end
end
