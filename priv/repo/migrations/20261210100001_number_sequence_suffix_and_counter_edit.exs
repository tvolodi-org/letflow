# Letflow.Repo.Migrations.NumberSequenceSuffixAndCounterEdit
#
# T-4374 (HR build slice 3, P-3, D-262 item 4):
#
#   * `number_sequence_definitions.suffix`: an optional text added after the number ("NN-K"). The
#     definition stays insert-only (its guard triggers are untouched); the column is set at create.
#   * the counter guard gains ONE more exception beside the cancel return of T-4215: a transaction
#     that sets the transaction-local setting `letflow.number_edit` to 'on' (only
#     `Letflow.NumberSequences.set_counter/5` does) may set the counter to any value >= 0. Every
#     other writer is refused as before. The edit writes an audit line in the same transaction.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); no table is added, no row is altered.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.NumberSequenceSuffixAndCounterEdit do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".number_sequence_definitions ADD COLUMN suffix text CHECK (suffix IS NULL OR char_length(suffix) BETWEEN 1 AND 8)|
      )

      execute(counter_guard_function(schema, true))
    end
  end

  def down do
    if prefix() do
      schema = prefix()
      execute(counter_guard_function(schema, false))

      execute(
        ~s|ALTER TABLE "#{schema}".number_sequence_definitions DROP COLUMN IF EXISTS suffix|
      )
    end
  end

  # The counter may be lowered by exactly one inside a returning transaction (T-4215), or set to
  # any value >= 0 inside an editing transaction (T-4374).
  defp counter_guard_function(schema, with_edit?) do
    edit =
      if with_edit? do
        " AND NOT (NEW.counter >= 0 AND coalesce(current_setting('letflow.number_edit', true), '') = 'on')"
      else
        ""
      end

    """
    CREATE OR REPLACE FUNCTION "#{schema}".guard_number_sequence_counters() RETURNS trigger AS $$
    BEGIN
      IF NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
         OR NEW.sequence_id IS DISTINCT FROM OLD.sequence_id
         OR NEW.period IS DISTINCT FROM OLD.period THEN
        RAISE EXCEPTION 'number sequence identity fields are immutable'
          USING ERRCODE = 'restrict_violation';
      END IF;

      IF NEW.counter < OLD.counter AND NOT (NEW.counter = OLD.counter - 1 AND coalesce(current_setting('letflow.number_return', true), '') = 'on')#{edit} THEN
        RAISE EXCEPTION 'number sequence counter cannot be lowered'
          USING ERRCODE = 'restrict_violation';
      END IF;

      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """
  end
end
