defmodule Letflow.Definitions.SolutionPackOverride.PatchTest do
  @moduledoc """
  REQ-617 / GH #3443, finding F-617-3 (INV-8): the shape of the jsonb column
  `solution_pack_overrides.patch`. The column carries no shape constraint, so a row written by a
  path other than the product's writer (a data migration, a manual repair) can hold any jsonb
  value. The writer refuses such a value; the reader tolerates it. Pure.
  """

  use ExUnit.Case, async: true

  alias Letflow.Definitions.SolutionPackOverride.Patch

  @patch %{"nodes.n1.label" => "Mine"}

  test "the writer accepts a map and refuses every other value" do
    assert {:ok, @patch} = Patch.cast(@patch)

    for value <- [["not", "a", "map"], "not a map", 42, 4.2, true, nil] do
      assert :error = Patch.cast(value)
    end
  end

  test "the reader tolerates every stored value" do
    # INV-8: loading such a row must not raise (the built-in `:map` type raises a cast error
    # while the row is read, and every reader of the row answers a 500).
    for value <- [@patch, ["not", "a", "map"], "not a map", 42, 4.2, true, nil] do
      assert {:ok, ^value} = Patch.load(value)
    end
  end

  test "the stored type is the jsonb map type and the dump keeps the value" do
    assert Patch.type() == :map
    assert {:ok, @patch} = Patch.dump(@patch)
    assert {:ok, ["not", "a", "map"]} = Patch.dump(["not", "a", "map"])
  end
end
