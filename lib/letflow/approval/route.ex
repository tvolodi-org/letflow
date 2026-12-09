defmodule Letflow.Approval.Route do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A): one stored approval route per module in the tenant schema table
  `approval_routes`. `stages` holds 0 or 1 stage (a row with an empty list is never stored); a stage is
  `%{"who" => %{"role" => name} | %{"user_id" => id}, "how_many" => 1..20, "one_action" => boolean}`.
  Written only by `Letflow.Approval.Routes`; read at run time by `Letflow.Approval.Stage` (T-4304, part B1).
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
