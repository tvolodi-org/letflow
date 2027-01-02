defmodule Letflow.Modules.TenantModuleUpgrade do
  @moduledoc """
  One row of the per-tenant `tenant_module_upgrades` journal (GH #3578 / REQ-640, decision 0055 D1).
  No `tenant_id` field: tenancy is the schema prefix (decision 0006 D2), so every use passes an
  explicit `prefix:` (INV-1), as `Letflow.Modules.TenantModule` does.

  Writers: `Letflow.Modules.UpgradePlan` (`planned` rows, REQ-768) and `Letflow.ModuleUpgrade.Apply`
  (`done` and `failed` rows, REQ-770; `touches` holds the stored apply response under `"result"` and what a
  rollback needs under `"undo"`), `Letflow.ModuleUpgrade.Rollback` (`kind: :rollback` rows; `touches` holds
  `"reverses"`, the id of the upgrade row it undid, and `"result"`), and `Letflow.Modules.Installs`
  (`kind: :uninstall` and `kind: :reactivate` rows; decision 0066 D7: one row per soft uninstall and per
  reactivation, with the actor and the rationale, in the same transaction as the status change; `touches`
  holds `"status_from"` and `"status_to"`).
  `kind` is limited to
  `:upgrade | :rollback | :uninstall | :reactivate` (0055 D11, amended by the uninstall record 0066 D7).
  A later
  status read must not expose `step_cursor`, `runner_id` or the lease fields (INV-2).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "tenant_module_upgrades" do
    field(:module_id, :string)
    field(:from_version, :string)
    field(:to_version, :string)
    field(:kind, Ecto.Enum, values: [:upgrade, :rollback, :uninstall, :reactivate])
    field(:state, Ecto.Enum, values: [:planned, :running, :failed, :done, :abandoned])
    field(:plan_hash, :string)
    field(:actor_id, :binary_id)
    field(:rationale, :string)
    field(:step_id, :string)
    field(:step_cursor, :string)
    field(:steps_done, {:array, :string}, default: [])
    field(:touches, :map)
    field(:catchup_from_seq, :integer)
    field(:runner_id, :string)
    field(:epoch, :integer, default: 1)
    field(:heartbeat_at, :utc_datetime_usec)
    field(:started_at, :utc_datetime_usec)
    field(:finished_at, :utc_datetime_usec)
    field(:error_code, :string)
  end

  @fields [
    :module_id,
    :from_version,
    :to_version,
    :kind,
    :state,
    :plan_hash,
    :actor_id,
    :rationale,
    :step_id,
    :step_cursor,
    :steps_done,
    :touches,
    :catchup_from_seq,
    :runner_id,
    :epoch,
    :heartbeat_at,
    :started_at,
    :finished_at,
    :error_code
  ]

  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(row, attrs) do
    row
    |> cast(attrs, @fields)
    |> validate_required([:module_id, :from_version, :to_version, :kind, :state])
  end
end
