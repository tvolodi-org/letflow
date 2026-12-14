defmodule Letflow.TenantProvisioner.Lifecycle do
  @moduledoc """
  REQ-572 / decision 0072 D4: the global `tenant_lifecycles` row of a tenant made by the
  provisioner credential. A tenant without a row is invisible to `/admin/v1` (P6).

  `lifecycle` is `active | suspended | expired | deleted`; `purged_at` is null until a purge has run
  (set once, never cleared; a purged tenant keeps its row). `deletion_requested_at` and `purged_at`
  are written by the DELETE/purge slice, never by this one.

  ## The tiers

  `tier` says how the tenant came to be: `demo` for a tenant the provisioner made (the self-service
  sign-up: it expires, the demo cap counts it, the sweep purges it), `production` for a real tenant
  the sweep never purges, and `operator` for a tenant the OPERATOR registered (T-4525: the "Register
  tenant" menu, routes 1 and 2).

  An operator tenant's row is the MARKER of the default modules (T-4525: `default_modules_state`),
  nothing more: it carries no expiry, no digests and no budget, the demo cap does not count it, the
  sweep never purges it, and it stays invisible to `/admin/v1` (P6).
  """

  use Ecto.Schema

  @primary_key {:tenant_id, :binary_id, autogenerate: false}
  @timestamps_opts [type: :utc_datetime_usec]
  schema "tenant_lifecycles" do
    field(:lifecycle, :string)
    field(:tier, :string)
    field(:language, :string)
    field(:expires_at, :utc_datetime_usec)
    field(:deletion_requested_at, :utc_datetime_usec)
    field(:purged_at, :utc_datetime_usec)
    field(:owner_grant_stored, :boolean, default: false)
    field(:default_modules_state, :string, default: "not_applicable")
    field(:default_modules_failure, :string)

    # T-1621: SHA-256 digests (never raw values) for the daily creation budgets; null on older rows.
    field(:source_ip_key, :binary)
    field(:email_domain_key, :binary)

    timestamps()
  end

  @type t :: %__MODULE__{}

  @doc """
  True for the row of a tenant the OPERATOR registered (T-4525): the tier `operator`.

  The tier names the row's origin, and no other origin carries it: the provisioner's own request
  writes the tier `demo` (`Letflow.TenantProvisioner.Request`, decision 0072 D6 P14) and the
  `production` tier means "a real tenant, never purged by the sweep".

  The readers that must keep the provisioner's registry the provisioner's own (the read model of
  `GET /admin/v1/tenants/:id`, the delete and the transitions of the provisioner credential) refuse
  such a row; the purge answers for it by the operator's own rule (T-2747).
  """
  @spec operator_row?(t()) :: boolean()
  def operator_row?(%__MODULE__{tier: "operator"}), do: true
  def operator_row?(%__MODULE__{}), do: false
end
