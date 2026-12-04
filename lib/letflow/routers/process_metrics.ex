defmodule Letflow.Routers.ProcessMetrics do
  @moduledoc """
  P-01 (owner D-242): `GET /api/v1/process-metrics/cycle-time?days=30&bucket=day|week`.

  Read-only cycle time (median, p90, count) per process and day/week bucket for the
  CALLER'S tenant, from `Letflow.Engine.ProcessMetrics`. Guarded by `:AuditRead`
  (held by TENANT_ADMIN and the tenant auditor; no new permission atom). The tenant
  comes only from the DB-resolved `conn.assigns.scoped_opts` (INV-1); no route
  takes a tenant identifier and none is read from the query (INV-10).

  Answers 200 `{"days", "bucket", "items": [{process, bucket_start, count,
  median_seconds, p90_seconds}]}`; 400 `invalid days` / `invalid bucket`.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Engine.ProcessMetrics

  authz_get "/cycle-time", :AuditRead do
    conn = fetch_query_params(conn)
    q = conn.query_params

    with {:ok, days} <- parse_days(Map.get(q, "days")),
         {:ok, bucket} <- parse_bucket(Map.get(q, "bucket")),
         {:ok, rows} <-
           ProcessMetrics.cycle_times(
             prefix: Keyword.fetch!(conn.assigns.scoped_opts, :prefix),
             days: days,
             bucket: bucket
           ) do
      Response.ok(conn, %{
        "days" => days,
        "bucket" => Atom.to_string(bucket),
        "items" => Enum.map(rows, &item/1)
      })
    else
      {:error, :invalid_days} -> Response.bad_request(conn, "invalid days")
      {:error, :invalid_bucket} -> Response.bad_request(conn, "invalid bucket")
      {:error, _} -> Response.bad_request(conn, "invalid request")
    end
  end

  authz_unmatched(:ordinary)

  defp parse_days(nil), do: {:ok, ProcessMetrics.default_days()}

  defp parse_days(v) when is_binary(v) and byte_size(v) <= 6 do
    case Integer.parse(v) do
      {n, ""} when n >= 1 -> if n <= ProcessMetrics.max_days(), do: {:ok, n}, else: bad_days()
      _ -> bad_days()
    end
  end

  defp parse_days(_), do: bad_days()

  defp bad_days, do: {:error, :invalid_days}

  defp parse_bucket(nil), do: {:ok, :day}
  defp parse_bucket("day"), do: {:ok, :day}
  defp parse_bucket("week"), do: {:ok, :week}
  defp parse_bucket(_), do: {:error, :invalid_bucket}

  defp item(r) do
    %{
      "process" => r.process,
      "bucket_start" => DateTime.to_iso8601(as_utc(r.bucket_start)),
      "count" => r.count,
      "median_seconds" => r.median_seconds,
      "p90_seconds" => r.p90_seconds
    }
  end

  defp as_utc(%DateTime{} = d), do: d
  defp as_utc(%NaiveDateTime{} = n), do: DateTime.from_naive!(n, "Etc/UTC")
end
