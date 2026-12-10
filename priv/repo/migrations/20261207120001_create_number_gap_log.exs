# Letflow.Repo.Migrations.CreateNumberGapLog
#
# T-4215 / BP-PLATFORM-32 (owner D-267 B2): a cancelled document's number returns to its series
# only if it is the LAST of the series; otherwise the number stays used and a gap is logged.
#
#   * `number_sequence_gap_log`: one row per cancel, `outcome` is 'returned' or 'gap'. A row is
#     never updated or deleted (the existing `number_sequence_refuse()` trigger function).
#   * the counter guard and the allocation-log delete guard gain ONE exception: a transaction that
#     sets the transaction-local setting `letflow.number_return` to 'on' (only
#     `Letflow.NumberSequences.cancel_number/4` does) may lower the counter by exactly one and
#     delete the row of the number it returns. Every other writer is refused as before.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept as well.
# The new table starts empty; no existing row is altered.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateNumberGapLog do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".number_sequence_gap_log (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        sequence_id uuid NOT NULL
          REFERENCES "#{schema}".number_sequence_definitions (id)
          ON UPDATE RESTRICT ON DELETE RESTRICT,
        period text NOT NULL,
        number bigint NOT NULL CHECK (number >= 1),
        formatted text NOT NULL,
        entity_type text NOT NULL,
        record_id uuid NOT NULL,
        outcome text NOT NULL CHECK (outcome IN ('returned', 'gap')),
        actor_id uuid,
        inserted_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX number_sequence_gap_log_record_index ON "#{schema}".number_sequence_gap_log (entity_type, record_id)|
      )

      execute(
        ~s|CREATE INDEX number_sequence_gap_log_seq_index ON "#{schema}".number_sequence_gap_log (sequence_id, period, number)|
      )

      for {name, timing} <- [{"update", "BEFORE UPDATE"}, {"delete", "BEFORE DELETE"}] do
        execute("""
        CREATE TRIGGER number_sequence_gap_log_guard_#{name}
          #{timing} ON "#{schema}".number_sequence_gap_log
          FOR EACH ROW EXECUTE FUNCTION "#{schema}".number_sequence_refuse()
        """)

        execute(
          ~s|ALTER TABLE "#{schema}".number_sequence_gap_log ENABLE ALWAYS TRIGGER number_sequence_gap_log_guard_#{name}|
        )
      end

      execute(refuse_function(schema, true))
      execute(counter_guard_function(schema, true))
    end
  end

  def down do
    if prefix() do
      schema = prefix()
      execute(counter_guard_function(schema, false))
      execute(refuse_function(schema, false))

      for name <- ~w(update delete) do
        execute(
          ~s|DROP TRIGGER IF EXISTS number_sequence_gap_log_guard_#{name} ON "#{schema}".number_sequence_gap_log|
        )
      end

      execute(~s|DROP TABLE IF EXISTS "#{schema}".number_sequence_gap_log|)
    end
  end

  # Only a DELETE on the allocation log inside a returning transaction passes.
  defp refuse_function(schema, with_return?) do
    bypass =
      if with_return? do
        """
        IF TG_OP = 'DELETE' AND TG_TABLE_NAME = 'number_sequence_numbers'
           AND coalesce(current_setting('letflow.number_return', true), '') = 'on' THEN
          RETURN OLD;
        END IF;
        """
      else
        ""
      end

    """
    CREATE OR REPLACE FUNCTION "#{schema}".number_sequence_refuse() RETURNS trigger AS $$
    BEGIN
      #{bypass}
      RAISE EXCEPTION 'number sequence data is immutable: this statement is refused'
        USING ERRCODE = 'restrict_violation';
    END;
    $$ LANGUAGE plpgsql
    """
  end

  # The counter may be lowered by exactly one, and only inside a returning transaction.
  defp counter_guard_function(schema, with_return?) do
    lowered =
      if with_return? do
        "IF NEW.counter < OLD.counter AND NOT (NEW.counter = OLD.counter - 1 AND coalesce(current_setting('letflow.number_return', true), '') = 'on') THEN"
      else
        "IF NEW.counter < OLD.counter THEN"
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

      #{lowered}
        RAISE EXCEPTION 'number sequence counter cannot be lowered'
          USING ERRCODE = 'restrict_violation';
      END IF;

      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """
  end
end
