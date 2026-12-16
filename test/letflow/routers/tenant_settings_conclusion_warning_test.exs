defmodule Letflow.Routers.TenantSettingsConclusionWarningTest do
  @moduledoc """
  T-4605 — slice S8 of `docs/bp/stock/conclusions.md` section 6: the two tenant setting keys of
  the stock conclusion warning (`stock.conclusion_warning_days` and
  `stock.conclusion_warning_user_ids`), their validation, the `GET`/`PATCH` answer, and the
  exclusion of the recipients from the company configuration bundle (they are users of THIS
  company and mean nothing in another one).

  The dispatch shape is `Letflow.Routers.TenantSettings`'s own `call/2` with the auth context
  assigned directly — the convention of `test/letflow/routers/country_pack_routes_test.exs`,
  which tests the same router's other keys.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Identity.Tenant
  alias Letflow.Identity.TenantSettings
  alias Letflow.TenantConfigBundle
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
    |> assign(:trace_id, "t4605")
    |> Letflow.Routers.TenantSettings.call(@opts)
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)
  defp settings(t), do: Repo.get!(Tenant, t.tenant_id).settings || %{}
  defp user_id, do: Ecto.UUID.generate()

  defp audit_count(t, action) do
    {:ok, %{rows: [[n]]}} =
      Ecto.Adapters.SQL.query(
        Repo,
        ~s|SELECT count(*) FROM "#{t.schema_name}".audit_entries WHERE action = $1|,
        [action]
      )

    n
  end

  test "S8-1: an untouched company reads 30 days and no recipient" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s1")

    b = call(:get, "/", t) |> json()
    assert b["stock.conclusion_warning_days"] == 30
    assert b["stock.conclusion_warning_user_ids"] == []
    assert settings(t) == %{}
  end

  test "S8-2: the two keys are written, read back and audited" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s2")
    ids = [user_id(), user_id()]

    r =
      call(:patch, "/", t, %{
        "stock.conclusion_warning_days" => 60,
        "stock.conclusion_warning_user_ids" => ids
      })

    assert r.status == 200
    assert settings(t)["stock.conclusion_warning_days"] == 60
    assert settings(t)["stock.conclusion_warning_user_ids"] == ids

    b = call(:get, "/", t) |> json()
    assert b["stock.conclusion_warning_days"] == 60
    assert b["stock.conclusion_warning_user_ids"] == ids

    assert audit_count(t, "tenant_settings.updated") == 1
  end

  test "S8-3: a warning window outside 1..365 is refused and nothing is written" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s3")
    assert call(:patch, "/", t, %{"stock.conclusion_warning_days" => 30}).status == 200

    # 30.0 is not in this list: Ecto compares the cast value with the stored one with `==`, and
    # 30.0 == 30, so that PATCH is a no-op change (nothing is written) and not a refusal.
    for bad <- [0, 366, -1, "30", 30.5, 1.5] do
      assert call(:patch, "/", t, %{"stock.conclusion_warning_days" => bad}).status == 422
    end

    assert settings(t)["stock.conclusion_warning_days"] == 30
  end

  test "S8-4: a recipient list that is not a list of distinct user ids is refused" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s4")
    one = user_id()

    for bad <- [
          "not-a-list",
          %{"a" => one},
          [one, one],
          ["not-a-uuid"],
          [String.duplicate("a", 4096)],
          List.duplicate(user_id(), 21)
        ] do
      assert call(:patch, "/", t, %{"stock.conclusion_warning_user_ids" => bad}).status == 422
    end

    assert settings(t)["stock.conclusion_warning_user_ids"] == nil
  end

  test "S8-5: a cleared key reads as the default again" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s5")
    id = user_id()

    assert call(:patch, "/", t, %{"stock.conclusion_warning_days" => 60}).status == 200
    assert call(:patch, "/", t, %{"stock.conclusion_warning_user_ids" => [id]}).status == 200

    assert call(:patch, "/", t, %{"stock.conclusion_warning_days" => nil}).status == 200
    assert call(:patch, "/", t, %{"stock.conclusion_warning_user_ids" => nil}).status == 200

    assert settings(t)["stock.conclusion_warning_days"] == nil
    assert settings(t)["stock.conclusion_warning_user_ids"] == nil

    b = call(:get, "/", t) |> json()
    assert b["stock.conclusion_warning_days"] == 30
    assert b["stock.conclusion_warning_user_ids"] == []
  end

  test "S8-6: the effective days and recipients are read from one function" do
    settings = %{"stock.conclusion_warning_days" => 45, "stock.conclusion_warning_user_ids" => []}
    assert TenantSettings.conclusion_warning_days(settings) == 45
    assert TenantSettings.conclusion_warning_days(%{}) == 30
    assert TenantSettings.conclusion_warning_days(nil) == 30
    assert TenantSettings.conclusion_warning_user_ids(settings) == []
    assert TenantSettings.conclusion_warning_user_ids(%{}) == []
    assert TenantSettings.max_conclusion_warning_user_ids() == 20
  end

  test "S8-7: the company configuration bundle leaves the recipients out and carries the days" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s7")
    mine = user_id()
    theirs = user_id()

    assert call(:patch, "/", t, %{
             "stock.conclusion_warning_days" => 60,
             "stock.conclusion_warning_user_ids" => [mine]
           }).status == 200

    assert {:ok, bundle} = TenantConfigBundle.export(t.tenant_id, t.schema_name)
    assert bundle["tenant_settings"]["stock.conclusion_warning_days"] == 60
    refute Map.has_key?(bundle["tenant_settings"], "stock.conclusion_warning_user_ids")

    # An imported bundle carries the days of the other company, never its recipients: the
    # importing company keeps its own list.
    body = %{
      "bundle_schema_version" => TenantConfigBundle.schema_version(),
      "tenant_settings" => %{
        "stock.conclusion_warning_days" => 45,
        "stock.conclusion_warning_user_ids" => [theirs]
      },
      "module_settings" => []
    }

    assert {:ok, _counts} = TenantConfigBundle.import(t.tenant_id, t.schema_name, user_id(), body)
    assert settings(t)["stock.conclusion_warning_days"] == 45
    assert settings(t)["stock.conclusion_warning_user_ids"] == [mine]
  end

  test "S8-8: a caller without the permission changes nothing" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4605-s8")

    r =
      call(:patch, "/", t, %{"stock.conclusion_warning_days" => 60}, ["TENANT_USER"])

    assert r.status in [403, 404]
    assert settings(t) == %{}
  end
end
