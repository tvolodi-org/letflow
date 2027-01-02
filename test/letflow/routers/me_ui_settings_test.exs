defmodule Letflow.Routers.MeUiSettingsTest do
  @moduledoc """
  T-1390: the tenant default `ui.document_layout_default` (tenant settings, written by the tenant
  admin through `PATCH /api/v1/tenant/settings`) and the effective layout read in
  `GET /api/v1/me/preferences` (user preference, else tenant default, else `row`).

  T-5759: the same answer carries the e-mail copy of the bell — the company switch
  `notifications.email_copy` in `tenant_defaults` and the user's own `notifications.email` in
  `effective` (`"on"` unless the user stored `"off"`). Real router,
  real tokens (D-098). `async: false`: tenant provisioning and the platform pin are VM-global.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Identity.Tenant
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.UserPreferences

  @prefs "/api/v1/me/preferences"
  @settings "/api/v1/tenant/settings"
  @key "ui.document_layout"
  @dkey "ui.document_layout_default"
  @email_key "notifications.email"
  @copy_key "notifications.email_copy"

  setup do
    Fixture.unpin!()
    %{a: a, b: b} = Fixture.two_tenants!()
    {:ok, a: a, b: b}
  end

  defp call(method, path, fixture, token, body) do
    method
    |> Fixture.api_conn(path, token, fixture.tenant.slug, body)
    |> Fixture.dispatch_api()
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)
  defp read(f, token), do: call(:get, @prefs, f, token, nil) |> json()
  defp set_default(f, token, v), do: call(:patch, @settings, f, token, %{@dkey => v})
  defp stored(f), do: Repo.get!(Tenant, f.tenant_id).settings || %{}

  test "E1 admin sets the default tabs", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    conn = set_default(a, admin, "tabs")
    assert conn.status == 200, conn.resp_body
    assert json(conn)["settings"][@dkey] == "tabs"
    assert stored(a)[@dkey] == "tabs"
  end

  test "E2 a user without a preference gets the tenant default", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    worker = Fixture.mint_token!(a, ["TASK_WORKER"])
    assert set_default(a, admin, "tabs").status == 200

    body = read(a, worker)
    assert body["preferences"] == %{}
    assert body["effective"] == %{@key => "tabs", @email_key => "on"}
    assert body["tenant_defaults"] == %{@key => "tabs", @copy_key => false}
  end

  test "E3 a user preference wins over the tenant default", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    alice = Fixture.mint_token!(a, ["TASK_WORKER"])
    bob = Fixture.mint_token!(a, ["TASK_WORKER"])
    assert set_default(a, admin, "tabs").status == 200
    assert call(:put, @prefs, a, alice, %{"preferences" => %{@key => "row"}}).status == 200

    assert read(a, alice)["effective"] == %{@key => "row", @email_key => "on"}
    assert read(a, alice)["tenant_defaults"] == %{@key => "tabs", @copy_key => false}
    assert read(a, bob)["effective"] == %{@key => "tabs", @email_key => "on"}
  end

  test "E4 a non-admin cannot set the default (403 with a reason)", %{a: a} do
    worker = Fixture.mint_token!(a, ["TASK_WORKER"])
    conn = set_default(a, worker, "tabs")
    assert conn.status == 403
    assert is_binary(json(conn)["detail"]) and json(conn)["detail"] != ""
    refute Map.has_key?(stored(a), @dkey)
  end

  test "E5 nothing stored reads row; null resets to row", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    assert read(a, admin)["effective"] == %{@key => "row", @email_key => "on"}
    assert set_default(a, admin, "tabs").status == 200
    assert read(a, admin)["effective"] == %{@key => "tabs", @email_key => "on"}
    assert set_default(a, admin, nil).status == 200
    assert read(a, admin)["effective"] == %{@key => "row", @email_key => "on"}
  end

  test "E6 an invalid value is refused with 422 and nothing changes", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])

    for bad <- ["grid", 5] do
      conn = set_default(a, admin, bad)
      assert conn.status == 422, conn.resp_body
      assert conn.resp_body =~ "ui.document_layout_default must be"
    end

    refute Map.has_key?(stored(a), @dkey)
  end

  test "E7 the default of tenant A does not reach tenant B", %{a: a, b: b} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    other = Fixture.mint_token!(b, ["TASK_WORKER"])
    assert set_default(a, admin, "tabs").status == 200
    assert read(b, other)["effective"] == %{@key => "row", @email_key => "on"}
  end

  test "E8 garbage values fall through to row without raising", %{a: a} do
    user_id = Ecto.UUID.generate()

    assert UserPreferences.tenant_defaults(%{@dkey => "grid"}) == %{
             @key => "row",
             @copy_key => false
           }

    assert UserPreferences.tenant_defaults(nil) == %{@key => "row", @copy_key => false}

    assert UserPreferences.effective(a.schema_name, user_id, %{@dkey => 7}) == %{
             @key => "row",
             @email_key => "on"
           }

    assert UserPreferences.effective(a.schema_name, user_id, %{@dkey => "tabs"}) == %{
             @key => "tabs",
             @email_key => "on"
           }
  end

  test "E9 the changeset accepts row, tabs and nil only" do
    tenant = %Tenant{settings: %{}}

    for ok <- ["row", "tabs", nil] do
      assert Tenant.settings_changeset(tenant, %{"settings" => %{@dkey => ok}}).valid?
    end

    for bad <- ["grid", "", 1, ["tabs"]] do
      refute Tenant.settings_changeset(tenant, %{"settings" => %{@dkey => bad}}).valid?
    end
  end

  test "E10 the company switch of the e-mail copy rides along with the tenant defaults", %{a: a} do
    admin = Fixture.mint_token!(a, ["TENANT_ADMIN"])
    worker = Fixture.mint_token!(a, ["TASK_WORKER"])

    # absent = off (the company has the e-mail channel off)
    assert read(a, worker)["tenant_defaults"][@copy_key] == false

    conn = call(:patch, @settings, a, admin, %{@copy_key => true})
    assert conn.status == 200, conn.resp_body
    assert read(a, worker)["tenant_defaults"][@copy_key] == true

    assert call(:patch, @settings, a, admin, %{@copy_key => false}).status == 200
    assert read(a, worker)["tenant_defaults"][@copy_key] == false
  end

  test "E11 the user's own e-mail switch is effective per user", %{a: a} do
    alice = Fixture.mint_token!(a, ["TASK_WORKER"])
    bob = Fixture.mint_token!(a, ["TASK_WORKER"])

    assert read(a, alice)["effective"][@email_key] == "on"

    conn = call(:put, @prefs, a, alice, %{"preferences" => %{@email_key => "off"}})
    assert conn.status == 200, conn.resp_body
    assert read(a, alice)["effective"][@email_key] == "off"
    assert read(a, bob)["effective"][@email_key] == "on"

    assert call(:put, @prefs, a, alice, %{"preferences" => %{@email_key => "on"}}).status == 200
    assert read(a, alice)["effective"][@email_key] == "on"
  end
end
