defmodule Letflow.Modules.Stock.Documents.ReceiptDamageTest do
  @moduledoc "T-3095: the pure rules of the damaged-on-receipt write-off."

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.Documents.ReceiptDamage

  @time "2026-12-01T10:00:00Z"

  defp received(no, quantity, extra \\ %{}),
    do:
      Map.merge(
        %{
          "line_no" => no,
          "catalog_item_id" => "item-#{no}",
          "catalog_uom_id" => "uom",
          "quantity" => quantity
        },
        extra
      )

  defp inspected(no, damaged, extra \\ %{}),
    do:
      Map.merge(
        %{
          "line_no" => no,
          "catalog_item_id" => "item-#{no}",
          "catalog_uom_id" => "uom",
          "damaged_quantity" => damaged
        },
        extra
      )

  defp version(id, type, header, lines),
    do: %{
      "document_id" => id,
      "version_no" => 1,
      "type_key" => type,
      "status" => "issued",
      "current" => true,
      "issuing_org_unit_id" => "unit",
      "content" => %{"header" => header, "lines" => lines}
    }

  defp receipt(lines \\ nil),
    do:
      version(
        "r",
        "stock_receipt",
        %{"org_unit_id" => "unit", "location_id" => "loc", "responsible_id" => "emp"},
        lines || [received(1, "10.000000000"), received(2, "2.000000000")]
      )

  defp inspection(lines),
    do:
      version(
        "i",
        "stock_inspection",
        %{"receipt_document_id" => "r", "receipt_version_no" => 1},
        lines
      )

  defp plan(receipt, inspection), do: ReceiptDamage.plan(receipt, inspection, @time)

  test "RD-1 only the damaged lines, renumbered, with the receipt's item and the damage" do
    lines = [inspected(1, "0.000000000"), inspected(2, "2.000000000")]

    assert {:ok, %{header: header, lines: [line]}} = plan(receipt(), inspection(lines))

    assert header == %{
             "org_unit_id" => "unit",
             "location_id" => "loc",
             "responsible_id" => "emp",
             "event_time" => @time,
             "reason_code" => "damaged_on_receipt"
           }

    assert line == %{
             "line_no" => 1,
             "catalog_item_id" => "item-2",
             "catalog_uom_id" => "uom",
             "quantity" => "2.000000000"
           }
  end

  test "RD-2 no damage is nothing" do
    assert plan(receipt(), inspection([inspected(1, "0"), inspected(2, "0.000000000")])) ==
             {:ok, :nothing}
  end

  test "RD-3 a line that does not fit the receipt is refused" do
    for lines <- [
          [inspected(1, "10.000000001")],
          [inspected(3, "1")],
          [inspected(1, "1", %{"catalog_item_id" => "other"})],
          [inspected(1, "1", %{"catalog_lot_id" => "lot"})],
          [inspected(1, "1"), inspected(1, "1")],
          [inspected(1, "-1")],
          [inspected(1, 1)],
          [inspected(1, String.duplicate("9", 10_000))],
          ["not a line"]
        ] do
      assert plan(receipt(), inspection(lines)) == :error, inspect(lines, limit: 5)
    end
  end

  test "RD-4 both versions must be the issued, current, named documents of one org unit" do
    good = inspection([inspected(1, "1")])
    assert {:ok, %{}} = plan(receipt(), good)

    for {key, value} <- [
          {"status", "cancelled"},
          {"current", false},
          {"type_key", "stock_issue"},
          {"issuing_org_unit_id", "elsewhere"}
        ] do
      assert plan(receipt(), Map.put(good, key, value)) == :error, "inspection #{key}"
      assert plan(Map.put(receipt(), key, value), good) == :error, "receipt #{key}"
    end

    assert plan(Map.put(receipt(), "document_id", "r2"), good) == :error
    assert plan(Map.put(receipt(), "version_no", 2), good) == :error
  end
end
