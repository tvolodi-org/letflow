# Letflow.Repo.Migrations.DropHrCompanySignerStartUnique
#
# T-5366 (design T-5361 part a): two signers of one company may start on the same day (a director and
# two deputies). The promoted table of `hr_company_signer` carried a UNIQUE (legal_entity_id,
# valid_from); the module version 0.18.0 declares none, so an existing tenant loses it here. The rule
# that stays (one start per person, one main signer per day) is `Letflow.Modules.Hr.Signers`.
# No row changes.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`). The guard and the entry in
# Letflow.TenantProvisioning's manifest are both required. The only interpolated value is the trusted
# `prefix()` schema name, quoted as an identifier (INV-7). No `down` effect: a tenant may hold two
# periods of one day by then.
defmodule Letflow.Repo.Migrations.DropHrCompanySignerStartUnique do
  use Ecto.Migration

  def up do
    if prefix() do
      execute(
        ~s|ALTER TABLE IF EXISTS "#{prefix()}".entity_hr_company_signer DROP CONSTRAINT IF EXISTS uq_hr_company_signer_from|
      )
    end
  end

  def down, do: :ok
end
