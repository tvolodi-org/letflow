defmodule Letflow.Approval.Decision do
  @moduledoc """
  T-4304 (BP-PLATFORM-39 part B1): one decision (`approve` or `reject`) of one person at one stage of one
  task of an approval route. Unique on `(task_id, stage, user_id)`: a second decision of the same person
  at the same stage is refused (409). Written only by `Letflow.Approval.Stage`.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "approval_decisions" do
    field(:tenant_id, :binary_id)
    field(:instance_id, :binary_id)
    field(:node_id, :string)
    field(:task_id, :binary_id)
    field(:stage, :integer, default: 0)
    field(:user_id, :binary_id)
    field(:decision, :string)

    timestamps(updated_at: false)
  end

  @type t :: %__MODULE__{}
end
