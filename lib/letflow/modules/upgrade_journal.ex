defmodule Letflow.Modules.UpgradeJournal do
  @moduledoc """
  The tenant's own upgrade journal, read (decision 0055 D1, decision 0066 D7 slice 4).

  The journal is the table `tenant_module_upgrades` of the tenant's own schema: one row per
  upgrade plan, upgrade apply, rollback, soft uninstall and reactivation. This module is the
  READ side of it: the rows of one module, for the tenant administrator who owns them.

  The rows are written by `Letflow.Modules.UpgradePlan` (`planned`), `Letflow.ModuleUpgrade.Apply`
  (`done`, `failed`), `Letflow.ModuleUpgrade.Rollback` (`rollback`) and `Letflow.Modules.Installs`
  (`uninstall`, `reactivate`); nothing here writes.

  ## Tenant scoping (INV-1)

  The tenant is the schema prefix `opts[:prefix]` and nothing else — no function here takes a
  tenant id, a schema name or a slug, and every query carries the prefix (the same convention
  `Letflow.Modules.Installs` follows).

  ## What a read shows (INV-2)

  An allow-list of columns, one map per row: the id, the module id, the kind, the state, the
  versions, the actor, the rationale, the timestamps and the error code. The columns a later
  status read must not expose (`step_cursor`, `runner_id`, `epoch`, `heartbeat_at`, `steps_done`,
  `catchup_from_seq`) and the stored payloads (`plan_hash`, `touches`) never leave this module;
  only the two status names of a transition (`status_from`, `status_to`) are taken out of
  `touches`, and only for a row that carries them.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Modules.TenantModuleUpgrade
  alias Letflow.Repo

  @doc """
  The journal rows of `module_id` in the tenant identified by `opts[:prefix]`, newest first.

  Read-only: no row is written, no row is locked. A module with no journal row (never planned,
  never uninstalled) gives an empty list, not an error: the read answers about the tenant's own
  history, and a module that was never touched has no history.
  """
  @spec list(String.t(), keyword()) :: [map()]
  def list(module_id, opts) when is_binary(module_id) do
    prefix = Keyword.fetch!(opts, :prefix)

    from(u in TenantModuleUpgrade, where: u.module_id == ^module_id)
    |> Repo.all(prefix: prefix)
    |> Enum.map(&entry/1)
    |> Enum.sort_by(&{at(&1["started_at"]), &1["id"]}, :desc)
  end

  # The sort key of a timestamp: the microseconds since the epoch, or 0 for a row that has none
  # (a planned row carries no start yet). A row without a start sorts last.
  defp at(nil), do: 0
  defp at(%DateTime{} = value), do: DateTime.to_unix(value, :microsecond)

  defp entry(row) do
    touches = row.touches || %{}

    %{
      "id" => row.id,
      "module_id" => row.module_id,
      "kind" => Atom.to_string(row.kind),
      "state" => Atom.to_string(row.state),
      "from_version" => row.from_version,
      "to_version" => row.to_version,
      "actor_id" => row.actor_id,
      "rationale" => row.rationale,
      "started_at" => row.started_at,
      "finished_at" => row.finished_at,
      "error_code" => row.error_code,
      "status_from" => Map.get(touches, "status_from"),
      "status_to" => Map.get(touches, "status_to")
    }
  end
end
