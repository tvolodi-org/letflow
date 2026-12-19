defmodule Letflow.Modules.Hr.Series do
  @moduledoc """
  The numbering of the three HR order series (HR slice H2, build row W2; design
  `docs/bp/hr/h2-order-engine.md` 4.2, 6 and 7, BP-HR-24): the last used number of every series, the
  next number and the gap log of the HR series.

  The Chief HR Officer holds `:HrAccess`, not `:NumberSequencesManage`, so the counters of the HR
  series are read here and not through the administrator's route `GET /api/v1/number-sequences`.
  Only the three series of the module are read; no other series of the tenant is named.

  The tenant comes from the request's `scoped_opts[:prefix]` only (INV-1); nothing here takes a
  tenant identifier (INV-10).
  """

  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.NumberSequences

  # The gap log of the tenant grows with every cancelled numbered record; the screen reads the
  # newest lines of the HR series only.
  @gap_log_cap 50

  @doc """
  The three HR series with their last used number and the next one, and the gap log of the HR
  series (the newest lines first).

  A series whose number definition the tenant does not have (the module is not installed) is not
  named at all: the list is then empty and the screen says so.
  """
  @spec list(String.t()) :: %{series: [map()], gap_log: [map()]}
  def list(prefix) when is_binary(prefix) do
    definitions = NumberSequences.list_definitions(prefix)
    counters = NumberSequences.current_counters(definitions, prefix)

    series =
      Enum.flat_map(OrderKinds.series(), fn key ->
        case definition(definitions, key) do
          nil ->
            []

          definition ->
            counter = Map.get(counters, definition.id, 0)

            [
              %{
                series: key,
                key: definition.key,
                letters: definition.suffix || "",
                period: definition.period,
                counter: counter,
                next_number: counter + 1
              }
            ]
        end
      end)

    %{series: series, gap_log: gap_log(prefix)}
  end

  defp definition(definitions, key) do
    wanted = OrderKinds.definition_key(key)
    Enum.find(definitions, &(&1.key == wanted))
  end

  # The gap lines of the three HR registers, the newest first, at most @gap_log_cap of them.
  defp gap_log(prefix) do
    prefix
    |> NumberSequences.list_gap_log()
    |> Enum.filter(&(&1.entity_type in register_types()))
    |> Enum.reverse()
    |> Enum.take(@gap_log_cap)
    |> Enum.map(fn line ->
      %{
        number: line.number,
        formatted: line.formatted,
        series: series_of(line.entity_type),
        outcome: line.outcome,
        inserted_at: line.inserted_at
      }
    end)
  end

  defp register_types do
    Enum.flat_map(OrderKinds.series(), fn key ->
      case OrderKinds.register_type(key) do
        {:ok, type} -> [type]
        :error -> []
      end
    end)
  end

  defp series_of(entity_type) do
    Enum.find_value(OrderKinds.series(), "", fn key ->
      case OrderKinds.register_type(key) do
        {:ok, ^entity_type} -> key
        _ -> nil
      end
    end)
  end
end
