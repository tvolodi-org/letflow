defmodule Letflow.Definitions.ProcessDefinitionBinding do
  @moduledoc """
  T-4690 (B1, design `docs/bp/tenant-process-binding.md` section 1): one row of the tenant schema table
  `process_definition_bindings` -- the tenant's chosen copy (`definition_id`) for one standard process key
  (`standard_key`, the module's fixed process name). One row per key (unique index). No row means the
  module's own stamped definition runs. Written only by `Letflow.Definitions.Bindings`; every query
  carries the tenant `prefix` (INV-1), there is no `tenant_id` column (0006 D2).
  """

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "process_definition_bindings" do
    field(:standard_key, :string)
    field(:definition_id, :binary_id)
    field(:based_on_key, :string)
    field(:based_on_version, :integer)
    field(:changed_by, :binary_id)
    field(:changed_at, :utc_datetime_usec)
    field(:reason, :string)

    timestamps()
  end

  @type t :: %__MODULE__{}

  @required [
    :standard_key,
    :definition_id,
    :based_on_key,
    :based_on_version,
    :changed_by,
    :changed_at,
    :reason
  ]

  @doc "Validates one row: lengths, `based_on_key == standard_key`, a non-blank reason."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(row, attrs) do
    row
    |> cast(attrs, @required)
    |> validate_required(@required)
    |> validate_length(:standard_key, min: 1, max: 255)
    |> validate_length(:reason, min: 1, max: 2000)
    |> validate_based_on_key()
    |> unique_constraint(:standard_key, name: :process_definition_bindings_key_index)
    |> foreign_key_constraint(:definition_id)
  end

  defp validate_based_on_key(changeset) do
    if get_field(changeset, :based_on_key) == get_field(changeset, :standard_key) do
      changeset
    else
      add_error(changeset, :based_on_key, "must equal standard_key")
    end
  end
end
