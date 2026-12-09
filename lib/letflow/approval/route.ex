defmodule Letflow.Approval.Route do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A): one stored approval route per module in the tenant schema table
  `approval_routes`. `stages` holds 1..5 ordered stages (a row with an empty list is never stored); a stage is
  `%{"who" => %{"role" => name} | %{"user_id" => id}, "how_many" => 1..20, "one_action" => boolean,
  "distinct_from_earlier" => boolean}` (T-4220; a slice-1 row may lack the last key: read as false).
  Written only by `Letflow.Approval.Routes`; read at run time by `Letflow.Approval.Stage` (T-4304, part B1; first stage only until 2B).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "approval_routes" do
    field(:tenant_id, :binary_id)
    field(:module_id, :string)
    field(:stages, {:array, :map})
    field(:changed_by, :binary_id)
    field(:reason, :string)

    timestamps()
  end

  @type t :: %__MODULE__{}
end
