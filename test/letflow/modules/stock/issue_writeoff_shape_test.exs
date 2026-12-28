defmodule Letflow.Modules.Stock.IssueWriteoffShapeTest do
  @moduledoc """
  REQ-715 / GH #3746 criterion 2, the pure part: `Shape` for the kinds `issue` and `write_off`, and the
  kind table. No database. Tests: S1, S2, K1.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.Modules.Stock.Documents.Shape

  @id "7c92df01-53e8-43c9-8f33-0cb6d90e34e1"

  defp line(extra \\ %{}),
    do: Map.merge(%{"catalog_item_id" => @id, "catalog_uom_id" => @id, "quantity" => "2"}, extra)

  defp body(kind, extra \\ %{}) do
    Map.merge(
      %{
        "kind" => kind,
        "org_unit_id" => @id,
        "location_id" => @id,
        "responsible_id" => @id,
        "event_time" => "2026-11-04T10:00:00Z",
        "lines" => [line()]
      },
      extra
    )
  end

  defp writeoff(extra), do: body("write_off", Map.merge(%{"reason_code" => "lost"}, extra))

  defp refusal(body), do: Shape.parse(body, :create)

  test "K1 the kind table has issue and write_off with distinct keys" do
    assert Shape.kinds() == Kinds.kinds()
    assert Enum.take(Kinds.kinds(), 3) == ["receipt", "issue", "write_off"]
    assert Kinds.get("issue").type_key == "stock_issue"
    assert Kinds.get("write_off").type_key == "stock_writeoff"
    assert Kinds.get("issue").definition == "stock_issue"
    assert Kinds.get("write_off").definition == "stock_writeoff"
    assert Kinds.get("issue").cause == "issue" and Kinds.get("write_off").cause == "write_off"
    assert Kinds.by_type_key("stock_writeoff").kind == "write_off"
    refute Kinds.get("issue").two_sided?
    assert {%{}, nil} = Kinds.sides(Kinds.get("write_off"), %{})

    # opening, quick_count and inspection are never offline: they carry no device_id (nil); the rest are distinct
    device_ids = for %{device_id: id} <- Kinds.all(), id != nil, do: id
    assert length(Enum.uniq(device_ids)) == length(device_ids)

    assert Enum.sort(for(%{device_id: nil, kind: k} <- Kinds.all(), do: k)) == [
             "inspection",
             "opening",
             "quick_count"
           ]

    assert length(Enum.uniq_by(Kinds.all(), & &1.prefix)) == length(Kinds.all())
  end

  test "S1 reason rules of a write-off and an issue" do
    assert {:ok, %{kind: "issue", header: %{"reason_text" => "kitchen"}}} =
             refusal(body("issue", %{"reason_text" => "kitchen"}))

    assert {:ok, %{kind: "write_off", header: %{"reason_code" => "lost"}}} =
             refusal(writeoff(%{}))

    assert {:ok, %{header: %{"reason_code" => "other", "reason_text" => "flood"}}} =
             refusal(writeoff(%{"reason_code" => "other", "reason_text" => "flood"}))

    assert {:error, {"field_required", %{"field" => "reason_code"}}} =
             refusal(Map.delete(writeoff(%{}), "reason_code"))

    for bad <- ["stolen", nil, 5, "LOST"] do
      assert {:error, {"reason_invalid", %{}}} = refusal(writeoff(%{"reason_code" => bad}))
    end

    assert {:error, {"reason_invalid", %{}}} = refusal(writeoff(%{"reason_code" => "other"}))

    assert {:error, {"reason_invalid", %{}}} =
             refusal(writeoff(%{"reason_code" => "other", "reason_text" => " "}))

    assert {:error, {"reason_invalid", %{}}} =
             refusal(writeoff(%{"reason_text" => String.duplicate("x", 501)}))

    assert {:ok, _} = refusal(writeoff(%{"reason_text" => String.duplicate("x", 500)}))
    assert {:error, {"reason_invalid", %{}}} = refusal(writeoff(%{"reason_text" => 5}))

    assert {:error, {"field_invalid", %{"field" => "reason_text"}}} =
             refusal(body("issue", %{"reason_text" => String.duplicate("x", 501)}))

    assert {:error, {"field_not_allowed", %{"field" => "reason_code"}}} =
             refusal(body("issue", %{"reason_code" => "lost"}))
  end

  test "S2 price, value and receipt-only keys are refused on issue and write-off" do
    for {kind, key} <- [
          {"issue", "line_value"},
          {"write_off", "line_value"},
          {"write_off", "unit_price"},
          {"write_off", "vat_rate"}
        ] do
      extra = %{"lines" => [line(), line(%{key => "1.5"})]}
      payload = if kind == "issue", do: body(kind, extra), else: writeoff(extra)

      assert {:error, {"field_not_allowed", %{"field" => ^key, "line_no" => 2}}} =
               refusal(payload)
    end

    for key <- ["counterparty_id", "supplier_document_ref", "received_on"] do
      value = if key == "counterparty_id", do: @id, else: "2026-01-01"

      assert {:error, {"field_not_allowed", %{"field" => ^key}}} =
               refusal(body("issue", %{key => value}))

      assert {:error, {"field_not_allowed", %{"field" => ^key}}} =
               refusal(writeoff(%{key => value}))
    end

    # the receipt is unchanged
    assert {:ok, %{kind: "receipt"}} =
             refusal(
               body("receipt", %{
                 "counterparty_id" => @id,
                 "received_on" => "2026-01-01",
                 "lines" => [line(%{"unit_price" => "1", "line_value" => "2"})]
               })
             )

    assert {:error, {"unknown_kind", %{}}} = refusal(body("bogus"))
  end

  # -- the price and VAT rate of an issue line (REQ-778, criterion 2) -------------------------------

  defp issue_lines(lines), do: refusal(body("issue", %{"lines" => lines}))

  test "P1 an issue line with a price and a rate is accepted with nine decimals" do
    assert {:ok, %{lines: [priced, bare]}} =
             issue_lines([line(%{"unit_price" => "1250.5", "vat_rate" => "16"}), line()])

    assert priced["unit_price"] == "1250.500000000" and priced["vat_rate"] == "16"
    refute Map.has_key?(bare, "unit_price") or Map.has_key?(bare, "vat_rate")

    for rate <- ["16", "10", "5", "0", "none"] do
      assert {:ok, %{lines: [%{"vat_rate" => ^rate}]}} =
               issue_lines([line(%{"unit_price" => "0", "vat_rate" => rate})])
    end
  end

  test "P2 the price and the rate are given together" do
    assert {:error, {"field_required", %{"field" => "vat_rate", "line_no" => 2}}} =
             issue_lines([line(), line(%{"unit_price" => "1"})])

    assert {:error, {"field_required", %{"field" => "unit_price", "line_no" => 1}}} =
             issue_lines([line(%{"vat_rate" => "16"})])
  end

  test "P3 a rate outside the closed list and a bad price are refused" do
    for bad <- ["12", "exempt", "16.0", 16, nil] do
      assert {:error, {"field_invalid", %{"field" => "vat_rate", "line_no" => 1}}} =
               issue_lines([line(%{"unit_price" => "1", "vat_rate" => bad})]),
             inspect(bad)
    end

    for bad <- ["-1", "1.1234567891", 1.5, nil] do
      assert {:error, {"price_invalid", %{"field" => "unit_price", "line_no" => 1}}} =
               issue_lines([line(%{"unit_price" => bad, "vat_rate" => "16"})]),
             inspect(bad)
    end
  end

  test "P4 the rate is refused on a receipt" do
    receipt =
      body("receipt", %{
        "counterparty_id" => @id,
        "lines" => [line(%{"unit_price" => "1", "vat_rate" => "16"})]
      })

    assert {:error, {"field_not_allowed", %{"field" => "vat_rate"}}} = refusal(receipt)
  end

  # -- the commission of the write-off (REQ-776, criterion 2) ---------------------------------------

  @chair "11111111-1111-4111-8111-111111111111"
  @member_a "22222222-2222-4222-8222-222222222222"
  @member_b "33333333-3333-4333-8333-333333333333"

  defp commission(extra) do
    Map.merge(
      %{
        "commission_order_number" => "12/2026",
        "commission_order_date" => "2026-11-04",
        "commission_chair_id" => @chair
      },
      extra
    )
  end

  test "S3 a write-off accepts the four commission keys and normalises them" do
    assert {:ok, %{kind: "write_off", header: header}} =
             refusal(writeoff(commission(%{"commission_member_ids" => [@member_b, @member_a]})))

    assert header["commission_order_number"] == "12/2026"
    assert header["commission_order_date"] == "2026-11-04"
    assert header["commission_chair_id"] == @chair

    # the member list is sorted, so the versioned content holds it in the order the view shows
    assert header["commission_member_ids"] == [@member_a, @member_b]

    # a commission without a member list carries an empty one
    assert {:ok, %{header: %{"commission_member_ids" => []}}} = refusal(writeoff(commission(%{})))
  end

  test "S4 the commission is optional as a whole, but one key needs the other three" do
    # a write-off without any commission key is unchanged
    assert {:ok, %{kind: "write_off", header: header}} = refusal(writeoff(%{}))
    refute Map.has_key?(header, "commission_chair_id")
    refute Map.has_key?(header, "commission_member_ids")

    # the order number, the order date and the chair are all required when one key is given
    for {given, missing} <- [
          {%{"commission_chair_id" => @chair}, "commission_order_number"},
          {%{"commission_order_number" => "12/2026"}, "commission_order_date"},
          {%{"commission_order_number" => "12/2026", "commission_order_date" => "2026-11-04"},
           "commission_chair_id"},
          {%{"commission_member_ids" => [@member_a]}, "commission_order_number"}
        ] do
      assert {:error, {"field_required", %{"field" => ^missing}}} =
               refusal(writeoff(given)),
             inspect(given)
    end

    # the first missing key of the three is the one named
    assert {:error, {"field_required", %{"field" => "commission_order_number"}}} =
             refusal(
               writeoff(%{
                 "commission_order_date" => "2026-11-04",
                 "commission_chair_id" => @chair
               })
             )
  end

  test "S5 a bad member list is field_invalid commission_member_ids" do
    # the same id twice
    assert {:error, {"field_invalid", %{"field" => "commission_member_ids"}}} =
             refusal(writeoff(commission(%{"commission_member_ids" => [@member_a, @member_a]})))

    # the same id in two cases: the ids are canonical text, so this is a duplicate
    assert {:error, {"field_invalid", %{"field" => "commission_member_ids"}}} =
             refusal(
               writeoff(
                 commission(%{"commission_member_ids" => [String.upcase(@member_a), @member_a]})
               )
             )

    # not an id
    assert {:error, {"field_invalid", %{"field" => "commission_member_ids"}}} =
             refusal(writeoff(commission(%{"commission_member_ids" => ["not-an-id"]})))

    # more than 500 members
    too_many = for _n <- 1..501, do: Ecto.UUID.generate()

    assert {:error, {"field_invalid", %{"field" => "commission_member_ids"}}} =
             refusal(writeoff(commission(%{"commission_member_ids" => too_many})))

    # the chair is not a member
    assert {:error, {"field_invalid", %{"field" => "commission_member_ids"}}} =
             refusal(writeoff(commission(%{"commission_member_ids" => [@chair, @member_a]})))
  end

  test "S6 a bad commission value is field_invalid with its own key" do
    assert {:error, {"field_invalid", %{"field" => "commission_order_number"}}} =
             refusal(writeoff(commission(%{"commission_order_number" => ""})))

    assert {:error, {"field_invalid", %{"field" => "commission_order_number"}}} =
             refusal(
               writeoff(commission(%{"commission_order_number" => String.duplicate("x", 101)}))
             )

    assert {:error, {"field_invalid", %{"field" => "commission_order_date"}}} =
             refusal(writeoff(commission(%{"commission_order_date" => "1999-12-31"})))

    assert {:error, {"field_invalid", %{"field" => "commission_order_date"}}} =
             refusal(writeoff(commission(%{"commission_order_date" => "2026-13-01"})))

    assert {:error, {"field_invalid", %{"field" => "commission_order_date"}}} =
             refusal(writeoff(commission(%{"commission_order_date" => "04.11.2026"})))

    assert {:error, {"field_invalid", %{"field" => "commission_chair_id"}}} =
             refusal(writeoff(commission(%{"commission_chair_id" => "not-an-id"})))
  end

  test "S7 the commission keys are refused on every other kind" do
    for kind <- ["issue", "transfer", "hand_over", "return", "receipt"] do
      for {key, value} <- [
            {"commission_order_number", "12/2026"},
            {"commission_order_date", "2026-11-04"},
            {"commission_chair_id", @chair},
            {"commission_member_ids", [@member_a]}
          ] do
        assert {:error, {"field_not_allowed", %{"field" => ^key}}} =
                 refusal(body(kind, %{key => value})),
               "#{kind} #{key}"
      end
    end
  end
end
