defmodule Letflow.TimeCodes.Kinds do
  @moduledoc """
  The CLOSED list of kinds of time (HR slice 5, D-268) and the country defaults of their codes.

  The list is system-fixed: a tenant never adds a kind. The defaults are platform data read at compile
  time from `priv/country_pack/<CC>/time_codes.json` (the way `Letflow.CountryPack.WorkingCalendar` reads
  its files): per kind a `code` (`nil` = no code, `"hours"` = the cell shows the number of hours), a
  `legend`, and the flags `counts_as_worked` and `in_totals`. A file must hold exactly these kinds.
  """

  @kinds ~w(worked_day shortened_day night_work overtime holiday_work day_off public_holiday annual_leave
            additional_leave unpaid_leave study_leave maternity_childcare_leave sick_leave business_trip
            downtime absence)

  @dir Path.expand("../../../priv/country_pack", __DIR__)
  @files Path.wildcard(Path.join(@dir, "*/time_codes.json"))
  for f <- @files, do: @external_resource(f)

  @defaults @files
            |> Map.new(fn f ->
              doc = f |> File.read!() |> Jason.decode!()
              country = Map.fetch!(doc, "country")

              if Path.basename(Path.dirname(f)) != country,
                do: raise("time codes: #{f} does not match its directory")

              rows = Map.fetch!(doc, "kinds")

              if Enum.sort(Enum.map(rows, & &1["kind"])) != Enum.sort(@kinds),
                do: raise("time codes: #{f} must hold exactly the system kinds")

              {country,
               Map.new(rows, fn r ->
                 {r["kind"],
                  %{
                    code: r["code"],
                    legend: r["legend"],
                    counts_as_worked: r["counts_as_worked"] == true,
                    in_totals: r["in_totals"] == true
                  }}
               end)}
            end)

  @doc "The system kinds, in display order."
  @spec all() :: [String.t()]
  def all, do: @kinds

  @doc "True when the value is one of the system kinds."
  @spec valid?(term()) :: boolean()
  def valid?(kind), do: is_binary(kind) and kind in @kinds

  @doc "The default rows of a country (`kind => row`); an unknown country reads the KZ file."
  @spec defaults(String.t()) :: %{String.t() => map()}
  def defaults(country),
    do:
      Map.get(@defaults, country) || Map.fetch!(@defaults, Letflow.CountryPack.default_country())
end
