# Letflow.Repo.Migrations.AddOutboundHeldAtToTenantSchemas
#
# T-3440 (Q3 of the one-tenant live restore) -- `outbound_held_at` on the tenant registry: while it
# is set, the tenant's outgoing mail and webhooks wait until an operator releases them. No backfill:
# no tenant is held until an operator holds it.
#
# PLACEMENT: GLOBAL (the public schema). Not in the tenant-scoped manifest.
defmodule Letflow.Repo.Migrations.AddOutboundHeldAtToTenantSchemas do
  use Ecto.Migration

  def change do
    alter table(:tenant_schemas) do
      add :outbound_held_at, :naive_datetime
    end
  end
end
