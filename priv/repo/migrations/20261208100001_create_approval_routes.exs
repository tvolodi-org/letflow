# Letflow.Repo.Migrations.CreateApprovalRoutes
#
# T-4219 (BP-PLATFORM-39 part A, owner OK D-253): one approval route per installed module in a tenant:
# who approves (a role or a person), how many different people, the one-action option. The table starts
# EMPTY in every schema and this migration writes no data; no row means today's behaviour, and nothing
# reads the table at run time in this part.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside the table as in
# every tenant table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateApprovalRoutes do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".approval_routes (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        module_id text NOT NULL CHECK (char_length(module_id) BETWEEN 1 AND 255),
        stages jsonb NOT NULL,
        changed_by uuid,
        reason text NOT NULL,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX approval_routes_module_index ON "#{schema}".approval_routes (module_id)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."approval_routes"|)
    end
  end
end
