defmodule Letflow.AddStandardVersionToOfficialFormTemplatesTest do
  @moduledoc """
  T-5158 (REQ-944 part 1, SR-23): `official_form_templates.standard_version` (MG1-MG5).
  Raw SQL against a provisioned tenant, so the migration, the CHECK and the trigger are what is judged.
  """
  use Letflow.DataCase, async: false

  import Letflow.DocumentSqlFixture

  alias Letflow.{Repo, TenantProvisioning}
  alias Letflow.Repo.Migrations.AddStandardVersionToOfficialFormTemplates, as: Mig

  @version 20_261_223_000_001
  @alice "0d5f6f55-5a3c-4b2e-9a27-6a7d7a4a1c11"
  @hash String.duplicate("b", 64)

  setup do
    %{schema_name: schema, tenant_id: tenant_id} = provisioned_tenant!("t5158-mig")
    %{schema: schema, tenant_id: tenant_id, t: table(schema, "official_form_templates")}
  end

  defp insert!(ctx, version_no, extra_cols \\ "", extra_vals \\ "") do
    id = Ecto.UUID.generate()

    exec!(
      """
      INSERT INTO #{ctx.t}
        (id, tenant_id, form_id, locale, version_no, status, content, byte_size, sha256, summary,
         created_by, inserted_at, updated_at#{extra_cols})
      VALUES ($1::uuid, $2::uuid, 'z2', 'ru', $3, 'draft', 'abc'::bytea, 3, $4, '{}'::jsonb,
         $5::uuid, now(), now()#{extra_vals})
      """,
      [id, ctx.tenant_id, version_no, String.duplicate("a", 64), @alice]
    )

    id
  end

  defp standard_version(ctx, id) do
    %{rows: [[v]]} =
      exec!("SELECT standard_version FROM #{ctx.t} WHERE id = $1::uuid", [id])

    v
  end

  test "MG1 registered last in the manifest; the column exists with default 'unknown'", ctx do
    # T-5365 CreateOfficialFormConstants appends after it
    assert {@version, Mig} = Enum.at(TenantProvisioning.tenant_scoped_migrations(), -2)

    %{rows: [[default, nullable]]} =
      exec!(
        """
        SELECT column_default, is_nullable FROM information_schema.columns
        WHERE table_schema = $1 AND table_name = 'official_form_templates' AND column_name = 'standard_version'
        """,
        [ctx.schema]
      )

    assert default =~ "unknown"
    assert nullable == "NO"
    assert standard_version(ctx, insert!(ctx, 1)) == "unknown"
  end

  test "MG2 a row from before the migration reads 'unknown'; a row after reads the hash", ctx do
    assert :ok = Ecto.Migrator.down(Repo, @version, Mig, prefix: ctx.schema, log: false)
    old = insert!(ctx, 1)
    assert :ok = Ecto.Migrator.up(Repo, @version, Mig, prefix: ctx.schema, log: false)

    assert standard_version(ctx, old) == "unknown"

    new = insert!(ctx, 2, ", standard_version", ", '#{@hash}'")
    assert standard_version(ctx, new) == @hash
  end

  test "MG3 the CHECK refuses a bad value and allows 'unknown' and a lower-case 64-hex", ctx do
    for bad <- ["ABC", String.duplicate("a", 63), String.duplicate("A", 64), ""] do
      assert {:refused, %Postgrex.Error{postgres: %{code: :check_violation}}} =
               attempt(
                 """
                 INSERT INTO #{ctx.t}
                   (id, tenant_id, form_id, locale, version_no, status, content, byte_size, sha256, summary,
                    created_by, inserted_at, updated_at, standard_version)
                 VALUES ($1::uuid, $2::uuid, 'z2', 'ru', 9, 'draft', 'abc'::bytea, 3, $3, '{}'::jsonb,
                    $4::uuid, now(), now(), $5)
                 """,
                 [Ecto.UUID.generate(), ctx.tenant_id, String.duplicate("a", 64), @alice, bad]
               )
    end

    assert standard_version(ctx, insert!(ctx, 3, ", standard_version", ", 'unknown'")) ==
             "unknown"

    assert standard_version(ctx, insert!(ctx, 4, ", standard_version", ", '#{@hash}'")) == @hash
  end

  test "MG4 the trigger refuses a change of standard_version in a transition", ctx do
    id = insert!(ctx, 1, ", standard_version", ", '#{@hash}'")

    assert {:refused, %Postgrex.Error{postgres: %{code: :restrict_violation}}} =
             attempt(
               """
               UPDATE #{ctx.t}
                  SET status = 'active', activated_by = $2::uuid, activated_at = now(),
                      standard_version = 'unknown'
                WHERE id = $1::uuid
               """,
               [id, @alice]
             )

    assert standard_version(ctx, id) == @hash
  end

  test "MG5 down then up is clean in a tenant schema; the public schema is untouched", ctx do
    assert :ok = Ecto.Migrator.down(Repo, @version, Mig, prefix: ctx.schema, log: false)

    %{rows: rows} =
      exec!(
        "SELECT 1 FROM information_schema.columns WHERE table_schema = $1 AND table_name = 'official_form_templates' AND column_name = 'standard_version'",
        [ctx.schema]
      )

    assert rows == []
    assert :ok = Ecto.Migrator.up(Repo, @version, Mig, prefix: ctx.schema, log: false)
    assert standard_version(ctx, insert!(ctx, 1)) == "unknown"

    %{rows: [[n]]} =
      exec!(
        "SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND column_name = 'standard_version'"
      )

    assert n == 0
  end
end
