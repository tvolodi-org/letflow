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
  alias Letflow.Entities.EntityTypeExtension
  alias Letflow.Entities.HandlerContext
  alias Letflow.Entities.HandlerWrites
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Entities.StepSource
  alias Letflow.Entities.TypeExtensions
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.Event
  alias Letflow.Modules.FixtureManaged
  alias Letflow.Routers.Entities.RecordImport
  alias Letflow.TenantProvisioning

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

  defp create_record(schema, entity_type, field_values) do
    {:ok, %{record: record}} = FixtureManaged.create_record(entity_type, field_values, schema)
    record
  end

  # A tenant that held the `x_` rows BEFORE its type was closed (design section 6.1): the rows
  # stay in the tenant's schema, but the layer does not manage them any more.
  defp insert_extension_row(ctx, entity_type, name, spec) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(ctx.schema)

    Repo.insert(
      %EntityTypeExtension{
        tenant_id: tenant_id,
        entity_type: entity_type,
        kind: "field",
        name: name,
        spec: spec,
        position: 1,
        status: "active"
      },
      prefix: ctx.schema
    )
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
    last_event(schema, record_id).payload
  end

  defp last_event(schema, _record_id) do
    Repo.one(
      from(e in Event,
        where: e.event_type == "ENTITY_RECORD_UPDATED",
        order_by: [desc: e.global_seq],
        limit: 1
      ),
      prefix: schema
    )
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

    test "a module create applies no default of a CLOSED type", ctx do
      # `fxm_uom` is the closed type of the fixture module (`:non_extensible_entity_types`,
      # REQ-550 slice I6). A tenant that held the row before the type was closed keeps the row
      # in its schema, but the layer does not manage it any more -- so the platform must not
      # write its default either (design section 6.1).
      insert_extension_row(ctx, "fxm_uom", "x_kind", %{"type" => "string", "default" => "closed"})

      refute TypeExtensions.extensible_type?("fxm_uom", ctx.schema)
      assert TypeExtensions.active_defaults("fxm_uom", ctx.schema) == %{}

      record = create_record(ctx.schema, "fxm_uom", %{"name" => "unit one"})

      refute Map.has_key?(record.field_values, "x_kind")
    end

    test "a command_multi line keeps the values written after the line was built", ctx do
      # The design's race (section 5.1): the values are committed between the module's read and
      # its write. The completion step reads the LOCKED row inside the transaction, so the new
      # value survives; a write that took the document from the pre-transaction read would store
      # the old one (or none).
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "before"})

      source =
        struct!(StepSource, %{
          kind: "process_step",
          instance_id: Ecto.UUID.generate(),
          task_id: Ecto.UUID.generate(),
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

      # the tenant writes AFTER the line was built and BEFORE the transaction runs
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "after"})

      assert {:ok, _changes} = Repo.transaction(multi)

      assert stored_values(ctx.schema, record.record_id) == %{
               "name" => "site two",
               "x_note" => "after"
             }
    end

    test "a module write of a record with a large x_ value stays updatable", ctx do
      # The module's own cap is measured without the `x_` portion (design section 5.1 rule 4),
      # and the completed document is stored as an oversized payload (the event store keeps it
      # beside the event when it is over 4096 bytes).
      record = create_record(ctx.schema)
      big = String.duplicate("v", 300_000)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => big})

      {:ok, %{record: updated}} =
        FixtureManaged.update_record(
          @type_name,
          record.record_id,
          %{"name" => "site two"},
          ctx.schema
        )

      assert updated.field_values["x_note"] == big
      assert stored_values(ctx.schema, record.record_id)["x_note"] == big

      # the completed document is over 4096 bytes, so the event carries a reference and the
      # payload itself is stored beside it
      event = last_event(ctx.schema, record.record_id)
      assert %{"$ref" => _ref} = event.payload

      stored =
        Repo.one(
          from(p in Letflow.EventStore.StoredPayload, where: p.event_id == ^event.event_id),
          prefix: ctx.schema
        )

      assert stored.payload["field_values"]["x_note"] == big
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

    test "a command_multi line that carries the stored x_ keys passes validation", ctx do
      # The handler update sends the WHOLE document back: the stored `x_` keys are in the line's
      # `field_values` (`lib/letflow/entities/handler_writes.ex::build_update` merges them in),
      # and the module definition refuses unknown keys. The drop of section 5.1 is what keeps the
      # write valid: without it the line is refused and every posting of a record that holds a
      # tenant value fails.
      record = create_record(ctx.schema)
      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      source =
        struct!(StepSource, %{
          kind: "process_step",
          instance_id: Ecto.UUID.generate(),
          task_id: Ecto.UUID.generate(),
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
        field_values: %{"name" => "site two", "x_note" => "tenant value"},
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

    test "an upsert whose body carries an x_ key drops it and keeps the stored value", ctx do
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

      # the re-import sends the whole document back, with the tenant's key in it
      changed = %{
        attrs
        | field_values: %{"name" => "site two", "x_note" => "attempt"},
          idempotency_key: Ecto.UUID.generate()
      }

      assert {:ok, %{outcome: :updated, record: updated}} =
               Records.upsert_record_by_external_ref(changed, ctx.schema, owner())

      assert updated.field_values["x_note"] == "one"

      assert stored_values(ctx.schema, record.record_id) == %{
               "name" => "site two",
               "x_note" => "one"
             }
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

      # the row really went through the module's own function (it was not refused)
      assert {:ok, %{outcome: :created, record_id: record_id}} = result
      assert is_binary(record_id)
    end

    test "a row without an x_ key keeps the stored x_ values of the record", ctx do
      # the record the row names already exists and holds a tenant value
      {:ok, %{record: record}} =
        Records.upsert_record_by_external_ref(
          %{
            entity_type: @type_name,
            external_ref: %{"system" => "req550", "id" => "row one"},
            field_values: %{"name" => "site one"},
            actor_id: @actor_id,
            idempotency_key: Ecto.UUID.generate()
          },
          ctx.schema,
          owner()
        )

      put_extension_values(ctx.schema, record.record_id, %{"x_note" => "tenant value"})

      entry = %{
        "record_id" => "row one",
        "external_ref" => %{"system" => "req550", "id" => "row one"},
        "field_values" => %{"name" => "site one"}
      }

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

      # the row's own values did not change, so the upsert writes nothing (design section 5.2:
      # the `:unchanged` comparison of a module upsert drops the `x_` keys from both sides)
      assert {:ok, %{outcome: :unchanged, record_id: record_id}} = result
      assert record_id == record.record_id
      assert stored_values(ctx.schema, record_id)["x_note"] == "tenant value"
    end

    test "the refusal is rendered by name in the answer of the route", _ctx do
      # Owner choice C3: the refusal names the column the clerk has to fix (design section 5.3).
      assert RecordImport.import_reason_json({:extension_key_refused, "x_note"}) == %{
               "type" => "extension_key_refused",
               "header" => "x_note"
             }
    end
  end

  # ── a handler write refuses an x_ key by name ────────────────────────────────────────────────

  describe "a handler write refuses an x_ key by name" do
    test "a create document that names an x_ key is refused with the name", ctx do
      handler_ctx = handler_context(ctx)

      Process.put({HandlerWrites, :call}, %{ctx: handler_ctx, produced: []})

      assert HandlerWrites.create(Ecto.Multi.new(), handler_ctx, %{
               entity_type: @type_name,
               field_values: %{"name" => "site one", "x_note" => "value"}
             }) == {:error, {:extension_key_refused, "x_note"}}

      assert HandlerWrites.update(Ecto.Multi.new(), handler_ctx, %{
               entity_type: @type_name,
               record_id: Ecto.UUID.generate(),
               expect: %{},
               set: %{"x_note" => "value"}
             }) == {:error, {:extension_key_refused, "x_note"}}
    after
      Process.delete({HandlerWrites, :call})
    end

    test "a create document without an x_ key is not refused", ctx do
      handler_ctx = handler_context(ctx)

      Process.put({HandlerWrites, :call}, %{ctx: handler_ctx, produced: []})

      # the target is not registered here, so the refusal that comes is that one, not the
      # x_ refusal: the command itself was well formed.
      assert {:error, :target_not_registered} =
               HandlerWrites.create(Ecto.Multi.new(), handler_ctx, %{
                 entity_type: @type_name,
                 field_values: %{"name" => "site one"}
               })
    after
      Process.delete({HandlerWrites, :call})
    end
  end

  defp handler_context(ctx) do
    %HandlerContext{
      prefix: ctx.schema,
      instance_id: Ecto.UUID.generate(),
      node_id: "post",
      definition_id: Ecto.UUID.generate(),
      definition_version: "1.0.0",
      actor_id: @actor_id,
      subject_id: @actor_id,
      activator_id: @actor_id,
      origin: {:task, Ecto.UUID.generate()},
      line_index: 0,
      handler: %{module_id: "fixture_managed", name: "write_probe", targets: [@type_name]}
    }
  end
end
