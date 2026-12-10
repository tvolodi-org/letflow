Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.PlansDueTest do
  @moduledoc """
  M-10 (REQ-925, BP-MAINTENANCE-30): `Plans.due_items/3` and `GET /plans/due` (DU-*), and the three new
  order-list filters (CD-*). `async: false`, committed tenants, real OIDC bearer tokens for the routes.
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

  describe "CD: order list filters" do
    defp order!(ctx, card, extra) do
      ok!(
        mnt(
          ctx.tok_a,
          :post,
          "/orders",
          Map.merge(
            %{
              "asset_card_id" => card,
              "description" => "w",
              "urgency" => "normal",
              "idempotency_key" => key()
            },
            extra
          )
        ),
        201
      )
    end

    test "CD-1/CD-2 planned range is inclusive, no date is excluded, plan_id narrows", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      plan = Ecto.UUID.generate()

      mk = fn d, p ->
        attrs = %{
          "asset_card_id" => card,
          "description" => "w",
          "urgency" => "normal",
          "type" => "preventive",
          "planned_date" => d
        }

        opts = %{actor_id: @actor, plan_id: p, idempotency_key: key()}
        {:ok, view} = Letflow.Modules.Maintenance.Orders.create(ctx.a.schema_name, attrs, opts)
        view
      end

      a = mk.("2030-01-10", plan)["id"]
      b = mk.("2030-01-20", nil)["id"]
      _c = mk.("2030-02-20", plan)
      none = order!(ctx, card, %{})["id"]

      ids = fn q ->
        ctx.tok_a
        |> mnt(:get, "/orders?" <> q)
        |> ok!(200)
        |> Map.fetch!("rows")
        |> Enum.map(& &1["id"])
        |> Enum.sort()
      end

      assert ids.("planned_from=2030-01-10&planned_until=2030-01-20") == Enum.sort([a, b])
      assert ids.("planned_from=2030-01-11&planned_until=2030-01-19") == []
      assert ids.("planned_until=2030-01-10") == [a]

      assert ids.("plan_id=#{plan}&planned_from=2030-01-01&planned_until=2030-02-28") |> length() ==
               2

      refute none in ids.("planned_from=2000-01-01")
      assert none in ids.("limit=200")
    end

    test "CD-3 bad values are refused with 422 invalid_filter", ctx do
      for q <- [
            "planned_from=2026-13-01",
            "planned_from=2026-01-011",
            "planned_from=2026-02-01&planned_until=2026-01-01",
            "planned_from=2026-01-01&planned_until=2026-03-05",
            "plan_id=nope"
          ] do
        conn = mnt(ctx.tok_a, :get, "/orders?" <> q)
        assert conn.status == 422, "#{q}: #{conn.resp_body}"
        assert conn.resp_body =~ "invalid_filter"
      end
    end

    test "CD-4 no new key answers as before", ctx do
      assert %{"rows" => [_ | _]} = ok!(mnt(ctx.tok_a, :get, "/orders"), 200)
    end
  end

  describe "DU: the calendar of due work" do
    defp due(ctx, from, until, extra \\ "") do
      mnt(ctx.tok_a, :get, "/plans/due?from=#{from}&until=#{until}#{extra}")
    end

    defp iso(d), do: Date.to_iso8601(d)

    test "DU-1 absorb: one entry on the common date with includes; add_up: one per work", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      anchor = link!(ctx, card, c)
      day = Date.shift(anchor, month: 3)

      rows = ok!(due(ctx, iso(day), iso(day)), 200)["rows"]
      assert [%{"work_key" => "lube", "includes" => [%{"key" => "check"}]} = row] = rows
      assert row["date"] == iso(day) and row["asset"]["id"] == card
      assert row["class"]["id"] == c["id"] and row["work_name"] == "Lubrication"

      ok!(mnt(ctx.tok_a, :put, "/settings", %{"combine_mode" => "add_up"}), 200)
      rows = ok!(due(ctx, iso(day), iso(day)), 200)["rows"]
      assert Enum.sort(Enum.map(rows, & &1["work_key"])) == ["check", "lube"]
      assert Enum.all?(rows, &(&1["includes"] == []))
    end

    test "DU-2 a date made into an order is not listed", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 10, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)
      assert {:ok, %{"made" => 3}} = run!(ctx, anchor)
      # The run made 10, 20, 30 days; 40 is beyond the horizon and stays.
      rows = ok!(due(ctx, iso(anchor), iso(Date.shift(anchor, day: 50))), 200)["rows"]
      assert Enum.map(rows, & &1["date"]) |> Enum.all?(&(&1 > iso(Date.shift(anchor, day: 30))))
      assert rows != []
    end

    test "DU-3 only the last past date of a work shows, flagged overdue", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      today = Date.shift(anchor, month: 6, day: 5)

      body =
        Plans.due_items(
          ctx.a.schema_name,
          %{
            "from" => iso(Date.shift(anchor, month: 6)),
            "until" => iso(Date.shift(today, day: 40))
          },
          %{today: today}
        )

      assert {:ok, %{"today" => t, "rows" => rows}} = body
      assert t == iso(today)
      {past, future} = Enum.split_with(rows, &(&1["date"] < iso(today)))
      assert [%{"date" => d, "overdue" => true}] = past
      assert d == iso(Date.shift(anchor, month: 6))
      assert Enum.all?(future, &(&1["overdue"] == false))
    end

    test "DU-4 a paused plan shows nothing; class_id narrows; unknown class is empty", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      d = iso(Date.shift(anchor, month: 1))
      assert [_] = ok!(due(ctx, d, d, "&class_id=#{c["id"]}"), 200)["rows"]
      assert [] = ok!(due(ctx, d, d, "&class_id=#{Ecto.UUID.generate()}"), 200)["rows"]
      ok!(mnt(ctx.tok_a, :put, "/classes/#{c["id"]}/plan", %{"status" => "paused"}), 200)
      assert [] = ok!(due(ctx, d, d), 200)["rows"]
    end

    test "DU-5 the cap truncates honestly and keeps the earliest dates", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)

      c =
        class!(ctx, [%{"key" => "w", "name" => "W", "period_value" => 1, "period_unit" => "day"}])

      anchor = link!(ctx, card, c)
      from = iso(Date.shift(anchor, day: 1))
      until = iso(Date.shift(anchor, day: 20))

      assert {:ok, %{"truncated" => true, "rows" => rows}} =
               Plans.due_items(ctx.a.schema_name, %{"from" => from, "until" => until}, %{cap: 5})

      assert Enum.map(rows, & &1["date"]) == for(n <- 1..5, do: iso(Date.shift(anchor, day: n)))
    end

    test "DU-6 range rules", ctx do
      for q <- [
            "",
            "?from=2030-01-01",
            "?from=2030-02-01&until=2030-01-01",
            "?from=2030-01-01&until=2030-03-05",
            "?from=2030-01-01&until=2030-01-02&x=1",
            "?from=2030-01-01&until=2030-01-02&class_id=bad"
          ] do
        conn = mnt(ctx.tok_a, :get, "/plans/due" <> q)
        assert conn.status == 422, "#{q}: #{conn.resp_body}"
        assert conn.resp_body =~ "invalid_range"
      end
    end

    test "DU-7 the view writes nothing", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)

      count = fn ->
        {Repo.aggregate(Latest, :count, prefix: ctx.a.schema_name),
         Repo.aggregate(Entry, :count, prefix: ctx.a.schema_name)}
      end

      before = count.()
      ok!(due(ctx, iso(anchor), iso(Date.shift(anchor, day: 60))), 200)
      assert count.() == before
    end

    test "DU-8 another tenant sees nothing, a role without the atom gets 403, flag off 404",
         ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx, [hd(@wts)])
      anchor = link!(ctx, card, c)
      d = iso(Date.shift(anchor, month: 1))
      assert [_] = ok!(due(ctx, d, d), 200)["rows"]

      conn = mnt(ctx.tok_b, :get, "/plans/due?from=#{d}&until=#{d}&class_id=#{c["id"]}")
      assert ok!(conn, 200)["rows"] == []

      worker = S.token(ctx, :a, ["TASK_WORKER"], sub: "mnt-du-worker")
      assert mnt(worker, :get, "/plans/due?from=#{d}&until=#{d}").status == 403

      old = Application.get_env(:letflow, :maintenance_enabled)
      Application.put_env(:letflow, :maintenance_enabled, false)
      on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, old) end)
      assert due(ctx, d, d).status == 404
    end
  end
end
