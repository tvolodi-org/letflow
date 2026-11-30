defmodule Letflow.AdmissionTenantFloorConfigTest do
  @moduledoc """
  T-3472: `config/runtime.exs` (prod block) reads `LETFLOW_ADMISSION_TENANT_FLOOR`,
  the guaranteed in-flight floor of an active tenant. Evaluated in-process through
  `Letflow.Test.RuntimeConfigEval`; `async: false` because the OS environment is global.
  """

  use ExUnit.Case, async: false
  @moduletag :unit

  alias Letflow.Test.RuntimeConfigEval, as: Eval

  setup do
    Eval.isolate_env()
  end

  defp evaluate(value) do
    Eval.valid_base()
    |> Map.merge(%{
      "DATABASE_URL" => "ecto://letflow:unused@localhost/letflow_unreachable",
      "LETFLOW_ADMISSION_TENANT_FLOOR" => value
    })
    |> Eval.evaluate(:prod)
    |> elem(0)
  end

  test "unset or blank is the default floor of 2" do
    for value <- [nil, ""] do
      assert {:ok, config} = evaluate(value)
      assert config[:letflow][:admission][:tenant_floor] == 2
    end
  end

  test "a positive integer is applied" do
    assert {:ok, config} = evaluate("5")
    assert config[:letflow][:admission][:tenant_floor] == 5
  end

  test "an invalid value stops the boot and names the variable" do
    for value <- ["abc", "0", "-1", "2.5", "3 "] do
      assert {:raised, message, _} = evaluate(value), "accepted #{inspect(value)}"
      assert message =~ "LETFLOW_ADMISSION_TENANT_FLOOR"
    end
  end
end
