# Letflow.Repo.Migrations.BackfillHrTypeRestrictions
#
# T-5441 (security audit T-5436, HIGH 1): the module `hr` wrote the `entity_type_restrictions` rows
# of its record types at install only, so a type added by a later version had none in an upgraded
# tenant and every role with `:EntitiesQuery` could read it. `Letflow.Modules.Hr.ensure_seeds/2` now
# writes them on upgrade; this migration repairs the tenants upgraded before. It only restricts
# (never grants, never deletes), is idempotent, and touches only a tenant that has the module row
# (active or not).
#
# Operator check, per tenant schema (rows returned = HR types that are not restricted):
#
#   SELECT DISTINCT d.name FROM "<schema>".entity_definitions d
#   WHERE d.name LIKE 'hr\_%'
#     AND NOT EXISTS (SELECT 1 FROM "<schema>".entity_type_restrictions r
#                     WHERE r.entity_type = d.name);
#
# The same over every tenant schema, as one `psql` statement followed by `\gexec`:
#
#   SELECT format('SELECT %L AS tenant_schema, d.name FROM %I.entity_definitions d '
#       || 'WHERE d.name LIKE ''hr\_%%'' AND NOT EXISTS (SELECT 1 FROM %I.entity_type_restrictions r '
#       || 'WHERE r.entity_type = d.name) GROUP BY d.name', schema_name, schema_name, schema_name)
#   FROM public.tenant_schemas \gexec
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`). The guard and the entry in
# Letflow.TenantProvisioning's manifest are both required. The only interpolated value is the trusted
# `prefix()` schema name, quoted as an identifier; the type names are bound parameters (INV-7).
# No `down` effect: removing a restriction would widen access.
defmodule Letflow.Repo.Migrations.BackfillHrTypeRestrictions do
  use Ecto.Migration

  # The record types of the module at this version; a literal, so that a later version of the module
  # does not change what this migration did.
  @types ~w(
    hr_employee_card hr_company_signer hr_order hr_order_reg_ls hr_order_reg_k hr_order_reg_p
    hr_time_record hr_timesheet_month hr_hiring_application hr_contract hr_contract_register
    hr_assignment hr_dismissal_document hr_notice_register hr_leave_application hr_leave_movement
  )

  def types, do: @types

  def up do
    if prefix() do
      repo().query!(
        ~s|INSERT INTO "#{prefix()}".entity_type_restrictions (id, entity_type, inserted_at, updated_at) | <>
          ~s|SELECT gen_random_uuid(), t.name, now() AT TIME ZONE 'utc', now() AT TIME ZONE 'utc' | <>
          ~s|FROM unnest($1::text[]) AS t(name) | <>
          ~s|WHERE EXISTS (SELECT 1 FROM "#{prefix()}".tenant_modules WHERE module_id = 'hr') | <>
          ~s|ON CONFLICT (entity_type) DO NOTHING|,
        [@types]
      )
    end
  end

  def down, do: :ok
end
