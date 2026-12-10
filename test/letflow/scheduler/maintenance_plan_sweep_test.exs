Code.require_file("../modules/stock/stock_fixture.exs", __DIR__)
Code.require_file("../modules/assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Scheduler.MaintenancePlanSweepTest do
  @moduledoc """
  M-7 C (REQ-922, BP-MAINTENANCE-27): the daily sweep `MaintenancePlanSweep.run/2` on committed tenants, the
  Poller tick, and the config switches. `async: false`; the clock is the `:now` option.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: A
  alias Letflow.Audit.Entry
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Installs
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Scheduler.MaintenancePlanSweep
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"
  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]

  setup do
    prior = Application.get_env(:letflow, :maintenance_plan_sweep)
    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: true, hour: 0)

    on_exit(fn ->
      if prior,
        do: Application.put_env(:letflow, :maintenance_plan_sweep, prior),
        else: Application.delete_env(:letflow, :maintenance_plan_sweep)
    end)

    ctx = S.setup_oidc!([:a, :b])
    a = tenant!("mnt-pa", ctx.names.a)
    b = tenant!("mnt-pb", ctx.names.b)

    ctx =
      Map.merge(ctx, %{
        a: a,
        b: b,
        tok_a: S.token(ctx, :a, ["TENANT_ADMIN"]),
        tok_b: S.token(ctx, :b, ["TENANT_ADMIN"])
      })

    ctx = Map.merge(ctx, %{unit_a: unit!(ctx.tok_a), unit_b: unit!(ctx.tok_b)})
    # One order through the route activates the order process of tenant A.
    card = card!(a.schema_name, ctx.unit_a)

    ok!(
      mnt(ctx.tok_a, :post, "/orders", %{
        "asset_card_id" => card,
        "description" => "warm up",
        "urgency" => "normal",
        "idempotency_key" => key()
      }),
      201
    )

    {:ok, ctx}
  end

  defp tenant!(prefix, realm) do
    t = S.tenant!(prefix, realm, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- @modules do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(), prefix: t.schema_name, rationale: "test: M-7 B")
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

  defp key, do: Ecto.UUID.generate()
  defp mnt(tok, method, path, body \\ nil), do: req(method, @base <> path, tok, body)

  defp ok!(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    Jason.decode!(conn.resp_body)
  end

  defp org!(tok, path, body) do
    ok!(
      req(:post, "/api/v1/modules/org" <> path, tok, Map.put(body, "idempotency_key", key())),
      201
    )
  end

  defp unit!(tok) do
    n = System.unique_integer([:positive])

    le =
      org!(tok, "/legal-entities", %{
        "code" => "L#{n}",
        "name" => "L#{n}",
        "bin" => String.pad_leading("#{n}", 12, "1")
      })["record_id"]

    site =
      org!(tok, "/sites", %{"code" => "S#{n}", "name" => "S#{n}", "legal_entity_id" => le})[
        "record_id"
      ]

    org!(tok, "/units", %{
      "code" => "U#{n}",
      "name" => "U#{n}",
      "legal_entity_id" => le,
      "site_id" => site
    })["record_id"]
  end

  defp card!(schema, unit, extra \\ %{}) do
    n = "M-#{System.unique_integer([:positive])}"

    A.card!(
      schema,
      n,
      Map.merge(
        %{
          "org_unit_id" => unit,
          "acquisition_cost" => "987654321.000000000",
          "name" => "Pump #{n}"
        },
        extra
      )
    ).record_id
  end

  defp class!(ctx, wts) do
    ok!(
      mnt(ctx.tok_a, :post, "/classes", %{
        "code" => "C#{System.unique_integer([:positive])}",
        "name" => "Pumps",
        "work_types" => wts,
        "idempotency_key" => key()
      }),
      201
    )
  end

  # Links a card to a class and returns the date of the link (the anchor).
  defp link!(ctx, card, class) do
    link = ok!(mnt(ctx.tok_a, :put, "/cards/#{card}/class", %{"class_id" => class["id"]}), 200)
    Date.from_iso8601!(link["linked_on"])
  end

  defp w10, do: [%{"key" => "w", "name" => "W", "period_value" => 10, "period_unit" => "day"}]

  defp planned!(ctx, wts \\ w10()) do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    c = class!(ctx, wts)
    link!(ctx, card, c)
    {card, c}
  end

  defp audits(ctx, action, prefix \\ nil) do
    Repo.all(from(e in Entry, where: e.action == ^action), prefix: prefix || ctx.a.schema_name)
  end

  defp leads(prefix) do
    from(l in Latest,
      where:
        l.entity_type == "maintenance_plan_due" and
          fragment("?->>'role' = 'lead'", l.field_values)
    )
    |> Repo.all(prefix: prefix)
  end

  defp sweep(ctx, opts \\ []), do: MaintenancePlanSweep.run(ctx.a.schema_name, opts)

  test "SW-1 the flag is off by default and nothing happens", ctx do
    assert Application.get_env(:letflow, :maintenance_plan_sweep) |> Keyword.get(:enabled)
    Application.put_env(:letflow, :maintenance_plan_sweep, [])
    refute MaintenancePlanSweep.enabled?()
    planned!(ctx)
    assert {:skipped, :disabled} = sweep(ctx)
    assert leads(ctx.a.schema_name) == []
    assert audits(ctx, "maintenance_plan.run") == []
    # only the boolean true turns it on
    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: "true")
    refute MaintenancePlanSweep.enabled?()
  end

  test "SW-1b the shipped default is off", _ctx do
    assert File.read!("config/config.exs") =~
             "config :letflow, :maintenance_plan_sweep, enabled: false"
  end

  test "SW-2 module off or not installed: skipped", ctx do
    planned!(ctx)
    Application.put_env(:letflow, :maintenance_enabled, false)
    on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, true) end)
    assert {:skipped, :module_disabled} = sweep(ctx)
    Application.put_env(:letflow, :maintenance_enabled, true)

    Repo.update_all(
      from(m in Letflow.Modules.TenantModule, where: m.module_id == "maintenance"),
      [set: [status: :uninstalled]],
      prefix: ctx.a.schema_name
    )

    assert {:skipped, :not_installed} = sweep(ctx)
  end

  test "SW-3 runs from the hour of the tenant zone, once a day", ctx do
    planned!(ctx)
    now = DateTime.utc_now()
    zone = TenantTimezone.of_tenant_id(ctx.a.tenant_id)
    {:ok, %Time{hour: h}} = TenantTimezone.local_time(now, zone)

    if h < 23 do
      Application.put_env(:letflow, :maintenance_plan_sweep, enabled: true, hour: h + 1)
      assert {:skipped, :not_yet} = sweep(ctx, now: now)
      assert leads(ctx.a.schema_name) == []
    end

    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: true, hour: h)
    assert {:ran, %{"made" => 3, "waiting" => 0}} = sweep(ctx, now: now)
    assert length(leads(ctx.a.schema_name)) == 3
    assert {:skipped, :done_today} = sweep(ctx, now: now)
    assert length(leads(ctx.a.schema_name)) == 3
  end

  test "SW-4/SW-7 the system makes the orders and its audit rows name no person", ctx do
    {card, c} = planned!(ctx)
    assert {:ran, %{"made" => 3, "trigger" => "sweep"}} = sweep(ctx)

    orders =
      ok!(mnt(ctx.tok_a, :get, "/orders?limit=200"), 200)["rows"]
      |> Enum.filter(&(&1["asset"]["id"] == card and &1["plan_id"] == c["id"]))

    assert length(orders) == 3 and Enum.all?(orders, &(&1["type"] == "preventive"))

    assert [run] =
             audits(ctx, "maintenance_plan.run") |> Enum.filter(&(&1.actor_kind == "system"))

    assert is_nil(run.actor_id) and run.after_state["trigger"] == "sweep"

    created =
      audits(ctx, "maintenance_work_order.created") |> Enum.filter(&(&1.actor_kind == "system"))

    assert length(created) == 3 and Enum.all?(created, &is_nil(&1.actor_id))
  end

  test "SW-5 both combine modes through the sweep", ctx do
    wts = [
      %{"key" => "a", "name" => "Short", "period_value" => 10, "period_unit" => "day"},
      %{"key" => "b", "name" => "Long", "period_value" => 20, "period_unit" => "day"}
    ]

    {card, _c} = planned!(ctx, wts)
    assert {:ran, %{"combine_mode" => "absorb"}} = sweep(ctx)
    # 10, 20, 30 days: the 20th day is ONE visit (b absorbs a)
    rows = ok!(mnt(ctx.tok_a, :get, "/orders?limit=200"), 200)["rows"]
    mine = Enum.filter(rows, &(&1["asset"]["id"] == card and &1["plan_id"]))
    by_date = Enum.frequencies_by(mine, & &1["planned_date"])
    assert Enum.all?(by_date, fn {_d, n} -> n == 1 end)
  end

  test "SW-6 caps hold per day across batches", ctx do
    ok!(
      req(:put, "/api/v1/tenant/modules/maintenance/settings", ctx.tok_a, %{
        "plan_cap_per_class" => 3,
        "plan_horizon_days" => 10
      }),
      200
    )

    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: true, hour: 0, batch: 2)
    planned!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 1, "period_unit" => "day"}])

    assert {:ran, %{"made" => 2, "waiting" => w1}} = sweep(ctx)
    assert w1 > 0
    assert {:ran, %{"made" => 1}} = sweep(ctx)

    # the class cap is reached and nothing is waiting: the day is done, the next look makes nothing
    assert {:skipped, :done_today} = sweep(ctx)
    assert length(leads(ctx.a.schema_name)) == 3
  end

  test "SW-8 the system never activates the order process", ctx do
    # Tenant B has no active order definition (only tenant A was warmed up).
    card = card!(ctx.b.schema_name, ctx.unit_b)

    c =
      ok!(
        mnt(ctx.tok_b, :post, "/classes", %{
          "code" => "CB",
          "name" => "B",
          "work_types" => w10(),
          "idempotency_key" => key()
        }),
        201
      )

    ok!(mnt(ctx.tok_b, :put, "/cards/#{card}/class", %{"class_id" => c["id"]}), 200)

    assert {:ran, %{"made" => 0, "failed_count" => 3}} =
             MaintenancePlanSweep.run(ctx.b.schema_name)

    assert leads(ctx.b.schema_name) == []
  end

  test "SW-9 one tenant's sweep touches nothing of another", ctx do
    planned!(ctx)
    before_b = length(audits(ctx, "maintenance_plan.run", ctx.b.schema_name))
    assert {:ran, _} = sweep(ctx)
    assert leads(ctx.b.schema_name) == []
    assert length(audits(ctx, "maintenance_plan.run", ctx.b.schema_name)) == before_b
  end

  test "SW-10 two checks at once make no duplicate", ctx do
    planned!(ctx)

    results =
      [Task.async(fn -> sweep(ctx) end), Task.async(fn -> sweep(ctx) end)]
      |> Task.await_many(60_000)

    assert Enum.any?(results, &match?({:ran, _}, &1))
    assert length(leads(ctx.a.schema_name)) == 3
  end

  test "SW-11 an installed tenant with no plan writes nothing", ctx do
    before = length(Repo.all(Entry, prefix: ctx.a.schema_name))
    assert {:skipped, :no_plan} = sweep(ctx)
    assert length(Repo.all(Entry, prefix: ctx.a.schema_name)) == before
  end

  test "SW-12 settings fall back to the defaults on bad values", _ctx do
    Application.put_env(:letflow, :maintenance_plan_sweep,
      hour: 99,
      interval_minutes: 0,
      batch: 500
    )

    assert MaintenancePlanSweep.hour() == 2
    assert MaintenancePlanSweep.interval_minutes() == 15
    assert MaintenancePlanSweep.batch() == 20
    assert MaintenancePlanSweep.due?(nil)
    refute MaintenancePlanSweep.due?(DateTime.utc_now())
  end

  test "PO-1/PO-2 the Poller tick runs the sweep only while the flag is on", ctx do
    planned!(ctx)

    tick = %{
      last_retention_run_at: nil,
      last_tick_started_at: nil,
      last_partition_maintenance_run_at: nil
    }

    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: false)
    assert {:noreply, state} = Letflow.Scheduler.Poller.handle_info(:tick, tick)
    refute Map.get(state, :last_maintenance_plan_sweep_at)
    assert leads(ctx.a.schema_name) == []

    Application.put_env(:letflow, :maintenance_plan_sweep, enabled: true, hour: 0)
    assert {:noreply, state} = Letflow.Scheduler.Poller.handle_info(:tick, tick)
    assert %DateTime{} = state.last_maintenance_plan_sweep_at
    assert length(leads(ctx.a.schema_name)) == 3
  end
end
