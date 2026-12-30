defmodule Letflow.Modules.MesCore.DeviationMeaningsTest do
  @moduledoc """
  REQ-935 part 1 (MES M9a): the closed set of signature meanings of
  `Letflow.Modules.MesCore.Deviations` (lib/letflow/modules/mes_core/deviations.ex).

  REQ-935 part 4 (MES M9d): the pack definition of `mes_signature`
  (priv/modules/mes_core/entity_definitions/mes_signature.json) names the four values instead of
  the free text it described before, and the description-only change keeps the logical shape of the
  type, so the upgrade of a tenant on mes_core 0.7.0 or 0.8.0 stays class A.
  """
  use ExUnit.Case, async: true

  alias Letflow.Modules.MesCore.Deviations
  alias Letflow.Modules.UpgradePlan

  @source "priv/modules/mes_core/entity_definitions/mes_signature.json"
  @pack "priv/modules/mes_core/pack.json"
  @previous_packs ["test/fixtures/previous_packs/mes_core_0_7_0.json",
                   "test/fixtures/previous_packs/mes_core_0_8_0.json"]

  test "M9A-03 meanings/0 has exactly the four keys and each carries a non-empty en, ru and kk text" do
    m = Deviations.meanings()
    assert Enum.sort(Map.keys(m)) == ["approved", "prepared", "released", "verified"]

    for {_k, t} <- m do
      assert Enum.sort(Map.keys(t)) == ["en", "kk", "ru"]
      assert Enum.all?(Map.values(t), &(is_binary(&1) and String.trim(&1) != ""))
    end
  end

  test "M9A-04 source scan: the en texts of the four meanings occur in no other file under lib/ and priv/modules/mes_core" do
    own = Path.expand("lib/letflow/modules/mes_core/deviations.ex")
    texts = for {_, t} <- Deviations.meanings(), do: t["en"]

    files =
      Path.wildcard("lib/**/*.ex") ++
        Path.wildcard("priv/modules/mes_core/**/*.{json,exs}")

    for f <- files, Path.expand(f) != own, text <- texts do
      refute File.read!(f) =~ text, "#{text} found in #{f}"
    end
  end

  test "M9A-05 the field meaning of mes_signature is still a string; the pack description names the four closed values instead of free text" do
    def = mes_signature_definition()

    assert Enum.find(def["fields"], &(&1["name"] == "meaning"))["type"] == "string"

    description = def["description"]

    for key <- Enum.sort(Map.keys(Deviations.meanings())) do
      assert description =~ key, "#{key} is not named in the pack description"
    end

    assert description =~ "prepared, verified, approved, released"
    assert description =~ "never free text"
    refute description =~ "meaning text"
    refute description =~ "Reviewed, Approved"
  end

  test "M9A-06 the pack carries the description of its source, so the pack is generated and never hand-edited" do
    packed = packed_signature()

    assert packed["definition_json"] == mes_signature_definition()
    assert packed["definition_json"]["description"] =~ "prepared, verified, approved, released"
  end

  test "M9A-07 the description-only change keeps the logical shape of mes_signature, so the upgrade of a tenant on 0.7.0 or 0.8.0 stays class A" do
    shape = packed_signature()["logical_shape_version"]

    for previous <- @previous_packs do
      assert packed_signature(previous)["logical_shape_version"] == shape,
             "the logical shape of mes_signature moved with the description"
    end

    old = packed_signature(hd(@previous_packs))["definition_json"]
    new = mes_signature_definition()

    assert UpgradePlan.classify_entity(old, new) == {"A", "metadata_changed"}
  end

  defp mes_signature_definition(path \\ @source) do
    path |> File.read!() |> Jason.decode!()
  end

  defp packed_signature(path \\ @pack) do
    document = path |> File.read!() |> Jason.decode!()

    Enum.find(document["entity_definitions"], &(&1["name"] == "mes_signature"))
  end
end
