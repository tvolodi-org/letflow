defmodule Letflow.Admission.History do
  @moduledoc """
  The hourly counters of the admission control (T-3478): per company and caller
  kind, the peak number of admissions in flight in the hour and the number of
  refusals. A pure map in the state of `Letflow.Admission`; no admission
  decision reads it, and a restart empties it.

  `company` is the tenant schema name, `nil` for a unit of the global budget
  alone (a sweep, a request before sign-in) or `:all`; `kind` is `t:kind/0` or
  `:all`. The `:all` rows are totals counted at one instant: peaks of different
  rows may fall at different instants and must not be added up. A peak is taken
  when a unit is granted and counts the units still held from earlier hours, so
  an hour with no new admission and no refusal has no row.

  Memory bound: the current hour and the 24 before it, times the companies that
  signed in during an hour (as `state.tenants` grows), times the kinds.
  """

  @hours 25
  @kinds [:person, :api_token, :runner, :sweep, :unauthenticated, :other]

  @type kind :: :person | :api_token | :runner | :sweep | :unauthenticated | :other
  @type holder :: {company :: String.t() | nil, kind()}
  @type row :: %{
          hour: integer(),
          company: String.t() | nil | :all,
          kind: kind() | :all,
          peak: non_neg_integer(),
          refused: non_neg_integer()
        }
  @type t :: %{
          optional({integer(), String.t() | nil | :all, atom()}) =>
            {non_neg_integer(), non_neg_integer()}
        }

  @doc "`kind` when it is a known caller kind, `:other` for anything else."
  @spec kind(term()) :: kind()
  def kind(kind) when kind in @kinds, do: kind
  def kind(_other), do: :other

  @doc """
  Counts one admission granted to `holder` in `hour` (hours since the Unix
  epoch); `held` lists the holders of every unit in flight, this one included.
  """
  @spec granted(t(), integer(), holder(), [holder()]) :: t()
  def granted(history, hour, holder, held) do
    update(history, hour, holder, fn {company, kind}, {peak, refused} ->
      in_flight = Enum.count(held, fn {c, k} -> company in [:all, c] and kind in [:all, k] end)
      {max(peak, in_flight), refused}
    end)
  end

  @doc "Counts one refusal of `holder` in `hour`."
  @spec refused(t(), integer(), holder()) :: t()
  def refused(history, hour, holder) do
    update(history, hour, holder, fn _row, {peak, refused} -> {peak, refused + 1} end)
  end

  @doc "The rows of the window that ends at `hour`, oldest hour first."
  @spec rows(t(), integer()) :: [row()]
  def rows(history, hour) do
    rows =
      for {{at, company, kind}, {peak, refused}} <- history, at > hour - @hours do
        %{hour: at, company: company, kind: kind, peak: peak, refused: refused}
      end

    Enum.sort_by(rows, & &1.hour)
  end

  # One event counts on the row of its company and kind and on the three totals.
  # The first event of an hour drops the hours that left the window.
  defp update(history, hour, {company, kind}, fun) do
    history =
      if Map.has_key?(history, {hour, :all, :all}),
        do: history,
        else: Map.filter(history, fn {{at, _, _}, _} -> at > hour - @hours end)

    Enum.reduce([{company, kind}, {company, :all}, {:all, kind}, {:all, :all}], history, fn
      {c, k} = row, history ->
        Map.update(history, {hour, c, k}, fun.(row, {0, 0}), &fun.(row, &1))
    end)
  end
end
