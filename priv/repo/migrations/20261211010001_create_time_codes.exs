# Letflow.Repo.Migrations.CreateTimeCodes
#
# T-4400 (HR build slice 5, B1, D-268): the tenant's own code, legend and two flags for a kind of time.
# Only rows the tenant EDITED are stored; the read merges them over the country default
# (priv/country_pack/<CC>/time_codes.json), so no backfill is needed. The table starts EMPTY and this
# migration writes no data.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside the table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateTimeCodes do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".time_codes (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        kind text NOT NULL CHECK (char_length(kind) BETWEEN 1 AND 64),
        code text CHECK (code IS NULL OR char_length(code) BETWEEN 1 AND 16),
        legend text CHECK (legend IS NULL OR char_length(legend) <= 800),
        counts_as_worked boolean NOT NULL,
        in_totals boolean NOT NULL,
        changed_by uuid,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(~s|CREATE UNIQUE INDEX time_codes_kind_index ON "#{schema}".time_codes (kind)|)
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."time_codes"|)
    end
  end
end
