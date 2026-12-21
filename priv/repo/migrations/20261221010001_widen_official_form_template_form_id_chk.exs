# Letflow.Repo.Migrations.WidenOfficialFormTemplateFormIdChk
#
# T-4832 (HR slice 9, build task H9-2; decision 0089 D5/S4a) -- the CHECK of
# `official_form_templates.form_id` allowed only 2 to 8 characters of a-z0-9, the shape of the form
# ids of that day (`z2`, `inv10`, `da1`). The HR forms and the assets/stock acts came later with
# longer ids and an underscore (`hr_working_calendar`, `hr_order_dismissal_agreement`), so a tenant
# could not store a copy of THEM: the upload raised the constraint error instead of storing the
# row, and the print of such a form could never read a copy of the tenant. The CHECK is re-added
# under the same name with the shape every shipped form id has (a-z, 0-9 and the underscore, 2 to
# 32 characters; the longest shipped id is 28 characters).
#
# No row changes: the ids that were allowed before stay allowed, and a stored row satisfies the
# wider CHECK.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered in
# Letflow.TenantProvisioning's manifest (both halves are required). The only interpolated value is
# the trusted `prefix()` schema name, quoted as an identifier (INV-7). `down` restores the narrow
# CHECK and fails when a row carries an id the narrow shape does not allow (a dev tool only).
defmodule Letflow.Repo.Migrations.WidenOfficialFormTemplateFormIdChk do
  use Ecto.Migration

  @wide "^[a-z0-9_]{2,32}$"
  @narrow "^[a-z0-9]{2,8}$"

  def up do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".official_form_templates DROP CONSTRAINT IF EXISTS official_form_templates_form_id_check|
      )

      execute("""
      ALTER TABLE "#{schema}".official_form_templates
        ADD CONSTRAINT official_form_templates_form_id_check
        CHECK (form_id ~ '#{@wide}')
      """)
    end
  end

  def down do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".official_form_templates DROP CONSTRAINT IF EXISTS official_form_templates_form_id_check|
      )

      execute("""
      ALTER TABLE "#{schema}".official_form_templates
        ADD CONSTRAINT official_form_templates_form_id_check
        CHECK (form_id ~ '#{@narrow}')
      """)
    end
  end
end
