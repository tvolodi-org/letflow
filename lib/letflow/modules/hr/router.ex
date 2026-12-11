defmodule Letflow.Modules.Hr.Router do
  @moduledoc """
  T-4405 (HR slice H1, build task B2): the routes of module `hr`, mounted by
  `Letflow.Routers.Modules` at `/api/v1/modules/hr`.

  | Route | Permission | Ok |
  |---|---|---|
  | `GET /officers` | `:HrOfficersManage` | 200 `{"officers": [user id, ...]}` |
  | `PUT /officers` (body `officers` list of user ids, `reason` text) | `:HrOfficersManage` | 200 `{"officers": [...]}` |
  | `GET /employees` (query `surname`, `iin`, `code`, `limit`, `cursor`) | `:HrAccess` | 200 `{"items", "next_cursor"}` |
  | `POST /employees` (org employee + card, one transaction, `Letflow.Modules.Hr.Cards`) | `:HrAccess` | 201 card, `warnings` |
  | `GET /employees/:id` (card record id) | `:HrAccess` | 200 card; 404 unknown id |

  `:HrOfficersManage` is the tenant administrator's; he is not an HR officer by that (design 3.1).
  422 `invalid_officers`, `invalid_reason`; 404 `user_not_found` (a user of another tenant included)
  and not installed. The tenant is `scoped_opts[:prefix]` only (INV-1); no route takes a tenant
  identifier and a `tenant_id` in the body is never read (INV-10). The HR routes of B3 to B5 check
  `:HrAccess`, which a user holds only through this list (`Letflow.Api.HrOfficers`).
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.RouterKit
  alias Letflow.Api.HrOfficers, as: Officers

  @not_found [:not_found, :unit_not_found, :position_not_found, :user_not_found]

  authz_get "/officers", :HrOfficersManage do
    Response.ok(conn, %{"officers" => Officers.list(prefix(conn))})
  end

  authz_put "/officers", :HrOfficersManage do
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

  # T-4406 (B3): the employee card. `:HrAccess` is held only through the officer list; the
  # tenant administrator is refused (403) and an unknown id is the same 404 as a foreign one.
  authz_get "/employees", :HrAccess do
    params = Plug.Conn.fetch_query_params(conn).query_params

    case Cards.list(prefix(conn), params) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :invalid_filter} -> RouterKit.unprocessable(conn, "invalid_filter", %{})
    end
  end

  authz_post "/employees", :HrAccess do
    attrs = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.create(prefix(conn), attrs, %{actor_id: actor})
        RouterKit.render(conn, result, 201, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  authz_get "/employees/:id", :HrAccess do
    case Cards.read(prefix(conn), conn.params["id"]) do
      {:ok, card} -> Response.ok(conn, card)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  authz_unmatched(:ordinary)

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
