defmodule Letflow.Modules.Hr.OrderKindsTest do
  @moduledoc "T-4424 (HR slice H2, B1): the kind registry and the three series."
  use ExUnit.Case, async: true

  alias Letflow.Modules.Hr.OrderKinds

  test "K-1: H2 ships exactly cancellation and bonus" do
    assert OrderKinds.kinds() == ["bonus", "cancellation"]
    assert OrderKinds.known?("bonus")
    refute OrderKinds.known?("hiring")
    refute OrderKinds.known?(nil)
  end

  test "K-2: bonus is numbered in series K and names 1 to 200 employees" do
    assert OrderKinds.series("bonus") == {:ok, "k"}
    assert {:ok, %{employees: {1, 200}}} = OrderKinds.fetch("bonus")
  end

  test "K-3: cancellation takes the series of the cancelled order, and refuses without one" do
    for s <- OrderKinds.series() do
      assert OrderKinds.series("cancellation", s) == {:ok, s}
    end

    assert OrderKinds.series("cancellation") == {:error, :series_required}
    assert OrderKinds.series("cancellation", "zz") == {:error, :series_required}
    assert OrderKinds.series("nope") == {:error, :unknown_kind}
  end

  test "K-4: each series has a register type and a definition key" do
    assert OrderKinds.series() == ["ls", "k", "p"]
    assert OrderKinds.register_type("ls") == {:ok, "hr_order_reg_ls"}
    assert OrderKinds.register_type("x") == :error
    assert OrderKinds.definition_key("p") == "hr.order.p"
  end
end
