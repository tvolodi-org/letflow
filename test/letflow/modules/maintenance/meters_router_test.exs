Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.MetersRouterTest do
  @moduledoc """
  M-8 (REQ-923, BP-MAINTENANCE-28): meters and hand-entered readings through the full `Letflow.Router` with real OIDC bearer tokens on
  committed tenants: MT-1..MT-12 (create, enter, list, lower value, correction, input rules, paging, atom, isolation, flag, retry). `async: false`, Sandbox `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: A
  alias Letflow.Audit.Entry
  alias Letflow.Modules.Installs
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"
  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]

  setup do
    ctx = S.setup_oidc!([:a, :b, :s, :n])
    a = tenant!("mnt-ra", ctx.names.a)
    b = tenant!("mnt-rb", ctx.names.b)

    ctx =
      Map.merge(ctx, %{
        a: a,
        b: b,
        tok_a: S.token(ctx, :a, ["TENANT_ADMIN"]),
        tok_b: S.token(ctx, :b, ["TENANT_ADMIN"])
      })

    {:ok, Map.merge(ctx, %{unit_a: unit!(ctx.tok_a), unit_b: unit!(ctx.tok_b)})}
  end

  defp tenant!(prefix, realm) do
    t = S.tenant!(prefix, realm, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- @modules do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(),
          prefix: t.schema_name,
          rationale: "test: M-8"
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

  defp meter!(ctx, card, code \\ "H1") do
    ok!(
      mnt(ctx.tok_a, :post, "/meters", %{
        "asset_card_id" => card,
        "code" => code,
        "unit" => "hours",
        "idempotency_key" => key()
      }),
      201
    )
  end

  defp reading(ctx, meter, attrs, tok \\ nil) do
    mnt(
      tok || ctx.tok_a,
      :post,
      "/meters/#{meter["id"]}/readings",
      Map.put_new(attrs, "idempotency_key", key())
    )
  end

  defp readings_count(ctx, meter) do
    length(ok!(mnt(ctx.tok_a, :get, "/meters/#{meter["id"]}/readings?limit=200"), 200)["rows"])
  end

  defp reason(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    Jason.decode!(conn.resp_body)["reason"]
  end

  test "MT-1 create: unique per card, cap 20, inactive card, audit", ctx do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    m = meter!(ctx, card)
    assert m["code"] == "H1" and m["unit"] == "hours" and m["last"] == nil

    conn =
      mnt(ctx.tok_a, :post, "/meters", %{
        "asset_card_id" => card,
        "code" => "H1",
        "unit" => "km",
        "idempotency_key" => key()
      })

    assert reason(conn, 409) == "meter_code_taken"

    for n <- 2..20, do: meter!(ctx, card, "H#{n}")

    conn =
      mnt(ctx.tok_a, :post, "/meters", %{
        "asset_card_id" => card,
        "code" => "H21",
        "unit" => "km",
        "idempotency_key" => key()
      })

    assert reason(conn, 409) == "meter_limit_reached"

    conn =
      mnt(ctx.tok_a, :post, "/meters", %{
        "asset_card_id" => Ecto.UUID.generate(),
        "code" => "X",
        "unit" => "km",
        "idempotency_key" => key()
      })

    assert reason(conn, 422) == "asset_card_not_found"

    n =
      Repo.aggregate(
        from(e in Entry, where: e.action == "maintenance_meter.created"),
        :count,
        prefix: ctx.a.schema_name
      )

    assert n == 20
  end

  test "MT-1x create: an x_ key of the body is dropped, not refused (REQ-550 slice I3)", ctx do
    # Design `docs/design/x-values-on-module-managed-types.md` section 5.3: a module route that
    # takes a record document drops an `x_` key of the body. `maintenance_meter` is an EXTENSIBLE
    # type (the maintenance module closes the request and the order only).
    card = card!(ctx.a.schema_name, ctx.unit_a)

    m =
      ok!(
        mnt(ctx.tok_a, :post, "/meters", %{
          "asset_card_id" => card,
          "code" => "HX",
          "unit" => "hours",
          "x_note" => "attempt",
          "idempotency_key" => key()
        }),
        201
      )

    assert m["code"] == "HX"
    refute Map.has_key?(m, "x_note")
  end

  test "MT-2 and MT-3 enter a reading, the card shows the last value and the reader", ctx do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    m = meter!(ctx, card)
    r = ok!(reading(ctx, m, %{"value" => 100, "note" => "start"}), 201)
    assert r["value"] == "100" and r["read_by"] == r["read_by"] and r["previous_value"] == nil
    assert {:ok, at, _} = DateTime.from_iso8601(r["read_at"])
    assert abs(DateTime.diff(DateTime.utc_now(), at)) < 10

    r2 = ok!(reading(ctx, m, %{"value" => "150.50"}), 201)
    assert r2["value"] == "150.5" and r2["previous_value"] == "100"

    list = ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/meters"), 200)
    assert list["card"]["id"] == card and is_binary(list["card"]["inventory_number"])
    assert [%{"last" => last}] = list["meters"]
    assert last["value"] == "150.5" and last["read_by"] == r["read_by"]

    n =
      Repo.aggregate(
        from(e in Entry, where: e.action == "maintenance_meter.reading_entered"),
        :count,
        prefix: ctx.a.schema_name
      )

    assert n == 2
  end

  test "MT-4 a lower value is refused, an equal one is allowed", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    ok!(reading(ctx, m, %{"value" => 100}), 201)
    assert reason(reading(ctx, m, %{"value" => 99}), 422) == "value_below_last"
    assert readings_count(ctx, m) == 1
    ok!(reading(ctx, m, %{"value" => 100}), 201)
  end

  test "MT-5 a correction is a new flagged reading and may be lower", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    ok!(reading(ctx, m, %{"value" => 500}), 201)
    assert reason(reading(ctx, m, %{"value" => 50, "correction" => true}), 422) == "note_required"
    c = ok!(reading(ctx, m, %{"value" => 50, "correction" => true, "note" => "typo"}), 201)
    assert c["correction"] == true and c["previous_value"] == "500"
    assert readings_count(ctx, m) == 2

    for method <- [:put, :patch, :delete] do
      conn = mnt(ctx.tok_a, method, "/meters/#{m["id"]}/readings/#{c["id"]}", %{})
      assert conn.status in [403, 404, 405]
    end
  end

  test "MT-6 input rules", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    future = DateTime.utc_now() |> DateTime.add(3600) |> DateTime.to_iso8601()

    cases = [
      {%{"value" => -1}, "value_invalid"},
      {%{"value" => 1.5}, "value_invalid"},
      {%{"value" => "1e3"}, "value_invalid"},
      {%{"value" => "1.2345"}, "value_invalid"},
      {%{"value" => 10_000_000_000_000}, "value_invalid"},
      {%{"value" => 5, "read_at" => "yesterday"}, "read_at_invalid"},
      {%{"value" => 5, "read_at" => future}, "read_at_in_future"},
      {%{"value" => 5, "note" => String.duplicate("a", 501)}, "note_too_long"}
    ]

    for {attrs, expected} <- cases do
      assert reason(reading(ctx, m, attrs), 422) == expected, inspect(attrs)
    end

    assert reason(reading(ctx, m, %{"value" => 5, "owner" => "x"}), 422) == "field_not_allowed"
    ok!(reading(ctx, m, %{"value" => 5}), 201)
    old = DateTime.utc_now() |> DateTime.add(-3600) |> DateTime.to_iso8601()

    assert reason(reading(ctx, m, %{"value" => 6, "read_at" => old}), 422) ==
             "read_at_before_last"

    assert readings_count(ctx, m) == 1

    conn =
      Plug.Test.conn(:post, @base <> "/meters/#{m["id"]}/readings", "[1]")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert conn.status == 422
  end

  test "MT-7 readings are paged newest first", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    base = DateTime.utc_now() |> DateTime.add(-600)

    for {v, i} <- Enum.with_index([10, 20, 30]) do
      at = base |> DateTime.add(i * 60) |> DateTime.to_iso8601()
      ok!(reading(ctx, m, %{"value" => v, "read_at" => at}), 201)
    end

    p1 = ok!(mnt(ctx.tok_a, :get, "/meters/#{m["id"]}/readings?limit=2"), 200)
    assert Enum.map(p1["rows"], & &1["value"]) == ["30", "20"]
    assert is_binary(p1["next_cursor"])

    p2 =
      ok!(
        mnt(
          ctx.tok_a,
          :get,
          "/meters/#{m["id"]}/readings?limit=2&cursor=" <> URI.encode_www_form(p1["next_cursor"])
        ),
        200
      )

    assert Enum.map(p2["rows"], & &1["value"]) == ["10"]
    assert p2["next_cursor"] == nil

    assert reason(mnt(ctx.tok_a, :get, "/meters/#{m["id"]}/readings?limit=0"), 422) ==
             "invalid_filter"
  end

  test "T-5451 a cursor with a NUL byte is a 422, not a 500", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    cursor = Base.url_encode64("a" <> <<0>> <> "|" <> Ecto.UUID.generate(), padding: false)

    conn = mnt(ctx.tok_a, :get, "/meters/#{m["id"]}/readings?cursor=#{cursor}")
    assert conn.status == 422, "#{conn.status} #{conn.resp_body}"
  end

  test "MT-8 the reading route is held by the narrow atom only", ctx do
    alias Letflow.Modules.Maintenance, as: M
    policies = Letflow.Modules.Catalog.route_policies_of(M.manifest())
    assert {"POST", "/meters/:id/readings", :MaintenanceMeterReadingEnter} in policies

    assert Enum.filter(policies, fn {_, _, a} -> a == :MaintenanceMeterReadingEnter end)
           |> length() == 1

    assert Letflow.Modules.Maintenance.Access.permission(:meter_reading) ==
             :MaintenanceMeterReadingEnter

    assert M.manifest().role_grants == %{}

    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))

    for role <- ["TASK_WORKER", "STOREKEEPER", "PROCESS_OPERATOR"] do
      tok = S.token(ctx, :a, [role], sub: "mnt-#{role}")
      assert reading(ctx, m, %{"value" => 1}, tok).status == 403
    end

    assert readings_count(ctx, m) == 0
  end

  defp strip(body), do: body |> Jason.decode!() |> Map.take(["status", "title", "type"])

  test "MT-9 another tenant sees the same 404 as an unknown id", ctx do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    m = meter!(ctx, card)
    ok!(reading(ctx, m, %{"value" => 7}), 201)
    unknown = %{"id" => Ecto.UUID.generate()}
    malformed = %{"id" => "not-a-uuid"}

    bodies =
      for target <- [m, unknown, malformed] do
        w = reading(ctx, target, %{"value" => 9}, ctx.tok_b)
        r = mnt(ctx.tok_b, :get, "/meters/#{target["id"]}/readings")
        assert w.status == 404 and r.status == 404
        {strip(w.resp_body), strip(r.resp_body)}
      end

    assert bodies |> Enum.uniq() |> length() == 1
    assert mnt(ctx.tok_b, :get, "/cards/#{card}/meters").status == 404
    assert readings_count(ctx, m) == 1
  end

  test "MT-10 flag off answers 404 on all four routes", ctx do
    card = card!(ctx.a.schema_name, ctx.unit_a)
    m = meter!(ctx, card)
    Application.put_env(:letflow, :maintenance_enabled, false)
    on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, true) end)

    assert mnt(ctx.tok_a, :post, "/meters", %{"idempotency_key" => key()}).status == 404
    assert mnt(ctx.tok_a, :get, "/cards/#{card}/meters").status == 404
    assert reading(ctx, m, %{"value" => 1}).status == 404
    assert mnt(ctx.tok_a, :get, "/meters/#{m["id"]}/readings").status == 404
  end

  test "MT-12 a retried key answers the original, another body is a 409", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    k = key()
    first = ok!(reading(ctx, m, %{"value" => 10, "idempotency_key" => k}), 201)
    ok!(reading(ctx, m, %{"value" => 20}), 201)
    again = reading(ctx, m, %{"value" => 10, "idempotency_key" => k})
    assert ok!(again, 201)["id"] == first["id"]

    assert reason(reading(ctx, m, %{"value" => 11, "idempotency_key" => k}), 409) ==
             "idempotency_key_reuse"

    assert readings_count(ctx, m) == 2
  end

  test "MT-11 two entries never leave a lower last value", ctx do
    m = meter!(ctx, card!(ctx.a.schema_name, ctx.unit_a))
    ok!(reading(ctx, m, %{"value" => 80}), 201)

    results =
      [90, 100]
      |> Enum.map(fn v -> Task.async(fn -> reading(ctx, m, %{"value" => v}).status end) end)
      |> Enum.map(&Task.await(&1, 30_000))

    assert Enum.all?(results, &(&1 in [201, 422]))
    list = ok!(mnt(ctx.tok_a, :get, "/cards/#{m["asset_card_id"]}/meters"), 200)
    assert [%{"last" => %{"value" => "100"}}] = list["meters"]
  end
end
