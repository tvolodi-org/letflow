# Letflow.Repo.Migrations.AddStandardVersionToOfficialFormTemplates
#
# T-5158 (REQ-944 part 1, SR-23, BP-PLATFORM-38) -- a tenant copy of an official form template
# remembers which standard it was made from: the column `standard_version` holds the 64-character
# lower-case hex hash of the standard template, or the word 'unknown'. Every row that exists reads
# 'unknown' (the DEFAULT is the backfill: the platform cannot know which standard an existing copy
# was made from). The DEFAULT STAYS, so a writer that does not set the column (every writer until
# part 2, and a build of an older release during a rolling deploy) stores 'unknown' and never fails.
#
# The trigger `guard_official_form_templates` compares `to_jsonb(OLD) - allowed` with
# `to_jsonb(NEW) - allowed`, so the new column is immutable with no change of the trigger.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered in
# Letflow.TenantProvisioning's manifest (both halves are required). The only interpolated value is
# the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.AddStandardVersionToOfficialFormTemplates do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      ALTER TABLE "#{schema}".official_form_templates
        ADD COLUMN standard_version text NOT NULL DEFAULT 'unknown'
      """)

      execute("""
      ALTER TABLE "#{schema}".official_form_templates
        ADD CONSTRAINT official_form_templates_standard_version_check
        CHECK (standard_version = 'unknown' OR standard_version ~ '^[0-9a-f]{64}$')
      """)
    end
  end

  def down do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".official_form_templates DROP CONSTRAINT IF EXISTS official_form_templates_standard_version_check|
      )

      execute(
        ~s|ALTER TABLE "#{schema}".official_form_templates DROP COLUMN IF EXISTS standard_version|
      )
    end
  end
end
