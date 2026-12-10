Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.PostingGuardTest do
  @moduledoc """
  MES-S2 (T-4250, BP-MES-10): the composed posting guard `Letflow.Modules.Stock.PostingGuard`
  (freeze first, then the lot rule behind the setting `lot_hold_enabled`). Tests PG1..PG7 call
  `check/2` with a neutral summary on committed tenants (Sandbox `:auto`, `async: false`).
  """

  use Letflow.DataCase, async: false

  alias Letflow.CatalogItemsFixture, as: CI
  alias Letflow.LocationsFixture, as: L
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Modules.Stock
  alias Letflow.Modules.Stock.FreezeGuard
  alias Letflow.Modules.Stock.PostingGuard
  alias Letflow.StockFixture, as: S

  @held_causes ~w(issue hand_over kind_change_out batch_consume)

  setup do
    ctx = S.setup_oidc!([:a, :b])
    a = world!(S.tenant!("pga", ctx.names.a).schema_name)
    b = world!(S.tenant!("pgb", ctx.names.b).schema_name)
    %{a: a, b: b}
  end

  defp world!(s) do
    uom = CI.uom!(s, "PGU")
    item = CI.item!(s, "PGI", uom.record_id)
    own = L.node!(s, "PG-OWN", "site")
    own2 = L.node!(s, "PG-OWN2", "site")
    cust = L.node!(s, "PG-CUST", "site", %{"customer_location" => true})
    %{s: s, item: item.record_id, own: own.record_id, own2: own2.record_id, cust: cust.record_id}
  end

  defp lot!(w, status) do
    {:ok, lot} =
      CatalogItems.create_lot(
        w.s,
        %{"item_id" => w.item, "code" => "L#{System.unique_integer([:positive])}"},
        %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
      )

    if status in ["quarantine", "rejected"] do
      {:ok, _} =
        CatalogItems.set_lot_quality(w.s, lot["record_id"], "quarantine", %{
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        })

      if status == "rejected" do
        {:ok, _} =
          CatalogItems.set_lot_quality(w.s, lot["record_id"], "rejected", %{
            actor_id: Ecto.UUID.generate(),
            idempotency_key: Ecto.UUID.generate()
          })
      end
    end

    lot["record_id"]
  end

  defp setting!(w, on) do
    settings = %{"count_freeze_limit_minutes" => 120}
    settings = if on == :absent, do: settings, else: Map.put(settings, "lot_hold_enabled", on)
    assert {:ok, _} = Installs.put_settings("stock", settings, prefix: w.s)
  end

  defp key(w, lot, location), do: %{"sku" => w.item, "lot" => lot, "location" => location}

  defp summary(cause, keys, in_keys \\ []) do
    %{
      ledger_id: "stock",
      cause: cause,
      document_type: "doc",
      document_id: "d1",
      keys: keys,
      in_keys: in_keys
    }
  end

  test "LH1b the setting exists, boolean, and the registration uses the composed guard" do
    m = Stock.manifest()
    assert m.settings_schema["properties"]["lot_hold_enabled"] == %{"type" => "boolean"}
    assert m.ledger["stock"].posting_guard == {PostingGuard, :check}
  end

  test "PG1 with the setting off or absent the composed guard equals the freeze guard", %{a: a} do
    for setting <- [:absent, false], status <- [nil, "released", "quarantine", "rejected"] do
      setting!(a, setting)
      lot = lot!(a, status)

      for cause <- @held_causes ++ ["transfer", "write_off", "receipt", "return"] do
        s = summary(cause, [key(a, lot, a.cust)], [key(a, lot, a.cust)])
        assert PostingGuard.check(a.s, s) == FreezeGuard.check(a.s, s)
        assert PostingGuard.check(a.s, s) == :ok
      end
    end
  end

  test "PG2 PG3 with the setting on a held lot cannot leave, released and no status can", %{a: a} do
    setting!(a, true)

    for status <- ["quarantine", "rejected"] do
      lot = lot!(a, status)
      k = key(a, lot, a.own)

      for cause <- @held_causes do
        assert PostingGuard.check(a.s, summary(cause, [k])) ==
                 {:held, "lot-" <> status, :unaliased}
      end

      kc = key(a, lot, a.cust)

      assert PostingGuard.check(a.s, summary("transfer", [kc], [kc])) ==
               {:held, "lot-" <> status, :unaliased}
    end

    for status <- [nil, "released"] do
      lot = lot!(a, status)
      k = key(a, lot, a.cust)

      for cause <- @held_causes do
        assert PostingGuard.check(a.s, summary(cause, [k])) == :ok
      end

      assert PostingGuard.check(a.s, summary("transfer", [k], [k])) == :ok
    end
  end

  test "PG4 the allowed movements stay allowed with a held lot", %{a: a} do
    setting!(a, true)
    lot = lot!(a, "quarantine")
    k = key(a, lot, a.own)

    for cause <-
          ~w(receipt opening write_off return count_difference count_set batch_produce reversal) do
      assert PostingGuard.check(
               a.s,
               summary(cause, [k], if(cause == "reversal", do: [], else: [k]))
             ) ==
               :ok
    end

    # between own places, and out of a customer place into an own place
    kin = key(a, lot, a.own2)
    kout = key(a, lot, a.own)
    assert PostingGuard.check(a.s, summary("transfer", [kout, kin], [kin])) == :ok
    kcust = key(a, lot, a.cust)
    assert PostingGuard.check(a.s, summary("transfer", [kcust, kin], [kin])) == :ok
    # no lot at all
    assert PostingGuard.check(a.s, summary("issue", [key(a, nil, a.own)])) == :ok
  end

  test "PG6 a lot of another tenant is not a hold in this tenant", %{a: a, b: b} do
    setting!(a, true)
    lot_b = lot!(b, "quarantine")
    assert PostingGuard.check(a.s, summary("issue", [key(a, lot_b, a.own)])) == :ok
  end

  test "PG7 an unknown stored status fails closed", %{a: a} do
    setting!(a, true)
    lot = lot!(a, nil)

    Letflow.Repo.query!(
      "UPDATE \"#{a.s}\".entity_record_latest SET field_values = jsonb_set(field_values, '{quality_status}', '\"weird\"') WHERE record_id = $1",
      [Ecto.UUID.dump!(lot)]
    )

    assert_raise RuntimeError, ~r/unknown quality_status/, fn ->
      PostingGuard.check(a.s, summary("issue", [key(a, lot, a.own)]))
    end
  end
end
