defmodule Letflow.Modules.Maintenance.Settings do
  @moduledoc """
  M-6 (REQ-914, BP-MAINTENANCE-25): the company setting `combine_mode` of module `maintenance`: how
  works of different periods combine on one due date. `"absorb"`: the longer work includes the
  shorter ones (one visit); `"add_up"`: every work is its own entry. Unset, unreadable or not
  installed reads as `"absorb"` (D-269 default; a tenant that does nothing keeps one visit per date).

  `put_combine_mode/3` stores through `Letflow.Modules.Installs.put_settings/3` (the schema of the
  manifest validates it) and writes one audit entry naming the actor with the value before and after,
  in the same transaction. It is the ONLY writer of `combine_mode`: the generic
  `PUT /api/v1/tenant/modules/maintenance/settings` route refuses a change of that key (omitted or
  echoed unchanged it keeps its stored value; owner rule 15 Dec 2026: one way to do a thing). Own file: the entry file is scanned by the
  H4 handler purity scan (no `Repo` there). The tenant is `prefix` from the token (INV-1).
  """

  alias Letflow.Audit
  alias Letflow.Modules.Installs
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @modes ~w(absorb add_up)
  @owned_setting_keys ["combine_mode"]
  @default "absorb"

  @doc "The allowed values."
  @spec modes() :: [String.t()]
  def modes, do: @modes

  @doc "The combine mode of the tenant (`\"absorb\"` when unset or unreadable)."
  @spec combine_mode(String.t()) :: String.t()
  def combine_mode(prefix) when is_binary(prefix) do
    case Repo.get_by(TenantModule, [module_id: "maintenance", status: :active], prefix: prefix) do
      %TenantModule{settings: %{"combine_mode" => mode}} when mode in @modes -> mode
      _ -> @default
    end
  rescue
    _ -> @default
  end

  @plan_defaults %{horizon_days: 30, cap_per_class: 20, cap_per_run: 100}
  @plan_keys %{
    horizon_days: {"plan_horizon_days", 1..365},
    cap_per_class: {"plan_cap_per_class", 1..1000},
    cap_per_run: {"plan_cap_per_run", 1..5000}
  }

  @doc """
  M-7 B (REQ-916): the plan engine settings read once: `combine_mode`, `horizon_days` (30),
  `cap_per_class` (20) and `cap_per_run` (100). An unset, unreadable or out-of-range value reads as
  its default.
  """
  @spec plan_settings(String.t()) :: %{atom() => term()}
  def plan_settings(prefix) when is_binary(prefix) do
    settings =
      case Repo.get_by(TenantModule, [module_id: "maintenance", status: :active], prefix: prefix) do
        %TenantModule{settings: %{} = current} -> current
        _ -> %{}
      end

    Enum.reduce(@plan_keys, %{combine_mode: combine_mode_of(settings)}, fn {name, {key, range}},
                                                                           acc ->
      value = Map.get(settings, key)

      value =
        if is_integer(value) and value in range, do: value, else: Map.fetch!(@plan_defaults, name)

      Map.put(acc, name, value)
    end)
  rescue
    _ -> Map.put(@plan_defaults, :combine_mode, @default)
  end

  defp combine_mode_of(%{"combine_mode" => mode}) when mode in @modes, do: mode
  defp combine_mode_of(_settings), do: @default

  @doc "Sets the mode and audits the change. `{:error, :combine_mode_invalid}` for any other value."
  @spec put_combine_mode(String.t(), term(), String.t()) ::
          {:ok, String.t()} | {:error, term()}
  def put_combine_mode(prefix, mode, actor) when is_binary(prefix) do
    if mode in @modes do
      Repo.transaction(fn ->
        before = combine_mode(prefix)

        with {:ok, row} <-
               Installs.put_settings("maintenance", settings(prefix, mode),
                 prefix: prefix,
                 actor_id: actor,
                 own_keys: @owned_setting_keys
               ),
             :ok <- audit(prefix, actor, before, mode) do
          row.settings["combine_mode"]
        else
          {:error, {:module_not_installed, _}} -> Repo.rollback(:definition_not_active)
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    else
      {:error, :combine_mode_invalid}
    end
  end

  defp settings(prefix, mode) do
    case Repo.get_by(TenantModule, [module_id: "maintenance", status: :active], prefix: prefix) do
      %TenantModule{settings: %{} = current} -> Map.put(current, "combine_mode", mode)
      _ -> %{"combine_mode" => mode}
    end
  end

  defp audit(prefix, actor, before, mode) do
    entry = %{
      actor_id: actor,
      action: "maintenance.settings.update",
      resource_type: "maintenance_settings",
      resource_id: "combine_mode",
      before_state: %{"combine_mode" => before},
      after_state: %{"combine_mode" => mode}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  @doc """
  The setting keys this module writes itself, through its own audited setter. The generic
  module-settings route refuses a change of them (omitted or echoed unchanged they keep their
  stored value), so `put_combine_mode/3` is the
  only writer of `combine_mode` (owner rule 15 Dec 2026: one way to do a thing).
  """
  @spec owned_setting_keys() :: [String.t()]
  def owned_setting_keys, do: @owned_setting_keys
end
