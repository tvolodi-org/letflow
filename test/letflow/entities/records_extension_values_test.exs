defmodule Letflow.Entities.RecordsExtensionValuesTest do
  @moduledoc """
  REQ-550 slice I3 (design `docs/design/x-values-on-module-managed-types.md` section 5, decision
  0067 D2): a MODULE write never sets, changes or clears a tenant's `x_` values, and never loses
  them.

    * a module update on a record with `x_` values keeps them byte for byte, and the event
      carries the completed document (design section 5.1 rule 1 and rule 2);
    * an `x_` key in the document a module supplies is dropped, never written (rule 1);
    * an unpinned module delete stores the `x_` values of the locked row (rule 5);
    * a module create applies the default of an ACTIVE extension row and nothing else (rule 2);
    * a module write is never blocked by a tenant field that no longer validates (rule 3);
    * a module write retried with the same key after a tenant edit returns the original
      (design section 5.2);
    * a re-import of an unchanged row that holds `x_` values is `:unchanged` and writes nothing
      (design section 5.2);
    * a managed import REFUSES an `x_` column or key by name (owner choice C3, section 5.3).

  The values route of slice I2b does not exist yet, so a test writes the tenant's values into the
  stored row the way that route will: the row of `entity_record_latest` is the one the completion
  step reads FOR UPDATE.

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.ManagedImport
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Entities.StepSource
  alias Letflow.Entities.TypeExtensions
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.Event
  alias Letflow.Modules.FixtureManaged

  @type_name "fxm_site"
  @actor_id "00000000-0000-0000-0000-0000000000a3"

  setup do
    base = Fx.tenant_case!("req550-i3")
    :ok = Fx.install_managed_fixture!(base.schema)

    %{schema: base.schema, user: base.user}
  end

  # ── helpers ─────────────────────────────────────────────────────────────────────────────────

  defp owner, do: ManagedTypes.owner_for!(FixtureManaged)

  defp create_record(schema, field_values \\ %{"name" => "site one"}) do
    {:ok, %{record: record}} = FixtureManaged.create_record(@type_name, field_values, schema)
    record
  end

  # The values route of slice I2b is not built yet: the tenant's values are written into the
  # stored row the way that route writes them.
  defp put_extension_values(schema, record_id, values) do
    row = Repo.get_by(Latest, [record_id: record_id, entity_type: @type_name], prefix: schema)
    merged = Map.merge(row.field_values, values)

    Repo.update_all(
      from(l in Latest, where: l.record_id == ^record_id),
      [set: [field_values: merged]],
      prefix: schema
    )
  end

  defp stored_values(schema, record_id) do
    Repo.get_by(Latest, [record_id: record_id, entity_type: @type_name], prefix: schema).field_values
  end

  defp last_event_payload(schema, record_id) do
    Repo.one(
      from(e in Event,
        where: e.payload["record_id"] == ^record_id,
        order_by: [desc: e.global_seq],
        limit: 1
      ),
      prefix: schema
    ).payload
  end

  defp event_count(schema), do: Repo.aggregate(Event, :count, prefix: schema)

  defp declare(ctx, name, spec) do
    {:ok, _row} =
      TypeExtensions.create_extension_audited(
        %{"entity_type" => @type_name, "name" => name, "spec" => spec},
        %{user_id: ctx.user.id},
        ctx.schema
      )
  end

  # ── the module write carries the tenant's values ───────────────────────────────────────────

  describe "a module write carries the tenant's x_ values" do
    test "a module update keeps the x_ values byte for byte, and the event carries them", ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      {:ok, %{record: updated}} =
        FixtureManaged.update_record(
          @type_name,
          record.record_id,
          %{"name" => "site two"},
          ctx.schema
        )

      assert updated.field_values == %{"name" => "site two", "x_note" => "tenant value"}

      assert stored_values(ctx.schema, record.record_id) == %{
               "name" => "site two",
               "x_note" => "tenant value"
             }

      assert last_event_payload(ctx.schema, record.record_id)["field_values"] == %{
               "name" => "site two",
               "x_note" => "tenant value"
             }
    end

    test "an x_ key of the body is dropped, the stored value stays", ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      {:ok, %{record: updated}} =
        FixtureManaged.update_record(
          @type_name,
          record.record_id,
          %{"name" => "site two", "x_note" => "attempt"},
          ctx.schema
        )

      assert updated.field_values["x_note"] == "tenant value"
    end

    test "an unpinned module delete stores the x_ values of the record", ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      {:ok, %{record: deleted}} =
        FixtureManaged.delete_record(@type_name, record.record_id, ctx.schema)

      assert deleted.deleted
      assert deleted.field_values["x_note"] == "tenant value"
      assert stored_values(ctx.schema, record.record_id)["x_note"] == "tenant value"
    end

    test "a module create applies the default of an active extension row and nothing else", ctx do
      declare(ctx, "x_kind", %{"type" => "string", "default" => "default value"})

      record = create_record(ctx.schema)

      assert record.field_values == %{"name" => "site one", "x_kind" => "default value"}
    end

    test "a module create applies no value of a retired extension row", ctx do
      {:ok, row} =
        TypeExtensions.create_extension_audited(
          %{
            "entity_type" => @type_name,
            "name" => "x_kind",
            "spec" => %{"type" => "string", "default" => "v"}
          },
          %{user_id: ctx.user.id},
          ctx.schema
        )

      {:ok, _retired} =
        TypeExtensions.retire_extension_audited(row.id, %{user_id: ctx.user.id}, ctx.schema)

      record = create_record(ctx.schema)

      refute Map.has_key?(record.field_values, "x_kind")
    end

    test "a module write is not blocked by an x_ value that no longer validates", ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "not an integer"})

      declare(ctx, "x_note", %{"type" => "integer", "min" => 1, "max" => 5})

      {:ok, %{record: updated}} =
        FixtureManaged.update_record(
          @type_name,
          record.record_id,
          %{"name" => "site two"},
          ctx.schema
        )

      assert updated.field_values["x_note"] == "not an integer"
    end

    test "a command_multi line of a module write carries the x_ values", ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      task_id = Ecto.UUID.generate()

      source =
        struct!(StepSource, %{
          kind: "process_step",
          instance_id: Ecto.UUID.generate(),
          task_id: task_id,
          node_id: "approve_site",
          definition_id: Ecto.UUID.generate(),
          definition_version: "3",
          line_index: 0,
          activator_id: Ecto.UUID.generate()
        })

      command = %{
        kind: :update,
        entity_type: @type_name,
        record_id: record.record_id,
        expected_last_event_global_seq: record.last_event_global_seq,
        field_values: %{"name" => "site two"},
        actor_id: @actor_id,
        source: source
      }

      assert {:ok, multi} = Records.command_multi(command, ctx.schema, owner())
      assert {:ok, _changes} = Repo.transaction(multi)

      assert stored_values(ctx.schema, record.record_id) == %{
               "name" => "site two",
               "x_note" => "tenant value"
             }
    end
  end

  # ── the replay ignores the x_ keys ──────────────────────────────────────────────────────────

  describe "the replay of a module write ignores the x_ keys" do
    test "a module write retried with the same key after a tenant edit returns the original",
         ctx do
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "one"})

      attrs = %{
        entity_type: @type_name,
        record_id: record.record_id,
        field_values: %{"name" => "site two"},
        actor_id: @actor_id,
        idempotency_key: Ecto.UUID.generate()
      }

      assert {:ok, %{record: first}} = Records.update_record(attrs, ctx.schema, owner())

      # the tenant edits the value AFTER the module write
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "two"})

      assert {:ok, %{record: replay, is_duplicate: true}} =
               Records.update_record(attrs, ctx.schema, owner())

      assert replay.last_event_global_seq == first.last_event_global_seq
      assert event_count(ctx.schema) == 2
    end

    test "a re-import of an unchanged row that holds x_ values writes nothing", ctx do
      attrs = %{
        entity_type: @type_name,
        external_ref: %{"system" => "req550", "id" => "row one"},
        field_values: %{"name" => "site one"},
        actor_id: @actor_id,
        idempotency_key: Ecto.UUID.generate()
      }

      assert {:ok, %{outcome: :created, record: record}} =
               Records.upsert_record_by_external_ref(attrs, ctx.schema, owner())

      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "one"})
      before = event_count(ctx.schema)

      assert {:ok, %{outcome: :unchanged}} =
               Records.upsert_record_by_external_ref(attrs, ctx.schema, owner())

      assert event_count(ctx.schema) == before
      assert stored_values(ctx.schema, record.record_id)["x_note"] == "one"
    end
  end

  # ── the import refuses an x_ column or key ─────────────────────────────────────────────────

  describe "a managed import refuses an x_ column or key by name" do
    test "a row that names an x_ key is refused and nothing is written", ctx do
      entry = %{
        "record_id" => "row one",
        "external_ref" => %{"system" => "req550", "id" => "row one"},
        "field_values" => %{"name" => "site one", "x_note" => "value"}
      }

      before = event_count(ctx.schema)

      assert {:ok, [result]} =
               ManagedImport.run(
                 "fixture_managed",
                 [entry],
                 @type_name,
                 @actor_id,
                 Ecto.UUID.generate(),
                 MapSet.new(),
                 ctx.schema,
                 false
               )

      assert {:error, "row one", {:error, {:extension_key_refused, "x_note"}}} = result
      assert event_count(ctx.schema) == before
    end

    test "a row without an x_ key reaches the module's own function", ctx do
      entry = %{
        "record_id" => "row one",
        "external_ref" => %{"system" => "req550", "id" => "row one"},
        "field_values" => %{"name" => "site one"}
      }

      assert {:ok, [_result]} =
               ManagedImport.run(
                 "fixture_managed",
                 [entry],
                 @type_name,
                 @actor_id,
                 Ecto.UUID.generate(),
                 MapSet.new(),
                 ctx.schema,
                 false
               )
    end
  end
end
