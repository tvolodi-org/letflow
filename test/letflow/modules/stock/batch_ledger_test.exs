defmodule Letflow.Modules.Stock.BatchLedgerTest do
  @moduledoc """
  MES-S1 (T-3820), the ledger half of the BA acceptance: the two new causes `batch_consume` and
  `batch_produce` post to the stock registration (`Letflow.Modules.Stock.manifest().ledger`; the count-freeze
  `posting_guard`, `ledger_ids` and `policy` keys are dropped: the guard needs freeze orders this
  test does not create, and the policy is run by hand), reverse, reconcile clean, and a consume above the on-hand is refused `insufficient_balance` with nothing written.
  The handler path is inert until M4, so the criterion is met at the ledger. Sandbox `:auto`,
  committed tenant, `async: false`. Tests: T-MES-L1..L3.
  """

  use Letflow.DataCase, async: false

  alias Letflow.LedgerFixture, as: Fx
  alias Letflow.Modules.Stock.LedgerPolicy

  @batch "7f1c2a3b-0000-4000-8000-00000000b001"

  setup do
    Fx.setup_auto_mode!()
    schema = Fx.tenant!()

    reg =
      Map.drop(Letflow.Modules.Stock.manifest().ledger["stock"], [
        :posting_guard,
        :ledger_ids,
        :policy
      ])

    %{schema: schema, reg: reg, side: side(), sku: Ecto.UUID.generate()}
  end

  defp side,
    do: %{
      "org_unit" => Ecto.UUID.generate(),
      "location" => Ecto.UUID.generate(),
      "responsible" => nil
    }

  defp cap(ctx, cause, qty, side_key) do
    side = %{
      org_unit: ctx.side["org_unit"],
      location: ctx.side["location"],
      responsible: nil
    }

    line =
      Map.put(
        %{line_id: Ecto.UUID.generate(), sku: ctx.sku, lot: nil, unit: "pcs", quantity: qty},
        side_key,
        side
      )

    command = %{
      cause: cause,
      related_document_id: @batch,
      document_type: "batch",
      document_id: "d1",
      lines: [line]
    }

    {:ok, posting} = LedgerPolicy.declare(command, ctx.reg)

    Fx.capability(ctx.schema, cause, posting.legs,
      registration_name: "stock",
      registration: ctx.reg,
      ledger_id: "stock",
      posting: Map.drop(posting, [:legs, :cause])
    )
  end

  test "T-MES-L1 produce adds, consume removes, both carry the batch reference", ctx do
    {:ok, produced} = Fx.post_tx(cap(ctx, "batch_produce", "10", :to))
    assert Decimal.equal?(Fx.total_on_hand(ctx.schema, "stock"), 10)
    row = Fx.entry_row(ctx.schema, produced.entry_id)
    assert row.cause == "batch_produce" and row.sign_rule == "positive"
    assert row.related_document_id == @batch

    {:ok, consumed} = Fx.post_tx(cap(ctx, "batch_consume", "4", :from))
    assert Decimal.equal?(Fx.total_on_hand(ctx.schema, "stock"), 6)
    row = Fx.entry_row(ctx.schema, consumed.entry_id)
    assert row.cause == "batch_consume" and row.sign_rule == "negative"
    assert row.related_document_id == @batch
    assert [{1, _k, q, _u, _a}] = Fx.leg_rows(ctx.schema, consumed.entry_id)
    assert Decimal.equal?(q, -4)
  end

  test "T-MES-L2 reversing the consume restores the balance", ctx do
    {:ok, _} = Fx.post_tx(cap(ctx, "batch_produce", "10", :to))
    {:ok, consumed} = Fx.post_tx(cap(ctx, "batch_consume", "4", :from))

    rev =
      Fx.reversal_capability(ctx.schema, consumed.entry_id,
        registration_name: "stock",
        registration: ctx.reg,
        ledger_id: "stock"
      )

    assert {:ok, _} = Fx.post_tx(rev)
    assert Decimal.equal?(Fx.total_on_hand(ctx.schema, "stock"), 10)
    assert {:ok, %{mismatches: []}} = Fx.reconcile_all(Fx.authorized(ctx.schema))
  end

  test "T-MES-L3 a consume above the on-hand is refused and nothing is written", ctx do
    {:ok, _} = Fx.post_tx(cap(ctx, "batch_produce", "3", :to))
    entries = Fx.count(ctx.schema, "ledger_entry")
    legs = Fx.count(ctx.schema, "ledger_leg")

    assert {:error, {:ledger_refused, :insufficient_balance, _wire, _details}} =
             Fx.post_tx(cap(ctx, "batch_consume", "5", :from))

    assert Fx.count(ctx.schema, "ledger_entry") == entries
    assert Fx.count(ctx.schema, "ledger_leg") == legs
    assert Decimal.equal?(Fx.total_on_hand(ctx.schema, "stock"), 3)
  end
end
