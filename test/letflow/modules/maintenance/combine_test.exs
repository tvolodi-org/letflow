defmodule Letflow.Modules.Maintenance.CombineTest do
  use ExUnit.Case, async: true

  alias Letflow.Modules.Maintenance.Combine

  defp wt(key, v, u), do: %{"key" => key, "name" => key, "period_value" => v, "period_unit" => u}

  @types [
    %{"key" => "check", "name" => "check", "period_value" => 1, "period_unit" => "month"},
    %{
      "key" => "lubrication",
      "name" => "lubrication",
      "period_value" => 3,
      "period_unit" => "month"
    }
  ]
  @range %{anchor: ~D[2026-01-15], from: ~D[2026-01-01], until: ~D[2027-01-15]}

  test "CB-1 absorb: the longer work leads on the common date" do
    list = Combine.due(Combine.effective_works(@types, %{}), "absorb", @range)
    assert length(list) == 12
    led = Enum.filter(list, &(&1["work_key"] == "lubrication"))
    assert length(led) == 4
    assert Enum.all?(led, &(&1["includes"] == ["check"]))
    assert Enum.find(list, &(&1["date"] == "2026-02-15"))["work_key"] == "check"
  end

  test "CB-2 add_up: one entry per work per date" do
    list = Combine.due(Combine.effective_works(@types, %{}), "add_up", @range)
    assert length(list) == 16
    assert Enum.all?(list, &(&1["includes"] == []))
    on = Enum.filter(list, &(&1["date"] == "2026-04-15"))
    assert Enum.map(on, & &1["work_key"]) == ["check", "lubrication"]
  end

  test "CB-3 equal periods: the earlier position leads" do
    works = Combine.effective_works([wt("a", 1, "month"), wt("b", 1, "month")], %{})
    [first | _] = Combine.due(works, "absorb", @range)
    assert first["work_key"] == "a"
    assert first["includes"] == ["b"]
  end

  test "CB-4 excluded work is absent, an own period replaces the class period" do
    works =
      Combine.effective_works(@types, %{
        "check" => %{"excluded" => true},
        "lubrication" => %{"period_value" => 6, "period_unit" => "month"}
      })

    assert [%{"key" => "lubrication", "period_value" => 6, "position" => 1}] = works
    list = Combine.due(works, "add_up", @range)
    assert Enum.map(list, & &1["date"]) == ["2026-07-15", "2027-01-15"]
  end

  test "CB-5 month end clamps and does not drift" do
    works = Combine.effective_works([wt("m", 1, "month")], %{})

    list =
      Combine.due(works, "add_up", %{
        anchor: ~D[2026-01-31],
        from: ~D[2026-01-01],
        until: ~D[2026-04-30]
      })

    assert Enum.map(list, & &1["date"]) == ["2026-02-28", "2026-03-31", "2026-04-30"]
  end

  test "CB-6 day periods and mixed units compare as days" do
    works = Combine.effective_works([wt("d", 45, "day"), wt("m", 1, "month")], %{})

    list =
      Combine.due(works, "absorb", %{
        anchor: ~D[2026-01-01],
        from: ~D[2026-01-01],
        until: ~D[2026-02-15]
      })

    assert [
             %{"date" => "2026-02-01", "work_key" => "m"},
             %{"date" => "2026-02-15", "work_key" => "d"}
           ] = list
  end

  test "CB-7 deterministic" do
    works = Combine.effective_works(@types, %{})
    assert Combine.due(works, "absorb", @range) == Combine.due(works, "absorb", @range)
  end
end
