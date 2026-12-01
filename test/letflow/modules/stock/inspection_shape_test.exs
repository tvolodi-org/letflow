defmodule Letflow.Modules.Stock.InspectionShapeTest do
  @moduledoc "T-3453: the pure shape check of the body of `POST /inspections`."
  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.Stock.Documents.InspectionShape

  @id "11111111-1111-4111-8111-111111111111"

  defp line(extra \\ %{}), do: Map.merge(%{"line_no" => 1, "damaged_quantity" => "2"}, extra)

  defp body(extra \\ %{}),
    do: Map.merge(%{"receipt_document_id" => @id, "lines" => [line()]}, extra)

  defp reason(body) do
    assert {:error, {reason, _extras}} = InspectionShape.parse(body)
    reason
  end

  test "IS-1 a body parses to the receipt id, the note and lines with 9-decimal quantities" do
    assert {:ok, parsed} = InspectionShape.parse(body(%{"note" => "wet"}))

    assert parsed == %{
             receipt_document_id: @id,
             note: "wet",
             lines: [%{"line_no" => 1, "damaged_quantity" => "2.000000000"}]
           }
  end

  test "IS-2 closed keys: server-set values are refused" do
    for key <- ~w(kind org_unit_id receipt_version_no received_quantity) do
      assert reason(body(%{key => "x"})) == "field_not_allowed"
    end

    assert reason(body(%{"lines" => [line(%{"received_quantity" => "9"})]})) ==
             "field_not_allowed"
  end

  test "IS-3 malformed bodies are refused, never raised (INV-8)" do
    for bad <- [nil, "x", [1]], do: assert(reason(bad) == "field_invalid")
    assert reason(Map.delete(body(), "receipt_document_id")) == "field_required"
    assert reason(Map.delete(body(), "lines")) == "field_required"
    assert reason(body(%{"receipt_document_id" => 7})) == "field_invalid"
    assert reason(body(%{"note" => 7})) == "field_invalid"
    assert reason(body(%{"note" => <<255>>})) == "field_invalid"
    assert reason(body(%{"lines" => []})) == "lines_count"
    assert reason(body(%{"lines" => %{}})) == "lines_count"
    assert reason(body(%{"lines" => List.duplicate(line(), 1001)})) == "lines_count"
    assert reason(body(%{"lines" => [1]})) == "field_invalid"
    assert reason(body(%{"lines" => [Map.delete(line(), "line_no")]})) == "field_invalid"
    assert reason(body(%{"lines" => [line(%{"line_no" => 0})]})) == "field_invalid"
    assert reason(body(%{"lines" => [line(%{"line_no" => "1"})]})) == "field_invalid"

    for q <- [nil, 2, "", "-1", "1e3", "1.0000000001", "1\n"] do
      assert reason(body(%{"lines" => [line(%{"damaged_quantity" => q})]})) == "quantity_invalid"
    end
  end

  test "IS-4 byte bounds come before any per-character work" do
    assert reason(body(%{"note" => String.duplicate("a", 501)})) == "field_invalid"

    huge = String.duplicate("9", 2_000_000)
    assert reason(body(%{"lines" => [line(%{"damaged_quantity" => huge})]})) == "quantity_invalid"

    # an invalid byte beyond the cap is never reached
    assert reason(body(%{"note" => String.duplicate("a", 600) <> <<255>>})) == "field_invalid"
  end

  test "IS-5 at most 47 lines may be damaged (what one write-off can hold, T-3095)" do
    numbered = fn damaged ->
      for no <- 1..60,
          do:
            line(%{"line_no" => no, "damaged_quantity" => if(no in damaged, do: "1", else: "0")})
    end

    assert {:ok, %{lines: lines}} = InspectionShape.parse(body(%{"lines" => numbered.(1..47)}))
    assert length(lines) == 60

    assert {:error, {"field_invalid", %{"field" => "damaged_quantity", "line_no" => 48}}} =
             InspectionShape.parse(body(%{"lines" => numbered.(1..48)}))

    # the limit counts damaged lines, not line numbers
    assert {:error, {"field_invalid", %{"line_no" => 60}}} =
             InspectionShape.parse(body(%{"lines" => numbered.(13..60)}))
  end
end
