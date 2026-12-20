# Letflow.Repo.Migrations.CreateProcessDefinitionBindings
#
# T-4690 (B1 of the per-tenant binding, design docs/bp/tenant-process-binding.md section 1, D-221 Q1
# option 1, D-253 core change): one row per standard process key that a tenant administrator bound to the
# tenant's own copy. The table starts EMPTY in every schema and this migration writes no data: no row means
# the module's own stamped definition runs, exactly as before.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); the schema is the tenant boundary, so the row
# carries no tenant_id (0006 D2).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered in
# Letflow.TenantProvisioning's manifest (both halves are required). The only interpolated value is the
# trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateProcessDefinitionBindings do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".process_definition_bindings (
        id uuid PRIMARY KEY,
        standard_key text NOT NULL CHECK (char_length(standard_key) BETWEEN 1 AND 255),
        definition_id uuid NOT NULL REFERENCES "#{schema}".process_definitions (id) ON DELETE RESTRICT,
        based_on_key text NOT NULL CHECK (based_on_key = standard_key),
        based_on_version integer NOT NULL,
        changed_by uuid NOT NULL,
        changed_at timestamptz NOT NULL,
        reason text NOT NULL,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX process_definition_bindings_key_index ON "#{schema}".process_definition_bindings (standard_key)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."process_definition_bindings"|)
    end
  end
end
