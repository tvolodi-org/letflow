defmodule Letflow.Modules.Maintenance.Combine do
  @moduledoc """
  M-6 (REQ-914, BP-MAINTENANCE-24/25, owner D-269): the pure part of the preventive plan. No Repo, no
  Application, no clock: the same input gives the same list.

  A work is `%{"key", "name", "period_value", "period_unit" => "day" | "month", "position"}`.

  `effective_works/2` takes the class work types in class order, drops the ones a card excludes and
  replaces the period where the card has its own.

  `due/3` lists the due dates inside `from..until`. Each due date of a work is the anchor shifted by
  `n * period` for `n >= 1`, computed from the anchor each time (no month-end drift: 31 Jan + 1 month
  is the last day of February, 31 Jan + 2 months is 31 Mar). Every work shares the anchor, so a
  monthly and a quarterly work meet every third month. Then the company mode decides:

  - `"absorb"`: one entry per date. The longest work due that day leads (`work_key`), the shorter
    ones are in `includes` (position order). Equal periods: the earlier position leads.
  - `"add_up"`: one entry per work per date, `includes` empty.

  "Longer" compares periods in days with a month counted as 30.4375 days (in integers).
  """

  @type work :: %{required(String.t()) => term()}
  @type entry :: %{String.t() => term()}

  @doc "The works of a card: class work types minus exclusions, with the card's own periods."
  @spec effective_works([map()], map()) :: [work()]
  def effective_works(work_types, exceptions) when is_list(work_types) and is_map(exceptions) do
    work_types
    |> Enum.with_index()
    |> Enum.flat_map(fn {wt, index} ->
      key = wt["key"]

      case Map.get(exceptions, key) do
        %{"excluded" => true} ->
          []

        %{"period_value" => v, "period_unit" => u} ->
          [Map.merge(wt, %{"period_value" => v, "period_unit" => u, "position" => index})]

        _ ->
          [Map.put(wt, "position", index)]
      end
    end)
  end

  @doc "Due entries of `works` between `from` and `until` (both included), sorted by date then position."
  @spec due([work()], String.t(), %{anchor: Date.t(), from: Date.t(), until: Date.t()}) ::
          [entry()]
  def due(works, mode, %{anchor: anchor, from: from, until: until})
      when mode in ["absorb", "add_up"] do
    works
    |> Enum.flat_map(fn work ->
      work
      |> dates(anchor, until)
      |> Enum.filter(&(Date.compare(&1, from) != :lt))
      |> Enum.map(&{&1, work})
    end)
    |> Enum.group_by(fn {date, _} -> date end, fn {_, work} -> work end)
    |> Enum.sort_by(fn {date, _} -> Date.to_gregorian_days(date) end)
    |> Enum.flat_map(fn {date, group} ->
      entries(date, Enum.sort_by(group, & &1["position"]), mode)
    end)
  end

  defp entries(date, group, "add_up") do
    Enum.map(
      group,
      &%{"date" => Date.to_iso8601(date), "work_key" => &1["key"], "includes" => []}
    )
  end

  defp entries(date, group, "absorb") do
    # sort_by is stable and `group` is in position order: the earlier position leads on equal periods.
    [lead | _] = Enum.sort_by(group, &(-span(&1)))

    [
      %{
        "date" => Date.to_iso8601(date),
        "work_key" => lead["key"],
        "includes" => for(w <- group, w["key"] != lead["key"], do: w["key"])
      }
    ]
  end

  # Period in 1/10000 days: a month is 304_375.
  defp span(%{"period_value" => v, "period_unit" => "day"}), do: v * 10_000
  defp span(%{"period_value" => v, "period_unit" => "month"}), do: v * 304_375

  defp dates(%{"period_value" => v, "period_unit" => unit}, anchor, until)
       when is_integer(v) and v > 0 do
    1
    |> Stream.iterate(&(&1 + 1))
    |> Stream.map(&shift(anchor, &1 * v, unit))
    |> Enum.take_while(&(Date.compare(&1, until) != :gt))
  end

  defp dates(_work, _anchor, _until), do: []

  defp shift(anchor, n, "day"), do: Date.shift(anchor, day: n)
  defp shift(anchor, n, "month"), do: Date.shift(anchor, month: n)
end
