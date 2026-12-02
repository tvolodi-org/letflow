defmodule Letflow.TenantPurge.Aside do
  @moduledoc """
  T-3444 (P7 of the one-tenant restore) -- the ASIDE copies of a tenant schema: the schemas a
  restore renames the old data to (`aside_<YYYYMMDD>_<schema>`) or a rollback leaves behind
  (`failed_<UTC>_<schema>`), the same names `Letflow.Release.CachedPlans` looks for. Variant A of
  the restore (drop and restore) leaves none.

  A copy holds the tenant's data and is in no registry, so it is found in the catalog by its name
  (a copy nobody recorded is found too). It goes in two ways:

  * the purge of its tenant drops every copy, in the purge transaction (`names_for_tenant/1`);
  * the hourly `Letflow.TenantProvisioner.Sweep` removes a copy after its drop-after date, the date
    in its name plus `Letflow.TenantProvisioner.Config.restore_aside_keep_days/0` (`sweep/1`).
    A name without a readable date and a copy of the platform tenant are left to the operator.

  Both drop through `Letflow.TenantPurge.drop_aside_schema!/1`, which accepts only a name that
  matches `@name` whole (INV-7).
  """

  require Logger

  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioner.Config
  alias Letflow.TenantPurge

  @name ~r/\A(?:aside|failed)_([0-9][0-9TtZz]{0,30})_(tenant_[0-9a-f]{32})\z/
  @max_name_bytes 63

  @doc "The tenant schema an aside copy's name belongs to, and the date in the name (or nil)."
  @spec parse(term()) :: {:ok, %{schema_name: String.t(), date: Date.t() | nil}} | :error
  def parse(name) when is_binary(name) and byte_size(name) <= @max_name_bytes do
    case Regex.run(@name, name) do
      [_all, stamp, schema_name] -> {:ok, %{schema_name: schema_name, date: date(stamp)}}
      nil -> :error
    end
  end

  def parse(_other), do: :error

  @doc "The last day a copy of `date` is kept: the sweep removes it after this day."
  @spec drop_after(Date.t()) :: Date.t()
  def drop_after(%Date{} = date), do: Date.add(date, Config.restore_aside_keep_days())

  @doc "The aside copies that exist now, of every tenant, as `{name, parsed}`."
  @spec list() :: [{String.t(), %{schema_name: String.t(), date: Date.t() | nil}}]
  def list do
    %{rows: rows} =
      Repo.query!(
        "SELECT nspname::text FROM pg_namespace WHERE nspname ~ '^(aside|failed)_' ORDER BY 1"
      )

    for [name] <- rows, {:ok, parsed} <- [parse(name)], do: {name, parsed}
  end

  @doc "The names of every aside copy of the tenant schema `schema_name`."
  @spec names_for_tenant(String.t()) :: [String.t()]
  def names_for_tenant(schema_name) when is_binary(schema_name),
    do: for({name, %{schema_name: ^schema_name}} <- list(), do: name)

  @doc """
  Removes the copies whose drop-after date is past on `opts[:now]` (default: the real clock),
  each in its own transaction, so one locked copy does not keep the others.
  """
  @spec sweep(keyword()) :: %{dropped: non_neg_integer(), failed: non_neg_integer()}
  def sweep(opts \\ []) do
    today = DateTime.to_date(Keyword.get(opts, :now) || DateTime.utc_now())

    expired =
      for {name, %{schema_name: schema_name, date: %Date{} = date}} <- list(),
          Date.compare(today, drop_after(date)) == :gt,
          not PlatformTenant.platform_prefix?(schema_name),
          do: name

    Enum.reduce(expired, %{dropped: 0, failed: 0}, fn name, acc ->
      Map.update!(acc, remove(name), &(&1 + 1))
    end)
  end

  defp remove(name) do
    {:ok, _} =
      Repo.transaction(fn ->
        Repo.query!("SET LOCAL lock_timeout = '5s'")
        TenantPurge.drop_aside_schema!(name)
      end)

    Logger.info("aside copy removed after its drop-after date (schema=#{name})")
    :dropped
  rescue
    exception ->
      Logger.error(
        "aside copy removal failed (schema=#{name}, reason=#{inspect(exception.__struct__)})"
      )

      :failed
  end

  defp date(<<year::binary-size(4), month::binary-size(2), day::binary-size(2), _::binary>>) do
    case Date.from_iso8601("#{year}-#{month}-#{day}") do
      {:ok, date} -> date
      {:error, _reason} -> nil
    end
  end

  defp date(_short), do: nil
end
