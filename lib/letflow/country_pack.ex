defmodule Letflow.CountryPack.Format do
  @moduledoc false
  # The shape check of a pack file; a separate module so the pack module can run it at compile time.
  alias Letflow.Currencies.Catalog

  def validate(
        %{"country" => c, "defaults" => d, "leave_minimums" => l, "print_forms" => f} = pack
      )
      when is_map(d) and is_list(l) and is_list(f) do
    types = for %{"type" => t} <- l, do: t

    cond do
      not (is_binary(c) and Regex.match?(~r/\A[A-Z]{2}\z/, c)) ->
        {:error, "bad country code"}

      not (is_binary(d["timezone"]) and
               Regex.match?(~r/\A[A-Za-z0-9_+\-\/]{1,64}\z/, d["timezone"])) ->
        {:error, "bad timezone"}

      not (is_binary(d["currency"]) and Catalog.known?(d["currency"])) ->
        {:error, "unknown currency"}

      not Enum.all?(l, &valid_leave_row?/1) ->
        {:error, "bad leave minimum row"}

      length(types) != length(Enum.uniq(types)) ->
        {:error, "duplicate leave type"}

      not (Enum.all?(f, &is_binary/1) and length(f) == length(Enum.uniq(f))) ->
        {:error, "bad print forms"}

      true ->
        {:ok, pack}
    end
  end

  def validate(_), do: {:error, "missing keys"}

  defp valid_leave_row?(%{"type" => "annual", "days" => d, "unit" => u})
       when is_integer(d) and d in 1..366 and u in ["calendar_days", "working_days"],
       do: true

  defp valid_leave_row?(_), do: false
end

defmodule Letflow.CountryPack do
  @moduledoc """
  The country data pack (BP-PLATFORM-36, T-4218, owner OK D-253): the defaults and legal tables of a
  country as PLATFORM DATA, the same for every tenant, read at compile time from
  `priv/country_pack/<CC>/pack.json` (the way `Letflow.CountryPack.WorkingCalendar` and
  `Letflow.Currencies.Catalog` read their files). A new country is a new file, not new code.

  The tenant holds only what it chose: `settings["country"]` and `settings["leave.days_per_year"]`.
  The one reading rule: an absent or nil country reads `"KZ"`, so a tenant that does nothing new reads
  what it read before. The country of a tenant created after REQ-943 part 5 is stored in its
  settings (both create changesets of `Letflow.Identity.Tenant`); the fallback to KZ stays for a row
  that predates it. The working calendar of BP-PLATFORM-34 is the first table of the pack; it is not
  copied into the tenant.

  Legal rules are rows and checks of core code, never scripts a tenant writes. No named shipped rule is
  needed yet: the first candidate (a leave that spans a public holiday) changes an algorithm, a table
  cannot express it, and it is left out until a tenant needs it.
  """

  alias Letflow.Currencies.Catalog
  alias Letflow.CountryPack.WorkingCalendar

  @default_country "KZ"
  @dir Path.expand("../../priv/country_pack", __DIR__)
  @files Path.wildcard(Path.join(@dir, "*/pack.json"))
  for f <- @files, do: @external_resource(f)

  @type pack :: map()

  @doc "Validates the shape of a decoded pack file."
  @spec validate(term()) :: {:ok, pack()} | {:error, String.t()}
  defdelegate validate(pack), to: Letflow.CountryPack.Format

  @packs @files
         |> Enum.map(fn f ->
           pack = f |> File.read!() |> Jason.decode!()

           case Letflow.CountryPack.Format.validate(pack) do
             {:ok, p} ->
               if Path.basename(Path.dirname(f)) != p["country"],
                 do: raise("country pack: #{f} does not match its directory")

               p

             {:error, why} ->
               raise "country pack #{f}: #{why}"
           end
         end)
         |> Map.new(&{&1["country"], &1})

  @doc "The country a company without the setting reads."
  @spec default_country() :: String.t()
  def default_country, do: @default_country

  @doc "Codes of the countries that have a pack, sorted."
  @spec countries() :: [String.t()]
  def countries, do: @packs |> Map.keys() |> Enum.sort()

  @doc "The pack of a country."
  @spec get(term()) :: {:ok, pack()} | :error
  def get(country) when is_binary(country), do: Map.fetch(@packs, country)
  def get(_), do: :error

  @doc "The country of a settings map: the stored code, else KZ."
  @spec country_of(map() | nil) :: String.t()
  def country_of(%{"country" => c}) when is_binary(c), do: c
  def country_of(_), do: @default_country

  @doc "Default time zone of a country (nil without a pack)."
  @spec default_timezone(String.t()) :: String.t() | nil
  def default_timezone(country), do: field(country, ["defaults", "timezone"])

  @doc "Default currency code of a country (nil without a pack)."
  @spec default_currency(String.t()) :: String.t() | nil
  def default_currency(country), do: field(country, ["defaults", "currency"])

  @doc "The legal minimum of a leave type as `%{days, unit}`, or nil."
  @spec leave_minimum(String.t(), String.t()) :: %{days: pos_integer(), unit: String.t()} | nil
  def leave_minimum(country, type) do
    with {:ok, pack} <- get(country),
         %{"days" => d, "unit" => u} <- Enum.find(pack["leave_minimums"], &(&1["type"] == type)) do
      %{days: d, unit: u}
    else
      _ -> nil
    end
  end

  @doc "Form ids of the country's default print forms (`[]` without a pack)."
  @spec print_forms(String.t()) :: [String.t()]
  def print_forms(country), do: field(country, ["print_forms"]) || []

  @doc "The tables of the pack with their sizes, for the GET answer."
  @spec summary(String.t()) :: map() | nil
  def summary(country) do
    case get(country) do
      {:ok, p} ->
        years =
          for y <- 2020..2040, WorkingCalendar.covers?(country, y), do: y

        %{
          "country" => country,
          "source" => p["source"],
          "defaults" => p["defaults"],
          "working_calendar" => %{
            "years" => years,
            "rows" => Enum.sum(for y <- years, do: length(WorkingCalendar.rows(country, y)))
          },
          "leave_minimums" =>
            Enum.map(p["leave_minimums"], &Map.take(&1, ["type", "days", "unit"])),
          "print_forms" => Enum.map(p["print_forms"], &%{"form" => &1})
        }

      :error ->
        nil
    end
  end

  @doc "Table row counts of a pack, for the load answer."
  @spec table_counts(pack(), String.t()) :: map()
  def table_counts(pack, country) do
    s = summary(country)

    %{
      "defaults" => map_size(pack["defaults"]),
      "working_calendar" => if(s, do: s["working_calendar"]["rows"], else: 0),
      "leave_minimums" => length(pack["leave_minimums"]),
      "print_forms" => length(pack["print_forms"])
    }
  end

  defp field(country, path) do
    case get(country) do
      {:ok, p} -> get_in(p, path)
      :error -> nil
    end
  end
end
