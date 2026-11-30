defmodule Letflow.Engine.ModuleOutputsTest do
  @moduledoc """
  T-3451: what of a write handler's answer may become instance variables. Pure.
  """

  use ExUnit.Case, async: true

  alias Letflow.Engine.ModuleOutputs
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Entry.Output

  @types [:string, :uuid, :number, :integer, :boolean, :object, :array, :any]

  defp entry do
    %Entry{
      name: "m.f",
      family: "m",
      version: "1",
      inputs: [],
      outputs: Enum.map(@types, &%Output{name: Atom.to_string(&1), type: &1}),
      permission: :P,
      side_effects: [],
      idempotency_key: [],
      platform_tenant_only: false
    }
  end

  defp names, do: Enum.map(@types, &Atom.to_string/1)

  test "declared_type/2 names the mapping type of an output, nil for anything else" do
    assert ModuleOutputs.declared_type(entry(), "uuid") == "string"
    assert ModuleOutputs.declared_type(entry(), "integer") == "integer"
    assert ModuleOutputs.declared_type(entry(), "any") == nil
    assert ModuleOutputs.declared_type(entry(), "absent") == nil
  end

  test "values of the declared types pass; a declared name not returned is not written" do
    answer = %{
      "string" => "s",
      "uuid" => Ecto.UUID.generate(),
      "number" => 1.5,
      "integer" => 2,
      "boolean" => false,
      "object" => %{"a" => [1, nil, "x"]},
      "array" => [%{"b" => true}]
    }

    assert ModuleOutputs.cut(entry(), answer, names()) == {:ok, answer}
    assert ModuleOutputs.cut(entry(), %{}, names()) == {:ok, %{}}
  end

  test "only names both declared by the step and by the entry survive" do
    answer = %{"string" => "s", "integer" => 1, "other" => "x"}

    assert ModuleOutputs.cut(entry(), answer, ["string", "other"]) == {:ok, %{"string" => "s"}}
  end

  test "a reserved key anywhere in the answer refuses it, declared or not" do
    for key <- ["_sys", "_sys.x"] do
      assert ModuleOutputs.cut(entry(), %{"string" => "s", key => "x"}, ["string"]) ==
               {:error, :output_rejected}
    end
  end

  test "a value that is not of the type or not JSON-native is refused" do
    for {name, value} <- [
          {"string", 1},
          {"string", <<0xFF, 0xFE>>},
          {"string", nil},
          {"uuid", "not-a-uuid"},
          {"uuid", :binary.copy(<<1>>, 16)},
          {"integer", 1.0},
          {"boolean", "true"},
          {"object", %{a: 1}},
          {"object", Date.utc_today()},
          {"object", %{"a" => {1, 2}}},
          {"array", [:atom]},
          {"array", [1 | 2]},
          {"any", "anything"}
        ] do
      assert ModuleOutputs.cut(entry(), %{name => value}, names()) == {:error, :output_rejected},
             inspect({name, value})
    end
  end

  test "the bound covers all the merged values together" do
    half = String.duplicate("x", div(ModuleOutputs.max_bytes(), 2) + 1)

    assert {:ok, _one} = ModuleOutputs.cut(entry(), %{"string" => half}, names())

    for answer <- [
          %{"string" => half, "array" => [half]},
          %{"array" => Enum.to_list(1..ModuleOutputs.max_bytes())},
          %{"integer" => Integer.pow(2, ModuleOutputs.max_bytes() * 9)}
        ] do
      assert ModuleOutputs.cut(entry(), answer, names()) == {:error, :output_rejected}
    end
  end

  test "an answer that is not a map is refused" do
    for answer <- [nil, [], "x", Date.utc_today()] do
      assert ModuleOutputs.cut(entry(), answer, names()) == {:error, :output_rejected}
    end
  end
end
