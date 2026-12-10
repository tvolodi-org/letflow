Code.require_file("catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.CatalogItems.ConvertRouteTest do
  @moduledoc """
  MES U3: `GET /api/v1/modules/catalog_items/convert` through the full pipeline with real bearer
  tokens. C1 answers, C2 refusals, C3 holders, C4 tenancy. `async: false`: tenant provisioning runs DDL.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.ModuleConnCase, as: M
  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo

  import Ecto.Query, only: [from: 2]
  import Letflow.CatalogItemsFixture, except: [values: 3]

  @base "/api/v1/modules/catalog_items"

  setup do
    a = installed_tenant!("mesu3a")
    b = installed_tenant!("mesu3b")
    s = a.schema
    kg = uom!(s, "kg", %{"dimension" => "mass"})
    t = uom!(s, "t", %{"dimension" => "mass"})
    l = uom!(s, "l", %{"dimension" => "volume"})
    bag = uom!(s, "bag", %{"dimension" => "count"})
    row!(s, t, kg, "1000")
    item = item!(s, "OIL", kg.record_id, %{"density_kg_per_l" => "0.8"})
    plain = item!(s, "PLAIN", kg.record_id)

    %{
      a: a,
      b: b,
      kg: kg.record_id,
      t: t.record_id,
      l: l.record_id,
      bag: bag.record_id,
      item: item.record_id,
      plain: plain.record_id,
      admin: user!(a, ["TENANT_ADMIN"]),
      admin_b: user!(b, ["TENANT_ADMIN"])
    }
  end

  defp row!(schema, from, to, factor) do
    create!(schema, "catalog_uom_conversion", %{
      "from_uom_id" => from.record_id,
      "to_uom_id" => to.record_id,
      "factor" => factor,
      "active" => true
    })
  end

  defp user!(ctx, roles) do
    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "mesu3-user-#{Ecto.UUID.generate()}",
        display_name: "Convert Route Test User",
        email: "mesu3-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: ctx.schema)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: ctx.schema)

    %{user_id: user.id, plaintext: plaintext, slug: ctx.slug}
  end

  defp get(user, query),
    do: M.call(:get, @base, "/convert?" <> URI.encode_query(query), user, %{}, "t-3794")

  defp body(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    M.json(conn)
  end

  describe "answers" do
    test "C1 table path with via, C1b density path", ctx do
      q = %{"amount" => "2.5", "from" => ctx.t, "to" => ctx.kg}
      r = body(get(ctx.admin, q), 200)
      assert r["amount"] == "2500" and r["rounded"] == false
      assert [%{"from" => _, "to" => _, "inverse" => false}] = r["via"]

      q = %{"amount" => "800", "from" => ctx.kg, "to" => ctx.l, "item_id" => ctx.item}
      r = body(get(ctx.admin, q), 200)
      assert r["amount"] == "1000"
      assert Enum.any?(r["via"], &(&1["kind"] == "density"))
    end
  end

  describe "refusals" do
    test "C2 each refusal has its fixed reason", ctx do
      reason = fn q, status -> body(get(ctx.admin, q), status)["reason"] end
      base = %{"amount" => "1", "from" => ctx.kg, "to" => ctx.l}

      assert reason.(Map.put(base, "item_id", ctx.plain), 422) == "density_missing"
      assert reason.(Map.put(base, "to", ctx.bag), 422) == "dimension_mismatch"
      assert reason.(Map.put(base, "amount", "abc"), 422) == "invalid_amount"
      # the converter raises Decimal.Error for 15+ digits or an overflow: 422, never a 500
      same = Map.put(base, "to", ctx.kg)
      assert reason.(Map.put(same, "amount", "100000000000000"), 422) == "invalid_amount"
      assert reason.(Map.put(same, "amount", "1E+6144"), 422) == "invalid_amount"
      assert reason.(Map.put(base, "from", "not-a-uuid"), 422) == "field_invalid"
      assert reason.(Map.put(base, "amount", String.duplicate("9", 65)), 422) == "field_invalid"
      assert reason.(Map.delete(base, "to"), 422) == "field_invalid"

      # without a litre unit there is no density bridge at all: the plain no-path refusal
      l = %{entity_type: "catalog_uom", record_id: ctx.l}

      update!(
        ctx.a.schema,
        l,
        Letflow.CatalogItemsFixture.values("catalog_uom", "litre", %{"dimension" => "volume"})
      )

      assert reason.(base, 422) == "conversion_not_found"
    end

    test "C2b ambiguous paths and a dimension mismatch", ctx do
      s = ctx.a.schema
      row!(s, %{record_id: ctx.t}, %{record_id: ctx.bag}, "2")
      row!(s, %{record_id: ctx.bag}, %{record_id: ctx.kg}, "7")
      q = %{"amount" => "1", "from" => ctx.t, "to" => ctx.kg}
      assert body(get(ctx.admin, q), 422)["reason"] == "conversion_ambiguous"

      q = %{"amount" => "1", "from" => ctx.bag, "to" => ctx.l, "item_id" => ctx.item}
      assert body(get(ctx.admin, q), 422)["reason"] == "dimension_mismatch"
    end

    test "C2c a stored row with a non-positive factor is refused as invalid_conversion_row",
         ctx do
      row!(ctx.a.schema, %{record_id: ctx.kg}, %{record_id: ctx.bag}, "0")
      q = %{"amount" => "1", "from" => ctx.t, "to" => ctx.kg}
      assert body(get(ctx.admin, q), 422)["reason"] == "invalid_conversion_row"
    end

    test "C5 a successful conversion writes nothing (no event, no record)", ctx do
      count = fn ->
        {Repo.aggregate(from(e in "events", select: e.id), :count, prefix: ctx.a.schema),
         Repo.aggregate(Latest, :count, prefix: ctx.a.schema)}
      end

      before = count.()
      q = %{"amount" => "2.5", "from" => ctx.t, "to" => ctx.kg}
      assert body(get(ctx.admin, q), 200)["amount"] == "2500"
      assert count.() == before
    end
  end

  describe "access and tenancy" do
    test "C3 holders: TENANT_ADMIN 200, other roles 403", ctx do
      q = %{"amount" => "1", "from" => ctx.t, "to" => ctx.kg}
      assert get(ctx.admin, q).status == 200

      for role <- ["PROCESS_OPERATOR", "TASK_WORKER", "TENANT_AUDITOR", "STOREKEEPER"] do
        assert get(user!(ctx.a, [role]), q).status == 403, role
      end
    end

    test "C4 a unit of another tenant is the same 404 as an unknown one", ctx do
      q = %{"amount" => "1", "from" => ctx.t, "to" => ctx.kg}
      assert get(ctx.admin_b, q).status == 404
      unknown = %{q | "to" => Ecto.UUID.generate()}
      assert get(ctx.admin, unknown).status == 404
      assert get(ctx.admin, Map.put(q, "item_id", Ecto.UUID.generate())).status == 404
    end
  end
end
