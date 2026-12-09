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

  describe "M-7 B pending/3" do
    @ctx %{
      anchor: ~D[2026-01-15],
      start: ~D[2026-01-15],
      today: ~D[2026-07-20],
      until: ~D[2026-08-20]
    }
    defp works, do: Combine.effective_works(@types, %{})

    test "P-1 the frontier drops the dates up to it" do
      list =
        Combine.pending(works(), "add_up", Map.put(@ctx, :frontier, %{"check" => ~D[2026-07-15]}))

      assert Enum.filter(list, &(&1["work_key"] == "check")) |> Enum.map(& &1["date"]) ==
               ["2026-08-15"]
    end

    test "P-2/P-3 only the last past date is kept; one past date skips nothing" do
      [past | future] = Combine.pending([hd(works())], "absorb", @ctx)
      assert past["date"] == "2026-07-15"
      assert past["skipped"] == %{"check" => for(m <- 2..6, do: "2026-0#{m}-15")}
      assert Enum.map(future, & &1["date"]) == ["2026-08-15"]
      assert future |> hd() |> Map.fetch!("skipped") == %{}

      one = Combine.pending([hd(works())], "absorb", %{@ctx | start: ~D[2026-07-01]})
      assert Enum.all?(one, &(&1["skipped"] == %{}))
    end

    test "P-4/P-5 absorb leads by the longest present; add_up per work; skipped per work" do
      ctx = %{@ctx | today: ~D[2026-04-15], until: ~D[2026-04-15]}

      [apr] = Combine.pending(works(), "absorb", %{ctx | today: ~D[2026-05-01]})
      assert apr["work_key"] == "lubrication" and apr["includes"] == ["check"]
      assert apr["skipped"] == %{"check" => ["2026-02-15", "2026-03-15"]}

      add = Combine.pending(works(), "add_up", %{ctx | today: ~D[2026-04-16]})
      keys = for e <- add, do: {e["date"], e["work_key"]}
      assert {"2026-04-15", "check"} in keys and {"2026-04-15", "lubrication"} in keys
      # at most one past entry per work
      assert length(add) == 2
    end

    test "P-6 start drops earlier dates without listing them" do
      list = Combine.pending([hd(works())], "absorb", %{@ctx | start: ~D[2026-07-20]})
      assert Enum.map(list, & &1["date"]) == ["2026-08-15"]
      assert Enum.all?(list, &(&1["skipped"] == %{}))
    end

    test "P-7 a changed period applies to the dates after the frontier" do
      works = Combine.effective_works([wt("w", 2, "month")], %{})
      list = Combine.pending(works, "absorb", Map.put(@ctx, :frontier, %{"w" => ~D[2026-07-15]}))
      assert list == []
      list2 = Combine.pending(works, "absorb", %{@ctx | until: ~D[2026-09-30]})
      assert Enum.map(list2, & &1["date"]) == ["2026-07-15", "2026-09-15"]
    end
  end

  describe "M-9 per-work anchors" do
    test "CB-M1 a work with its own anchor counts from it, a bad value is ignored" do
      works =
        @types
        |> Combine.effective_works(%{})
        |> Combine.with_anchors(%{"check" => "2026-01-20", "lubrication" => "nope", "x" => 5})

      assert hd(works)["anchor"] == ~D[2026-01-20]
      refute Map.has_key?(List.last(works), "anchor")
      assert Combine.with_anchors(works, :bad) == works

      list = Combine.due(works, "add_up", %{@range | until: ~D[2026-04-30]})
      checks = for e <- list, e["work_key"] == "check", do: e["date"]
      assert checks == ["2026-02-20", "2026-03-20", "2026-04-20"]
      lubes = for e <- list, e["work_key"] == "lubrication", do: e["date"]
      assert lubes == ["2026-04-15"]
    end

    test "CB-M2 next_date is the first date after, with month-end anchors" do
      w = wt("w", 1, "month")
      assert Combine.next_date(w, ~D[2026-01-31], ~D[2026-02-28]) == ~D[2026-03-31]
      assert Combine.next_date(w, ~D[2026-01-31], ~D[2026-01-31]) == ~D[2026-02-28]
    end
  end
end
