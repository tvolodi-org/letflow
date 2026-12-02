defmodule Letflow.Release.RestoreAudit do
  @moduledoc """
  T-3444 (P6 of the one-tenant restore) -- `Letflow.Release.record_tenant_restore/4`: the audit
  line of a restore of ONE tenant, written AFTER the restore committed into the PLATFORM tenant's
  audit chain (`audit_entries` is tenant-scoped, so the restored tenant's own rows came back from
  the dump). Action `platform.tenant.restored`, resource the tenant, actor the operator.

  The actor is a user id the operator names: it must be an active PLATFORM_ADMIN of the platform
  tenant (INV-10). There is no HTTP route; the authority is host access to the release.

  No record value can enter the line (INV-4): only a set stamp, a SHA-256, a time, row counts
  under table names, check verdicts (`pass`/`fail`) and the name of an aside copy that exists and
  belongs to this tenant. Every text is bounded in bytes before it is parsed. A refusal is an
  atom and writes nothing.
  """

  alias Letflow.Audit
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TenantPurge.Aside

  @max_entries 64
  @max_count 1_000_000_000_000_000

  @type summary :: %{
          schema_name: String.t(),
          aside_name: String.t() | nil,
          aside_drop_after: String.t() | nil
        }

  @doc """
  Writes the line. `details` is a map: `set_stamp`, `manifest_sha256`, `from` (ISO-8601, the time
  of the dump), `rows_before`, `rows_after` (table name => row count), `checks` (check name =>
  `"pass"` or `"fail"`) and, only when the restore kept an aside copy, `aside_name`.
  """
  @spec run(term(), term(), term()) :: {:ok, summary()} | {:error, atom()}
  def run(schema_name, operator_id, details) do
    with {:ok, registration} <- TenantProvisioning.operator_registration(schema_name),
         {:ok, platform_prefix} <- platform_prefix(),
         {:ok, actor_id} <- operator(operator_id, platform_prefix),
         {:ok, state} <- after_state(details, registration.schema_name),
         :ok <- write(registration.tenant_id, actor_id, state, platform_prefix) do
      {:ok,
       %{
         schema_name: registration.schema_name,
         aside_name: state["aside_name"],
         aside_drop_after: state["aside_drop_after"]
       }}
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] -> {:error, :audit_failed}
  end

  defp platform_prefix do
    case PlatformTenant.platform_prefix() do
      {:ok, prefix} -> {:ok, prefix}
      :error -> {:error, :platform_tenant_unset}
    end
  end

  defp operator(operator_id, prefix) do
    with {:ok, id} <- Ecto.UUID.cast(operator_id),
         true <- Identity.platform_admin_member?(id, prefix: prefix),
         %User{} = user <- Repo.get(User, id, prefix: prefix),
         true <- Identity.active_user?(user) do
      {:ok, id}
    else
      _other -> {:error, :operator_not_platform_admin}
    end
  end

  defp after_state(details, schema_name) when is_map(details) do
    with {:ok, stamp} <- check(details, :set_stamp, &stamp/1),
         {:ok, sha} <- check(details, :manifest_sha256, &sha256/1),
         {:ok, from} <- check(details, :from, &time/1),
         {:ok, before} <- check(details, :rows_before, &entries(&1, fn v -> count?(v) end)),
         {:ok, later} <- check(details, :rows_after, &entries(&1, fn v -> count?(v) end)),
         {:ok, checks} <-
           check(details, :checks, &entries(&1, fn v -> v in ["pass", "fail"] end)),
         :ok <- all_passed(checks),
         {:ok, {aside, drop_after}} <- check(details, :aside_name, &aside(&1, schema_name)) do
      {:ok,
       %{
         "set_stamp" => stamp,
         "manifest_sha256" => sha,
         "from" => from,
         "rows_before" => before,
         "rows_after" => later,
         "aside_name" => aside,
         "aside_drop_after" => drop_after,
         "checks" => checks
       }}
    end
  end

  defp after_state(_details, _schema_name), do: {:error, :invalid_details}

  # A restore with a failed check did not succeed: it writes no "restored" line (and no refusal line).
  defp all_passed(checks),
    do:
      if(Enum.all?(checks, fn {_name, v} -> v == "pass" end),
        do: :ok,
        else: {:error, :restore_failed}
      )

  defp check(details, key, parser) do
    case parser.(Map.get(details, key)) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, invalid(key)}
    end
  end

  # Literal atoms, never built from the key: the SAST gate (G-12) refuses a computed atom.
  defp invalid(:set_stamp), do: :invalid_set_stamp
  defp invalid(:manifest_sha256), do: :invalid_manifest_sha256
  defp invalid(:from), do: :invalid_from
  defp invalid(:rows_before), do: :invalid_rows_before
  defp invalid(:rows_after), do: :invalid_rows_after
  defp invalid(:checks), do: :invalid_checks
  defp invalid(:aside_name), do: :invalid_aside_name

  defp stamp(value) when is_binary(value) and byte_size(value) == 16 do
    if value =~ ~r/\A[0-9]{8}T[0-9]{6}Z\z/, do: {:ok, value}, else: :error
  end

  defp stamp(_other), do: :error

  defp sha256(value) when is_binary(value) and byte_size(value) == 64 do
    if value =~ ~r/\A[0-9a-f]{64}\z/, do: {:ok, value}, else: :error
  end

  defp sha256(_other), do: :error

  defp time(value) when is_binary(value) and byte_size(value) <= 40 do
    case DateTime.from_iso8601(value) do
      {:ok, at, _offset} -> {:ok, DateTime.to_iso8601(at)}
      {:error, _reason} -> :error
    end
  end

  defp time(_other), do: :error

  defp entries(map, value?)
       when is_map(map) and map_size(map) > 0 and map_size(map) <= @max_entries do
    if Enum.all?(map, fn {key, value} -> name?(key) and value?.(value) end),
      do: {:ok, map},
      else: :error
  end

  defp entries(_other, _value?), do: :error

  defp name?(key),
    do: is_binary(key) and byte_size(key) <= 63 and key =~ ~r/\A[a-z][a-z0-9_.]*\z/

  defp count?(value), do: is_integer(value) and value >= 0 and value <= @max_count

  # Variant A keeps no copy. A named copy must exist, be this tenant's and carry a date.
  defp aside(nil, _schema_name), do: {:ok, {nil, nil}}

  defp aside(name, schema_name) do
    with {:ok, %{schema_name: ^schema_name, date: %Date{} = date}} <- Aside.parse(name),
         true <- List.keymember?(Aside.list(), name, 0) do
      {:ok, {name, Date.to_iso8601(Aside.drop_after(date))}}
    else
      _other -> :error
    end
  end

  defp write(tenant_id, actor_id, state, platform_prefix) do
    attrs = %{
      actor_id: actor_id,
      action: "platform.tenant.restored",
      resource_type: "tenant",
      resource_id: tenant_id,
      trace_id: nil,
      before_state: nil,
      after_state: state
    }

    case Audit.insert_entry(Repo, attrs, platform_prefix) do
      {:ok, _entry} -> :ok
      {:error, _reason} -> {:error, :audit_failed}
    end
  end
end
