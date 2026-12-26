defmodule Letflow.Modules.MesCore.DeviationMeaningsTest do
  @moduledoc """
  REQ-935 part 1 (MES M9a): the closed set of signature meanings of
  `Letflow.Modules.MesCore.Deviations` (lib/letflow/modules/mes_core/deviations.ex).
  """
  use ExUnit.Case, async: true

  alias Letflow.Modules.MesCore.Deviations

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

  test "M9A-05 the pack description of mes_signature names the four values; the field type is still string" do
    pack = "priv/modules/mes_core/pack.json" |> File.read!() |> Jason.decode!()
    json = Jason.encode!(pack)
    assert json =~ "prepared, verified, approved, released"

    def =
      "priv/modules/mes_core/entity_definitions/mes_signature.json"
      |> File.read!()
      |> Jason.decode!()

    assert Enum.find(def["fields"], &(&1["name"] == "meaning"))["type"] == "string"
  end
end
