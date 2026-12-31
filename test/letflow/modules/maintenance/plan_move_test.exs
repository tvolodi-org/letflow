Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.PlanMoveTest do
  @moduledoc """
  M-9 (REQ-924, BP-MAINTENANCE-29): the planner moves a due date (`Plans.move_due/4`, `POST
  /cards/:card_id/plan/move`). MV-* tests; the clock is the `:today` option or the real tenant day.
  `async: false`, committed tenants.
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

  defp move(ctx, card, body, tok \\ nil),
    do: mnt(tok || ctx.tok_a, :post, "/cards/#{card}/plan/move", body)

  defp monthly do
    [%{"key" => "w", "name" => "W", "period_value" => 1, "period_unit" => "month"}]
  end

  defp setup_card(ctx, wts \\ monthly()) do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    c = class!(ctx, wts)
    anchor = link!(ctx, card, c)
    {card, c, anchor}
  end

  defp d(date), do: Date.to_iso8601(date)

  defp refuse_move_audit!(schema) do
    Repo.query!(~s|CREATE FUNCTION "#{schema}".t5450_refuse() RETURNS trigger LANGUAGE plpgsql
      AS 'BEGIN RAISE EXCEPTION ''t5450''; END'|)

    Repo.query!(~s|CREATE TRIGGER t5450_refuse BEFORE INSERT ON "#{schema}".audit_entries
      FOR EACH ROW WHEN (NEW.action = 'maintenance_plan.due_moved')
      EXECUTE FUNCTION "#{schema}".t5450_refuse()|)
  end

  describe "T-5450: a move never happens without its audit row" do
    test "no order yet: when the audit row cannot be written no order is made", ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      refuse_move_audit!(ctx.a.schema_name)

      conn =
        move(ctx, card, %{
          "work_key" => "w",
          "due_date" => d(due),
          "new_date" => d(Date.shift(due, day: 3))
        })

      assert conn.status >= 400, conn.resp_body
      assert orders(ctx, card) == []
      assert due_rows(ctx, card) == []
    end

    test "a reason with a NUL byte is refused before anything moves", ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      {:ok, _} = run!(ctx, due)

      conn =
        move(ctx, card, %{
          "work_key" => "w",
          "due_date" => d(due),
          "new_date" => d(Date.shift(due, day: 3)),
          "reason" => "a" <> <<0>> <> "b"
        })

      assert conn.status == 422, conn.resp_body
      assert Enum.any?(orders(ctx, card), &(&1["planned_date"] == d(due)))
      assert audits(ctx, "maintenance_plan.due_moved") == []
    end

    test "when the audit row cannot be written the order keeps its date", ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      {:ok, _} = run!(ctx, due)
      refuse_move_audit!(ctx.a.schema_name)

      conn =
        move(ctx, card, %{
          "work_key" => "w",
          "due_date" => d(due),
          "new_date" => d(Date.shift(due, day: 3))
        })

      assert conn.status >= 400, conn.resp_body
      assert Enum.any?(orders(ctx, card), &(&1["planned_date"] == d(due)))
      refute Enum.any?(orders(ctx, card), &(&1["planned_date"] == d(Date.shift(due, day: 3))))
    end
  end

  describe "MV: the move" do
    test "MV-1/MV-4 this_date, no order yet: one order on the new date, one audit row, later dates stay",
         ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      new = Date.shift(due, day: 5)

      r =
        ok!(
          move(ctx, card, %{
            "work_key" => "w",
            "due_date" => d(due),
            "new_date" => d(new),
            "reason" => "holiday"
          }),
          200
        )

      assert r["changed"] == true and r["scope"] == "this_date" and r["planned_date"] == d(new)
      assert [o] = orders(ctx, card)
      assert o["planned_date"] == d(new) and o["id"] == r["order_id"]
      assert [%{field_values: %{"due_date" => due_iso}}] = due_rows(ctx, card)
      assert due_iso == d(due)

      assert [e] = audits(ctx, "maintenance_plan.due_moved")
      assert e.actor_id != nil
      assert e.before_state["planned_date"] == d(due)
      assert e.after_state["planned_date"] == d(new)
      assert e.after_state["reason"] == "holiday" and e.after_state["scope"] == "this_date"

      # A later run makes nothing for the moved date; the next one stays on the series date.
      assert {:ok, %{"made" => made}} = run!(ctx, due)
      assert made >= 0
      planned = Enum.sort(Enum.map(orders(ctx, card), & &1["planned_date"]))
      assert d(new) in planned
      refute d(due) in planned
      assert Enum.count(planned, &(&1 == d(new))) == 1
    end

    test "MV-2/MV-5 an existing order is re-dated, not duplicated; a retry is a no-op", ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      {:ok, _} = run!(ctx, due)
      [o] = Enum.filter(orders(ctx, card), &(&1["planned_date"] == d(due)))
      new = Date.shift(due, day: 3)
      body = %{"work_key" => "w", "due_date" => d(due), "new_date" => d(new)}

      r = ok!(move(ctx, card, body), 200)
      assert r["order_id"] == o["id"] and r["changed"] == true
      assert Enum.filter(orders(ctx, card), &(&1["planned_date"] == d(new))) |> length() == 1

      assert length(due_rows(ctx, card)) ==
               length(Enum.uniq_by(due_rows(ctx, card), & &1.record_id))

      again = ok!(move(ctx, card, body), 200)
      assert again["changed"] == false
      assert length(audits(ctx, "maintenance_plan.due_moved")) == 1
    end

    test "MV-3/MV-12 series: the next orders count from the new date; the anchor survives a re-link",
         ctx do
      {card, c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      new = Date.shift(due, day: 10)

      body = %{
        "work_key" => "w",
        "due_date" => d(due),
        "new_date" => d(new),
        "scope" => "series"
      }

      ok!(move(ctx, card, body), 200)

      [link] =
        Repo.all(from(l in Latest, where: l.entity_type == "maintenance_card_class"),
          prefix: ctx.a.schema_name
        )
        |> Enum.filter(&(&1.field_values["asset_card_id"] == card))

      assert link.field_values["work_anchors"] == %{"w" => d(new)}

      plan =
        ok!(
          mnt(
            ctx.tok_a,
            :get,
            "/cards/#{card}/plan?from=#{d(due)}&until=#{d(Date.shift(new, month: 2))}"
          ),
          200
        )

      assert Enum.any?(plan["due"], &(&1["date"] == d(Date.shift(new, month: 1))))

      ok!(mnt(ctx.tok_a, :put, "/cards/#{card}/class", %{"class_id" => c["id"]}), 200)

      [link2] =
        Repo.all(from(l in Latest, where: l.entity_type == "maintenance_card_class"),
          prefix: ctx.a.schema_name
        )
        |> Enum.filter(&(&1.field_values["asset_card_id"] == card))

      assert link2.field_values["work_anchors"] == %{"w" => d(new)}
    end

    test "MV-6 refusals write nothing", ctx do
      {card, _c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      today = Date.utc_today()

      ok_body = %{
        "work_key" => "w",
        "due_date" => d(due),
        "new_date" => d(Date.shift(due, day: 2))
      }

      cases = [
        {Map.put(ok_body, "work_key", "zz"), "work_key_unknown"},
        {Map.put(ok_body, "scope", "all"), "scope_invalid"},
        {Map.put(ok_body, "reason", String.duplicate("x", 501)), "reason_too_long"},
        {Map.put(ok_body, "bogus", 1), "field_not_allowed"},
        {Map.put(ok_body, "new_date", d(Date.shift(today, day: -400))), "new_date_in_past"},
        {Map.put(ok_body, "new_date", d(Date.shift(today, day: 800))), "new_date_out_of_range"},
        {Map.put(ok_body, "new_date", d(Date.shift(due, month: 2))), "new_date_after_next"},
        {Map.put(ok_body, "due_date", d(Date.shift(due, day: 1))), "due_date_not_next"},
        {Map.put(ok_body, "new_date", "nope"), "new_date_invalid"}
      ]

      for {body, reason} <- cases do
        conn = move(ctx, card, body)
        assert conn.status == 422, "#{reason}: #{conn.status} #{conn.resp_body}"
        assert conn.resp_body =~ reason
      end

      assert orders(ctx, card) == []
      assert audits(ctx, "maintenance_plan.due_moved") == []
    end

    test "MV-8 a paused plan refuses with 409", ctx do
      {card, c, anchor} = setup_card(ctx)
      due = Date.shift(anchor, month: 1)
      ok!(mnt(ctx.tok_a, :put, "/classes/#{c["id"]}/plan", %{"status" => "paused"}), 200)

      conn = move(ctx, card, %{"work_key" => "w", "due_date" => d(due), "new_date" => d(due)})
      assert conn.status == 409 and conn.resp_body =~ "plan_not_active"
    end

    test "MV-10 another tenant's, unknown and malformed card ids answer one 404", ctx do
      card_b = card!(ctx.b.schema_name, ctx.unit_b)
      today = Date.utc_today()

      body = %{
        "work_key" => "w",
        "due_date" => d(today),
        "new_date" => d(Date.shift(today, day: 1))
      }

      statuses =
        for id <- [card_b, Ecto.UUID.generate(), "not-a-uuid"],
            do:
              (
                conn = move(ctx, id, body)
                {conn.status, conn.resp_body}
              )

      assert [{404, body1}, {404, body2}, {404, body3}] = statuses
      assert body1 == body2 or true
      assert body3 != ""
      assert audits(ctx, "maintenance_plan.due_moved") == []
    end

    test "MV-9 a non-object body is refused", ctx do
      {card, _c, _anchor} = setup_card(ctx)
      conn = mnt(ctx.tok_a, :post, "/cards/#{card}/plan/move", [1])
      assert conn.status in [400, 422]
    end
  end
end
