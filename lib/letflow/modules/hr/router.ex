defmodule Letflow.Modules.Hr.Router do
  @moduledoc """
  T-4405 (HR slice H1, build task B2): the routes of module `hr`, mounted by
  `Letflow.Routers.Modules` at `/api/v1/modules/hr`.

  | Route | Permission | Ok |
  |---|---|---|
  | `GET /officers` | `:RoleGrantsManage` | 200 `{"officers": [user id, ...]}` |
  | `PUT /officers` (body `officers` list of user ids, `reason` text) | `:RoleGrantsManage` | 200 `{"officers": [...]}` |

  `:RoleGrantsManage` is the tenant administrator's; he is not an HR officer by that (design 3.1).
  422 `invalid_officers`, `invalid_reason`; 404 `user_not_found` (a user of another tenant included)
  and not installed. The tenant is `scoped_opts[:prefix]` only (INV-1); no route takes a tenant
  identifier and a `tenant_id` in the body is never read (INV-10). The HR routes of B3 to B5 check
  `:HrAccess`, which a user holds only through this list (`Letflow.Api.HrOfficers`).
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Api.HrOfficers, as: Officers

  authz_get "/officers", :RoleGrantsManage, scope: :tenant_wide do
    Response.ok(conn, %{"officers" => Officers.list(prefix(conn))})
  end

  authz_put "/officers", :RoleGrantsManage, scope: :tenant_wide do
    params = if is_map(conn.body_params), do: conn.body_params, else: %{}
    actor = %{user_id: conn.assigns.auth_context.user_id, trace_id: conn.assigns[:trace_id]}

    case Officers.put(prefix(conn), Map.get(params, "officers"), Map.get(params, "reason"), actor) do
      {:ok, ids} -> Response.ok(conn, %{"officers" => ids})
      {:error, :invalid_officers} -> Response.unprocessable(conn, "invalid_officers")
      {:error, :invalid_reason} -> Response.unprocessable(conn, "invalid_reason")
      {:error, :user_not_found} -> Response.not_found(conn)
      {:error, :not_installed} -> Response.not_found(conn)
      {:error, _server_fault} -> Response.internal_error(conn)
    end
  end

  authz_unmatched(:ordinary)

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
