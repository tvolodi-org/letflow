defmodule Letflow.Dictionaries.Row do
  @moduledoc """
  T-4745: one stored row of the tenant table `dictionary_values`, a value the tenant added to a reference
  dictionary. Written only by `Letflow.Dictionaries`; the system values are not rows (see
  `Letflow.Dictionaries.Seed`).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "dictionary_values" do
    field(:tenant_id, :binary_id)
    field(:dictionary, :string)
    field(:code, :string)
    field(:name_kk, :string)
    field(:name_ru, :string)
    field(:name_en, :string)
    field(:sort, :integer)
    field(:active, :boolean, default: true)
    field(:changed_by, :binary_id)

    timestamps()
  end

  @type t :: %__MODULE__{}
end
