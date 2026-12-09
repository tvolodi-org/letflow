defmodule Letflow.Routers.ApprovalRoutesTest do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A) -- `Letflow.Routers.ApprovalRoutes` through its own `call/2`.
  R-1 GET shape, R-2 PUT, R-3 uniform 403, R-4 non-interactive 403, R-5 fixed 422 texts, R-6 INV-8,
  R-7 cross-tenant (INV-10).
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Api.Scope.Grants
  alias Letflow.Approval.Route
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S

  @opts Letflow.Routers.ApprovalRoutes.init([])
  @keys ~w(changed_at changed_by changed_by_name installed module_id reason stages)

  defp tenant! do
    t = S.tenant!()

    Repo.insert!(
      %TenantModule{module_id: "stock", version: "1.0.0", installed_at: DateTime.utc_now()},
      prefix: t.schema_name
    )

    users = for i <- 1..2, do: S.insert_user!(t.schema_name, "h#{i}")
    S.grant_role!(t.schema_name, "approvers", Enum.map(users, & &1.id))
    t
  end

  defp wide(uid),
    do: %Grants{
      user_id: uid,
      rows_by_role: %{
        "TENANT_ADMIN" => [%{principal_type: :group, tenant_wide: true, scope_node_id: nil}]
      }
    }

  defp call(method, path, t, opts \\ []) do
    uid = Keyword.get(opts, :user_id, Ecto.UUID.generate())

    auth = %{
      user_id: uid,
      tenant_id: t.tenant_id,
      roles: Keyword.get(opts, :roles, ["TENANT_ADMIN"]),
      credential: Keyword.get(opts, :credential, :oidc),
      scope_grants: wide(uid)
    }

    conn(method, path)
    |> Map.put(:body_params, Keyword.get(opts, :body, %{}))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, auth)
    |> assign(:trace_id, "t4219")
    |> Letflow.Routers.ApprovalRoutes.call(@opts)
  end

  defp put(t, mod, body, opts \\ []), do: call(:put, "/#{mod}", t, [body: body] ++ opts)
  defp rows(t), do: Repo.all(Route, prefix: t.schema_name)

  defp good,
    do: %{
      "stages" => [%{"who" => %{"role" => "approvers"}, "how_many" => 2}],
      "reason" => "UAT"
    }

  test "R-1 GET answers every module with exactly the contract keys" do
    t = tenant!()
    conn = call(:get, "/", t)
    assert conn.status == 200
    assert %{"items" => [item]} = Jason.decode!(conn.resp_body)
    assert item |> Map.keys() |> Enum.sort() == @keys
    assert %{"module_id" => "stock", "installed" => true, "stages" => []} = item
  end

  test "R-2 PUT saves the route and GET shows it" do
    t = tenant!()
    conn = put(t, "stock", good())
    assert conn.status == 200
    assert %{"stages" => [%{"how_many" => 2}]} = Jason.decode!(conn.resp_body)
    assert [_] = rows(t)
    assert %{"items" => [%{"stages" => [_]}]} = Jason.decode!(call(:get, "/", t).resp_body)
  end

  test "R-3 a role other than TENANT_ADMIN is refused with the uniform 403; nothing written" do
    t = tenant!()

    for r <- [["TASK_WORKER"], ["TENANT_AUDITOR"], ["PLATFORM_ADMIN"]] do
      assert call(:get, "/", t, roles: r).status == 403
      c = put(t, "stock", good(), roles: r)
      assert c.status == 403
      assert c.resp_body =~ "insufficient permissions"
    end

    assert rows(t) == []
  end

  test "R-4 a non-interactive credential is refused" do
    t = tenant!()
    assert call(:get, "/", t, credential: :api_token).status == 403
    assert put(t, "stock", good(), credential: :api_token).status == 403
    assert rows(t) == []
  end

  test "R-5 fixed 422 texts; the reason and the role name are not echoed" do
    t = tenant!()
    secret = "SECRETROLE"

    bad = %{
      "stages" => [%{"who" => %{"role" => secret}, "how_many" => 1}],
      "reason" => "SECRETREASON"
    }

    c = put(t, "stock", bad)
    assert c.status == 422
    assert c.resp_body =~ "unknown_role"
    refute c.resp_body =~ secret
    refute c.resp_body =~ "SECRETREASON"

    big = %{good() | "stages" => [%{"who" => %{"role" => "approvers"}, "how_many" => 3}]}
    assert put(t, "stock", big).resp_body =~ "not_enough_holders"
    assert put(t, "nomod", good()).resp_body =~ "unknown_module"
    assert put(t, "stock", %{good() | "reason" => ""}).resp_body =~ "invalid_reason"
    assert rows(t) == []
  end

  test "R-6 a body that is not an object answers 422 invalid_body, never 500" do
    t = tenant!()

    for b <- [%{"stages" => "x", "reason" => "r"}, %{}, [1], "x"] do
      c = put(t, "stock", b)
      assert c.status == 422, inspect(b)
      assert c.resp_body =~ "invalid_body"
    end
  end

  test "R-7 tenant B does not see tenant A's route; a tenant_id in the body is refused" do
    a = tenant!()
    b = tenant!()
    assert put(a, "stock", good()).status == 200
    assert %{"items" => [%{"stages" => []}]} = Jason.decode!(call(:get, "/", b).resp_body)
    c = put(b, "stock", Map.put(good(), "tenant_id", a.tenant_id))
    assert c.status == 422 and c.resp_body =~ "invalid_body"
    assert rows(b) == []
  end

  test "R-8 three ordered stages save; stage_conflict and six stages answer 422, route unchanged" do
    t = tenant!()
    [u1, u2] = for i <- 1..2, do: S.insert_user!(t.schema_name, "p#{i}")
    st = fn u, extra -> Map.merge(%{"who" => %{"user_id" => u.id}, "how_many" => 1}, extra) end

    three = %{
      "stages" => [st.(u1, %{}), st.(u2, %{}), st.(u1, %{"one_action" => true})],
      "reason" => "UAT"
    }

    c = put(t, "stock", three)
    assert c.status == 200

    assert %{"stages" => [%{"who" => %{"user_id" => id}} | _] = stages} =
             Jason.decode!(c.resp_body)

    assert id == u1.id and length(stages) == 3
    assert Enum.all?(stages, &Map.has_key?(&1, "distinct_from_earlier"))

    conflict = %{
      "stages" => [st.(u1, %{}), st.(u1, %{"distinct_from_earlier" => true})],
      "reason" => "UAT"
    }

    c = put(t, "stock", conflict)
    assert c.status == 422 and c.resp_body =~ "stage_conflict"

    six = %{"stages" => List.duplicate(st.(u1, %{}), 6), "reason" => "UAT"}
    c = put(t, "stock", six)
    assert c.status == 422 and c.resp_body =~ "too_many_stages"

    assert [%Route{stages: stages}] = rows(t)
    assert length(stages) == 3
  end
end
