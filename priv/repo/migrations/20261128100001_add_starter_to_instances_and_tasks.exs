# Letflow.Repo.Migrations.AddStarterToInstancesAndTasks
#
# T-3296 (design "process start and forms" 6.5 P1): `assignee_type: "STARTER"`.
# `instance_projections.started_by` is the person who started the instance (set once at
# creation; a sub-process child inherits its parent's value). `tasks.starter_id` is the
# copy of it on a STARTER task, written only by `Letflow.Engine.TaskActivation.insert_task_row/4`.
#
# EXISTING ROWS (QA is deployed from `main` by auto-CD): both columns are nullable with no
# default and no backfill, so every existing instance and task reads NULL. No definition used
# "STARTER" before, so no existing flow changes. Catalogue-only change (no table rewrite).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and so is this file's
# registration in `Letflow.TenantProvisioning`'s `@tenant_scoped_migration_manifest`.
#
# The only interpolation is the schema name from `prefix()` (INV-7). `down` is guarded by
# `IF EXISTS` because a replay may find no table.
defmodule Letflow.Repo.Migrations.AddStarterToInstancesAndTasks do
  use Ecto.Migration

  @spec up() :: any()
  def up do
    if prefix() do
      schema = prefix()

      execute(~s|ALTER TABLE "#{schema}".instance_projections ADD COLUMN started_by uuid NULL|)
      execute(~s|ALTER TABLE "#{schema}".tasks ADD COLUMN starter_id uuid NULL|)
    end
  end

  @spec down() :: any()
  def down do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE IF EXISTS "#{schema}".instance_projections DROP COLUMN IF EXISTS started_by|
      )

      execute(~s|ALTER TABLE IF EXISTS "#{schema}".tasks DROP COLUMN IF EXISTS starter_id|)
    end
  end
end
