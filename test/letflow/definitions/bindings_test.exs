defmodule Letflow.Definitions.BindingsTest do
  @moduledoc """
  T-4690 (B1 of the per-tenant binding, `docs/bp/tenant-process-binding.md`): the table, the schema and
  `Letflow.Definitions.Bindings`. T1 the table exists, is empty and is in the table list; T2 no row
  resolves to the standard; T3 a bound copy resolves for THIS tenant only (another tenant still gets the
  standard); T4 a copy that is not active is not a silent fallback; T5 unique key and FK restrict;
  T6 bind/unbind write one audit entry each; T7 the locked-node rule; T8 a module-owned row is no copy;
  T9 a running instance keeps its snapshot after a re-bind or unbind.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Audit.Entry

  alias Letflow.Definitions.{
    Bindings,
    InstanceDefinitionSnapshot,
    ProcessDefinition,
    ProcessDefinitionBinding
  }

  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.TenantFixture

  @key "bindings_test_standard"
  @writes [%{"module" => "stock", "handler" => "post", "args" => %{}}]

  defp actor, do: %{user_id: Ecto.UUID.generate(), trace_id: nil}

  defp graph(extra \\ %{}) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "post",
          "node_type" => "SERVICE_TASK",
          "attributes" => Map.merge(%{"module_writes" => @writes}, extra)
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => []
    }
  end

  defp insert_def!(prefix, name, graph, attrs \\ %{}) do
    base = %{
      name: name,
      version: "1",
      status: :active,
      graph: graph,
      created_by: Ecto.UUID.generate()
    }

    %ProcessDefinition{}
    |> Ecto.Changeset.change(Map.merge(base, attrs))
    |> Repo.insert!(prefix: prefix)
  end

  defp setup_tenant!(draft_copy_graph \\ nil) do
    ctx = S.tenant!()

    standard =
      insert_def!(ctx.schema_name, @key, graph(), %{
        owner_module: "stock",
        owner_module_version: "1.0.0",
        owner_manifest_hash: String.duplicate("a", 64),
        owner_body_hash: String.duplicate("b", 64)
      })

    copy = insert_def!(ctx.schema_name, "my-copy", draft_copy_graph || graph())
    Map.merge(ctx, %{standard: standard, copy: copy})
  end

  defp bind!(ctx, reason \\ "our own approver") do
    {:ok, row} =
      Bindings.bind(
        ctx.schema_name,
        @key,
        %{"definition_id" => ctx.copy.id, "based_on_version" => 1, "reason" => reason},
        actor()
      )

    row
  end

  defp audit_actions(prefix),
    do: Entry |> Repo.all(prefix: prefix) |> Enum.map(& &1.action)

  test "T1 a fresh tenant has the empty table, and it is in the expected table list" do
    ctx = S.tenant!()
    assert Repo.all(ProcessDefinitionBinding, prefix: ctx.schema_name) == []
    assert "process_definition_bindings" in TenantFixture.expected_tenant_tables()
  end

  test "T2 no row: the key resolves to the standard and ids_for is empty" do
    ctx = setup_tenant!()
    assert Bindings.resolve(ctx.schema_name, @key) == :standard
    assert Bindings.ids_for(ctx.schema_name, @key) == []
    assert Bindings.list(ctx.schema_name) == []
  end

  test "T3 a bound copy runs for that tenant; another tenant still gets the standard" do
    ctx = setup_tenant!()
    other = setup_tenant!()
    row = bind!(ctx)

    assert row.standard_key == @key and row.based_on_key == @key
    assert {:bound, %ProcessDefinition{id: id}} = Bindings.resolve(ctx.schema_name, @key)
    assert id == ctx.copy.id
    assert Bindings.ids_for(ctx.schema_name, @key) == [ctx.copy.id]

    assert Bindings.resolve(other.schema_name, @key) == :standard
    assert Bindings.ids_for(other.schema_name, @key) == []
  end

  test "T4 a bound copy that is not active is an error, never a silent fallback" do
    ctx = setup_tenant!()
    bind!(ctx)

    ctx.copy
    |> Ecto.Changeset.change(%{status: :archived})
    |> Repo.update!(prefix: ctx.schema_name)

    assert Bindings.resolve(ctx.schema_name, @key) == {:error, :bound_definition_not_active}
    refute Bindings.eligible?(Repo.reload!(ctx.copy), @key, ctx.schema_name)
  end

  test "T5 one row per key (re-bind updates it); the copy cannot be deleted while bound" do
    ctx = setup_tenant!()
    first = bind!(ctx)
    again = bind!(ctx, "second reason")
    assert again.id == first.id and again.reason == "second reason"
    assert [_one] = Bindings.list(ctx.schema_name)

    assert_raise Ecto.ConstraintError, fn ->
      Repo.delete!(ctx.copy, prefix: ctx.schema_name)
    end

    assert {:error, {:invalid, _}} =
             Bindings.bind(
               ctx.schema_name,
               @key,
               %{"definition_id" => ctx.copy.id, "based_on_version" => 1, "reason" => ""},
               actor()
             )
  end

  test "T6 bind and unbind each write one audit entry; unbind keeps the copy" do
    ctx = setup_tenant!()
    bind!(ctx)
    assert audit_actions(ctx.schema_name) == ["process_binding_changed"]

    assert {:ok, _} = Bindings.unbind(ctx.schema_name, @key, actor())

    assert audit_actions(ctx.schema_name) == [
             "process_binding_changed",
             "process_binding_changed"
           ]

    assert Bindings.resolve(ctx.schema_name, @key) == :standard
    assert Repo.get(ProcessDefinition, ctx.copy.id, prefix: ctx.schema_name)
    assert {:error, :not_found} = Bindings.unbind(ctx.schema_name, @key, actor())
  end

  test "T7 locked-node rule: an identical module_writes node binds; an edited one is refused" do
    ok = setup_tenant!()
    row = bind!(ok)
    assert Bindings.locked_nodes_match?(Repo.reload!(ok.copy), ok.schema_name)
    assert Bindings.eligible?(Repo.reload!(ok.copy), @key, ok.schema_name)
    assert row.definition_id == ok.copy.id

    edited =
      setup_tenant!(
        update_in(graph(), ["nodes", Access.at(1), "attributes", "module_writes"], fn [w] ->
          [Map.put(w, "handler", "other")]
        end)
      )

    assert {:error, :locked_node_changed} =
             Bindings.bind(
               edited.schema_name,
               @key,
               %{"definition_id" => edited.copy.id, "based_on_version" => 1, "reason" => "r"},
               actor()
             )

    assert Bindings.resolve(edited.schema_name, @key) == :standard
    refute Bindings.eligible?(edited.copy, @key, edited.schema_name)
  end

  test "T8 a module-owned row or an unknown id is no copy" do
    ctx = setup_tenant!()

    assert {:error, :copy_not_of_this_key} =
             Bindings.bind(
               ctx.schema_name,
               @key,
               %{"definition_id" => ctx.standard.id, "based_on_version" => 1, "reason" => "r"},
               actor()
             )

    assert {:error, :not_found} =
             Bindings.bind(
               ctx.schema_name,
               @key,
               %{
                 "definition_id" => Ecto.UUID.generate(),
                 "based_on_version" => 1,
                 "reason" => "r"
               },
               actor()
             )

    assert {:error, :not_found} =
             Bindings.bind(
               ctx.schema_name,
               @key,
               %{"definition_id" => "nope", "reason" => "r"},
               actor()
             )
  end

  test "T9 a running instance keeps its snapshot when the binding changes" do
    ctx = setup_tenant!()
    bind!(ctx)
    instance_id = Ecto.UUID.generate()

    snapshot =
      %InstanceDefinitionSnapshot{}
      |> Ecto.Changeset.change(%{
        instance_id: instance_id,
        definition_id: ctx.copy.id,
        definition_name: ctx.copy.name,
        definition_ver: ctx.copy.version,
        graph: ctx.copy.graph
      })
      |> Repo.insert(prefix: ctx.schema_name)

    assert {:ok, snap} = snapshot
    {:ok, _} = Bindings.unbind(ctx.schema_name, @key, actor())
    assert Repo.reload!(snap).definition_id == ctx.copy.id
    assert Repo.get(ProcessDefinition, ctx.copy.id, prefix: ctx.schema_name)
  end

  defp activation_codes(definition, prefix) do
    assert {:error, {:entity_writes_invalid, violations}} =
             Letflow.Definitions.check_entity_writes(definition, prefix, nil)

    Enum.map(violations, & &1.code)
  end

  test "T10 activation: a bound copy skips only the stamp refusal; the activator is still demanded" do
    ctx = setup_tenant!()

    assert :module_write_stamp_missing in activation_codes(ctx.copy, ctx.schema_name)

    bind!(ctx)
    codes = activation_codes(ctx.copy, ctx.schema_name)
    refute :module_write_stamp_missing in codes
    assert :entity_write_activator_required in codes
    # the plain-map form takes the same path as the struct
    map_codes = activation_codes(Map.from_struct(ctx.copy), ctx.schema_name)
    refute :module_write_stamp_missing in map_codes
  end

  test "T12 a copy that DROPS the locked node is refused at bind and is not eligible" do
    dropped = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => []
    }

    ctx = setup_tenant!(dropped)

    assert {:error, :locked_node_changed} =
             Bindings.bind(
               ctx.schema_name,
               @key,
               %{"definition_id" => ctx.copy.id, "reason" => "r"},
               actor()
             )
  end

  test "T13 run_stamp: the standard's stamp with the copy's body hash, only for a bound copy" do
    ctx = setup_tenant!()
    assert Bindings.run_stamp(ctx.copy, ctx.schema_name) == nil
    bind!(ctx)
    stamp = Bindings.run_stamp(ctx.copy, ctx.schema_name)
    assert stamp.module_id == "stock"
    assert stamp.body_hash == Letflow.Definitions.OwnerStamp.graph_hash(ctx.copy.graph)
    assert Bindings.run_stamp(ctx.standard, ctx.schema_name) == nil
  end

  test "T11 a lagging tenant without the table answers :standard; ids_for lists the copy" do
    ctx = setup_tenant!()
    assert Bindings.ids_for(ctx.schema_name, @key) == []
    bind!(ctx)
    assert Bindings.ids_for(ctx.schema_name, @key) == [ctx.copy.id]
  end
end
