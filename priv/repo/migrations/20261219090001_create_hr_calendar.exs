# Letflow.Repo.Migrations.CreateHrCalendar
#
# T-4776 (HR build slice 9, H9-1, D-276/D-277): the working calendar of a year -- the company's
# own rows over the country default of the country pack (`docs/bp/hr/h9-working-calendar.md`
# section 5.1). Two tenant tables:
#
#   * hr_calendar_years -- the state of a year for the company (the marker that makes "the company
#     has opened this year" checkable, and not "the company has no rows this year");
#   * hr_calendar_days -- one day of the company's own calendar (a holiday, a moved day off, a
#     weekend worked instead, a shortened day); the two halves of a swap carry each other's id in
#     `pair_id`.
#
# Both tables start EMPTY: the country default is read from the pack (`priv/country_pack/<CC>/`),
# never copied by a migration, so this migration writes no data.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); `tenant_id` is kept inside each table.
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered
# in Letflow.TenantProvisioning's manifest (both halves are required). The only interpolated value
# is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateHrCalendar do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".hr_calendar_years (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        year integer NOT NULL CHECK (year BETWEEN 1900 AND 2999),
        source text NOT NULL CHECK (source IN ('country', 'manual')),
        taken_over_at timestamptz NOT NULL,
        taken_over_by uuid,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX hr_calendar_years_year_index ON "#{schema}".hr_calendar_years (tenant_id, year)|
      )

      execute("""
      CREATE TABLE "#{schema}".hr_calendar_days (
        id uuid PRIMARY KEY,
        tenant_id uuid NOT NULL,
        year_id uuid NOT NULL REFERENCES "#{schema}".hr_calendar_years (id) ON DELETE CASCADE,
        date date NOT NULL,
        kind text NOT NULL CHECK (kind IN ('public_holiday', 'day_off_moved', 'worked_instead', 'short_day')),
        name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 200),
        state text NOT NULL DEFAULT 'active' CHECK (state IN ('active', 'cancelled')),
        pair_id uuid,
        changed_by uuid,
        inserted_at timestamptz NOT NULL,
        updated_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX hr_calendar_days_date_index ON "#{schema}".hr_calendar_days (year_id, date)|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."hr_calendar_days"|)
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."hr_calendar_years"|)
    end
  end
end
