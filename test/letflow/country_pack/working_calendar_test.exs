defmodule Letflow.CountryPack.WorkingCalendarTest do
  use ExUnit.Case, async: true

  alias Letflow.CountryPack.WorkingCalendar, as: WC

  test "Kazakhstan 2026 is seeded, ordered, with known kinds and no duplicates" do
    rows = WC.rows("KZ", 2026)
    assert WC.covers?("KZ", 2026)
    assert "KZ" in WC.countries()
    assert length(rows) > 15
    assert rows == Enum.sort_by(rows, & &1.date)
    assert Enum.all?(rows, &(&1.kind in WC.kinds() and &1.date.year == 2026 and &1.name != ""))
    assert length(Enum.uniq_by(rows, &{&1.date, &1.kind})) == length(rows)
    refute WC.covers?("KZ", 2019)
    assert WC.rows("XX", 2026) == []
  end

  test "a holiday on a weekday and a moved day off are not working days" do
    refute WC.working_day?("KZ", ~D[2026-01-01])
    refute WC.working_day?("KZ", ~D[2026-03-09])
    assert WC.working_day?("KZ", ~D[2026-03-10])
  end

  test "weekends are off and an unknown country keeps the plain 5-day week" do
    refute WC.working_day?("KZ", ~D[2026-02-14])
    assert WC.working_day?("XX", ~D[2026-01-01])
    refute WC.working_day?("XX", ~D[2026-01-03])
  end

  test "working days of a month follow the table" do
    # January 2026: 22 weekdays, minus 1, 2, 7 January
    assert WC.working_days_in_month("KZ", 2026, 1) == 19
    # February 2026: 20 weekdays, no holidays
    assert WC.working_days_in_month("KZ", 2026, 2) == 20
    assert WC.working_days_between("KZ", ~D[2026-02-10], ~D[2026-02-01]) == 0
  end

  test "next working day and adding working days skip holidays" do
    assert WC.next_working_day("KZ", ~D[2026-01-06]) == ~D[2026-01-08]
    assert WC.next_working_day("KZ", ~D[2026-03-06]) == ~D[2026-03-10]
    assert WC.add_working_days("KZ", ~D[2026-03-06], 0) == ~D[2026-03-06]
    assert WC.add_working_days("KZ", ~D[2026-03-06], 2) == ~D[2026-03-11]
  end
end
