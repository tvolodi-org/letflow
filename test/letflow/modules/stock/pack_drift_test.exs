defmodule Letflow.Modules.Stock.PackDriftTest do
  @moduledoc """
  GH #3749 / REQ-712 criterion 1 (extended by REQ-700 / GH #3737 with the count types) (tests P-01..P-04): the drift guard named
  in the header of `priv/modules/stock/generate_pack.exs`. `pack.json` is committed output of that
  script; this test re-reads the source document and proves the committed pack still says
  exactly what they say: `definition_json` equal to the decoded source, the content-derived
  `entity_definition_id`, and the logical-shape digest.

  Pure file reads plus the pure `Shape.logical_shape_of/1`: no database. `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Entities.Definition.Shape

  @dir Path.join([File.cwd!(), "priv", "modules", "stock"])
  @types ~w(stock_receipt stock_receipt_line stock_opening stock_opening_line stock_quick_count stock_quick_count_line stock_inspection stock_inspection_line stock_issue stock_issue_line stock_writeoff stock_writeoff_line stock_writeoff_commission_member stock_transfer stock_transfer_line stock_handover stock_handover_line stock_return stock_return_line count_order count_order_scope count_commission_member count_sheet_line count_entry count_signature count_freeze_location stock_posting_mark stock_conclusion stock_conclusion_item)

  defp pack, do: @dir |> Path.join("pack.json") |> File.read!() |> Jason.decode!()

  defp source(type),
    do: @dir |> Path.join("entity_definitions/#{type}.json") |> File.read!() |> Jason.decode!()

  defp entry(type), do: Enum.find(pack()["entity_definitions"], &(&1["name"] == type))

  # Same derivation as the generator: a SHA-256 prefix laid out as UUID text.
  defp expected_id(type) do
    h =
      :crypto.hash(:sha256, "letflow-stock:" <> type)
      |> binary_part(0, 16)
      |> Base.encode16(case: :lower)

    Enum.join(
      [
        binary_part(h, 0, 8),
        binary_part(h, 8, 4),
        binary_part(h, 12, 4),
        binary_part(h, 16, 4),
        binary_part(h, 20, 12)
      ],
      "-"
    )
  end

  # Atom-keyed Definition document from the source JSON (the keys and types the location document uses).
  defp atomise(raw) do
    raw
    |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)
    |> Map.update!(:fields, fn fields ->
      Enum.map(fields, fn f ->
        f = Map.new(f, fn {k, v} -> {String.to_existing_atom(k), v} end)
        Map.update!(f, :type, &String.to_existing_atom/1)
      end)
    end)
    |> maybe_update(:indexes, fn ix -> Enum.map(ix, &atom_keys/1) end)
    |> maybe_update(:foreign_keys, fn fks -> Enum.map(fks, &atom_keys/1) end)
    |> maybe_update(:constraints, fn cs ->
      Enum.map(cs, fn c -> c |> atom_keys() |> Map.update!(:type, &String.to_existing_atom/1) end)
    end)
  end

  defp maybe_update(map, key, fun) do
    if Map.has_key?(map, key), do: Map.update!(map, key, fun), else: map
  end

  defp atom_keys(map), do: Map.new(map, fn {k, v} -> {String.to_existing_atom(k), v} end)

  test "P-01: the pack holds exactly the twenty-nine entity definitions, in the source set, and nothing else" do
    document = pack()

    assert document["pack_id"] == "letflow-stock"

    assert document["entity_definitions"] |> Enum.map(& &1["name"]) |> Enum.sort() ==
             Enum.sort(@types)

    assert document["definitions"] |> Enum.map(& &1["process_key"]) |> Enum.sort() ==
             ~w(stock_count_posting stock_handover stock_issue stock_opening stock_quick_count stock_receipt stock_receive_inspect stock_return stock_reversal stock_transfer stock_writeoff)

    assert document["variable_schemas"] == []
    assert document["service_catalog_entries"] == []
    assert document["manifest"] == %{"required_roles" => []}
  end

  test "P-02: every packed definition_json equals the decoded source document" do
    for type <- @types do
      entry = entry(type)

      assert entry["definition_json"] == source(type),
             "#{type}: pack.json drifted from its source"

      assert entry["display_name"] == source(type)["display_name"]
    end
  end

  test "P-03: every entity_definition_id is the content-derived id, so regeneration is stable" do
    for type <- @types do
      assert entry(type)["entity_definition_id"] == expected_id(type)
    end

    ids = Enum.map(pack()["entity_definitions"], & &1["entity_definition_id"])
    assert ids == Enum.uniq(ids)
  end

  test "P-04: every logical_shape_version is the digest of the source's logical shape" do
    for type <- @types do
      digest =
        type |> source() |> atomise() |> Shape.logical_shape_of() |> Base.encode16(case: :lower)

      assert entry(type)["logical_shape_version"] == digest, "#{type}: shape digest drifted"
    end
  end
end
