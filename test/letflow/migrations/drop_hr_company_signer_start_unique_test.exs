defmodule Letflow.Migrations.DropHrCompanySignerStartUniqueTest do
  @moduledoc """
  T-5366: tenant migration 20261229000001 drops the unique (company, start) of the promoted table of
  `hr_company_signer` in a tenant that already has it, and does nothing in a tenant without the table.
  """

  use Letflow.DataCase, async: false

  alias Letflow.TenantFixture

  @version 20_261_229_000_001
  @migration Letflow.Repo.Migrations.DropHrCompanySignerStartUnique
  @file_name "20261229000001_drop_hr_company_signer_start_unique.exs"

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t5366m")

    unless Code.ensure_loaded?(@migration) do
      Code.require_file(Path.join([:code.priv_dir(:letflow), "repo", "migrations", @file_name]))
    end

    {:ok, s: t.schema_name}
  end

  defp up(schema) do
    Ecto.Migrator.run(Repo, [{@version, @migration}], :down,
      all: true,
      prefix: schema,
      log: false
    )

    Ecto.Migrator.run(Repo, [{@version, @migration}], :up, all: true, prefix: schema, log: false)
  end

  defp constraints(schema) do
    Repo.query!(
      "SELECT constraint_name FROM information_schema.table_constraints " <>
        "WHERE constraint_schema = $1 AND constraint_name = 'uq_hr_company_signer_from'",
      [schema]
    ).rows
  end

  test "a tenant with the old constraint loses it", %{s: s} do
    Repo.query!(
      ~s|CREATE TABLE "#{s}".entity_hr_company_signer (legal_entity_id text, valid_from date, | <>
        ~s|CONSTRAINT uq_hr_company_signer_from UNIQUE (legal_entity_id, valid_from))|
    )

    assert constraints(s) == [["uq_hr_company_signer_from"]]
    up(s)
    assert constraints(s) == []
  end

  test "a tenant without the table is left alone", %{s: s} do
    up(s)
    assert constraints(s) == []
  end
end
