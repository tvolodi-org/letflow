defmodule Letflow.Modules.MesCore.LotHold do
  @moduledoc """
  MES M5 (REQ-930, BP-MES-15): installing `mes_core` switches the stock setting `lot_hold_enabled`
  on, once. With it on, the posting guard of the stock module keeps a lot
  in quality status `quarantine` or `rejected` from leaving stock.

  The key is written only when it was never written: a stored `true` or `false` stays, so an
  administrator who sets it back (`PUT /api/v1/tenant/modules/stock/settings`) is never overridden.
  Called by `on_install/3` alone, never by `ensure_seeds/2` (which also runs on upgrade and on boot
  repair). No lot is written: a lot with no stored status already reads as released.

  The write goes through `Letflow.Modules.Installs.put_settings/3` (the stock manifest's schema
  validates the whole map), which appends `module.settings_changed`; this module appends its own
  `mes_core.install.lot_hold_enabled` entry in the same transaction. The tenant is the install
  prefix (INV-1). Own file: the entry file is scanned by the H4 handler purity scan.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Modules.Installs
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @key "lot_hold_enabled"

  @doc """
  Writes `#{@key} = true` to the stored settings of module `stock` when the map has no such key.
  `{:error, reason}` on any refusal (the caller's transaction must roll back).
  """
  @spec switch_on(String.t(), Ecto.UUID.t()) :: :ok | {:error, term()}
  def switch_on(prefix, actor_id) when is_binary(prefix) do
    result =
      Repo.transaction(fn ->
        with {:ok, settings} <- stored_settings(prefix),
             false <- Map.has_key?(settings, @key),
             {:ok, _row} <-
               Installs.put_settings("stock", Map.put(settings, @key, true),
                 prefix: prefix,
                 actor_id: actor_id
               ),
             {:ok, _entry} <- audit(prefix, actor_id) do
          :written
        else
          true -> :kept
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # The row is locked, so a concurrent settings write cannot be lost between this read and ours.
  defp stored_settings(prefix) do
    query =
      from(m in TenantModule,
        where: m.module_id == "stock" and m.status == :active,
        lock: "FOR UPDATE"
      )

    case Repo.one(query, prefix: prefix) do
      %TenantModule{settings: %{} = settings} -> {:ok, settings}
      _ -> {:error, {:module_not_installed, "stock"}}
    end
  end

  defp audit(prefix, actor_id) do
    Audit.insert_entry(
      Repo,
      %{
        actor_id: actor_id,
        action: "mes_core.install.lot_hold_enabled",
        resource_type: "module_settings",
        resource_id: "stock",
        before_state: %{@key => "absent"},
        after_state: %{@key => true}
      },
      prefix
    )
  end
end
