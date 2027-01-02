defmodule Letflow.Entities.Record.GeneratedColumnWriteTest do
  @moduledoc """
  T-5823: a `:localized_text` field's per-locale columns are `GENERATED ALWAYS AS (...) STORED`
  in the per-entity-type table -- Postgres computes them from the row's own `field_values`.
  A write that NAMES such a column is refused by Postgres ("cannot insert a non-DEFAULT value
  into column \"title_kk\""), so the two write paths that populate the per-entity-type table
  must never name them:

    * `Letflow.Entities.Record.Projector` -- the backfill that populates a freshly created
      per-entity-type table (`insert_entity_table_row/4`);
    * `Letflow.Entities.Record.LiveProjection` -- the live dual write of every later create /
      update (`write_entity_table_row/3`).

  ## The defect this closes (red proof, on the unmodified tree)

  A per-entity-type table is created by `Letflow.TenantProvisioning.ensure_entity_table/2` the
  first time one of its columns is promoted; the creation carries the entity type's FULL
  promoted-column set, `DDL.localized_text_column_specs/1`'s per-locale generated columns
  included. The backfill that follows (`Letflow.Entities.Record.Projector.rebuild_projection/2`)
  then wrote EVERY promoted column by name -- the generated ones included -- and Postgres
  refused the whole backfill. The refusal surfaced as `run_column_promotion/1` returning
  `{:error, {:ddl_failed, %Postgrex.Error{}}}` ("cannot insert a non-DEFAULT value into column
  \"title_kk\"") for every entity type carrying a `:localized_text` field: the exam module's
  `exam`, `question`, `category` and `answer_option` among them. A tenant that already holds
  records of such a type could never get its per-entity-type table created.

  The same refusal reached the live dual write, so a record write of a type whose per-entity-type
  table exists failed the same way -- the generated column has to be left to Postgres in BOTH
  write paths.

  A minimal hand-built definition with a single `%{type: :localized_text, locales: ["en"]}` field
  reproduces it identically (the same note `priv/modules/exam/README.md`'s own KNOWN BLOCKER
  section records for the sibling ISS-0624 defect), so this file does not install the exam pack:
  it proves the defect of the two write paths themselves.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Entities.Definitions
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.Tenant
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.ColumnPromotion
  alias Letflow.TenantProvisioning.Registration
  alias Letflow.Test.SandboxAutoMode

  import Ecto.Query

  # ---------------------------------------------------------------------------------
  # Fixtures -- the same shape `test/letflow/tenant_provisioning/column_promotion_test.exs`
  # uses: real DDL, `teardown: false`, and an own `on_exit/1` that drops the schema, clears
  # the global `entity_column_promotions` rows (they carry a FK to `tenants`) and restores the
  # sandbox mode.
  # ---------------------------------------------------------------------------------

  defp drop_schema!(schema_name) do
    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{schema_name}" CASCADE))
  end

  defp provisioned_tenant do
    SandboxAutoMode.provision!(Letflow.Repo, fn ->
      %{tenant_id: tenant_id, schema_name: schema_name} =
        TenantFixture.provisioned_tenant!(
          slug_prefix: "t5823-generated-column",
          display_name: "T-5823 Generated Column Test Tenant",
          teardown: false
        )

      on_exit(fn ->
        # The on_exit callback runs in its own process, so the sandbox mode is
        # entered through the helper the checker requires (an inline
        # `Sandbox.mode(_, :auto)` outside its frozen allowlist fails the build).
        SandboxAutoMode.enter_auto_mode!(Letflow.Repo)

        case TenantProvisioning.schema_name_for_tenant(tenant_id) do
          {:ok, schema_name} -> drop_schema!(schema_name)
          {:error, :invalid_tenant_id} -> :ok
        end

        Repo.delete_all(from(r in Registration, where: r.tenant_id == ^tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^tenant_id))
        Repo.delete_all(from(t in Tenant, where: t.id == ^tenant_id))

        SandboxAutoMode.exit_auto_mode!(Letflow.Repo)
      end)

      assert {:ok, _seed_result} = EventTypes.seed!(schema_name)

      %{tenant_id: tenant_id, schema_name: schema_name}
    end)
  end

  # A minimal entity type carrying ONE `:localized_text` field -- the shape of the exam
  # module's `exam.title` (REQ-301's own field type). The per-locale columns it promotes are
  # `title_kk`, `title_ru` and `title_en`.
  defp create_active_definition!(schema) do
    definition = %{
      name: "note",
      display_name: "Note",
      fields: [
        %{
          name: "title",
          type: :localized_text,
          locales: ["kk", "ru", "en"],
          search_strategy: :plain,
          queried: true,
          required: true
        },
        %{name: "status", type: :string, queried: true}
      ]
    }

    assert {:ok, entity_definition} =
             Definitions.create_definition(
               %{definition: definition, created_by: Ecto.UUID.generate()},
               schema
             )

    assert {:ok, activated} =
             Definitions.activate_definition(
               entity_definition.name,
               Ecto.UUID.generate(),
               "go-live",
               schema
             )

    activated
  end

  defp create_record!(schema, field_values) do
    attrs = %{
      entity_type: "note",
      field_values: field_values,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    assert {:ok, %{record: record}} = Records.create_record(attrs, schema)
    record
  end

  defp entity_table_row(schema, table_name, record_id, column_name) do
    sql =
      "SELECT \"#{column_name}\" FROM \"#{schema}\".\"#{table_name}\" WHERE record_id = ($1::text)::uuid"

    case Repo.query!(sql, [record_id]) do
      %Postgrex.Result{rows: [[value]]} -> value
      %Postgrex.Result{rows: []} -> :no_row
    end
  end

  # ---------------------------------------------------------------------------------
  # Failure (1) -- the backfill of a per-entity-type table that already has rows.
  # ---------------------------------------------------------------------------------

  describe "backfill of a per-entity-type table whose type carries a :localized_text field" do
    test "run_column_promotion/1 creates the table and backfills the existing rows (generated columns left to Postgres)" do
      %{tenant_id: tenant_id, schema_name: schema} = provisioned_tenant()

      create_active_definition!(schema)

      # A record of this type ALREADY exists -- the exam rows of the reported failure.
      record =
        create_record!(schema, %{
          "title" => %{"kk" => "on bir", "ru" => "один"},
          "status" => "draft"
        })

      assert {:ok, table_name} = TenantProvisioning.table_name_for_entity_type("note")
      refute TenantProvisioning.entity_table_exists?(schema, table_name)

      # The promotion creates the table (carrying the FULL promoted-column set, the
      # per-locale generated columns included) and backfills it from the existing rows.
      assert {:ok, [row]} =
               TenantProvisioning.register_column_promotion(
                 "note",
                 "title_kk",
                 %{
                   pg_type: "text",
                   nullable: true,
                   generated_as: ~s{field_values->'title'->>'kk'}
                 },
                 [tenant_id]
               )

      assert {:ok, %ColumnPromotion{status: "ddl_applied"}} =
               TenantProvisioning.run_column_promotion(row.id)

      assert TenantProvisioning.entity_table_exists?(schema, table_name)

      # The backfilled row carries the values Postgres computed for the generated columns.
      assert entity_table_row(schema, table_name, record.record_id, "title_kk") == "on bir"
      assert entity_table_row(schema, table_name, record.record_id, "title_ru") == "один"
      assert entity_table_row(schema, table_name, record.record_id, "status") == "draft"
    end
  end

  # ---------------------------------------------------------------------------------
  # The live dual write -- the same generated columns, on every later write.
  # ---------------------------------------------------------------------------------

  describe "live dual write into a per-entity-type table whose type carries a :localized_text field" do
    test "a record write of a type whose table exists succeeds (generated columns left to Postgres)" do
      %{tenant_id: tenant_id, schema_name: schema} = provisioned_tenant()

      create_active_definition!(schema)

      # The table exists already (created while the type held no rows): the
      # ordinary promotion of "status" creates it, carrying the FULL
      # promoted-column set -- the per-locale generated columns included.
      assert {:ok, [status_row]} =
               TenantProvisioning.register_column_promotion(
                 "note",
                 "status",
                 %{pg_type: "text", nullable: true},
                 [tenant_id]
               )

      assert {:ok, %ColumnPromotion{status: "ddl_applied"}} =
               TenantProvisioning.run_column_promotion(status_row.id)

      # The generated column's own promotion is registered too (it is what a
      # later locale or definition version adds through ALTER TABLE).
      assert {:ok, [generated_row]} =
               TenantProvisioning.register_column_promotion(
                 "note",
                 "title_kk",
                 %{
                   pg_type: "text",
                   nullable: true,
                   generated_as: ~s{field_values->'title'->>'kk'}
                 },
                 [tenant_id]
               )

      assert {:ok, %ColumnPromotion{status: "ddl_applied"}} =
               TenantProvisioning.run_column_promotion(generated_row.id)

      record = create_record!(schema, %{"title" => %{"kk" => "eki"}, "status" => "draft"})

      assert {:ok, table_name} = TenantProvisioning.table_name_for_entity_type("note")
      assert entity_table_row(schema, table_name, record.record_id, "title_kk") == "eki"
      assert entity_table_row(schema, table_name, record.record_id, "status") == "draft"
    end
  end
end
