# Letflow.Repo.Migrations.CreateApprovalDecisions
#
# T-4304 (BP-PLATFORM-39 part B1, owner OK D-253): one row per decision of one person at an approval
# route stage. The table starts EMPTY in every schema and this migration writes no data; a task of a node
# that is no route stage never writes here.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside the table as in
# every tenant table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateApprovalDecisions do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".approval_decisions (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        instance_id uuid NOT NULL,
        node_id text NOT NULL,
        task_id uuid NOT NULL REFERENCES "#{schema}".tasks (id) ON DELETE CASCADE,
        stage integer NOT NULL DEFAULT 0,
        user_id uuid NOT NULL,
        decision text NOT NULL CHECK (decision IN ('approve', 'reject')),
        inserted_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX approval_decisions_task_stage_user_index ON "#{schema}".approval_decisions (task_id, stage, user_id)|
      )

      execute(
        ~s|CREATE INDEX approval_decisions_instance_index ON "#{schema}".approval_decisions (instance_id)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."approval_decisions"|)
    end
  end
end
