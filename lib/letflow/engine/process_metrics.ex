defmodule Letflow.Engine.ProcessMetrics do
  @moduledoc """
  Cycle time of completed process instances per process (P-01, owner D-242).

  Cycle time = `completed_at - started_at` of a COMPLETED `instance_projections`
  row; cancelled and errored instances are not cycle times. Per process (definition
  name) and per bucket (day or week, UTC) it returns the instance count, the median
  and the 90th percentile in seconds. Window: the last `days` days (default 30,
  at most 366), judged on `completed_at`.

  Follows the common process-mining practice of reporting a median and a high
  percentile (not the mean) of the lead time per process. Customisation points:
  the window length, the bucket size and, per installation, which processes exist
  (process definitions); nothing is hard-coded per customer.

  One aggregate query inside the caller's tenant schema (`opts[:prefix]`, validated
  by `TenantProvisioning.tenant_id_for_schema_name/1` before the query; INV-1), bound
  parameters only (INV-7). The result carries process NAMES, never ids.
  """

  import Ecto.Query

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @default_days 30
  @max_days 366

  @spec default_days() :: pos_integer()
  def default_days, do: @default_days

  @spec max_days() :: pos_integer()
  def max_days, do: @max_days

  @doc """
  `opts`: `:prefix` (required), `:days` (1..#{@max_days}), `:bucket` (`:day | :week`),
  `:now` (test clock). Returns `{:ok, [row]}`, rows sorted by process name then bucket
  start; each row is `%{process, bucket_start, count, median_seconds, p90_seconds}`.
  """
  @spec cycle_times(keyword()) ::
          {:ok, [map()]} | {:error, :invalid_schema_name | :invalid_days | :invalid_bucket}
  def cycle_times(opts) when is_list(opts) do
    prefix = Keyword.get(opts, :prefix)
    days = Keyword.get(opts, :days, @default_days)
    bucket = Keyword.get(opts, :bucket, :day)
    now = Keyword.get(opts, :now, DateTime.utc_now())

    with {:ok, _} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         :ok <- check_days(days),
         {:ok, unit} <- unit(bucket) do
      since = DateTime.add(now, -days * 86_400, :second)
      {:ok, query(prefix, since, now, unit)}
    end
  end

  defp check_days(d) when is_integer(d) and d >= 1 and d <= @max_days, do: :ok
  defp check_days(_), do: {:error, :invalid_days}

  defp unit(:day), do: {:ok, dynamic([p], fragment("date_trunc('day', ?)", p.completed_at))}
  defp unit(:week), do: {:ok, dynamic([p], fragment("date_trunc('week', ?)", p.completed_at))}
  defp unit(_), do: {:error, :invalid_bucket}

  defp query(prefix, since, until, unit) do
    from(p in InstanceProjection,
      join: d in ProcessDefinition,
      on: d.id == p.definition_id,
      where: p.status == :completed and not is_nil(p.completed_at),
      where: p.completed_at >= ^since and p.completed_at <= ^until,
      group_by: ^[dynamic([p, d], d.name), unit],
      select: %{
        process: d.name,
        count: count(p.instance_id),
        median_seconds:
          fragment(
            "percentile_cont(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)))",
            p.completed_at,
            p.started_at
          ),
        p90_seconds:
          fragment(
            "percentile_cont(0.9) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (? - ?)))",
            p.completed_at,
            p.started_at
          )
      },
      select_merge: ^%{bucket_start: unit}
    )
    |> Repo.all(prefix: prefix)
    |> Enum.sort_by(&{&1.process, &1.bucket_start})
    |> Enum.map(fn r ->
      %{r | median_seconds: round1(r.median_seconds), p90_seconds: round1(r.p90_seconds)}
    end)
  end

  defp round1(nil), do: nil
  defp round1(v), do: v |> to_float() |> Float.round(1)

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(v) when is_number(v), do: v * 1.0
end
