defmodule Letflow.Routers.TenantCustomRoles do
  @moduledoc """
  T-4706 (tenant-defined roles 2/3, owner decision 15 Dec 2026, standard RBAC) -- the API to manage
  a tenant's custom roles, mounted at `/tenant/custom-roles` by `Letflow.Plugs.ApiPipeline`.

    * `GET /` (`:CustomRolesRead`) -> `{"roles": [{"name", "permissions", "bound_groups"}]}`;
    * `GET /grantable` (`:CustomRolesRead`) -> `{"grantable": [{"id", "module"}]}`, the closed list
      (`Authorization.grantable_custom/0`) the card offers, with the module that owns each;
    * `POST /` (`:CustomRolesManage`) body `{"name", "permissions"}` -> 201;
    * `PUT /:name` (`:CustomRolesManage`) body `{"permissions"}`, a whole-list replace -> 200;
    * `DELETE /:name` (`:CustomRolesManage`) -> 200 with the deleted role; 409 `custom_role_in_use`
      while a group is bound, unless `?unbind=true` (the bindings go, the audit line says so).

  A group is bound to / unbound from a custom role through the EXISTING `POST /roles` and
  `POST /roles/:id/rebind` of `Letflow.Routers.Identity` (they accept a custom name since slice 1).

  Both keys map to the existing `:UsersGroupsRolesManage`, which must be held TENANT-WIDE by an
  interactive credential (the same check as `Letflow.Routers.TenantRoleGrants`). The tenant is
  `scoped_opts[:prefix]` only (INV-1). A permission outside `grantable_custom/0` is 422 naming it
  (no escalation); a built-in role name or a routing role name is refused. Bodies are built field
  by field (INV-2). Data and audit: `Letflow.Api.TenantCustomRoles`.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Authorization
  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Api.TenantCustomRoles
  alias Letflow.Api.TenantGrants
  alias Letflow.Identity.ScopedGrants

  authz_get "/", :CustomRolesRead do
    with_admin(conn, fn conn -> Response.ok(conn, %{"roles" => roles_body(prefix(conn))}) end)
  end

  authz_get "/grantable", :CustomRolesRead do
    with_admin(conn, fn conn -> Response.ok(conn, %{"grantable" => grantable_body()}) end)
  end

  authz_post "/", :CustomRolesManage do
    with_admin(conn, fn conn ->
      params = params(conn)

      case TenantCustomRoles.create(
             prefix(conn),
             Map.get(params, "name"),
             Map.get(params, "permissions"),
             ScopedGrants.actor_from_conn(conn)
           ) do
        {:ok, item} -> Response.created(conn, role_body(item, 0))
        {:error, reason} -> refuse(conn, reason)
      end
    end)
  end

  authz_put "/:name", :CustomRolesManage do
    with_admin(conn, fn conn ->
      case TenantCustomRoles.update(
             prefix(conn),
             conn.params["name"],
             Map.get(params(conn), "permissions"),
             ScopedGrants.actor_from_conn(conn)
           ) do
        {:ok, item} -> Response.ok(conn, role_body(item, bound(prefix(conn), item.name)))
        {:error, reason} -> refuse(conn, reason)
      end
    end)
  end

  authz_delete "/:name", :CustomRolesManage do
    with_admin(conn, fn conn ->
      unbind? = Plug.Conn.fetch_query_params(conn).query_params["unbind"] == "true"

      case TenantCustomRoles.delete(
             prefix(conn),
             conn.params["name"],
             ScopedGrants.actor_from_conn(conn),
             unbind: unbind?
           ) do
        {:ok, item} -> Response.ok(conn, role_body(item, 0))
        {:error, reason} -> refuse(conn, reason)
      end
    end)
  end

  authz_unmatched(:ordinary)

  defp with_admin(conn, fun) do
    with {:ok, conn} <- Scope.require_tenant_wide(conn, :UsersGroupsRolesManage),
         {:ok, conn, %{kind: :user}} <- Scope.principal_from_conn(conn) do
      fun.(conn)
    else
      _refused -> Response.forbidden(conn, "insufficient permissions")
    end
  rescue
    _error -> Response.internal_error(conn)
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

  defp params(conn), do: if(is_map(conn.body_params), do: conn.body_params, else: %{})

  defp bound(prefix, name), do: Map.get(TenantCustomRoles.bound_counts(prefix), name, 0)

  defp roles_body(prefix) do
    counts = TenantCustomRoles.bound_counts(prefix)

    prefix
    |> TenantCustomRoles.list()
    |> Enum.map(&role_body(&1, Map.get(counts, &1.name, 0)))
  end

  defp role_body(%{name: name, permissions: permissions}, bound_groups),
    do: %{"name" => name, "permissions" => permissions, "bound_groups" => bound_groups}

  defp grantable_body do
    Enum.map(Authorization.grantable_custom(), fn permission ->
      %{
        "id" => Atom.to_string(permission),
        "module" => TenantGrants.permission_module(permission)
      }
    end)
  end

  defp refuse(conn, {:permission_not_grantable, names}),
    do: Response.unprocessable_with(conn, "permission_not_grantable", %{"permissions" => names})

  defp refuse(conn, :role_not_found), do: Response.not_found(conn)
  defp refuse(conn, :role_in_use), do: Response.conflict(conn, "custom_role_in_use")
  defp refuse(conn, :name_in_use), do: Response.conflict(conn, "name_in_use")

  defp refuse(conn, reason) when reason in [:invalid_role_name, :name_is_a_built_in_role],
    do: Response.unprocessable(conn, Atom.to_string(reason))

  defp refuse(conn, :invalid_permissions), do: Response.unprocessable(conn, "invalid_permissions")
  defp refuse(conn, _other), do: Response.internal_error(conn)
end
