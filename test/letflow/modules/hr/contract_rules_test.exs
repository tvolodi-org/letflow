defmodule Letflow.Modules.Hr.ContractRulesTest do
  @moduledoc """
  T-4433 (HR H3 B1): the step-2 save rules of the labour contract (design h3-hiring.md section 3
  refusal table and section 5). Pure, no database; invented data only (D-261).
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.Hr.ContractRules

  defp base(extra \\ %{}) do
    Map.merge(
      %{
        "kind" => "open_ended",
        "salary" => "250000",
        "start_date" => "2026-03-02",
        "probation_months" => 3,
        "probation_from" => "2026-03-02",
        "probation_to" => "2026-06-02"
      },
      extra
    )
  end

  test "R-1: a complete open-ended contract passes with no warning" do
    assert {:ok, []} = ContractRules.check(base(), ~D[2026-02-20])
  end

  test "R-2: fixed-term needs an end date; open-ended must not carry one" do
    assert {:error, {:field_invalid, "end_date"}} =
             ContractRules.check(base(%{"kind" => "fixed_term"}))

    assert {:ok, _} =
             ContractRules.check(base(%{"kind" => "fixed_term", "end_date" => "2027-03-01"}))

    assert {:error, {:field_invalid, "end_date"}} =
             ContractRules.check(base(%{"end_date" => "2027-03-01"}))

    assert {:error, {:field_invalid, "kind"}} = ContractRules.check(base(%{"kind" => "other"}))

    assert {:error, {:field_invalid, "end_date"}} =
             ContractRules.check(base(%{"kind" => "fixed_term", "end_date" => "2026-01-01"}))
  end

  test "R-3: salary empty, zero, negative, text or oversized is refused" do
    for bad <- [
          nil,
          "",
          "0",
          "-5",
          "abc",
          0,
          "1234567890123456789",
          1.5,
          "Infinity",
          "Inf",
          "-Infinity",
          "NaN",
          "1e999999"
        ] do
      assert {:error, {:field_invalid, "salary"}} = ContractRules.check(base(%{"salary" => bad})),
             inspect(bad)
    end

    assert {:ok, _} = ContractRules.check(base(%{"salary" => 1}))
  end

  test "R-4: probation dates reversed or missing are refused" do
    assert {:error, {:field_invalid, "probation_to"}} =
             ContractRules.check(base(%{"probation_from" => "2026-07-01"}))

    assert {:error, {:field_invalid, "probation_from"}} =
             ContractRules.check(base(%{"probation_from" => nil}))

    assert {:error, {:field_invalid, "probation_months"}} =
             ContractRules.check(base(%{"probation_months" => "3"}))
  end

  test "R-5: probation none needs a reason and no dates" do
    none = %{"probation_months" => 0, "probation_from" => nil, "probation_to" => nil}

    assert {:error, {:field_invalid, "probation_reason"}} = ContractRules.check(base(none))
    assert {:ok, []} = ContractRules.check(base(Map.put(none, "probation_reason", "transfer")))

    assert {:error, {:field_invalid, "probation_from"}} =
             ContractRules.check(base(%{"probation_months" => nil, "probation_reason" => "x"}))
  end

  test "R-6: a probation over three months is a warning, not a refusal" do
    assert {:ok, ["probation_over_3_months"]} =
             ContractRules.check(base(%{"probation_months" => 4, "probation_to" => "2026-07-02"}))
  end

  test "R-7: a start date before the application date is refused; no application means no check" do
    assert {:error, {:field_invalid, "start_date"}} = ContractRules.check(base(), ~D[2026-03-03])
    assert {:ok, _} = ContractRules.check(base(), nil)

    assert {:error, {:field_invalid, "start_date"}} =
             ContractRules.check(base(%{"start_date" => "x"}))
  end

  test "R-8: a body that is not a map is refused" do
    assert {:error, {:field_invalid, "body"}} = ContractRules.check([1])
  end
end
