# Letflow.Repo.Migrations.CreateOfficialFormConstants
#
# T-5365 (design T-5359 part b) -- the company's own template constants: a name and its value,
# in one plain form and in Kazakh and Russian, used by the company's own copies of the official
# forms. The table starts empty: no existing row is altered; existing tenants get it from the boot
# replay (MigrationReplayBoot).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered
# in Letflow.TenantProvisioning's manifest. The only interpolated value is the trusted `prefix()`
# schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateOfficialFormConstants do
  use Ecto.Migration

  def up do
    if prefix() do
      s = prefix()

      execute("""
      CREATE TABLE "#{s}".official_form_constants (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        name text NOT NULL CHECK (name ~ '^[a-z0-9_]{1,60}$'),
        value text,
        value_kk text,
        value_ru text,
        created_by uuid NOT NULL,
        updated_by uuid NOT NULL,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX official_form_constants_name_index ON "#{s}".official_form_constants (name)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."official_form_constants"|)
    end
  end
end
