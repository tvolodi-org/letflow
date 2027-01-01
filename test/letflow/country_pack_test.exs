defmodule Letflow.CountryPackTest do
  use Letflow.DataCase, async: false

  alias Letflow.CountryPack
  alias Letflow.CountryPack.Format
  alias Letflow.CountryPack.WorkingCalendar
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.TenantTimezone

  test "D-1: an absent or nil country reads KZ" do
    assert CountryPack.country_of(nil) == "KZ"
    assert CountryPack.country_of(%{}) == "KZ"
    assert CountryPack.country_of(%{"country" => nil}) == "KZ"
    assert CountryPack.country_of(%{"country" => "KZ"}) == "KZ"
    assert "KZ" in CountryPack.countries()
  end

  test "D-2: the KZ pack matches what the platform reads today" do
    assert {:ok, pack} = CountryPack.get("KZ")
    assert {:ok, _} = Format.validate(pack)
    assert TenantTimezone.known_zone?(CountryPack.default_timezone("KZ"))
    assert CountryPack.default_timezone("KZ") == TenantTimezone.default()
    assert CountryPack.default_currency("KZ") == Letflow.Currencies.Catalog.default_code()
    assert CountryPack.print_forms("KZ") == Letflow.Documents.FormPrint.forms()
    assert CountryPack.leave_minimum("KZ", "annual") == %{days: 24, unit: "calendar_days"}
    assert CountryPack.leave_minimum("KZ", "sick") == nil
    assert CountryPack.print_forms("XX") == []
    assert CountryPack.get("XX") == :error
  end

  test "D-3: a bad pack is refused" do
    {:ok, good} = CountryPack.get("KZ")
    assert {:ok, _} = Format.validate(good)
    assert {:error, _} = Format.validate(%{good | "country" => "kz"})
    assert {:error, _} = Format.validate(put_in(good, ["defaults", "currency"], "ZZZ"))

    assert {:error, _} =
             Format.validate(%{
               good
               | "leave_minimums" => [
                   %{"type" => "annual", "days" => 0, "unit" => "calendar_days"}
                 ]
             })

    assert {:error, _} =
             Format.validate(%{
               good
               | "leave_minimums" => [
                   %{"type" => "annual", "days" => 400, "unit" => "calendar_days"}
                 ]
             })

    row = hd(good["leave_minimums"])
    assert {:error, _} = Format.validate(%{good | "leave_minimums" => [row, row]})

    assert {:error, _} =
             Format.validate(%{good | "leave_minimums" => [%{row | "unit" => "weeks"}]})

    assert {:error, _} = Format.validate(%{good | "print_forms" => ["z1", "z1"]})
    assert {:error, _} = Format.validate(%{})
  end

  test "D-4: the working calendar is the first table of the pack" do
    s = CountryPack.summary("KZ")
    assert 2026 in s["working_calendar"]["years"]
    assert 2027 in s["working_calendar"]["years"]

    assert s["working_calendar"]["rows"] ==
             Enum.sum(
               Enum.map(s["working_calendar"]["years"], &length(WorkingCalendar.rows("KZ", &1)))
             )

    assert CountryPack.summary("XX") == nil
  end

  test "Z-1: the time zone of a tenant without settings is Asia/Almaty" do
    assert TenantTimezone.of(%Tenant{settings: nil}) == "Asia/Almaty"
    assert TenantTimezone.of(%Tenant{settings: %{"country" => "KZ"}}) == "Asia/Almaty"

    assert TenantTimezone.of(%Tenant{settings: %{"timezone" => "Europe/Berlin"}}) ==
             "Europe/Berlin"
  end
end
