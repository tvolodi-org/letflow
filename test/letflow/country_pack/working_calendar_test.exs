defmodule Letflow.CountryPack.WorkingCalendarTest do
  use ExUnit.Case, async: true

  alias Letflow.CountryPack.WorkingCalendar, as: WC

  test "Kazakhstan 2026 is seeded, ordered, with known kinds and no duplicates" do
    rows = WC.rows("KZ", 2026)
    assert WC.covers?("KZ", 2026)
    assert "KZ" in WC.countries()
    assert length(rows) > 15
    assert rows == Enum.sort_by(rows, & &1.date, Date)
    assert Enum.all?(rows, &(&1.kind in WC.kinds() and &1.date.year == 2026 and &1.name != ""))
    assert length(Enum.uniq_by(rows, &{&1.date, &1.kind})) == length(rows)
    refute WC.covers?("KZ", 2019)
    assert WC.rows("XX", 2026) == []
  end

  test "the rows of a year come in the order of the calendar, not in the order of the fields of a date" do
    dates = Enum.map(WC.rows("KZ", 2026), & &1.date)

    # the months of the year are mixed, and the order of the fields of a date is another order
    # (the day of the month comes before the month)
    assert dates == Enum.sort(dates, Date)
    assert dates != Enum.sort(dates)
    assert List.first(dates) == ~D[2026-01-01]
    assert List.last(dates) == ~D[2026-12-17]
  end

  test "the order of the rows is the order of the calendar, with the months and the years mixed" do
    rows = [
      %{country: "KZ", date: ~D[2026-03-21], kind: :public_holiday, name: "Nauryz"},
      %{country: "KZ", date: ~D[2025-12-31], kind: :public_holiday, name: "New Year"},
      %{country: "KZ", date: ~D[2026-01-07], kind: :public_holiday, name: "Orthodox Christmas"},
      %{
        country: "KZ",
        date: ~D[2026-03-08],
        kind: :public_holiday,
        name: "International Women's Day"
      }
    ]

    assert Enum.map(WC.sort_rows(rows), & &1.date) == [
             ~D[2025-12-31],
             ~D[2026-01-07],
             ~D[2026-03-08],
             ~D[2026-03-21]
           ]

    # the term order of the dates is another order: the day of the month comes before the month
    assert Enum.map(rows, & &1.date) != Enum.map(WC.sort_rows(rows), & &1.date)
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

  describe "leave_days/4 (H5-1)" do
    test "a holiday inside the span is excluded and listed" do
      assert {:ok, %{days: 2, excluded: ex, setting: "excluded"}} =
               WC.leave_days("KZ", ~D[2026-01-01], ~D[2026-01-04])

      assert Enum.map(ex, & &1.date) == [~D[2026-01-01], ~D[2026-01-02]]
    end

    test "weekend holidays are excluded, a moved day off is counted" do
      assert {:ok, %{days: 2}} = WC.leave_days("KZ", ~D[2026-03-20], ~D[2026-03-24])

      assert {:ok, %{days: 4, excluded: [%{date: ~D[2026-03-08]}]}} =
               WC.leave_days("KZ", ~D[2026-03-06], ~D[2026-03-10])
    end

    test "counted keeps every day; nil reads excluded" do
      assert {:ok, %{days: 4, excluded: [], setting: "counted"}} =
               WC.leave_days("KZ", ~D[2026-01-01], ~D[2026-01-04], "counted")

      assert {:ok, %{days: 2}} = WC.leave_days("KZ", ~D[2026-01-01], ~D[2026-01-04], nil)
    end

    test "a span into an uncovered year answers calendar_missing unless counted" do
      assert {:error, :calendar_missing} = WC.leave_days("KZ", ~D[2026-12-30], ~D[2027-01-02])
      assert {:error, :calendar_missing} = WC.leave_days("XX", ~D[2026-01-01], ~D[2026-01-04])
      assert {:ok, %{days: 4}} = WC.leave_days("KZ", ~D[2026-12-30], ~D[2027-01-02], "counted")
    end

    test "a reversed span is refused" do
      assert {:error, :bad_span} = WC.leave_days("KZ", ~D[2026-01-05], ~D[2026-01-04])
    end

    test "the excluded days come in the order of the calendar" do
      assert {:ok, %{excluded: excluded}} =
               WC.leave_days("KZ", ~D[2026-01-01], ~D[2026-12-31])

      dates = Enum.map(excluded, & &1.date)

      assert dates == Enum.sort(dates, Date)
      assert List.first(dates) == ~D[2026-01-01]
      assert List.last(dates) == ~D[2026-12-17]
    end
  end
end
