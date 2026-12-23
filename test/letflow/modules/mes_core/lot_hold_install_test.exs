Code.require_file("../stock/two_side_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.LotHoldInstallTest do
  @moduledoc """
  MES M5 (REQ-930, BP-MES-15): installing `mes_core` switches the stock setting `lot_hold_enabled`
  on once, with one audit entry; an existing value is kept; no lot is written. Committed tenants,
  Sandbox `:auto`, `async: false` (the install runs DDL).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.Entities.Record.Latest
  alias Letflow.LedgerFixture, as: LF
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Modules.Stock.PostingGuard
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.StockTwoSideFixture, as: T

  @moduletag timeout: 300_000
  @action "mes_core.install.lot_hold_enabled"
  @why "test: REQ-930"

  setup do
    ctx = P.setup!([:a, :b])
    Map.put(ctx, :actor, Ecto.UUID.generate())
  end

  defp install(schema, actor),
    do: Installs.install("mes_core", actor, prefix: schema, rationale: @why)

  defp stock_settings(schema),
    do: Repo.get_by!(TenantModule, [module_id: "stock"], prefix: schema).settings

  defp store!(schema, settings) do
    assert {:ok, _} = Installs.put_settings("stock", settings, prefix: schema)
  end

  defp installed?(schema),
    do: Repo.exists?(from(m in TenantModule, where: m.module_id == "mes_core"), prefix: schema)

  defp audits(schema, action) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT actor_id::text, resource_type, resource_id::text, before_state, after_state | <>
          ~s|FROM "#{schema}".audit_entries WHERE action = $1|,
        [action]
      )

    rows
  end

  defp api(token, method, path, body) do
    Plug.Test.conn(method, "/api/v1" <> path, Jason.encode!(body))
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp quarantine!(ctx) do
    assert {:ok, _} =
             CatalogItems.set_lot_quality(ctx.schema, ctx.ma.lot, "quarantine", %{
               actor_id: ctx.holder.id,
               idempotency_key: Ecto.UUID.generate()
             })
  end

  defp guard(schema, lot),
    do: PostingGuard.check(schema, %{ledger_id: "stock", cause: "issue", keys: [%{"lot" => lot}]})

  defp lot_states(schema) do
    from(r in Latest,
      where: r.entity_type == "catalog_lot" and r.deleted == false,
      select: {r.record_id, r.field_values}
    )
    |> Repo.all(prefix: schema)
    |> Map.new(fn {id, values} -> {id, Map.get(values, "quality_status", :absent)} end)
  end

  test "T-M5-01 install writes lot_hold_enabled true, count_freeze_limit_minutes keeps its value, one audit entry with before absent / after true",
       ctx do
    store!(ctx.schema, %{"count_freeze_limit_minutes" => 90})
    assert {:ok, _} = install(ctx.schema, ctx.actor)

    assert stock_settings(ctx.schema) == %{
             "count_freeze_limit_minutes" => 90,
             "lot_hold_enabled" => true
           }

    assert [[actor, "module_settings", "stock", before, aft]] = audits(ctx.schema, @action)
    assert actor == ctx.actor
    assert before == %{"lot_hold_enabled" => "absent"}
    assert aft == %{"lot_hold_enabled" => true}
  end

  test "T-M5-02 install without stock is refused, no mes_core row, no setting, no audit", ctx do
    bare = LF.tenant_fixture!()
    on_exit(fn -> S.drop_pack_rows!(bare.tenant_id) end)

    for id <- ["org", "catalog_items", "locations", "codes"] do
      assert {:ok, _} = Installs.install(id, ctx.actor, prefix: bare.schema_name, rationale: @why)
    end

    assert {:error, {:dependency_not_installed, "stock"}} = install(bare.schema_name, ctx.actor)

    refute installed?(bare.schema_name)
    refute Repo.get_by(TenantModule, [module_id: "stock"], prefix: bare.schema_name)
    assert audits(bare.schema_name, @action) == []
  end

  test "T-M5-03 a stored map that holds the key (true, then false) is not touched, no audit",
       ctx do
    other = P.tenant_b!(ctx)

    for {schema, value} <- [{ctx.schema, true}, {other.b.schema_name, false}] do
      stored = %{"lot_hold_enabled" => value, "count_freeze_limit_minutes" => 45}
      store!(schema, stored)
      assert {:ok, _} = install(schema, ctx.actor)
      assert stock_settings(schema) == stored
      assert audits(schema, @action) == []
    end
  end

  test "T-M5-04 a stored map with a key the stock schema refuses: install refused, no mes_core row",
       ctx do
    Repo.update_all(
      from(m in TenantModule, where: m.module_id == "stock"),
      [set: [settings: %{"not_in_schema" => 1}]],
      prefix: ctx.schema
    )

    assert {:error, {:on_install_failed, {:settings_validation_failed, _}}} =
             install(ctx.schema, ctx.actor)

    refute installed?(ctx.schema)
    assert stock_settings(ctx.schema) == %{"not_in_schema" => 1}
    assert audits(ctx.schema, @action) == []
  end

  test "T-M5-05 ensure-seeds and upgrade do not write the key after an admin set false", ctx do
    assert {:ok, _} = install(ctx.schema, ctx.actor)

    off = %{"lot_hold_enabled" => false}
    assert api(ctx.tok_a, :put, "/tenant/modules/stock/settings", off).status == 200

    path = "/tenant/modules/mes_core"
    ensured = api(ctx.tok_a, :post, path <> "/ensure-seeds", %{"rationale" => @why})
    assert ensured.status == 200, ensured.resp_body
    assert stock_settings(ctx.schema) == off

    Repo.update_all(
      from(m in TenantModule, where: m.module_id == "mes_core"),
      [set: [version: "0.8.0"]],
      prefix: ctx.schema
    )

    plan = api(ctx.tok_a, :post, path <> "/upgrade/plan", %{})
    assert plan.status == 200, plan.resp_body

    upgraded =
      api(ctx.tok_a, :post, path <> "/upgrade", %{
        "plan_hash" => S.json(plan)["plan_hash"],
        "rationale" => @why
      })

    assert upgraded.status == 200, upgraded.resp_body
    assert stock_settings(ctx.schema) == off
    assert length(audits(ctx.schema, @action)) == 1
  end

  test "T-M5-06 lot count and every stored quality_status unchanged by the install; no catalog_lot.quality_changed entry",
       ctx do
    item = Cat.item!(ctx.schema, "M5ITEM", ctx.ma.uom, %{"tracking_policy" => "lot"}).record_id
    Cat.lot!(ctx.schema, item, "M5-PLAIN")
    Cat.lot!(ctx.schema, item, "M5-Q", %{"quality_status" => "quarantine"})

    before = lot_states(ctx.schema)
    assert :absent in Map.values(before)
    assert "quarantine" in Map.values(before)

    assert {:ok, _} = install(ctx.schema, ctx.actor)

    assert lot_states(ctx.schema) == before
    assert audits(ctx.schema, "catalog_lot.quality_changed") == []
  end

  test "T-M5-07 second tenant gets its own setting; a tenant without mes_core keeps the hold off",
       ctx do
    other = P.tenant_b!(ctx)
    b = other.b.schema_name

    assert {:ok, _} =
             CatalogItems.set_lot_quality(b, other.mb.lot, "quarantine", %{
               actor_id: ctx.actor,
               idempotency_key: Ecto.UUID.generate()
             })

    assert {:ok, _} = install(ctx.schema, ctx.actor)

    refute Map.has_key?(stock_settings(b) || %{}, "lot_hold_enabled")
    assert guard(b, other.mb.lot) == :ok
    assert audits(b, @action) == []

    assert {:ok, _} = install(b, ctx.actor)
    assert stock_settings(b)["lot_hold_enabled"] == true
    assert guard(b, other.mb.lot) == {:held, "lot-quarantine", :unaliased}
    assert length(audits(b, @action)) == 1
  end

  test "T-M5-08 a quarantined lot is then refused 409 posting_held (label lot-quarantine); PUT stock settings with false lets it through",
       ctx do
    assert {:ok, _} = install(ctx.schema, ctx.actor)

    m2 = T.b2!(ctx)
    receipt = P.issue!(ctx)
    P.post_and_complete!(ctx, receipt["id"])
    T.receive!(ctx, ctx.ma, "10")
    doc = T.issue!(ctx, T.body("hand_over", ctx.ma, ctx.ma, m2))
    task = P.pending_task(ctx, doc["id"], "post")
    quarantine!(ctx)

    conn = api(ctx.tok_a, :post, "/tasks/#{task.id}/complete", %{})
    assert conn.status == 409, conn.resp_body
    assert conn.resp_body =~ "posting_held"
    assert conn.resp_body =~ "lot-quarantine"

    stored = api(ctx.tok_a, :get, "/tenant/modules/stock/settings", %{})
    assert stored.status == 200, stored.resp_body
    assert %{"settings" => %{"lot_hold_enabled" => true} = current} = S.json(stored)

    off = Map.put(current, "lot_hold_enabled", false)
    assert api(ctx.tok_a, :put, "/tenant/modules/stock/settings", off).status == 200

    conn = api(ctx.tok_a, :post, "/tasks/#{task.id}/complete", %{})
    assert conn.status == 200, conn.resp_body
    assert P.get!(ctx, doc["id"])["state"] == "posted"
  end
end
