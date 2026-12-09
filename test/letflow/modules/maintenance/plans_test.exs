Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.PlansTest do
  @moduledoc """
  M-7 B (REQ-916, BP-MAINTENANCE-26): the plan engine `Plans.run/2` and `Plans.set_status/4`, and the two
  routes. PL-1..PL-11 call the engine as a function (the clock is the `:today` option); RT-* go through the
  full `Letflow.Router` with real OIDC bearer tokens. `async: false`, committed tenants.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: A
  alias Letflow.Audit.Entry
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Installs
  alias Letflow.Modules.Maintenance.Plans
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"
  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]
  @wts [
    %{"key" => "check", "name" => "Check", "period_value" => 1, "period_unit" => "month"},
    %{"key" => "lube", "name" => "Lubrication", "period_value" => 3, "period_unit" => "month"}
  ]

  setup do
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

  defp class!(ctx, wts \\ @wts) do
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

  @actor "5d3f6a40-0000-4000-8000-000000000001"

  defp run!(ctx, today), do: Plans.run(ctx.a.schema_name, %{actor_id: @actor, today: today})

  defp orders(ctx, card) do
    rows = ok!(mnt(ctx.tok_a, :get, "/orders?limit=200"), 200)["rows"]
    Enum.filter(rows, &(&1["asset"]["id"] == card and &1["plan_id"]))
  end

  defp due_rows(ctx, card) do
    from(l in Latest,
      where:
        l.entity_type == "maintenance_plan_due" and
          fragment("?->>'asset_card_id' = ?", l.field_values, ^card)
    )
    |> Repo.all(prefix: ctx.a.schema_name)
  end

  defp audits(ctx, action) do
    Repo.all(from(e in Entry, where: e.action == ^action), prefix: ctx.a.schema_name)
  end

  describe "PL: the engine" do
    test "PL-1/PL-2 one order per due date, a rerun makes nothing", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 10, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)

      assert {:ok, %{"made" => 3, "failed_count" => 0} = r1} = run!(ctx, anchor)
      assert r1["until"] == Date.to_iso8601(Date.shift(anchor, day: 30))

      expected = for n <- [10, 20, 30], do: Date.to_iso8601(Date.shift(anchor, day: n))
      orders = orders(ctx, card)
      assert Enum.sort(Enum.map(orders, & &1["planned_date"])) == expected
      assert Enum.all?(orders, &(&1["type"] == "preventive" and &1["plan_id"] == c["id"]))
      assert length(due_rows(ctx, card)) == 3
      assert {:ok, %{"made" => 0}} = run!(ctx, anchor)
      assert length(orders(ctx, card)) == 3
    end

    test "PL-3 an order made first with the entry key is found again", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      date = anchor |> Date.shift(month: 1) |> Date.to_iso8601()

      attrs = %{
        "asset_card_id" => card,
        "description" => "Check",
        "urgency" => "normal",
        "type" => "preventive",
        "planned_date" => date
      }

      opts = %{
        actor_id: @actor,
        plan_id: c["id"],
        idempotency_key: Plans.order_key(card, c["id"], "check", date)
      }

      assert {:ok, _} = Letflow.Modules.Maintenance.Orders.create(ctx.a.schema_name, attrs, opts)
      assert {:ok, %{"made" => 0, "existing" => 1}} = run!(ctx, Date.shift(anchor, day: 5))
      assert length(due_rows(ctx, card)) == 1
    end

    test "PL-4 absorb: one order with both names; add_up: one per work", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      anchor = link!(ctx, card, c)
      # The third month: both works are due.
      today = Date.shift(anchor, month: 3)
      assert {:ok, %{"combine_mode" => "absorb"}} = run!(ctx, Date.shift(today, day: -1))

      rows = due_rows(ctx, card)
      common = rows |> Enum.filter(&(&1.field_values["due_date"] == Date.to_iso8601(today)))
      assert Enum.sort(Enum.map(common, & &1.field_values["role"])) == ["included", "lead"]
      assert common |> Enum.map(& &1.field_values["order_id"]) |> Enum.uniq() |> length() == 1
      lead = Enum.find(common, &(&1.field_values["role"] == "lead"))
      assert lead.field_values["work_key"] == "lube"
      common_order = Enum.find(orders(ctx, card), &(&1["id"] == lead.field_values["order_id"]))

      assert common_order["description"] =~ "Lubrication" and
               common_order["description"] =~ "Check"
    end

    test "PL-4b add_up makes one order per work on the common date", ctx do
      ok!(mnt(ctx.tok_a, :put, "/settings", %{"combine_mode" => "add_up"}), 200)
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      anchor = link!(ctx, card, c)
      today = Date.shift(anchor, month: 3)
      assert {:ok, %{"combine_mode" => "add_up"}} = run!(ctx, Date.shift(today, day: -1))

      on_common = Enum.filter(orders(ctx, card), &(&1["planned_date"] == Date.to_iso8601(today)))
      assert length(on_common) == 2
    end

    test "PL-5 caps: per class and per run, the rest waits for a later run", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 1, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)

      ok!(
        req(:put, "/api/v1/tenant/modules/maintenance/settings", ctx.tok_a, %{
          "plan_cap_per_class" => 2,
          "plan_horizon_days" => 10
        }),
        200
      )

      assert {:ok, %{"made" => 2, "waiting" => 8}} = run!(ctx, anchor)
      assert {:ok, %{"made" => 2, "waiting" => 6}} = run!(ctx, anchor)
      assert length(due_rows(ctx, card)) == 4
    end

    test "PL-12 a budget holds the per-class and per-run caps across batches", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 1, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)
      opts = %{actor_id: @actor, today: anchor}

      # 19 of the 20 per-class orders were made earlier today: one more fits, the rest waits.
      budget = %{limit: 5, used_by_class: %{c["id"] => 19}}

      assert {:ok, %{"made" => 1, "waiting" => waiting}} =
               Plans.run(ctx.a.schema_name, Map.put(opts, :budget, budget))

      assert waiting > 0

      # The per-run limit of the batch holds when the class has room.
      assert {:ok, %{"made" => 2}} =
               Plans.run(
                 ctx.a.schema_name,
                 Map.put(opts, :budget, %{limit: 2, used_by_class: %{}})
               )
    end

    test "PL-13 the manual run keeps its audit shape: a person, trigger manual", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      link!(ctx, card, c)
      ok!(mnt(ctx.tok_a, :post, "/plans/run", %{}), 200)

      assert [row | _] = audits(ctx, "maintenance_plan.run")
      assert row.actor_kind == "user"
      assert is_binary(row.actor_id)
      assert row.after_state["trigger"] == "manual"
    end

    test "PL-14 a system run names no actor in the run row nor in the order rows", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 10, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)

      assert {:ok, %{"made" => 3}} =
               Plans.run(ctx.a.schema_name, %{
                 actor_id: Letflow.EventStore.platform_actor_id(),
                 actor_kind: "system",
                 trigger: "sweep",
                 today: anchor
               })

      assert [row] =
               audits(ctx, "maintenance_plan.run") |> Enum.filter(&(&1.actor_kind == "system"))

      assert is_nil(row.actor_id) and row.after_state["trigger"] == "sweep"

      created =
        audits(ctx, "maintenance_work_order.created") |> Enum.filter(&(&1.actor_kind == "system"))

      assert length(created) == 3 and Enum.all?(created, &is_nil(&1.actor_id))
    end

    test "PL-6 a long stop makes only the last past order and names the skipped ones", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      today = Date.shift(anchor, month: 6, day: 5)
      assert {:ok, %{"made" => 2, "skipped_periods" => 5}} = run!(ctx, today)

      past = Enum.filter(orders(ctx, card), &(&1["planned_date"] < Date.to_iso8601(today)))
      assert [%{"planned_date" => last}] = past
      assert last == Date.to_iso8601(Date.shift(anchor, month: 6))

      assert [entry] = audits(ctx, "maintenance_plan.periods_skipped")
      assert entry.after_state["made_for"] == last
      assert entry.after_state["skipped_count"] == 5
      assert length(entry.after_state["skipped"]["check"]) == 5
    end

    test "PL-7 pause makes nothing; resume skips the dates of the pause; end is final", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)

      assert {:ok, %{"plan_status" => "paused"}} =
               Plans.set_status(ctx.a.schema_name, c["id"], "paused", %{actor_id: key()})

      assert {:ok, %{"made" => 0}} = run!(ctx, Date.shift(anchor, month: 2))
      resume_day = Date.shift(anchor, month: 2)

      assert {:ok, %{"plan_status" => "active", "plan_resumed_on" => on}} =
               Plans.set_status(ctx.a.schema_name, c["id"], "active", %{
                 actor_id: key(),
                 today: resume_day
               })

      assert on == Date.to_iso8601(resume_day)
      assert {:ok, %{"made" => made, "skipped_periods" => 0}} = run!(ctx, resume_day)
      assert made >= 1
      assert Enum.all?(orders(ctx, card), &(&1["planned_date"] >= on))

      assert {:ok, %{"plan_status" => "ended"}} =
               Plans.set_status(ctx.a.schema_name, c["id"], "ended", %{actor_id: key()})

      assert {:error, :plan_ended} =
               Plans.set_status(ctx.a.schema_name, c["id"], "active", %{actor_id: key()})

      assert {:error, :plan_status_invalid} =
               Plans.set_status(ctx.a.schema_name, c["id"], "bogus", %{actor_id: key()})

      assert {:ok, %{"made" => 0}} = run!(ctx, Date.shift(anchor, month: 9))
      assert length(audits(ctx, "maintenance_plan.status_changed")) == 3
    end

    test "PL-8 an excluded work, an inactive class and a card without a unit", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)

      ok!(
        mnt(ctx.tok_a, :put, "/cards/#{card}/class", %{
          "class_id" => c["id"],
          "exceptions" => %{"check" => %{"excluded" => true}}
        }),
        200
      )

      assert {:ok, %{"made" => 0}} = run!(ctx, anchor)

      ok!(
        mnt(ctx.tok_a, :put, "/classes/#{c["id"]}", %{
          "name" => "Pumps",
          "work_types" => [hd(@wts)],
          "active" => false
        }),
        200
      )

      assert {:ok, %{"made" => 0}} = run!(ctx, anchor)
    end

    test "PL-9/PL-10 a run of tenant A touches nothing of B; no class means zeros", ctx do
      assert {:ok, %{"made" => 0, "waiting" => 0, "failed_count" => 0}} =
               Plans.run(ctx.b.schema_name, %{actor_id: key(), today: Date.utc_today()})

      assert {:ok, %{"made" => 0, "combine_mode" => "absorb"}} = run!(ctx, Date.utc_today())
    end

    test "PL-11 the due key is unique", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      assert {:ok, %{"made" => 1}} = run!(ctx, Date.shift(anchor, day: 5))
      [row] = due_rows(ctx, card)

      attrs = %{
        entity_type: "maintenance_plan_due",
        field_values: row.field_values,
        actor_id: key(),
        idempotency_key: key()
      }

      owner = Letflow.Entities.ManagedTypes.owner_for!(Letflow.Modules.Maintenance)
      # scope-all: SEC-518-R1 (test: a second row with the same due key is refused)
      assert {:error, _} = Letflow.Entities.Records.create_record(attrs, ctx.a.schema_name, owner)
    end
  end

  describe "ST/RT: settings and routes" do
    test "ST-1 settings readers default; the schema refuses a zero cap", ctx do
      assert %{horizon_days: 30, cap_per_class: 20, cap_per_run: 100, combine_mode: "absorb"} =
               Letflow.Modules.Maintenance.Settings.plan_settings(ctx.a.schema_name)

      conn =
        req(:put, "/api/v1/tenant/modules/maintenance/settings", ctx.tok_a, %{
          "plan_cap_per_run" => 0
        })

      assert conn.status in [400, 422]
    end

    test "RT-1/RT-3/RT-4 the run route and the plan route", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      link!(ctx, card, c)

      run = ok!(mnt(ctx.tok_a, :post, "/plans/run", %{}), 200)
      assert Map.has_key?(run, "made") and Map.has_key?(run, "failed_count")

      conn = mnt(ctx.tok_a, :post, "/plans/run", %{"x" => 1})
      assert conn.status == 422

      path = "/classes/#{c["id"]}/plan"

      assert ok!(mnt(ctx.tok_a, :put, path, %{"status" => "paused"}), 200)["plan_status"] ==
               "paused"

      assert ok!(mnt(ctx.tok_a, :put, path, %{"status" => "ended"}), 200)["plan_status"] ==
               "ended"

      assert mnt(ctx.tok_a, :put, path, %{"status" => "active"}).status == 409
      assert mnt(ctx.tok_a, :put, path, %{"status" => "x"}).status == 422
      assert mnt(ctx.tok_a, :put, path, %{"other" => "x"}).status == 422
    end

    test "RT-2 roles without the atom get 403; another tenant's class is 404", ctx do
      c = class!(ctx)

      for role <- ["TASK_WORKER", "PROCESS_OPERATOR", "STOREKEEPER", "TENANT_AUDITOR"] do
        tok = S.token(ctx, :a, [role], sub: "mnt-pl-#{role}")
        assert mnt(tok, :post, "/plans/run", %{}).status == 403
        assert mnt(tok, :put, "/classes/#{c["id"]}/plan", %{"status" => "paused"}).status == 403
      end

      other = mnt(ctx.tok_b, :put, "/classes/#{c["id"]}/plan", %{"status" => "paused"})

      unknown =
        mnt(ctx.tok_b, :put, "/classes/#{Ecto.UUID.generate()}/plan", %{"status" => "paused"})

      assert other.status == 404, other.resp_body
      assert unknown.status == 404

      assert Regex.replace(~r/"trace_id":"[^"]*"/, other.resp_body, "") ==
               Regex.replace(~r/"trace_id":"[^"]*"/, unknown.resp_body, "")
    end

    test "RT-2b the flag off answers 404", ctx do
      old = Application.get_env(:letflow, :maintenance_enabled)
      Application.put_env(:letflow, :maintenance_enabled, false)
      on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, old) end)
      assert mnt(ctx.tok_a, :post, "/plans/run", %{}).status == 404
    end
  end
end
