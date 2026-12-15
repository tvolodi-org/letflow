defmodule Letflow.Routers.TenantRoleGrants do
  @moduledoc """
  T-1570 (D-097) -- the per-tenant grant switch, mounted at `/tenant/role-grants` by
  `Letflow.Plugs.ApiPipeline`.

  T-4555 (owner D-276 point 1, 14 Dec 2026) generalises it from "the STOREKEEPER's asset access"
  to the normal model: the tenant administrator grants a permission to a ROLE, and every user who
  holds that role gets it.

    * `GET /` (`:RoleGrantsRead`)  -> `{"roles": {"TASK_WORKER": ["HrAccess"]},
      "grantable": {"TASK_WORKER": ["HrAccess"], ...}}`; `grantable` names, per role, the
      permissions the tenant may switch on (the HR permissions only when the `hr` module is
      installed), `roles` the stored ones;
    * `PUT /` (`:RoleGrantsManage`) -> body `{"role": "TASK_WORKER", "permissions": ["HrAccess"]}`,
      a whole-list replace for that role (`[]` switches the role's grants off); an atom outside
      the closed list is 422, a role that may not be granted anything (a platform role included)
      is 422 too.

  Both keys map to the existing `:UsersGroupsRolesManage`, which must be held TENANT-WIDE by an
  interactive credential (an API token is refused). The tenant is `scoped_opts[:prefix]` only
  (INV-1); the route takes no tenant identifier. The data lives in `Letflow.Api.TenantGrants`.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Authorization
  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Api.TenantGrants
  alias Letflow.Identity.ScopedGrants

  authz_get "/", :RoleGrantsRead do
    with_admin(conn, fn conn ->
      Response.ok(conn, body(prefix(conn)))
    end)
  end

  authz_put "/", :RoleGrantsManage do
    with_admin(conn, fn conn -> handle_put(conn) end)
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

  defp handle_put(conn) do
    params = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case TenantGrants.role_from_string(Map.get(params, "role")) do
      nil ->
        Response.unprocessable(conn, "invalid_grants")

      role ->
        permissions = Map.get(params, "permissions")

        if is_list(permissions) and Enum.all?(permissions, &is_binary/1) do
          actor = ScopedGrants.actor_from_conn(conn)

          case TenantGrants.put_role(prefix(conn), role, permissions, actor) do
            {:ok, saved} -> Response.ok(conn, body(prefix(conn), role, saved))
            {:error, :invalid_grants} -> Response.unprocessable(conn, "invalid_grants")
            {:error, :not_installed} -> Response.not_found(conn)
            {:error, _server_fault} -> Response.internal_error(conn)
          end
        else
          Response.unprocessable(conn, "invalid_grants")
        end
    end
  end

  # The stored grants and the closed set the tenant may switch on. `grantable` is narrowed to the
  # modules the tenant has installed, so the HR permissions appear only with the `hr` module.
  defp body(prefix, role \\ nil, saved \\ nil) do
    installed = TenantGrants.installed(prefix)
    overlay = TenantGrants.load(prefix)

    payload = %{
      "roles" => TenantGrants.roles(overlay),
      "grantable" => grantable_map(installed)
    }

    if role && saved do
      Map.put(payload, "saved", %{"role" => Atom.to_string(role), "permissions" => saved})
    else
      payload
    end
  end

  defp grantable_map(installed) do
    Enum.reduce(Authorization.grantable(), %{}, fn {role, _permissions}, acc ->
      case TenantGrants.grantable_for(role, installed) do
        list when is_list(list) and list != [] -> Map.put(acc, Atom.to_string(role), list)
        _ -> acc
      end
    end)
  end
end
