Code.require_file("../stock/stock_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.UnmatchedTest do
  @moduledoc """
  BP-MAINTENANCE-21: a path under the maintenance mount that is not one of its routes is refused by
  `authz_unmatched(:ordinary)` with the uniform 403 for a TENANT_ADMIN (the
  authorisation plug denies the `:UnmatchedRoute` marker before the router's 404, so the caller
  learns nothing about which paths exist). `async: false`, Sandbox `:auto`; the flag is on in
  `config/test.exs`.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.Installs
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"

  setup do
    ctx = S.setup_oidc!([:a])
    t = S.tenant!("mnt-un", ctx.names.a, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"] do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(), prefix: t.schema_name, rationale: "test: M-1")
    end

    {:ok, %{tok: S.token(ctx, :a, ["TENANT_ADMIN"])}}
  end

  defp req(method, path, token) do
    method
    |> Plug.Test.conn(path)
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  test "U-01 a path outside the routes is refused 403 for a TENANT_ADMIN", %{tok: tok} do
    for {method, path} <- [
          {:get, "/no-such-route"},
          {:post, "/orders/#{Ecto.UUID.generate()}/no-such-action"},
          {:get, "/voice"},
          {:post, "/webhook"}
        ] do
      conn = req(method, @base <> path, tok)
      assert conn.status == 403, "#{method} #{path}: #{conn.status} #{conn.resp_body}"
      assert %{"title" => "Forbidden"} = Jason.decode!(conn.resp_body)
    end
  end

  test "U-02 a verb the real route does not serve gets the same 403", %{tok: tok} do
    conn = req(:delete, @base <> "/orders/#{Ecto.UUID.generate()}", tok)
    assert conn.status == 403
    assert %{"title" => "Forbidden"} = Jason.decode!(conn.resp_body)
  end
end
