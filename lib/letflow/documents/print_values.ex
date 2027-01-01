defmodule Letflow.Documents.PrintValues do
  @moduledoc """
  T-5536: how a stored instant and a stored decimal print on a paper, shared by the modules whose
  forms print them (the stock acts and count papers, the two production papers of `mes_core`). Moved
  from `Letflow.Modules.Stock.CountPaperwork`, which delegates here; the behaviour is unchanged.

  Pure: the UTC offset of a zone needs the database (`Letflow.Documents.PrintZone`), so the caller
  passes `names.offsets` (seconds per instant, under a key of the caller's choice).
  """

  @type lang :: :ru | :kk | :en

  # Kazakh is a machine draft.
  @unknown_unit %{ru: "неизвестная единица", kk: "белгісіз өлшем бірлігі", en: "unknown unit"}
  @record_id ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  @doc "The words printed for a unit whose record cannot be read (`nil` or an unknown language is `:en`)."
  @spec unknown_unit(term()) :: String.t()
  def unknown_unit(lang), do: Map.get(@unknown_unit, unit_lang(lang), @unknown_unit.en)

  @doc "True when `ref` has the shape of a record id: such a value is never shown."
  @spec record_id?(term()) :: boolean()
  def record_id?(ref), do: is_binary(ref) and Regex.match?(@record_id, ref)

  @doc "The text of a value: a binary as it is, `nil` as an empty text, anything else as its string."
  @spec text(term()) :: String.t()
  def text(nil), do: ""
  def text(v) when is_binary(v), do: v
  def text(v), do: to_string(v)

  @doc """
  The time of a printed paper, localized like the UI plus the zone offset the stored instant was
  shifted by: `04-11-2026 10:00 (UTC+05:00)` (ru/kk), `2026-11-04 10:00 (UTC+05:00)` (en). A text
  that is not a time prints as stored.
  """
  @spec print_time(term(), map(), term(), lang()) :: String.t()
  def print_time(nil, _names, _key, _lang), do: ""

  def print_time(value, names, key, lang) do
    case to_utc(value) do
      {:ok, dt} ->
        offset = offset_of(names, key)
        shifted = DateTime.add(dt, offset, :second)
        "#{format_local(shifted, lang)} (UTC#{offset_text(offset)})"

      :error ->
        text(value)
    end
  end

  @doc """
  The calendar date of a stored instant in the zone: `04-11-2026` (ru/kk), `2026-11-04` (en). A text
  that is not a time prints as stored.
  """
  @spec print_date(term(), map(), term(), lang()) :: String.t()
  def print_date(nil, _names, _key, _lang), do: ""

  def print_date(value, names, key, lang) do
    case to_utc(value) do
      {:ok, dt} ->
        pattern = if lang == :en, do: "%Y-%m-%d", else: "%d-%m-%Y"
        dt |> DateTime.add(offset_of(names, key), :second) |> Calendar.strftime(pattern)

      :error ->
        text(value)
    end
  end

  @doc "The localized wall clock of an already shifted instant: ru/kk `DD-MM-YYYY HH:MM`, en `YYYY-MM-DD HH:MM`."
  @spec format_local(DateTime.t(), lang()) :: String.t()
  def format_local(%DateTime{} = shifted, lang) do
    pattern = if lang == :en, do: "%Y-%m-%d %H:%M", else: "%d-%m-%Y %H:%M"
    Calendar.strftime(shifted, pattern)
  end

  @doc "A stored instant (a `DateTime` or an ISO 8601 text) as a UTC `DateTime`."
  @spec to_utc(term()) :: {:ok, DateTime.t()} | :error
  def to_utc(%DateTime{} = dt), do: {:ok, dt}

  def to_utc(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> {:ok, dt}
      _ -> :error
    end
  end

  def to_utc(_), do: :error

  @doc """
  A stored plain decimal text regrouped for print. ru/kk `49 360,5` (no-break space, comma), en
  `49,360.5`. Trailing zeros of the fraction are dropped, a value is never rounded; anything else is
  returned as stored.
  """
  @spec number(term(), lang()) :: String.t()
  def number(value, lang) do
    str = text(value)

    case Regex.run(~r/\A(-?)(\d+)(?:\.(\d+))?\z/, str) do
      [_, sign, int, frac] -> group_number(sign, int, String.trim_trailing(frac, "0"), lang)
      [_, sign, int] -> group_number(sign, int, "", lang)
      _ -> str
    end
  end

  defp group_number(sign, int, frac, lang) do
    {group, point} = if lang == :en, do: {",", "."}, else: {"\u00A0", ","}

    grouped =
      int
      |> String.graphemes()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.map(&(&1 |> Enum.reverse() |> Enum.join()))
      |> Enum.reverse()
      |> Enum.join(group)

    sign <> grouped <> if(frac == "", do: "", else: point <> frac)
  end

  defp unit_lang(lang) when lang in [:ru, :kk, :en], do: lang
  defp unit_lang("ru"), do: :ru
  defp unit_lang("kk"), do: :kk
  defp unit_lang(_), do: :en

  defp offset_of(names, key), do: names |> Map.get(:offsets, %{}) |> Map.get(key, 0)

  defp offset_text(offset) do
    sign = if offset < 0, do: "-", else: "+"
    abs_off = abs(offset)
    "#{sign}#{abs_off |> div(3600) |> pad()}:#{abs_off |> rem(3600) |> div(60) |> pad()}"
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
