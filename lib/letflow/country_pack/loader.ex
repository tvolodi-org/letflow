defmodule Letflow.CountryPack.Loader do
  @moduledoc """
  Loads the country pack into one tenant (BP-PLATFORM-36, T-4218).

  One transaction with a row lock on the caller's own tenant. It fills only the settings keys that are
  absent (`country`, `timezone`, `leave.days_per_year`), sets the tenant currency only when the tenant
  has none and the pack currency differs from what it reads today, and writes one `country_pack.loaded`
  audit line when it wrote something. A second run writes nothing; a value the tenant set is kept.
  An invalid pack value refuses the whole load and nothing is written.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.CountryPack
  alias Letflow.Currencies
  alias Letflow.Identity.Tenant
  alias Letflow.Repo

  @keys ["country", "timezone", "leave.days_per_year"]

  @spec load(Ecto.UUID.t(), String.t(), term()) :: {:ok, map()} | {:error, term()}
  def load(tenant_id, prefix, actor_id) do
    Repo.transaction(fn ->
      with {:ok, tenant} <- lock(tenant_id),
           country = CountryPack.country_of(tenant.settings),
           {:ok, pack} <- fetch_pack(country),
           {:ok, answer} <- do_load(tenant, country, pack, prefix, actor_id) do
        answer
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc false
  @spec load_pack(Ecto.UUID.t(), String.t(), map() | :error, term()) ::
          {:ok, map()} | {:error, term()}
  def load_pack(tenant_id, prefix, pack, actor_id) do
    Repo.transaction(fn ->
      with {:ok, tenant} <- lock(tenant_id),
           {:ok, pack} <- fetch_pack_or(pack),
           {:ok, answer} <- do_load(tenant, pack["country"], pack, prefix, actor_id) do
        answer
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp fetch_pack(country) do
    case CountryPack.get(country) do
      {:ok, p} -> {:ok, p}
      :error -> {:error, :no_pack}
    end
  end

  defp fetch_pack_or(:error), do: {:error, :no_pack}
  defp fetch_pack_or(%{} = p), do: {:ok, p}

  defp lock(tenant_id) do
    case Repo.one(from(t in Tenant, where: t.id == ^tenant_id, lock: "FOR UPDATE")) do
      nil -> {:error, :not_found}
      t -> {:ok, t}
    end
  end

  defp do_load(tenant, country, pack, prefix, actor_id) do
    old = tenant.settings || %{}

    wanted = %{
      "country" => country,
      "timezone" => pack["defaults"]["timezone"],
      "leave.days_per_year" => annual_days(pack)
    }

    missing = Enum.filter(@keys, &(Map.get(old, &1) == nil and Map.get(wanted, &1) != nil))
    kept = (@keys -- missing) |> Enum.sort()
    written = Map.take(wanted, missing)

    with {:ok, _} <- write_settings(tenant, Map.merge(old, written), written),
         {:ok, currency} <- write_currency(prefix, pack, actor_id) do
      after_state =
        if currency == "written",
          do: Map.put(written, "currency", pack["defaults"]["currency"]),
          else: written

      if after_state != %{} do
        Audit.insert_entry(
          Repo,
          %{
            actor_id: actor_id,
            action: "country_pack.loaded",
            resource_type: "tenant_settings",
            resource_id: tenant.id,
            before_state: Map.new(after_state, fn {k, _} -> {k, nil} end),
            after_state: after_state
          },
          prefix
        )
      end

      {:ok,
       %{
         "country" => country,
         "written" => Enum.sort(missing),
         "kept" => kept,
         "currency" => currency,
         "tables" => CountryPack.table_counts(pack, country)
       }}
    end
  end

  defp annual_days(pack) do
    case Enum.find(pack["leave_minimums"], &(&1["type"] == "annual")) do
      %{"days" => d} -> d
      _ -> nil
    end
  end

  defp write_settings(_tenant, _merged, written) when map_size(written) == 0,
    do: {:ok, :unchanged}

  defp write_settings(tenant, merged, _written) do
    cs = Tenant.settings_changeset(tenant, %{"settings" => merged})

    if cs.valid?, do: Repo.update(cs), else: {:error, cs}
  end

  defp write_currency(prefix, pack, actor_id) do
    code = pack["defaults"]["currency"]

    if Currencies.tenant_currency_opt(prefix) == nil and
         code != Currencies.tenant_currency(prefix) do
      case Currencies.switch(
             prefix,
             code,
             %{"active" => true, "tenant_currency" => true},
             actor_id
           ) do
        {:ok, _} -> {:ok, "written"}
        {:error, reason} -> {:error, reason}
      end
    else
      {:ok, "kept"}
    end
  end
end
