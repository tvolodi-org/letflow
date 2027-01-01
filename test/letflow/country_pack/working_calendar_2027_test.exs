defmodule Letflow.CountryPack.WorkingCalendar2027Test do
  @moduledoc """
  T-5635: `priv/country_pack/KZ/working_calendar_2027.json` against the norms of the Ministry of
  Labour's production calendar for 2027 (gov.kz document 1119065, read 2027-01-01): five-day week,
  247 working days, 1976 hours.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.CountryPack.WorkingCalendar, as: WC

  @month_norms [18, 20, 18, 22, 18, 22, 21, 22, 22, 20, 22, 22]
  @file_2027 Path.expand("../../../priv/country_pack/KZ/working_calendar_2027.json", __DIR__)

  test "the month norms and the year total are the official ones" do
    assert Enum.map(1..12, &WC.working_days_in_month("KZ", 2027, &1)) == @month_norms

    total = WC.working_days_between("KZ", ~D[2027-01-01], ~D[2027-12-31])
    assert total == 247
    assert total * 8 == 1976
  end

  test "the moved days off" do
    moved = for r <- WC.rows("KZ", 2027), r.kind == :day_off_moved, do: r.date

    assert moved == [~D[2027-01-04], ~D[2027-03-24], ~D[2027-05-03], ~D[2027-05-10]]
  end

  test "Constitution Day is 15 March; 30 August and 17 December are working days" do
    refute WC.working_day?("KZ", ~D[2027-03-15])
    assert WC.working_day?("KZ", ~D[2027-08-30])
    assert WC.working_day?("KZ", ~D[2027-12-17])
  end

  # No signed order was found for the moves of 3 July and 11 December (see `unconfirmed`).
  test "the unconfirmed July and December moves are not applied" do
    assert WC.working_day?("KZ", ~D[2027-07-05])
    refute WC.working_day?("KZ", ~D[2027-07-03])
    refute WC.working_day?("KZ", ~D[2027-12-11])
  end

  test "Kurban ait falls on Sunday 16 May and moves nothing" do
    assert Enum.any?(WC.rows("KZ", 2027), &(&1.date == ~D[2027-05-16]))
    assert WC.working_day?("KZ", ~D[2027-05-17])
  end

  test "every source is recorded with title, number, date, address and date read" do
    doc = @file_2027 |> File.read!() |> Jason.decode!()

    assert length(doc["sources"]) >= 4
    assert doc["unconfirmed"] != []

    for s <- doc["sources"] do
      for key <- ~w(title number date url read gives) do
        assert is_binary(s[key]) and s[key] != "", "source without #{key}"
      end
    end
  end
end
