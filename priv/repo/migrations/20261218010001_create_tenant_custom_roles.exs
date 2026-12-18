# Letflow.Repo.Migrations.CreateTenantCustomRoles
#
# T-4693 (tenant-defined roles 1/3, owner decision 15 Dec 2026): a tenant's own named bundle of
# grantable permissions. The table starts EMPTY and this migration writes no data. A custom role
# is not a role() atom: it is held per user through a group bound to its name (tenant_role) and
# resolved at the request edge.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside the table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateTenantCustomRoles do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".tenant_custom_roles (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 128),
        permissions text[] NOT NULL DEFAULT '{}',
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX tenant_custom_roles_name_index ON "#{schema}".tenant_custom_roles (name)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."tenant_custom_roles"|)
    end
  end
end
