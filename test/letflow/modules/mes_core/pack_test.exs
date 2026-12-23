defmodule Letflow.Modules.MesCore.PackTest do
  @moduledoc "T-1841 (MES M1): the `letflow-mes-core` pack is valid JSON, matches the manifest and holds the recipe entity types (M2)."

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.MesCore

  test "P-01: pack decodes, id and version match, nine types, the one movement process" do
    pack =
      Path.join(["priv", MesCore.manifest().pack])
      |> File.read!()
      |> Jason.decode!()

    assert pack["pack_id"] == "letflow-mes-core"
    assert pack["version"] == MesCore.manifest().version
    assert Enum.map(pack["definitions"], & &1["process_key"]) == ["mes_batch_movement"]

    assert Enum.map(pack["entity_definitions"], & &1["name"]) ==
             [
               "mes_recipe",
               "mes_recipe_version",
               "mes_recipe_line",
               "mes_work_order",
               "mes_batch_record",
               "mes_deviation",
               "mes_signature",
               "mes_qc_sample",
               "mes_qc_result"
             ]

    assert pack["service_catalog_entries"] == []
    assert pack["variable_schemas"] == []
  end
end
