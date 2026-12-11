defmodule Letflow.TimeCodes.Row do
  @moduledoc """
  HR slice 5 (T-4400): one stored row of the tenant table `time_codes`, the tenant's edit of one kind of
  time. Written only by `Letflow.TimeCodes`; a kind with no stored row reads the country default.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "time_codes" do
    field(:tenant_id, :binary_id)
    field(:kind, :string)
    field(:code, :string)
    field(:legend, :string)
    field(:counts_as_worked, :boolean)
    field(:in_totals, :boolean)
    field(:changed_by, :binary_id)

    timestamps()
  end

  @type t :: %__MODULE__{}
end
