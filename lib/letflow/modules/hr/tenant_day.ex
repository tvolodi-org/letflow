defmodule Letflow.Modules.Hr.TenantDay do
  @moduledoc """
  The calendar day of a tenant, for the dates HR writes by itself (T-5571). The server day is UTC:
  between 00:00 and the offset of the tenant zone it is the day before, and on 1 January it is the
  year before -- the order then carries the date of the year before, and a year series numbers it
  in the sequence of that year (T-5689).

  A tenant that cannot be read falls back to the UTC day.
  """

  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.TenantProvisioning

  @doc "Today in the zone of the tenant that owns the schema `prefix`."
  @spec today(String.t()) :: Date.t()
  def today(prefix) when is_binary(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id),
         {:ok, date} <- TenantTimezone.today(TenantTimezone.of(tenant)) do
      date
    else
      _ -> Date.utc_today()
    end
  end
end
