# Letflow.Repo.Migrations.AddOperatorTierToTenantLifecycles
#
# T-4525: the tier `operator` on the GLOBAL `tenant_lifecycles` table.
#
# A tenant the OPERATOR registered (the "Register tenant" menu, `POST /api/v1/tenants` and
# `POST /api/v1/onboarding`) had no lifecycle row at all, so the chain's step
# `tenant.install_default_modules` installed nothing for it and the tenant got none of the
# platform's default modules (the owner's tenant `sss-co` of 12 Dec 2026). The registration now
# writes a row for it, with the tier `operator`: the row says where the tenant came from, and the
# readers that must keep the provisioner's registry the provisioner's own (the read model of
# `GET /admin/v1/tenants/:id`, its delete and its transitions) tell the two apart by it.
#
# The tier's own vocabulary was full: `demo` is the provisioner's own tier (its request refuses
# `production`, decision 0072 D6 P14) and `production` means "a real tenant, never purged by the
# sweep" -- a meaning the purge and the sweep already read. A third value says the third origin
# instead of overloading one of the two.
#
# Expand-only: no row is written and no row is changed -- the existing rows keep their tier (the
# check is widened, not narrowed), so the platform tenant, `bpm-default` and every tenant already
# registered stay exactly as they are.
#
# GLOBAL table (like `default_modules_state`): not a tenant-scoped migration, not in
# `Letflow.TenantProvisioning.tenant_scoped_migrations/0`.
defmodule Letflow.Repo.Migrations.AddOperatorTierToTenantLifecycles do
  use Ecto.Migration

  def up do
    drop constraint(:tenant_lifecycles, :tenant_lifecycles_tier_chk)

    create constraint(:tenant_lifecycles, :tenant_lifecycles_tier_chk,
             check: "tier IN ('demo', 'production', 'operator')"
           )
  end

  def down do
    drop constraint(:tenant_lifecycles, :tenant_lifecycles_tier_chk)

    create constraint(:tenant_lifecycles, :tenant_lifecycles_tier_chk,
             check: "tier IN ('demo', 'production')"
           )
  end
end
