# Letflow.Repo.Migrations.AddPausedAtToTenantSchemas
#
# T-3439 (P1 of the one-tenant live restore) -- `paused_at` on the tenant registry: every background
# reader of `tenant_schemas` skips a row that has it, so a deactivated or operator-paused tenant runs
# no timer, no queued task, no notification send and no retention fanout.
#
# The tenants that are ALREADY inactive are paused by the backfill: they were meant to be quiet, and
# nothing would ever set the column for them otherwise.
#
# PLACEMENT: GLOBAL (the public schema). Not in the tenant-scoped manifest.
defmodule Letflow.Repo.Migrations.AddPausedAtToTenantSchemas do
  use Ecto.Migration

  def change do
    alter table(:tenant_schemas) do
      add :paused_at, :naive_datetime
    end

    execute(backfill_sql(), "SELECT 1")
  end

  @doc false
  def backfill_sql do
    """
    UPDATE public.tenant_schemas AS ts
    SET paused_at = (now() AT TIME ZONE 'utc')::timestamp(0)
    FROM public.tenants AS t
    WHERE t.id = ts.tenant_id AND t.status = 'inactive' AND ts.paused_at IS NULL
    """
  end
end
