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

  M-9 (REQ-924): a work may carry its own `"anchor"` (`with_anchors/2`, a planner's series move); it
  replaces the shared anchor for that work only. Without one nothing changes.

  `pending/3` (M-7 B) is the same arithmetic with a per-work frontier and the last-period rule.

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

  @doc """
  M-9 (REQ-924): puts `"anchor"` (a `Date`) on each work whose key is in `anchors` (work key => ISO
  date, a planner's series move). A bad value is ignored, never raised.
  """
  @spec with_anchors([work()], term()) :: [work()]
  def with_anchors(works, anchors) when is_list(works) and is_map(anchors) do
    Enum.map(works, fn work ->
      with text when is_binary(text) <- Map.get(anchors, work["key"]),
           true <- byte_size(text) <= 10,
           {:ok, date} <- Date.from_iso8601(text) do
        Map.put(work, "anchor", date)
      else
        _ -> work
      end
    end)
  end

  def with_anchors(works, _anchors) when is_list(works), do: works

  @doc "M-9: the first date of the series of `work` (shared `anchor` unless it has its own) after `after_date`."
  @spec next_date(work(), Date.t(), Date.t()) :: Date.t() | nil
  def next_date(work, anchor, %Date{} = after_date) do
    until = Date.shift(after_date, year: 5)

    work
    |> dates(anchor, until)
    |> Enum.find(&(Date.compare(&1, after_date) == :gt))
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

  @doc """
  M-7 B (REQ-916, BP-MAINTENANCE-26, D-244 b): the entries the plan engine still has to make.
  `ctx`: `anchor`, `start` (the first date that may be made: the link or the last resume), `today`,
  `until`, and `frontier` (work key => the last date already made for that work).

  Per work only dates after its frontier, from `start` and up to `until` count. The last-period rule
  works per work: of the dates before `today` only the LAST is kept; the earlier ones are listed in
  the entry's `"skipped"` (work key => ISO dates). Dates from `today` on are all kept. Then the mode
  groups them as `due/3` does. Each entry also carries `"skipped"` (empty map when nothing skipped);
  the skipped dates of a work are named once, on the first entry that covers that work.
  """
  @spec pending([work()], String.t(), map()) :: [entry()]
  def pending(works, mode, %{anchor: anchor, start: start, today: today, until: until} = ctx)
      when mode in ["absorb", "add_up"] do
    frontier = Map.get(ctx, :frontier, %{})

    {kept, skipped} =
      Enum.reduce(works, {[], %{}}, fn work, {kept_acc, skipped_acc} ->
        key = work["key"]
        floor = Map.get(frontier, key)

        dates =
          work
          |> dates(anchor, until)
          |> Enum.filter(&(Date.compare(&1, start) != :lt))
          |> Enum.filter(&(floor == nil or Date.compare(&1, floor) == :gt))

        {past, future} = Enum.split_with(dates, &(Date.compare(&1, today) == :lt))
        {skip, keep_past} = Enum.split(past, max(length(past) - 1, 0))

        skipped_acc =
          if skip == [],
            do: skipped_acc,
            else: Map.put(skipped_acc, key, Enum.map(skip, &Date.to_iso8601/1))

        {kept_acc ++ Enum.map(keep_past ++ future, &{&1, work}), skipped_acc}
      end)

    entries =
      kept
      |> Enum.group_by(fn {date, _} -> date end, fn {_, work} -> work end)
      |> Enum.sort_by(fn {date, _} -> Date.to_gregorian_days(date) end)
      |> Enum.flat_map(fn {date, group} ->
        entries(date, Enum.sort_by(group, & &1["position"]), mode)
      end)

    # The skipped dates of a work are named once: on the first entry that covers the work.
    {entries, _left} =
      Enum.map_reduce(entries, skipped, fn entry, left ->
        keys = [entry["work_key"] | entry["includes"]]
        {Map.put(entry, "skipped", Map.take(left, keys)), Map.drop(left, keys)}
      end)

    entries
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

  defp dates(%{"period_value" => v, "period_unit" => unit} = work, anchor, until)
       when is_integer(v) and v > 0 do
    anchor = Map.get(work, "anchor", anchor)

    1
    |> Stream.iterate(&(&1 + 1))
    |> Stream.map(&shift(anchor, &1 * v, unit))
    |> Enum.take_while(&(Date.compare(&1, until) != :gt))
  end

  defp dates(_work, _anchor, _until), do: []

  defp shift(anchor, n, "day"), do: Date.shift(anchor, day: n)
  defp shift(anchor, n, "month"), do: Date.shift(anchor, month: n)
end
