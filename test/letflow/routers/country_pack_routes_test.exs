defmodule Letflow.Routers.CountryPackRoutesTest do
  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.CountryPack.Loader
  alias Letflow.Identity.Tenant
  alias Letflow.TenantFixture

  @opts Letflow.Routers.TenantSettings.init([])

  defp call(method, path, tenant, body \\ %{}, roles \\ ["TENANT_ADMIN"]) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant.tenant_id,
      roles: roles
    })
    |> assign(:trace_id, "t4218")
    |> Letflow.Routers.TenantSettings.call(@opts)
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)
  defp settings(t), do: Repo.get!(Tenant, t.tenant_id).settings || %{}

  defp audit_count(t, action) do
    {:ok, %{rows: [[n]]}} =
      Ecto.Adapters.SQL.query(
        Repo,
        ~s|SELECT count(*) FROM "#{t.schema_name}".audit_entries WHERE action = $1|,
        [action]
      )

    n
  end

  test "R-1: GET on an untouched tenant answers KZ, Almaty, 24" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-r1")
    b = call(:get, "/", t) |> json()
    assert b["country"] == "KZ"
    assert b["timezone"] == "Asia/Almaty"
    assert b["leave.days_per_year"] == 24
  end

  test "R-2/R-3: country KZ accepted with one audit line, UZ refused and unchanged" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-r2")
    assert call(:patch, "/", t, %{"country" => "KZ"}).status == 200
    assert settings(t)["country"] == "KZ"
    assert audit_count(t, "tenant_settings.updated") == 1
    r = call(:patch, "/", t, %{"country" => "UZ"})
    assert r.status == 422
    assert settings(t)["country"] == "KZ"
  end

  test "R-6: leave days below the minimum are refused, a higher value kept" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-r6")
    assert call(:patch, "/", t, %{"leave.days_per_year" => 25}).status == 200
    assert call(:patch, "/", t, %{"leave.days_per_year" => 23}).status == 422
    assert settings(t)["leave.days_per_year"] == 25
  end

  test "R-4: a non-holder gets 403 or 404 on PATCH, GET country-pack and POST load" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-r4")

    for {m, p, b} <- [
          {:patch, "/", %{"country" => "KZ"}},
          {:get, "/country-pack", %{}},
          {:post, "/country-pack/load", %{}}
        ] do
      assert call(m, p, t, b, ["TENANT_USER"]).status in [403, 404]
    end

    assert settings(t) == %{}
  end

  test "R-7: GET country-pack lists the tables" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-r7")
    b = call(:get, "/country-pack", t) |> json()
    assert b["defaults"] == %{"timezone" => "Asia/Almaty", "currency" => "KZT"}
    assert Enum.find(b["leave_minimums"], &(&1["type"] == "annual"))["days"] == 24
    assert Enum.map(b["print_forms"], & &1["form"]) == Letflow.CountryPack.print_forms("KZ")
    assert b["working_calendar"]["rows"] > 0
  end

  test "L-1/L-2/R-5: load writes absent values once, second run writes nothing" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-l1")
    r = call(:post, "/country-pack/load", t)
    assert r.status == 200
    b = json(r)
    assert b["written"] == ["country", "leave.days_per_year", "timezone"]
    assert b["currency"] == "kept"
    assert b["tables"]["leave_minimums"] == 1

    assert settings(t) == %{
             "country" => "KZ",
             "timezone" => "Asia/Almaty",
             "leave.days_per_year" => 24
           }

    assert audit_count(t, "country_pack.loaded") == 1

    b2 = call(:post, "/country-pack/load", t) |> json()
    assert b2["written"] == []
    assert audit_count(t, "country_pack.loaded") == 1
  end

  test "L-3: a tenant value is kept" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-l3")
    call(:patch, "/", t, %{"leave.days_per_year" => 30, "timezone" => "Europe/Moscow"})
    b = call(:post, "/country-pack/load", t) |> json()
    assert b["written"] == ["country"]
    assert "leave.days_per_year" in b["kept"] and "timezone" in b["kept"]
    assert settings(t)["leave.days_per_year"] == 30
  end

  test "L-4: the pack currency is written only when the company has none" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-l4")
    pack = synthetic(%{"defaults" => %{"timezone" => "Asia/Almaty", "currency" => "UZS"}})

    assert {:ok, %{"currency" => "written"}} =
             Loader.load_pack(t.tenant_id, t.schema_name, pack, nil)

    assert Letflow.Currencies.tenant_currency(t.schema_name) == "UZS"

    assert {:ok, %{"currency" => "kept"}} =
             Loader.load_pack(
               t.tenant_id,
               t.schema_name,
               synthetic(%{"defaults" => %{"timezone" => "Asia/Almaty", "currency" => "KZT"}}),
               nil
             )
  end

  test "L-5/L-6: no pack and a bad pack value write nothing" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4218-l5")
    assert {:error, :no_pack} = Loader.load_pack(t.tenant_id, t.schema_name, :error, nil)
    bad = synthetic(%{"defaults" => %{"timezone" => "Nowhere/Zone", "currency" => "KZT"}})
    assert {:error, %Ecto.Changeset{}} = Loader.load_pack(t.tenant_id, t.schema_name, bad, nil)
    assert settings(t) == %{}
    assert audit_count(t, "country_pack.loaded") == 0
  end

  defp synthetic(over) do
    {:ok, kz} = Letflow.CountryPack.get("KZ")
    Map.merge(kz, over)
  end

  test "H5-1: leave.public_holidays reads excluded by default, accepts the two values only" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4456-h1")
    assert (call(:get, "/", t) |> json())["leave.public_holidays"] == "excluded"
    assert call(:patch, "/", t, %{"leave.public_holidays" => "counted"}).status == 200
    assert (call(:get, "/", t) |> json())["leave.public_holidays"] == "counted"
    assert call(:patch, "/", t, %{"leave.public_holidays" => "maybe"}).status == 422
    assert call(:patch, "/", t, %{"leave.public_holidays" => true}).status == 422
    assert settings(t)["leave.public_holidays"] == "counted"
  end
end
