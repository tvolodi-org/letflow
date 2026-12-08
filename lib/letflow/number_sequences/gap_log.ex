defmodule Letflow.NumberSequences.GapLog do
  @moduledoc """
  Persistence shape of a `number_sequence_gap_log` row (T-4215, BP-PLATFORM-32): one line per
  cancelled numbered record. `outcome` is `"returned"` (the number was the last of its series and
  went back to the counter) or `"gap"` (a later number exists: the number stays used). A row is
  never updated or deleted (trigger).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "number_sequence_gap_log" do
    field(:tenant_id, :binary_id)
    field(:sequence_id, :binary_id)
    field(:period, :string)
    field(:number, :integer)
    field(:formatted, :string)
    field(:entity_type, :string)
    field(:record_id, Ecto.UUID)
    field(:outcome, :string)
    field(:actor_id, Ecto.UUID)
    field(:inserted_at, :utc_datetime_usec)
  end
end
