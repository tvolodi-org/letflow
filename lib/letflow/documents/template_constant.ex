defmodule Letflow.Documents.TemplateConstant do
  @moduledoc """
  Persistence shape of a tenant's `official_form_constants` row (T-5365). The only writer is
  `Letflow.Documents.TemplateConstants`; callers pass `prefix:` for the tenant schema.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}

  schema "official_form_constants" do
    field(:tenant_id, :binary_id)
    field(:name, :string)
    field(:value, :string)
    field(:value_kk, :string)
    field(:value_ru, :string)
    field(:created_by, :binary_id)
    field(:updated_by, :binary_id)
    field(:inserted_at, :utc_datetime_usec)
    field(:updated_at, :utc_datetime_usec)
  end
end
