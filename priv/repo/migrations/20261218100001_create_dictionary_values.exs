# Letflow.Repo.Migrations.CreateDictionaryValues
#
# T-4745 (reference dictionaries, slice 1 of 3): the tenant's own values of a reference dictionary
# (countries, legal document types, state organizations, education levels). The SYSTEM values are not
# stored here: they are the versioned seed file priv/dictionaries/seed.json, read by every tenant
# (Letflow.Dictionaries.Seed). The table starts EMPTY and this migration writes no data.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside the table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateDictionaryValues do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".dictionary_values (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        dictionary text NOT NULL CHECK (char_length(dictionary) BETWEEN 1 AND 64),
        code text NOT NULL CHECK (char_length(code) BETWEEN 1 AND 32),
        name_kk text NOT NULL CHECK (char_length(name_kk) BETWEEN 1 AND 200),
        name_ru text NOT NULL CHECK (char_length(name_ru) BETWEEN 1 AND 200),
        name_en text NOT NULL CHECK (char_length(name_en) BETWEEN 1 AND 200),
        sort integer NOT NULL,
        active boolean NOT NULL DEFAULT true,
        changed_by uuid,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX dictionary_values_code_index ON "#{schema}".dictionary_values (dictionary, lower(code))|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."dictionary_values"|)
    end
  end
end
