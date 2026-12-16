Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("posting_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ConclusionsTest do
  @moduledoc """
  T-4599 / BP-STOCK-01 slice S2 (`docs/bp/stock/conclusions.md` section 4): the conclusion write
  routes through the full router with real tokens on committed tenants: rules, refusals,
  permissions, audit lines and tenant isolation. `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG

  @moduletag timeout: 300_000

  setup do
    ctx = P.setup!([:a, :b, :s])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))
    Map.put(ctx, :tok_sk, S.token(ctx, :a, ["STOREKEEPER"], sub: "cn-keeper"))
  end

  defp body(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "number" => "TH-7",
        "conclusion_date" => "2026-03-05",
        "kind" => "export",
        "tnved_code" => "8471 30 0000",
        "valid_from" => "2026-03-05",
        "valid_to" => "2027-03-04",
        "items" => [ctx.ma.item, ctx.ma.lot_item]
      },
      extra
    )
  end

  defp send!(method, path, tok, body, status),
    do: D.request(method, "/conclusions" <> path, tok, body) |> P.status!(status)

  defp create!(ctx, extra \\ %{}), do: send!(:post, "", ctx.tok_a, body(ctx, extra), 201)

  defp register!(ctx, id), do: send!(:post, "/#{id}/register", ctx.tok_a, %{}, 200)

  defp registered!(ctx) do
    %{"id" => id} = create!(ctx)
    register!(ctx, id)
    id
  end

  defp stored(ctx, type) do
    Repo.all(from(r in Latest, where: r.entity_type == ^type and not r.deleted),
      prefix: ctx.schema
    )
  end

  defp audit(ctx) do
    Repo.all(
      from(e in Entry, where: e.resource_type == "stock_conclusion", order_by: e.timestamp),
      prefix: ctx.schema
    )
  end

  test "create fills the name, normalises the code and keeps the items in order", ctx do
    view = send!(:post, "", ctx.tok_sk, body(ctx, %{"note" => " first "}), 201)

    assert %{"state" => "draft", "name" => "TH-7 от 05.03.2026", "tnved_code" => "8471300000"} =
             view

    assert view["items"] == [ctx.ma.item, ctx.ma.lot_item]
    assert view["note"] == "first"
    assert [_] = stored(ctx, "stock_conclusion")
    assert length(stored(ctx, "stock_conclusion_item")) == 2
  end

  test "a draft is replaced whole, items included", ctx do
    %{"id" => id} = create!(ctx, %{"note" => "old"})
    new = body(ctx, %{"kind" => "import", "items" => [ctx.ma.lot_item]})
    view = send!(:put, "/#{id}", ctx.tok_a, new, 200)
    assert view["kind"] == "import" and view["items"] == [ctx.ma.lot_item]
    refute Map.has_key?(view, "note")
    assert [row] = stored(ctx, "stock_conclusion_item")
    assert row.field_values["catalog_item_id"] == ctx.ma.lot_item
  end

  test "field refusals name the field and write nothing", ctx do
    cases = [
      {%{"number" => ""}, "field_invalid", "number"},
      {%{"number" => String.duplicate("1", 65)}, "field_invalid", "number"},
      {%{"number" => "A\u0000B"}, "field_invalid", "number"},
      {%{"conclusion_date" => "05.03.2026"}, "field_invalid", "conclusion_date"},
      {%{"kind" => "transit"}, "field_invalid", "kind"},
      {%{"tnved_code" => "123"}, "field_invalid", "tnved_code"},
      {%{"tnved_code" => "12345678901"}, "field_invalid", "tnved_code"},
      {%{"tnved_code" => "84A1"}, "field_invalid", "tnved_code"},
      {%{"valid_to" => "2026-03-04"}, "validity_order", "valid_to"},
      {%{"issued_by" => String.duplicate("a", 501)}, "field_invalid", "issued_by"},
      {%{"note" => 5}, "field_invalid", "note"},
      {%{"items" => "x"}, "field_invalid", "items"},
      {%{"items" => [ctx.ma.item, ctx.ma.item]}, "item_duplicate", "items"},
      {%{"state" => "registered"}, "field_not_allowed", "state"},
      {%{"name" => "typed"}, "field_not_allowed", "name"}
    ]

    for {extra, reason, field} <- cases do
      answer = send!(:post, "", ctx.tok_a, body(ctx, extra), 422)
      assert {answer["reason"], answer["field"]} == {reason, field}, inspect(extra)
    end

    assert send!(:post, "", ctx.tok_a, [1], 422)["reason"] == "field_invalid"
    assert stored(ctx, "stock_conclusion") == []
    assert audit(ctx) == []
  end

  test "valid_to equal to valid_from is accepted", ctx do
    create!(ctx, %{"valid_to" => "2026-03-05"})
  end

  test "an unknown, inactive, other-company or non-catalog-item id is the same 404", ctx do
    uom = Cat.uom!(ctx.schema, "CN#{System.unique_integer([:positive])}")
    off = Cat.item!(ctx.schema, "CNOFF", uom.record_id, %{"active" => false})

    for bad <- [Ecto.UUID.generate(), off.record_id, ctx.mb.item, ctx.ma.uom, "zzz"] do
      send!(:post, "", ctx.tok_a, body(ctx, %{"items" => [ctx.ma.item, bad]}), 404)
    end

    assert stored(ctx, "stock_conclusion") == []
  end

  test "number and date are unique among the conclusions that are not cancelled", ctx do
    id = registered!(ctx)
    assert send!(:post, "", ctx.tok_a, body(ctx), 409)["reason"] == "conclusion_duplicate"

    %{"id" => other} = create!(ctx, %{"conclusion_date" => "2026-03-06"})
    answer = send!(:put, "/#{other}", ctx.tok_a, body(ctx), 409)
    assert answer["reason"] == "conclusion_duplicate"

    send!(:post, "/#{id}/cancel", ctx.tok_a, %{"reason" => "typing error"}, 200)
    create!(ctx)
  end

  test "registration needs a draft with at least one item", ctx do
    %{"id" => id} = create!(ctx, %{"items" => []})
    answer = send!(:post, "/#{id}/register", ctx.tok_a, %{}, 422)
    assert {answer["reason"], answer["field"]} == {"no_items", "items"}

    send!(:put, "/#{id}", ctx.tok_a, body(ctx), 200)
    assert register!(ctx, id)["state"] == "registered"
    answer = send!(:post, "/#{id}/register", ctx.tok_a, %{}, 409)
    assert answer["reason"] == "conclusion_registered"
  end

  test "an item made inactive after the draft was saved stops the registration", ctx do
    uom = Cat.uom!(ctx.schema, "CL#{System.unique_integer([:positive])}")
    item = Cat.item!(ctx.schema, "CNLATE", uom.record_id)
    %{"id" => id} = create!(ctx, %{"items" => [item.record_id]})

    {1, _} =
      Repo.update_all(
        from(r in Latest,
          where: r.record_id == ^item.record_id,
          update: [set: [field_values: fragment("? || '{\"active\": false}'", r.field_values)]]
        ),
        [],
        prefix: ctx.schema
      )

    kept = body(ctx, %{"items" => [item.record_id], "note" => "kept"})
    assert send!(:put, "/#{id}", ctx.tok_a, kept, 200)["note"] == "kept"
    send!(:post, "/#{id}/register", ctx.tok_a, %{}, 404)
    assert [%{field_values: %{"state" => "draft"}}] = stored(ctx, "stock_conclusion")
  end

  test "a registered conclusion keeps only note and issued_by editable and is not deleted", ctx do
    id = registered!(ctx)

    for change <- [%{"kind" => "import"}, %{"items" => []}, %{"note" => "x", "number" => "9"}] do
      answer = send!(:put, "/#{id}", ctx.tok_a, change, 409)
      assert answer["reason"] == "conclusion_registered", inspect(change)
    end

    view = send!(:put, "/#{id}", ctx.tok_a, %{"note" => "kept", "issued_by" => "MTI"}, 200)
    assert %{"state" => "registered", "note" => "kept", "issued_by" => "MTI"} = view
    assert view["items"] == [ctx.ma.item, ctx.ma.lot_item]

    view = send!(:put, "/#{id}", ctx.tok_a, %{"note" => nil}, 200)
    refute Map.has_key?(view, "note")
    assert view["issued_by"] == "MTI"

    lines = audit(ctx)
    assert List.last(lines).after_state["text_changed"] == ["note"]
    assert send!(:put, "/#{id}", ctx.tok_a, %{}, 200) == view
    assert audit(ctx) == lines

    assert send!(:delete, "/#{id}", ctx.tok_a, nil, 409)["reason"] == "conclusion_registered"
  end

  test "cancel needs a registered conclusion and a reason; a cancelled one is read-only", ctx do
    %{"id" => draft} = create!(ctx, %{"conclusion_date" => "2026-03-07"})
    answer = send!(:post, "/#{draft}/cancel", ctx.tok_a, %{"reason" => "no"}, 409)
    assert answer["reason"] == "conclusion_not_registered"

    id = registered!(ctx)

    for {given, reason} <- [
          {%{}, "reason_required"},
          {%{"reason" => "   "}, "reason_required"},
          {%{"reason" => String.duplicate("a", 501)}, "reason_too_long"},
          {%{"reason" => 5}, "field_invalid"}
        ] do
      assert send!(:post, "/#{id}/cancel", ctx.tok_a, given, 422)["reason"] == reason
    end

    view = send!(:post, "/#{id}/cancel", ctx.tok_a, %{"reason" => "re-issued"}, 200)
    assert %{"state" => "cancelled", "cancel_reason" => "re-issued", "cancelled_at" => _} = view

    for {method, path, given} <- [
          {:put, "/#{id}", %{"note" => "x"}},
          {:post, "/#{id}/register", %{}},
          {:post, "/#{id}/cancel", %{"reason" => "again"}},
          {:delete, "/#{id}", nil}
        ] do
      assert send!(method, path, ctx.tok_a, given, 409)["reason"] == "conclusion_cancelled"
    end
  end

  test "a draft is deleted with its items", ctx do
    %{"id" => id} = create!(ctx)
    send!(:delete, "/#{id}", ctx.tok_a, nil, 204)
    assert stored(ctx, "stock_conclusion") == []
    assert stored(ctx, "stock_conclusion_item") == []
    send!(:delete, "/#{id}", ctx.tok_a, nil, 404)
  end

  test "one audit line per create, change, register, cancel and delete, by the caller", ctx do
    %{"id" => id} = create!(ctx)
    send!(:put, "/#{id}", ctx.tok_a, body(ctx, %{"kind" => "import"}), 200)
    register!(ctx, id)
    send!(:post, "/#{id}/cancel", ctx.tok_a, %{"reason" => "re-issued"}, 200)
    %{"id" => second} = create!(ctx)
    send!(:delete, "/#{second}", ctx.tok_a, nil, 204)

    entries = audit(ctx)

    assert Enum.map(entries, &{&1.action, &1.resource_id}) == [
             {"stock_conclusion.created", id},
             {"stock_conclusion.changed", id},
             {"stock_conclusion.registered", id},
             {"stock_conclusion.cancelled", id},
             {"stock_conclusion.created", second},
             {"stock_conclusion.deleted", second}
           ]

    assert Enum.all?(entries, &is_binary(&1.actor_id))
    changed = Enum.at(entries, 1)
    assert changed.before_state["kind"] == "export" and changed.after_state["kind"] == "import"
  end

  test "a role without the permission is 403 on every route", ctx do
    id = Ecto.UUID.generate()
    tok = S.token(ctx, :a, ["AUDITOR"], sub: "cn-auditor")

    for {method, path, given} <- [
          {:post, "", body(ctx)},
          {:put, "/#{id}", %{}},
          {:post, "/#{id}/register", %{}},
          {:post, "/#{id}/cancel", %{"reason" => "x"}},
          {:delete, "/#{id}", nil}
        ] do
      send!(method, path, tok, given, 403)
    end
  end

  test "a scoped caller gets the uniform 404 on every route", ctx do
    s = S.tenant!("stk-cs", ctx.names.s)
    node = RSG.node!(s.schema_name)
    tok = S.token(ctx, :s, ["TENANT_ADMIN"], sub: "cn-scoped")
    S.get("/balances", tok) |> P.status!(200)

    _ =
      RSG.raw_delete_rows!(
        s.schema_name,
        RSG.group_of!(s.schema_name, "TENANT_ADMIN"),
        "TENANT_ADMIN"
      )

    user = Repo.one!(from(u in User, where: u.username == "cn-scoped"), prefix: s.schema_name)
    :ok = RSG.raw_user_row!(s.schema_name, user.id, "TENANT_ADMIN", node)
    id = Ecto.UUID.generate()

    send!(:post, "", tok, body(ctx), 404)
    send!(:put, "/#{id}", tok, %{}, 404)
    send!(:post, "/#{id}/register", tok, %{}, 404)
    send!(:post, "/#{id}/cancel", tok, %{"reason" => "x"}, 404)
    send!(:delete, "/#{id}", tok, nil, 404)
  end

  test "another company's conclusion is the same 404 as an unknown id and stays unchanged", ctx do
    %{"id" => draft} = create!(ctx)

    for {method, suffix, given} <- [
          {:put, "", %{"note" => "foreign"}},
          {:post, "/register", %{}},
          {:post, "/cancel", %{"reason" => "foreign"}},
          {:delete, "", nil}
        ] do
      foreign = send!(method, "/#{draft}" <> suffix, ctx.tok_b, given, 404)
      unknown = send!(method, "/#{Ecto.UUID.generate()}" <> suffix, ctx.tok_b, given, 404)
      assert Map.delete(foreign, "trace_id") == Map.delete(unknown, "trace_id")
    end

    assert [%{field_values: %{"state" => "draft"}}] = stored(ctx, "stock_conclusion")
    assert [%{action: "stock_conclusion.created"}] = audit(ctx)
  end
end
