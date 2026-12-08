# Letflow.Repo.Migrations.CreateStockMinimum
#
# T-4225 (BP-STOCK-56, owner D-269): one minimum quantity per item AND place, per tenant. The low-stock
# list compares it with the on-hand quantity read from the stock ledger. A pair without a row has no
# minimum and is never listed. The quantity is in the item's base unit.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); no tenant_id column (0006 D2). No FK:
# items and places are entity records of other modules.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateStockMinimum do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".stock_minimum (
        id uuid PRIMARY KEY,
        item_id uuid NOT NULL,
        location_id uuid NOT NULL,
        minimum numeric NOT NULL CHECK (minimum >= 0),
        updated_by uuid NOT NULL,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX stock_minimum_pair_index ON "#{schema}".stock_minimum (item_id, location_id)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}".stock_minimum|)
    end
  end
end
