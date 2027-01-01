Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("posting_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ConclusionReadsTest do
  @moduledoc """
  T-4600 / BP-STOCK-57 slice S3 (`docs/bp/stock/conclusions.md`): the conclusion read routes through
  the full router with real tokens on committed tenants, and the validity borders at a fixed date.
  `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Modules.Stock.ConclusionReads, as: Reads
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG
  alias Letflow.TenantProvisioning

  @moduletag timeout: 300_000

  setup do
    ctx = P.setup!([:a, :b, :s])
    Map.merge(ctx, P.tenant_b!(ctx))
  end

  defp send!(method, path, tok, body, status),
    do: D.request(method, "/conclusions" <> path, tok, body) |> P.status!(status)

  defp read!(ctx, path, status \\ 200), do: send!(:get, path, ctx.tok_a, nil, status)

  defp create!(ctx, number, extra \\ %{}) do
    body =
      Map.merge(
        %{
          "number" => number,
          "conclusion_date" => "2026-03-05",
          "kind" => "export",
          "tnved_code" => "8471300000",
          "valid_from" => day(-10),
          "valid_to" => day(200),
          "items" => [ctx.ma.item]
        },
        extra
      )

    send!(:post, "", ctx.tok_a, body, 201)["id"]
  end

  defp registered!(ctx, number, extra \\ %{}) do
    id = create!(ctx, number, extra)
    send!(:post, "/#{id}/register", ctx.tok_a, %{}, 200)
    id
  end

  defp day(offset), do: Date.utc_today() |> Date.add(offset) |> Date.to_iso8601()

  defp numbers(ctx, query) do
    answer = read!(ctx, "?" <> URI.encode_query(query))
    Enum.map(answer["rows"], & &1["number"])
  end

  # T-4605 (slice S8): the company's own warning window -- the setting of the tenant the prefix names.
  defp set_warning_days!(ctx, days) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(ctx.schema)
    {:ok, tenant} = Identity.get_tenant(tenant_id)

    {:ok, _tenant} =
      Identity.update_tenant_settings(tenant.slug, %{
        "settings" => Map.put(tenant.settings || %{}, "stock.conclusion_warning_days", days)
      })
  end

  describe "validity borders" do
    @fields %{"state" => "registered", "valid_from" => "2026-03-10", "valid_to" => "2026-06-30"}

    for {today, expected} <- [
          {~D[2026-03-09], "not_yet_valid"},
          {~D[2026-03-10], "valid"},
          {~D[2026-05-30], "valid"},
          {~D[2026-05-31], "ending"},
          {~D[2026-06-30], "ending"},
          {~D[2026-07-01], "expired"}
        ] do
      test "#{today} reads as #{expected}" do
        assert Reads.validity(@fields, unquote(Macro.escape(today)), 30) == unquote(expected)
      end
    end

    test "only a registered conclusion has a validity" do
      for state <- ~w(draft cancelled) do
        assert Reads.validity(%{@fields | "state" => state}, ~D[2026-05-31], 30) == nil
      end
    end

    test "the validity filter puts the same record in the same class as the pill", ctx do
      registered!(ctx, "B-1", %{"valid_from" => "2026-03-10", "valid_to" => "2026-06-30"})
      create!(ctx, "B-draft", %{"valid_from" => "2026-03-10", "valid_to" => "2026-06-30"})
      classes = ~w(not_yet_valid valid ending expired)

      for today <- [
            ~D[2026-03-09],
            ~D[2026-03-10],
            ~D[2026-05-30],
            ~D[2026-05-31],
            ~D[2026-06-30],
            ~D[2026-07-01]
          ] do
        expected = Reads.validity(@fields, today, 30)

        for class <- classes do
          {:ok, answer} = Reads.list(ctx.schema, %{"validity" => class}, today)
          found = Enum.map(answer["rows"], &{&1["number"], &1["validity"]})
          assert found == if(class == expected, do: [{"B-1", class}], else: []), "#{today}"
        end
      end
    end
  end

  describe "the company's warning window (T-4605, slice S8)" do
    test "without a setting the window is 30 days", ctx do
      id = registered!(ctx, "W-30", %{"valid_to" => day(45)})

      assert %{"validity" => "valid"} = read!(ctx, "/#{id}")
      assert numbers(ctx, validity: "ending") == []
      assert numbers(ctx, validity: "valid") == ["W-30"]
    end

    test "with the setting at 60 a conclusion that ends in 45 days reads and filters as ending",
         ctx do
      set_warning_days!(ctx, 60)
      id = registered!(ctx, "W-60", %{"valid_to" => day(45)})

      assert %{"validity" => "ending"} = read!(ctx, "/#{id}")
      assert numbers(ctx, validity: "ending") == ["W-60"]
      assert numbers(ctx, validity: "valid") == []
    end
  end

  describe "GET /conclusions" do
    test "an empty register", ctx do
      assert read!(ctx, "") == %{"rows" => [], "total" => 0, "page" => 1, "limit" => 50}
    end

    test "nearest end date first, cancelled hidden unless asked, with validity and item count",
         ctx do
      registered!(ctx, "late", %{"valid_to" => day(300)})
      registered!(ctx, "soon", %{"valid_to" => day(5), "items" => [ctx.ma.item, ctx.ma.lot_item]})
      create!(ctx, "draft", %{"valid_to" => day(100)})
      gone = registered!(ctx, "gone")
      send!(:post, "/#{gone}/cancel", ctx.tok_a, %{"reason" => "typo"}, 200)

      answer = read!(ctx, "")
      assert answer["total"] == 3

      assert Enum.map(answer["rows"], &{&1["number"], &1["validity"], &1["item_count"]}) == [
               {"soon", "ending", 2},
               {"draft", nil, 1},
               {"late", "valid", 1}
             ]

      assert numbers(ctx, state: "cancelled") == ["gone"]
      assert read!(ctx, "?state=all")["total"] == 4
      assert numbers(ctx, state: "draft") == ["draft"]
      assert numbers(ctx, state: "registered") == ["soon", "late"]
      assert numbers(ctx, validity: "ending") == ["soon"]
    end

    test "kind and item filters", ctx do
      create!(ctx, "E-1")
      create!(ctx, "I-1", %{"kind" => "import", "items" => [ctx.ma.lot_item]})

      assert numbers(ctx, kind: "import") == ["I-1"]
      assert numbers(ctx, item: ctx.ma.lot_item) == ["I-1"]
      assert numbers(ctx, item: ctx.ma.item) == ["E-1"]
      assert numbers(ctx, item: ctx.ma.lot_item, kind: "export") == []
      assert numbers(ctx, item: Ecto.UUID.generate()) == []
    end

    test "search by number, customs code prefix, item code and item name", ctx do
      create!(ctx, "KZ-ABC-1", %{"tnved_code" => "8471300000"})
      create!(ctx, "QQ-2", %{"tnved_code" => "0302110000", "items" => [ctx.ma.lot_item]})

      item =
        Repo.one!(from(r in Latest, where: r.record_id == ^ctx.ma.lot_item), prefix: ctx.schema)

      assert numbers(ctx, search: "abc") == ["KZ-ABC-1"]
      assert numbers(ctx, search: "0302 11") == ["QQ-2"]
      assert numbers(ctx, search: "1100") == []
      assert "QQ-2" in numbers(ctx, search: item.field_values["code"])
      assert "QQ-2" in numbers(ctx, search: String.upcase(item.field_values["name"]))
      assert numbers(ctx, search: "no such text %_") == []
    end

    test "sort by number, conclusion date and kind, both directions", ctx do
      create!(ctx, "B", %{"conclusion_date" => "2026-01-02", "kind" => "import"})
      create!(ctx, "A", %{"conclusion_date" => "2026-02-02", "kind" => "export"})

      assert numbers(ctx, sort: "number") == ["A", "B"]
      assert numbers(ctx, sort: "number", dir: "desc") == ["B", "A"]
      assert numbers(ctx, sort: "conclusion_date") == ["B", "A"]
      assert numbers(ctx, sort: "kind", dir: "desc") == ["B", "A"]
    end

    test "pages carry the total of all matches", ctx do
      for n <- 1..3, do: create!(ctx, "P-#{n}", %{"valid_to" => day(n)})

      assert %{"total" => 3, "page" => 1, "limit" => 2, "rows" => first} = read!(ctx, "?limit=2")
      assert Enum.map(first, & &1["number"]) == ["P-1", "P-2"]
      assert numbers(ctx, limit: 2, page: 2) == ["P-3"]
      assert %{"total" => 3, "rows" => []} = read!(ctx, "?limit=2&page=3")
    end

    test "an unknown key or value, a repeated key and an over-long search are 422", ctx do
      for query <- [
            "kind=transit",
            "state=open",
            "validity=soon",
            "item=nope",
            "sort=note",
            "dir=up",
            "page=0",
            "page=x",
            "limit=201",
            "colour=red",
            "kind=import&kind=export",
            "kind[a]=import",
            "search=a%00b",
            "search=" <> String.duplicate("a", 257)
          ] do
        assert read!(ctx, "?" <> query, 422)["reason"] == "invalid_filter", query
      end
    end
  end

  describe "GET /conclusions/:id" do
    test "header, items in line order and the history, newest first", ctx do
      id = create!(ctx, "D-1", %{"items" => [ctx.ma.lot_item, ctx.ma.item]})
      send!(:post, "/#{id}/register", ctx.tok_a, %{}, 200)
      send!(:post, "/#{id}/cancel", ctx.tok_a, %{"reason" => "reissued"}, 200)

      view = read!(ctx, "/#{id}")

      assert %{
               "id" => ^id,
               "number" => "D-1",
               "name" => "D-1 от 05.03.2026",
               "state" => "cancelled",
               "cancel_reason" => "reissued",
               "validity" => nil,
               "history_truncated" => false
             } = view

      assert Enum.map(view["items"], & &1["id"]) == [ctx.ma.lot_item, ctx.ma.item]

      for item <- view["items"] do
        assert is_binary(item["code"]) and is_binary(item["name"]) and is_binary(item["unit"])
        assert item["active"] == true
      end

      assert Enum.map(view["history"], & &1["action"]) == ["cancelled", "registered", "created"]
      assert Enum.all?(view["history"], &(is_binary(&1["actor_id"]) and is_binary(&1["at"])))
      assert hd(view["history"])["after"]["cancel_reason"] == "reissued"
    end

    test "an item made inactive since stays and is marked", ctx do
      id = create!(ctx, "D-2")
      query = from(r in Latest, where: r.record_id == ^ctx.ma.item)
      row = Repo.one!(query, prefix: ctx.schema)

      {1, _} =
        Repo.update_all(query, [set: [field_values: Map.put(row.field_values, "active", false)]],
          prefix: ctx.schema
        )

      assert [%{"active" => false, "code" => code}] = read!(ctx, "/#{id}")["items"]
      assert code == row.field_values["code"]
    end

    test "a deleted draft, a non-uuid id and a query key are refused", ctx do
      id = create!(ctx, "D-3")
      assert read!(ctx, "/#{id}?lang=ru", 422)["reason"] == "invalid_filter"
      send!(:delete, "/#{id}", ctx.tok_a, nil, 204)
      read!(ctx, "/#{id}", 404)
      read!(ctx, "/not-a-uuid", 404)
    end
  end

  describe "who reads" do
    test "another company sees nothing: the same 404 as an unknown id, an empty list", ctx do
      id = registered!(ctx, "X-1")

      foreign = send!(:get, "/#{id}", ctx.tok_b, nil, 404)
      unknown = send!(:get, "/#{Ecto.UUID.generate()}", ctx.tok_b, nil, 404)
      assert Map.delete(foreign, "trace_id") == Map.delete(unknown, "trace_id")

      for query <- ["", "?state=all", "?search=X-1", "?item=#{ctx.ma.item}"] do
        assert %{"total" => 0, "rows" => []} = send!(:get, query, ctx.tok_b, nil, 200)
      end
    end

    test "a scoped caller gets the uniform 404 on both routes", ctx do
      s = S.tenant!("stk-crs", ctx.names.s)
      node = RSG.node!(s.schema_name)
      tok = S.token(ctx, :s, ["TENANT_ADMIN"], sub: "cr-scoped")
      S.get("/balances", tok) |> P.status!(200)

      _ =
        RSG.raw_delete_rows!(
          s.schema_name,
          RSG.group_of!(s.schema_name, "TENANT_ADMIN"),
          "TENANT_ADMIN"
        )

      user = Repo.one!(from(u in User, where: u.username == "cr-scoped"), prefix: s.schema_name)
      :ok = RSG.raw_user_row!(s.schema_name, user.id, "TENANT_ADMIN", node)

      send!(:get, "", tok, nil, 404)
      send!(:get, "/#{Ecto.UUID.generate()}", tok, nil, 404)
    end
  end

  # T-5634: the routes judge the validity on the day of the tenant. `OtherDayZone` makes that day
  # differ from the UTC day at every hour, so a one-day conclusion of the tenant's today reads as
  # `not_yet_valid` or `expired` to a UTC comparison.
  test "the list and the card judge the validity on the day of the tenant (T-5634)", ctx do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(ctx.schema)
    today = tenant_id |> Letflow.OtherDayZone.set!() |> Date.to_iso8601()
    id = registered!(ctx, "TZ-1", %{"valid_from" => today, "valid_to" => today})

    assert %{"validity" => "ending"} = read!(ctx, "/#{id}")
    assert numbers(ctx, validity: "ending") == ["TZ-1"]
  end
end
