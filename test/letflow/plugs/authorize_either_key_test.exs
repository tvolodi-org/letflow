defmodule Letflow.Plugs.AuthorizeEitherKeyTest do
  @moduledoc """
  REQ-929 AC7: a read route that admits either of two permissions
  (`authz_get path, key, or_key: other_key`, `lib/letflow/api/authorized_router.ex`,
  `lib/letflow/plugs/authorize.ex`). DB-free, as `authorize_test.exs`.

  No built-in role holds `MesRecipeRead` without `MesWorkOrderRead`, so the "other key only" caller
  is proved with a pair a role splits (`MES_QC_ANALYST` holds `MesQcRead` only), and the route of
  the module is pinned by what its compiled router declares.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  import Plug.Test
  import Plug.Conn

  defmodule EitherRouter do
    use Letflow.Api.AuthorizedRouter

    authz_get "/either", :MesWorkOrderRead, or_key: :MesQcRead do
      send_resp(conn, 200, "ok")
    end

    authz_get "/one", :MesWorkOrderRead do
      send_resp(conn, 200, "ok")
    end

    authz_unmatched(:ordinary)
  end

  defp get(path, roles) do
    conn(:get, path)
    |> assign(:trace_id, "either-key-test")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: Ecto.UUID.generate(),
      roles: roles
    })
    |> EitherRouter.call(EitherRouter.init([]))
  end

  test "the declared key admits, the other key admits, neither is refused" do
    # the declared key only
    assert get("/either", ["MES_OPERATOR"]).status == 200
    # the other key only: refused by the same route without the alternative
    assert get("/either", ["MES_QC_ANALYST"]).status == 200
    assert get("/one", ["MES_QC_ANALYST"]).status == 403
    # neither
    for roles <- [["STOREKEEPER"], ["TENANT_AUDITOR"], []] do
      assert get("/either", roles).status == 403, inspect(roles)
    end
  end

  test "the other key is the decided one when it admits" do
    assert get("/either", ["MES_QC_ANALYST"]).assigns.access_decision.kind == :Allow

    assert EitherRouter.__authz_routes__()
           |> Enum.all?(&match?({"GET", _, :MesWorkOrderRead}, &1))

    assert EitherRouter.__authz_route_alternatives__() == [{"GET", "/either", :MesQcRead}]
  end

  test "only a read route has an alternative" do
    source = """
    defmodule Letflow.Plugs.AuthorizeEitherKeyTest.WriteRouter do
      use Letflow.Api.AuthorizedRouter

      authz_post "/x", :MesWorkOrderManage, or_key: :MesQcManage do
        conn
      end
    end
    """

    assert_raise CompileError, fn -> Code.compile_string(source) end
  end

  test "REQ-929 AC7: batch movements admits MesWorkOrderRead or MesRecipeRead, no other route has one" do
    alternatives =
      for module <- Application.spec(:letflow, :modules),
          Code.ensure_loaded?(module),
          function_exported?(module, :__authz_route_alternatives__, 0),
          route <- module.__authz_route_alternatives__(),
          do: {module, route}

    path = "/work-orders/:id/batch-movements"
    router = Letflow.Modules.MesCore.Router

    assert alternatives == [{router, {"GET", path, :MesRecipeRead}}]
    assert {"GET", path, :MesWorkOrderRead} in router.__authz_routes__()
  end
end
