defmodule Letflow.Engine.ModuleCallSourceRefusedRuntimeTest do
  @moduledoc """
  T-3460 (the missing tests of the G2-A fence of T-3449): the RUN-TIME twin of the module
  fence.

  The dispatch guard (`Letflow.Engine.ModuleStep.authorize/4`, called by
  `Letflow.Engine.apply_module_call/8`) asks `Letflow.Definitions.ModuleCalls.source_violations/2`
  of the PINNED graph of the running instance and refuses a graph that carries the forbidden
  shape (a write-like `module_call` beside a SUB_PROCESS that merges values back) with the
  closed audit detail `:source_refused`.

  The G2-A tests of T-3449 call `source_violations/2` DIRECTLY (a function-level proof). This
  file proves the ENGINE refuses: the pinned graph of a running instance is rewritten, the step
  is entered, the guard reads the pinned graph, the step is refused, nothing is written and the
  task stays pending.

  The second half is the CHILD RE-VERSIONED after the parent's activation: the interface sits
  on the PARENT's node, so a new version of the child does not widen what the parent takes
  back -- the parent's own check is unchanged and the running instance's merge stays empty.

  `async: false`: module installs and DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Engine
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo

  @function "fixture_ledger_post.post_alpha"

  # ── graphs ───────────────────────────────────────────────────────────────────────────────

  defp call_node(id, note_var) do
    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "module_call" => %{
          "function" => @function,
          "args" => %{"note" => %{"var" => note_var}}
        }
      }
    }
  end

  defp human(id, extra \\ %{}),
    do: %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" =>
        Map.merge(%{"role" => "REVIEWER", "required_permission" => "FxlpPost"}, extra)
    }

  defp child(attributes),
    do: %{"id" => "sub", "node_type" => "SUB_PROCESS", "attributes" => attributes}

  # The child G2-A allows: its interface declares NO outputs, so it merges nothing back.
  defp merging_nothing_child(name),
    do:
      child(%{
        "definition_name" => name,
        "interface" => %{"inputs" => [], "outputs" => []}
      })

  # START -> the given nodes in order -> END.
  defp chain(middle) do
    nodes =
      [%{"id" => "start", "node_type" => "START"}] ++
        middle ++ [%{"id" => "end", "node_type" => "END"}]

    edges =
      nodes
      |> Enum.map(& &1["id"])
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index(1)
      |> Enum.map(fn {[a, b], i} -> %{"id" => "e#{i}", "source" => a, "target" => b} end)

    %{"nodes" => nodes, "edges" => edges}
  end

  # ── helpers ───────────────────────────────────────────────────────────────────────────────

  defp tenant!(slug), do: PFx.case!(slug, [])

  defp activator(ctx, credential) do
    Activator.from_auth_context(
      %{user_id: ctx.completer.id, roles: ["TENANT_ADMIN"], credential: credential},
      false
    )
  end

  defp activate(ctx, graph) do
    {:ok, draft} =
      Definitions.create(
        %{name: Fx.unique("t3460"), version: "1.0", graph: graph, created_by: ctx.completer.id},
        prefix: ctx.schema
      )

    Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx, :oidc))
  end

  defp activate!(ctx, graph) do
    {:ok, %{definition: definition}} = activate(ctx, graph)
    definition
  end

  defp start(ctx, definition, variables) do
    Engine.create(
      %{
        definition_id: definition.id,
        initial_variables: variables,
        actor_id: ctx.completer.id,
        idempotency_key: Fx.unique("t3460-start")
      },
      prefix: ctx.schema,
      module_start: true
    )
  end

  defp complete(ctx, instance_id) do
    task = Fx.pending_task!(ctx.schema, instance_id)
    PFx.complete(%{ctx | task: task})
  end

  defp projection(ctx, instance_id),
    do: Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.schema)

  defp notes(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s(SELECT field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" WHERE entity_type = 'fxlp_note' ORDER BY 1)
      )

    List.flatten(rows)
  end

  defp refusal_details(ctx),
    do:
      ctx.schema |> Fx.audit_rows("entity_write.refused") |> Enum.map(& &1.after_state["detail"])

  # The PINNED graph of the instance, with the child's attributes replaced: the row is written
  # straight into the table, the way a forged snapshot looks.
  defp repin_child!(ctx, instance_id, child_attributes) do
    {1, _} =
      Repo.update_all(
        from(s in InstanceDefinitionSnapshot, where: s.instance_id == ^instance_id),
        [set: [graph: repinned_graph(ctx, instance_id, child_attributes)]],
        prefix: ctx.schema
      )

    :ok
  end

  defp repinned_graph(ctx, instance_id, child_attributes) do
    {:ok, snapshot} =
      Letflow.Definitions.SnapshotStore.get_by_instance_id(instance_id, prefix: ctx.schema)

    Map.update!(snapshot.graph, "nodes", fn nodes ->
      Enum.map(nodes, fn
        %{"id" => "sub"} = node -> put_in(node, ["attributes"], child_attributes)
        node -> node
      end)
    end)
  end

  # ── the runs ─────────────────────────────────────────────────────────────────────────────

  describe "RT-3 the dispatch guard refuses a pinned graph that carries the forbidden shape" do
    test "a child whose interface is missing is refused with :source_refused" do
      ctx = tenant!("t3460-src-bare")
      child_name = Fx.unique("t3460-child")

      definition =
        activate!(
          ctx,
          chain([human("approve"), call_node("post", "a"), merging_nothing_child(child_name)])
        )

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"a" => "parent-value"})

      # The pinned graph now carries the forbidden shape: the child merges EVERYTHING back.
      repin_child!(ctx, id, %{"definition_name" => child_name})

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} = complete(ctx, id)

      assert notes(ctx) == []
      assert refusal_details(ctx) == ["source_refused"]
      assert projection(ctx, id).current_nodes == ["approve"]
      assert Fx.pending_task!(ctx.schema, id).node_id == "approve"
    end

    test "a child whose interface declares an output is refused with :source_refused" do
      ctx = tenant!("t3460-src-merge")
      child_name = Fx.unique("t3460-child")

      definition =
        activate!(
          ctx,
          chain([human("approve"), call_node("post", "a"), merging_nothing_child(child_name)])
        )

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"a" => "parent-value"})

      repin_child!(ctx, id, %{
        "definition_name" => child_name,
        "interface" => %{
          "inputs" => [],
          "outputs" => [
            %{"name" => "x", "json_schema" => %{"type" => "string"}, "required" => false}
          ]
        }
      })

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} = complete(ctx, id)

      assert notes(ctx) == []
      assert refusal_details(ctx) == ["source_refused"]
      assert projection(ctx, id).current_nodes == ["approve"]
      assert Fx.pending_task!(ctx.schema, id).node_id == "approve"
    end
  end

  describe "RT-4 the child re-versioned after the parent's activation" do
    test "the parent's own check is unchanged and the running instance's merge stays empty" do
      ctx = tenant!("t3460-reversion")
      child_name = Fx.unique("t3460-child")
      parent_name = Fx.unique("t3460-parent")

      graph =
        chain([human("approve"), call_node("post", "a"), merging_nothing_child(child_name)])

      # The child, version 1: active when the parent is switched on.
      {:ok, child_v1} =
        Definitions.create(
          %{
            name: child_name,
            version: "1.0",
            graph: chain([human("inner")]),
            created_by: ctx.completer.id
          },
          prefix: ctx.schema
        )

      {:ok, _} = Definitions.activate(child_v1.id, prefix: ctx.schema)

      # The parent, switched on with the child that merges nothing.
      {:ok, parent_v1} =
        Definitions.create(
          %{name: parent_name, version: "1.0", graph: graph, created_by: ctx.completer.id},
          prefix: ctx.schema
        )

      {:ok, %{definition: definition}} =
        Definitions.activate(parent_v1.id, prefix: ctx.schema, activator: activator(ctx, :oidc))

      # THE CHILD IS RE-VERSIONED after the parent's activation: the new version declares a
      # variable of its own and is the ACTIVE one from now on.
      {:ok, child_v2} =
        Definitions.create(
          %{
            name: child_name,
            version: "2.0",
            graph: chain([human("inner", %{"completer_inputs" => ["a"]})]),
            created_by: ctx.completer.id
          },
          prefix: ctx.schema
        )

      {:ok, _} = Definitions.activate(child_v2.id, prefix: ctx.schema)

      # The parent's own check is unchanged: the interface on the PARENT's node still declares
      # no outputs, so the write-like step beside it still runs.
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"a" => "parent-value"})
      assert {:ok, %{instance_status: :active}} = complete(ctx, id)
      assert notes(ctx) == ["parent-value"]

      # The child that runs is the NEW ACTIVE version.
      child_instance =
        Repo.get_by!(InstanceProjection, [parent_instance_id: id], prefix: ctx.schema)

      assert child_instance.definition_id == child_v2.id

      # The child's completion merges NOTHING into the parent: the parent's interface declares
      # no outputs, whatever version of the child ran.
      task = Fx.pending_task!(ctx.schema, child_instance.instance_id)

      assert {:ok, %{instance_status: :completed}} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"a" => "child-value"},
                   actor_id: ctx.completer.id,
                   idempotency_key: Fx.unique("t3460-inner")
                 },
                 prefix: ctx.schema,
                 credential: :oidc
               )

      assert projection(ctx, id).status == :completed
      assert projection(ctx, id).variables == %{"a" => "parent-value"}

      # The parent's own check is still the same after the child's re-versioning: a new
      # version of the parent, with the same interface on its own node, is switched on.
      {:ok, parent_v2} =
        Definitions.create(
          %{name: parent_name, version: "2.0", graph: graph, created_by: ctx.completer.id},
          prefix: ctx.schema
        )

      assert {:ok, _activated} =
               Definitions.activate(parent_v2.id,
                 prefix: ctx.schema,
                 activator: activator(ctx, :oidc)
               )
    end
  end
end
