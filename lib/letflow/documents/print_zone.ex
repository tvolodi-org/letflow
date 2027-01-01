defmodule Letflow.Documents.PrintZone do
  @moduledoc """
  T-5536: the database side of the times of a printed paper, shared by the modules whose forms print
  them: the time zone of a company and the UTC offset of a stored instant in it. Moved from
  `Letflow.Modules.Stock.CountPaperworkSource`, which delegates here; the behaviour is unchanged.

  One bound-parameter statement per instant (INV-7); a failing statement gives offset 0 (INV-8).
  """

  alias Letflow.Documents.PrintValues
  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Repo

  @doc "The time zone of the tenant, the default zone when it has none or an unknown one."
  @spec zone(term()) :: String.t()
  def zone(tenant_id) do
    with {:ok, tenant} <- Identity.get_tenant(tenant_id),
         name = TenantTimezone.of(tenant),
         true <- TenantTimezone.known_zone?(name) do
      name
    else
      _ -> TenantTimezone.default()
    end
  end

  @doc "The UTC offset in seconds of an instant in `zone`; 0 for a value that is not an instant."
  @spec offset(String.t(), term()) :: integer()
  def offset(zone, value) do
    with {:ok, at} <- PrintValues.to_utc(value),
         {:ok, %{rows: [[seconds]]}} when is_integer(seconds) <-
           Repo.query(
             "SELECT EXTRACT(EPOCH FROM ($1::timestamptz AT TIME ZONE $2) - ($1::timestamptz AT TIME ZONE 'UTC'))::int",
             [at, zone]
           ) do
      seconds
    else
      _ -> 0
    end
  rescue
    _ -> 0
  end
end
