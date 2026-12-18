defmodule Letflow.Api.TenantCustomRoles.Row do
  @moduledoc """
  T-4693: one stored row of the tenant table `tenant_custom_roles`, a tenant-defined role (a name
  and a bundle of permissions). Written and read only by `Letflow.Api.TenantCustomRoles`.
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "tenant_custom_roles" do
    field(:tenant_id, :binary_id)
    field(:name, :string)
    field(:permissions, {:array, :string}, default: [])

    timestamps()
  end

  @type t :: %__MODULE__{}
end
