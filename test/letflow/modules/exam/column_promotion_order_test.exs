defmodule Letflow.Modules.Exam.ColumnPromotionOrderTest do
  @moduledoc """
  T-5823, failure (2): "on an installed exam tenant in tests, the column promotions of the
  child entity types fail at install because the parent tables `entity_exam` and `entity_session`
  do not exist (logged by `ensure_column_promotions/2`)".

  ## What the platform's own contract is

  `priv/modules/exam/README.md`'s own "ACTIVATION/PROMOTION ORDER IS A DAG, AND GETTING IT WRONG
  FAILS OPAQUELY" section states it: a per-entity-type table carries a `REFERENCES` clause for
  EVERY `fk_def` its entity type declares, so every FK target's table must exist before the
  referencing table is created, or Postgres fails with an opaque `42P01`. The platform's own
  install-time helper implements that contract -- `Letflow.Modules.EntityActivation
  .activate_and_promote/3` walks the names in the caller's FK-DAG order and PROMOTES each type
  (which creates its table) before the next type is activated.

  ## What this file proves

  1. The reported failure reproduces: the same install, with the types activated in the order
     `Letflow.ExamFixtures.activate_exam_definitions_after_pack_install!/1` activates them (the
     six runtime types BEFORE the authoring ones), leaves every child type's column promotion
     at `ddl_failed`, because the parent tables (`entity_session`, `entity_exam`) were never
     created -- nothing promotes the parents in that order.
  2. The cause is the ORDER, not the platform's DDL: the very same install, with the types
     activated AND promoted in the FK-DAG order the README prescribes, promotes every type and
     creates the real Postgres foreign key.

  So the failure is an artefact of the TEST FIXTURE's activation order, not of the product:
  `Letflow.ExamFixtures.activate_exam_definitions_after_pack_install!/1` activates the exam types
  in a non-DAG order and never promotes them. Nothing in the product's own install path does
  that.

  The one place where the PLATFORM hands a non-DAG order to the table creator on its own is
  `Letflow.Modules.EnsureSeeds.run/5` (the upgrade/repair step): it hands the exam manifest's
  `manages_entity_types` to `EntityActivation.ensure_promoted/2`, and that list was ALPHABETICAL
  -- so `entity_certificate` was created before `entity_session` and the repair failed with the
  same 42P01. `EntityActivation`'s own moduledoc states the rule ("the order is pack content,
  not computed here"), so the order belongs to the module: T-5823 puts the exam manifest's list
  into the FK-DAG order (the pack document's own order), and the third test below proves the
  platform's repair step then creates every table and the real foreign key.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import ExUnit.CaptureLog

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.Definitions
  alias Letflow.Entities.EventTypes
  alias Letflow.Modules.EntityActivation
  alias Letflow.Modules.Exam
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.ColumnPromotion

  # The FK DAG's topological order over the seventeen packed documents' own
  # `foreign_keys` (priv/modules/exam/README.md's own table).
  @dag_order ~w(
    category tag exam
    question exam_section
    answer_option question_tag exam_question_rule
    exam_question_rule_tag exam_manual_question
    session session_question session_answer session_event session_question_score
    certificate exam_assignment
  )

  # The order `Letflow.ExamFixtures.activate_exam_definitions_after_pack_install!/1` activates
  # them in: the six runtime/result types first, the authoring types after. `session_question`
  # (an FK target of `session` and `question`) is activated before either of them.
  @fixture_order ~w(
    session session_question session_answer session_event session_question_score certificate
    exam question answer_option exam_question_rule exam_manual_question category
  )

  defp installed_tenant do
    fixture =
      TenantFixture.provisioned_tenant!(
        slug_prefix: "t5823-exam-promotion-order",
        display_name: "T-5823 Exam Promotion Order Test Tenant"
      )

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^fixture.tenant_id))

      Repo.delete_all(
        from(b in SolutionPackArtefactBase, where: b.tenant_id == ^fixture.tenant_id)
      )

      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^fixture.tenant_id))
    end)

    {:ok, _seeded} = EventTypes.seed!(fixture.schema_name)
    actor_id = Ecto.UUID.generate()

    assert {:ok, _tenant_module} =
             Installs.install("exam", actor_id,
               prefix: fixture.schema_name,
               rationale: "test: T-5823"
             )

    %{tenant_id: fixture.tenant_id, schema_name: fixture.schema_name, actor_id: actor_id}
  end

  defp promotions(tenant_id, entity_type) do
    Repo.all(
      from(p in ColumnPromotion,
        where: p.tenant_id == ^tenant_id and p.entity_type == ^entity_type,
        order_by: p.attribute
      )
    )
  end

  defp table_exists?(schema, entity_type) do
    {:ok, table} = TenantProvisioning.table_name_for_entity_type(entity_type)
    TenantProvisioning.entity_table_exists?(schema, table)
  end

  # The real Postgres foreign key of a promoted column, read from pg_constraint.
  defp foreign_key_target(schema, table, column) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT c.confrelid::regclass::text
        FROM pg_constraint c
        JOIN pg_class t ON t.oid = c.conrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace
        WHERE n.nspname = $1 AND t.relname = $2
          AND c.contype = 'f'
          AND (SELECT attname FROM pg_attribute
               WHERE attrelid = c.conrelid AND attnum = c.conkey[1]) = $3
        """,
        [schema, table, column]
      )

    case rows do
      [[target]] -> target
      [] -> nil
    end
  end

  describe "failure (2) -- the column promotion of a child entity type whose parent's table is missing" do
    test "reproduces: the child type's promotion fails and the parent table does not exist" do
      %{tenant_id: tenant_id, schema_name: schema, actor_id: actor_id} = installed_tenant()

      # `session_question` declares the constraint uq_session_question_session_id_question_id
      # over its FK columns, so its activation triggers the platform's own column promotion
      # (Letflow.Entities.Definitions.ensure_column_promotions/2) -- which creates the table,
      # and the table's REFERENCES clauses name the parents' tables.
      log =
        capture_log(fn ->
          for entity_type <- @fixture_order do
            assert {:ok, _activated} =
                     Definitions.activate_definition(entity_type, actor_id, "T-5823", schema)
          end
        end)

      # The platform's own log line of the reported failure.
      assert log =~ "ensure_column_promotions/2: run_column_promotion/1 failed"
      assert log =~ "entity_session"

      rows = promotions(tenant_id, "session_question")

      assert rows != []

      # The promotion never reached "ddl_applied": the DDL error aborted the
      # transaction that carries the status write (Letflow.TenantProvisioning's
      # own mark_ddl_failed_and_return/3 comment says so), so the row is left
      # at "pending" -- the retryable state the promotion lifecycle names.
      assert Enum.all?(rows, &(&1.status == "pending")),
             "expected every session_question promotion to be left pending, got: #{inspect(rows)}"

      # The parents' tables were never created: nothing in this order promotes them.
      refute table_exists?(schema, "session")
      refute table_exists?(schema, "question")
      refute table_exists?(schema, "session_question")
    end
  end

  describe "the same install, activated and promoted in the FK-DAG order" do
    test "every type's promotion succeeds and the foreign key is a real Postgres constraint" do
      %{tenant_id: tenant_id, schema_name: schema, actor_id: actor_id} = installed_tenant()

      for entity_type <- @dag_order do
        assert {:ok, _activated} =
                 Definitions.activate_definition(entity_type, actor_id, "T-5823", schema)
      end

      # The platform's own repair step, given the FK-DAG order (the contract the README
      # states and `EntityActivation.activate_and_promote/3` implements for the eight
      # modules that use it).
      assert {:ok, _created} = EntityActivation.ensure_promoted(schema, @dag_order)

      for entity_type <- @dag_order do
        rows = promotions(tenant_id, entity_type)

        assert Enum.all?(rows, &(&1.status == "ddl_applied")),
               "expected every #{entity_type} promotion to be applied, got: #{inspect(rows)}"
      end

      assert table_exists?(schema, "session")
      assert table_exists?(schema, "question")
      assert table_exists?(schema, "session_question")

      # The FK is a real Postgres constraint, not a name in a JSON blob.
      assert foreign_key_target(schema, "entity_session_question", "session_id") ==
               "#{schema}.entity_session"
    end
  end

  describe "the platform's own repair step, given the order the exam manifest itself carries" do
    test "creates every per-entity-type table and the real foreign key" do
      %{schema_name: schema, actor_id: actor_id} = installed_tenant()

      for entity_type <- @dag_order do
        assert {:ok, _activated} =
                 Definitions.activate_definition(entity_type, actor_id, "T-5823", schema)
      end

      # `Letflow.Modules.EnsureSeeds.run/5` (the platform's own upgrade/repair
      # step) hands the manifest's `manages_entity_types` to this call, so the
      # ORDER of that list is the order the tables are created in. It is the
      # FK-DAG order (T-5823) -- with an alphabetical one the step created
      # `entity_certificate` before `entity_session` and failed with 42P01.
      assert {:ok, _created} =
               EntityActivation.ensure_promoted(schema, Exam.manifest().manages_entity_types)

      for entity_type <- @dag_order do
        assert table_exists?(schema, entity_type),
               "expected the per-entity-type table of #{entity_type} to exist"
      end

      assert foreign_key_target(schema, "entity_session_question", "session_id") ==
               "#{schema}.entity_session"
    end
  end
end
