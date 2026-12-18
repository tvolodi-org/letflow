Code.require_file("../stock/stock_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.SettingsTest do
  @moduledoc """
  ONE writer for `combine_mode` (owner rule 15 Dec 2026: one way to do a thing).

  The module's own setter (`PUT /api/v1/modules/maintenance/settings` →
  `Letflow.Modules.Maintenance.Settings.put_combine_mode/3`) is the only writer: every change
  writes exactly one audit line naming who changed it, when, and the value before and after.

  The generic module-settings route (`PUT /api/v1/tenant/modules/maintenance/settings`) refuses
  that key and keeps its stored value, so it can neither write the setting nor reset it
  silently while writing another key of the same map.

  `async: false`: real provisioned tenants, real bearer tokens, Sandbox `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Identity.User
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Installs
  alias Letflow.Modules.Maintenance.Settings
  alias Letflow.Modules.TenantModule
  alias Letflow.StockFixture, as: S

  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]
  @module_base "/api/v1/modules/maintenance"
  @generic_base "/api/v1/tenant/modules"

  setup do
    ctx = S.setup_oidc!([:a])
    tenant = tenant!("mnt-set", ctx.names.a)

    ctx =
      Map.merge(ctx, %{
        tenant: tenant,
        schema: tenant.schema_name,
        tok: S.token(ctx, :a, ["TENANT_ADMIN"]),
        sub: "mock-subject-" <> ctx.names.a
      })

    {:ok, ctx}
  end

  defp tenant!(prefix, realm) do
    t = S.tenant!(prefix, realm, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- @modules do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(),
          prefix: t.schema_name,
          rationale: "test: the setting has one writer"
        )
    end

    t
  end

  defp req(method, path, token, body) do
    conn =
      case body do
        nil -> Plug.Test.conn(method, path)
        body -> Plug.Test.conn(method, path, Jason.encode!(body))
      end

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  defp stored_mode(schema) do
    [settings] =
      Repo.all(
        from(m in TenantModule, where: m.module_id == "maintenance", select: m.settings),
        prefix: schema
      )

    Map.get(settings, "combine_mode")
  end

  defp audit_rows(schema) do
    Repo.all(from(e in Entry, where: e.action == "maintenance.settings.update"), prefix: schema)
  end

  # The caller of the route: the user the platform provisioned for the token's subject
  # (`ClaimMapping` maps the subject to the user's `external_id`).
  defp user_id(ctx) do
    Repo.one!(from(u in User, where: u.external_id == ^ctx.sub), prefix: ctx.schema).id
  end

  describe "S1 the module's own setter writes the setting and audits it" do
    test "one change writes exactly one audit line with who, when, before and after", ctx do
      conn = req(:put, @module_base <> "/settings", ctx.tok, %{"combine_mode" => "add_up"})

      assert conn.status == 200
      assert json(conn) == %{"combine_mode" => "add_up"}
      assert stored_mode(ctx.schema) == "add_up"

      assert [entry] = audit_rows(ctx.schema)
      assert entry.actor_id == user_id(ctx)
      assert entry.actor_kind == "user"
      assert entry.resource_type == "maintenance_settings"
      assert entry.resource_id == "combine_mode"
      assert entry.before_state == %{"combine_mode" => "absorb"}
      assert entry.after_state == %{"combine_mode" => "add_up"}
      assert %DateTime{} = entry.timestamp
    end

    test "the second change names the first value as its before value", ctx do
      assert req(:put, @module_base <> "/settings", ctx.tok, %{"combine_mode" => "add_up"}).status ==
               200

      assert req(:put, @module_base <> "/settings", ctx.tok, %{"combine_mode" => "absorb"}).status ==
               200

      assert [first, second] = audit_rows(ctx.schema)
      assert first.before_state == %{"combine_mode" => "absorb"}
      assert first.after_state == %{"combine_mode" => "add_up"}
      assert second.before_state == %{"combine_mode" => "add_up"}
      assert second.after_state == %{"combine_mode" => "absorb"}
    end
  end

  describe "S2 the generic module-settings route is not a second writer" do
    test "it refuses combine_mode, writes nothing and audits nothing", ctx do
      assert req(:put, @module_base <> "/settings", ctx.tok, %{"combine_mode" => "add_up"}).status ==
               200

      conn =
        req(:put, @generic_base <> "/maintenance/settings", ctx.tok, %{"combine_mode" => "absorb"})

      assert conn.status == 422
      assert json(conn)["detail"] =~ "combine_mode"

      assert stored_mode(ctx.schema) == "add_up"
      assert [_one] = audit_rows(ctx.schema)
    end

    test "it cannot change combine_mode silently while writing another key", ctx do
      assert req(:put, @module_base <> "/settings", ctx.tok, %{"combine_mode" => "add_up"}).status ==
               200

      conn =
        req(:put, @generic_base <> "/maintenance/settings", ctx.tok, %{"plan_horizon_days" => 40})

      assert conn.status == 200
      assert json(conn)["settings"]["plan_horizon_days"] == 40

      # the owned key keeps its stored value: the generic route cannot reset it
      assert stored_mode(ctx.schema) == "add_up"
      assert [_one] = audit_rows(ctx.schema)
    end

    test "a body that is not an object is refused, never a crash", ctx do
      conn = req(:put, @generic_base <> "/maintenance/settings", ctx.tok, [1])

      assert conn.status == 422
      assert stored_mode(ctx.schema) == nil
      assert [] == audit_rows(ctx.schema)
    end
  end

  describe "S3 the declaration of the owned key" do
    test "the maintenance module owns combine_mode; a module without a setter owns none" do
      assert Settings.owned_setting_keys() == ["combine_mode"]
      assert Catalog.owned_setting_keys("maintenance") == ["combine_mode"]
      assert Catalog.owned_setting_keys("assets") == []
      assert Catalog.owned_setting_keys("no_such_module") == []
    end
  end
end
