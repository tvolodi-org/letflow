defmodule Letflow.Routers.TimeCodesTest do
  @moduledoc """
  T-4401 (HR slice 5, B2) -- `Letflow.Routers.TimeCodes` through its own `call/2`.
  T-1 GET shape, T-2 PUT then GET, T-3 DELETE resets, T-4 refusals name the field, T-5 forbidden
  (no permission, non-interactive credential), T-6 cross-tenant (INV-10).
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Api.Scope.Grants
  alias Letflow.SodSupport, as: S

  @opts Letflow.Routers.TimeCodes.init([])
  @keys ~w(code counts_as_worked in_totals kind legend source)

  defp wide(uid, role),
    do: %Grants{
      user_id: uid,
      rows_by_role: %{role => [%{principal_type: :group, tenant_wide: true, scope_node_id: nil}]}
    }

  defp call(method, path, t, opts \\ []) do
    uid = Ecto.UUID.generate()
    role = Keyword.get(opts, :role, "TENANT_ADMIN")

    auth = %{
      user_id: uid,
      tenant_id: t.tenant_id,
      roles: [role],
      credential: Keyword.get(opts, :credential, :oidc),
      scope_grants: wide(uid, role)
    }

    conn(method, path)
    |> Map.put(:body_params, Keyword.get(opts, :body, %{}))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, auth)
    |> assign(:trace_id, "t4401")
    |> Letflow.Routers.TimeCodes.call(@opts)
  end

  defp items(t) do
    %{"items" => items} = Jason.decode!(call(:get, "/", t).resp_body)
    Map.new(items, &{&1["kind"], &1})
  end

  test "T-1 GET answers every kind with exactly the contract keys" do
    t = S.tenant!()
    conn = call(:get, "/", t)
    assert conn.status == 200
    all = items(t)
    assert map_size(all) == 16
    assert all |> Map.values() |> hd() |> Map.keys() |> Enum.sort() == @keys
    assert %{"code" => "Б", "source" => "default"} = all["sick_leave"]
    assert %{"code" => nil} = all["downtime"]
  end

  test "T-2 PUT saves a row and GET shows it; the other tenant is untouched" do
    t = S.tenant!()
    other = S.tenant!()
    conn = call(:put, "/downtime", t, body: %{"code" => "Z9", "legend" => "Idle"})
    assert conn.status == 200

    assert %{"code" => "Z9", "legend" => "Idle", "source" => "tenant"} =
             Jason.decode!(conn.resp_body)

    assert %{"code" => "Z9"} = items(t)["downtime"]
    assert %{"code" => nil, "source" => "default"} = items(other)["downtime"]
  end

  test "T-3 DELETE returns the row to the country default" do
    t = S.tenant!()
    call(:put, "/downtime", t, body: %{"code" => "Z9"})
    conn = call(:delete, "/downtime", t)
    assert conn.status == 200
    assert %{"code" => nil, "source" => "default"} = Jason.decode!(conn.resp_body)
    assert %{"code" => nil} = items(t)["downtime"]
  end

  test "T-4 refusals are 422 and name the field" do
    t = S.tenant!()
    call(:put, "/downtime", t, body: %{"code" => "Z9"})

    taken = call(:put, "/study_leave", t, body: %{"code" => "z9"})
    assert taken.status == 422

    assert %{"detail" => "time_code_taken", "field" => "code", "other_kind" => "downtime"} =
             Jason.decode!(taken.resp_body)

    digits = call(:put, "/business_trip", t, body: %{"code" => "123"})
    assert digits.status == 422
    assert %{"detail" => "time_code_invalid", "field" => "code"} = Jason.decode!(digits.resp_body)

    long = call(:put, "/downtime", t, body: %{"legend" => String.duplicate("x", 201)})
    assert %{"detail" => "time_legend_too_long"} = Jason.decode!(long.resp_body)

    unknown = call(:put, "/nonsense", t, body: %{"code" => "Q1"})
    assert unknown.status == 422
    assert %{"detail" => "time_kind_unknown"} = Jason.decode!(unknown.resp_body)
    assert call(:delete, "/nonsense", t).status == 422

    assert %{"code" => "Z9"} = items(t)["downtime"]
    assert %{"code" => nil} = items(t)["study_leave"]
  end

  test "T-5 a caller without the permission, or a non-interactive credential, gets the uniform 403" do
    t = S.tenant!()

    for role <- ["TENANT_AUDITOR", "STOREKEEPER", "PROCESS_DESIGNER"],
        {m, p} <- [{:get, "/"}, {:put, "/downtime"}, {:delete, "/downtime"}] do
      conn = call(m, p, t, role: role, body: %{"code" => "Z9"})
      assert conn.status == 403, "#{role} #{m}"
    end

    assert call(:get, "/", t, credential: :api_key).status == 403
    assert call(:put, "/downtime", t, credential: :api_key, body: %{"code" => "Z9"}).status == 403
    assert %{"code" => nil} = items(t)["downtime"]
  end

  test "T-6 cross-tenant: a tenant-id path or header never reaches another tenant's table" do
    t = S.tenant!()
    other = S.tenant!()
    call(:put, "/downtime", other, body: %{"code" => "Z9"})
    assert call(:get, "/#{other.tenant_id}", t).status in [404, 403]
    assert %{"code" => nil} = items(t)["downtime"]
    assert %{"code" => "Z9"} = items(other)["downtime"]
  end
end
