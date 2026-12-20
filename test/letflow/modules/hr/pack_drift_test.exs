defmodule Letflow.Modules.Hr.PackDriftTest do
  @moduledoc """
  T-4404 (HR B1): the drift guard named
  in the header of `priv/modules/hr/generate_pack.exs`. `pack.json` is committed output of that
  script; this test re-reads the two source documents and proves the committed pack still says
  exactly what they say: `definition_json` equal to the decoded source, the content-derived
  `entity_definition_id`, and the logical-shape digest.

  Pure file reads plus the pure `Shape.logical_shape_of/1`: no database. `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Entities.Definition.Shape

  @hr_dir Path.join([File.cwd!(), "priv", "modules", "hr"])
  @types ~w(hr_employee_card hr_company_signer hr_order hr_order_reg_ls hr_order_reg_k hr_order_reg_p hr_time_record hr_timesheet_month hr_hiring_application hr_contract hr_contract_register hr_assignment hr_dismissal_document hr_notice_register hr_leave_application hr_leave_movement)

  defp pack, do: @hr_dir |> Path.join("pack.json") |> File.read!() |> Jason.decode!()

  defp source(type),
    do: @hr_dir |> Path.join("entity_definitions/#{type}.json") |> File.read!() |> Jason.decode!()

  defp entry(type), do: Enum.find(pack()["entity_definitions"], &(&1["name"] == type))

  # Same derivation as the generator: a SHA-256 prefix laid out as UUID text.
  defp expected_id(type) do
    h =
      :crypto.hash(:sha256, "letflow-hr:" <> type)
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

  # Atom-keyed Definition document from the source JSON (the keys and types the org documents use).
  defp atomise(raw) do
    raw
    |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)
    |> Map.update!(:fields, fn fields ->
      Enum.map(fields, fn f ->
        f = Map.new(f, fn {k, v} -> {String.to_existing_atom(k), v} end)
        Map.update!(f, :type, &String.to_existing_atom/1)
      end)
    end)
    # a type with no constraints (hr_order) carries no `:constraints` key, as in the generator
    |> then(fn doc ->
      if Map.has_key?(doc, :constraints) do
        Map.update!(doc, :constraints, fn cs ->
          Enum.map(cs, fn c ->
            c = Map.new(c, fn {k, v} -> {String.to_existing_atom(k), v} end)
            Map.update!(c, :type, &String.to_existing_atom/1)
          end)
        end)
      else
        doc
      end
    end)
    |> atomise_list("foreign_keys")
    |> atomise_list("indexes")
  end

  defp atomise_list(doc, key) do
    case Map.fetch(doc, String.to_existing_atom(key)) do
      {:ok, items} ->
        Map.put(
          doc,
          String.to_existing_atom(key),
          Enum.map(items, fn i -> Map.new(i, fn {k, v} -> {String.to_existing_atom(k), v} end) end)
        )

      :error ->
        doc
    end
  end

  test "P-01: the pack holds the fourteen entity definitions and the hiring and order approval processes, nothing else" do
    document = pack()

    assert document["pack_id"] == "letflow-hr"

    assert document["entity_definitions"] |> Enum.map(& &1["name"]) |> Enum.sort() ==
             Enum.sort(@types)

    assert [
             %{"process_key" => "hr_hiring", "graph" => %{"nodes" => nodes}},
             %{"process_key" => "hr_order_approval"}
           ] =
             Enum.sort_by(document["definitions"], & &1["process_key"])

    assert Enum.map(nodes, & &1["id"]) ==
             ["start"] ++ Letflow.Modules.Hr.HiringProcess.steps() ++ ["end"]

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

  test "P-05: the pack lists the card before the signer, the order before its registers" do
    names = Enum.map(pack()["entity_definitions"], & &1["name"])
    assert names == @types
  end

  test "P-04: every logical_shape_version is the digest of the source's logical shape" do
    for type <- @types do
      digest =
        type |> source() |> atomise() |> Shape.logical_shape_of() |> Base.encode16(case: :lower)

      assert entry(type)["logical_shape_version"] == digest, "#{type}: shape digest drifted"
    end
  end
end
