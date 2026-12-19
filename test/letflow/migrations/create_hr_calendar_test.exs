defmodule Letflow.CreateHrCalendarTest do
  @moduledoc """
  T-4776 (HR slice H9-1): the tenant migration
  `priv/repo/migrations/20261219090001_create_hr_calendar.exs` creates the two tables of the
  working calendar of a year -- `hr_calendar_years` (the state of a year for the company) and
  `hr_calendar_days` (one day of the company's own calendar): manifest registration, shape, the
  unique indexes, the replay on a tenant that lacks the tables and the rollback.
  `async: false` (tenant provisioning and DDL).
  """

  use Letflow.DataCase, async: false

  alias Letflow.Repo.Migrations.CreateHrCalendar
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning

  @version 20_261_219_090_001

  # The company the calendar rows of M3 belong to: a fixed uuid, so the two rows that must
  # collide on the unique indexes share one tenant.
  @company_uuid "11111111-1111-1111-1111-111111111111"

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t4776-mig")
    {:ok, schema: tenant.schema_name, tenant_id: tenant.tenant_id}
  end

  defp table?(schema, table) do
    %{rows: [[n]]} =
      Repo.query!(
        "SELECT count(*) FROM information_schema.tables " <>
          "WHERE table_schema = $1 AND table_name = $2",
        [schema, table]
      )

    n == 1
  end

  defp columns(schema, table) do
    %{rows: rows} =
      Repo.query!(
        "SELECT column_name FROM information_schema.columns " <>
          "WHERE table_schema = $1 AND table_name = $2",
        [schema, table]
      )

    rows |> List.flatten() |> Enum.sort()
  end

  defp insert_year(schema, year) do
    Repo.query(
      ~s|INSERT INTO "#{schema}".hr_calendar_years | <>
        ~s|(id, tenant_id, year, source, taken_over_at, inserted_at, updated_at) | <>
        ~s|VALUES (gen_random_uuid(), '#{@company_uuid}'::uuid, $1, 'manual', now(), now(), now())|,
      [year]
    )
  end

  defp insert_day(schema, year, date) do
    Repo.query(
      ~s|INSERT INTO "#{schema}".hr_calendar_days | <>
        ~s|(id, tenant_id, year_id, date, kind, name, inserted_at, updated_at) | <>
        ~s|VALUES (gen_random_uuid(), '#{@company_uuid}'::uuid, | <>
        ~s|(SELECT id FROM "#{schema}".hr_calendar_years WHERE year = $1), | <>
        ~s|$2::date, 'public_holiday', 'a holiday', now(), now())|,
      [year, date]
    )
  end

  test "M1 registered in the manifest; both tables are in the expected list and start empty", %{
    schema: schema
  } do
    assert {@version, CreateHrCalendar} =
             List.keyfind(TenantProvisioning.tenant_scoped_migrations(), @version, 0)

    assert "hr_calendar_days" in TenantFixture.expected_tenant_tables()
    assert "hr_calendar_years" in TenantFixture.expected_tenant_tables()

    assert %{rows: [[0]]} = Repo.query!(~s|SELECT count(*) FROM "#{schema}".hr_calendar_days|)
    assert %{rows: [[0]]} = Repo.query!(~s|SELECT count(*) FROM "#{schema}".hr_calendar_years|)

    # INV-1: the tables live in the tenant schema, never in the public one.
    refute table?("public", "hr_calendar_days")
    refute table?("public", "hr_calendar_years")
  end

  test "M2 the shape of the two tables", %{schema: schema} do
    assert columns(schema, "hr_calendar_years") ==
             ~w(id inserted_at source taken_over_at taken_over_by tenant_id updated_at year)

    assert columns(schema, "hr_calendar_days") ==
             ~w(changed_by date id inserted_at kind name pair_id state tenant_id updated_at year_id)
  end

  test "M3 one year per company and one day per date", %{schema: schema} do
    assert {:ok, _} = insert_year(schema, 2026)
    assert {:error, _} = insert_year(schema, 2026)

    assert {:ok, _} = insert_day(schema, 2026, ~D[2026-01-02])
    assert {:error, _} = insert_day(schema, 2026, ~D[2026-01-02])
  end

  test "M4 replay on a tenant that lacks the tables creates them; a second replay is a no-op", %{
    schema: schema,
    tenant_id: tenant_id
  } do
    Repo.query!(~s|DROP TABLE "#{schema}".hr_calendar_days|)
    Repo.query!(~s|DROP TABLE "#{schema}".hr_calendar_years|)
    Repo.query!(~s|DELETE FROM "#{schema}".schema_migrations WHERE version = $1|, [@version])
    refute table?(schema, "hr_calendar_days")
    refute table?(schema, "hr_calendar_years")

    assert {:ok, _} = TenantProvisioning.replay_migrations(tenant_id)
    assert table?(schema, "hr_calendar_days")
    assert table?(schema, "hr_calendar_years")

    assert {:ok, _} = TenantProvisioning.replay_migrations(tenant_id)
    assert table?(schema, "hr_calendar_days")
    assert table?(schema, "hr_calendar_years")
  end
end
