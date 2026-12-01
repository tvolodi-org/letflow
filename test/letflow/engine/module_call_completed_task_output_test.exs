defmodule Letflow.Engine.ModuleCallCompletedTaskOutputTest do
  @moduledoc """
  T-3455 (decision 0094, amendment of 2026-11-30 on the module family, part A; GAP 1 of the
  pilot's conversion): a `module_call` handler reads the SAVED completion values of a named
  earlier HUMAN_TASK of its OWN instance.

  The definition's args carry NO person value (decision 0094 (b) stays): the step names the task
  it wants read with a `const`, and the handler reads the saved data of the instance it runs in.
  The platform cuts the answer to that task's declared form keys; the handler bounds the values
  itself.

  The faked module entry is `fixture_ledger_post.record_task_output`.

  `async: false`: module installs and DDL.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Engine
  alias Letflow.Engine.CompletedTaskOutput
  alias Letflow.Entities.HandlerContext
  alias Letflow.Entities.HandlerWrites
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo

  @read "fixture_ledger_post.record_task_output"
  @plain "fixture_ledger_post.plain"

  # The human task of the chain: its form declares ONE key, `work_done`.
  @form %{"type" => "object", "properties" => %{"work_done" => %{"type" => "string"}}}

  defp human(id, extra \\ %{}) do
    %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" =>
        Map.merge(
          %{
            "role" => "REVIEWER",
            "required_permission" => "FxlpPost",
            "form_schema" => @form
          },
          extra
        )
    }
  end

  # The module_call step: the args are CONSTS, so no person value reaches the call.
  defp call(id, task_node, function \\ @read, args \\ nil) do
    args = args || %{"task_node" => %{"const" => task_node}}

    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{"module_call" => %{"function" => function, "args" => args}}
    }
  end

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

  defp tenant!(slug), do: PFx.case!(slug, [])

  defp activate(ctx, graph, name \\ nil) do
    {:ok, draft} =
      Definitions.create(
        %{
          name: name || Fx.unique("t3455"),
          version: "1.0",
          graph: graph,
          created_by: ctx.completer.id
        },
        prefix: ctx.schema
      )

    activator =
      Activator.from_auth_context(
        %{user_id: ctx.completer.id, roles: ["TENANT_ADMIN"], credential: :oidc},
        false
      )

    Definitions.activate(draft.id, prefix: ctx.schema, activator: activator)
  end

  defp activate!(ctx, graph, name \\ nil) do
    {:ok, %{definition: definition}} = activate(ctx, graph, name)
    definition
  end

  defp start(ctx, definition, variables) do
    Engine.create(
      %{
        definition_id: definition.id,
        initial_variables: variables,
        actor_id: ctx.completer.id,
        idempotency_key: Fx.unique("t3455-start")
      },
      prefix: ctx.schema,
      module_start: true
    )
  end

  defp complete(ctx, instance_id, output_variables) do
    task = Fx.pending_task!(ctx.schema, instance_id)

    Engine.complete_task(
      task.id,
      %{
        output_variables: output_variables,
        actor_id: ctx.completer.id,
        idempotency_key: Fx.unique("t3455-complete")
      },
      prefix: ctx.schema,
      credential: :oidc
    )
  end

  defp notes(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s(SELECT record_id::text, field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" WHERE entity_type = 'fxlp_note' ORDER BY 2)
      )

    rows
  end

  defp codes({:error, {:platform_calls_invalid, violations}}), do: Enum.map(violations, & &1.code)

  describe "A1 the handler reads the saved output of an earlier task of its own instance" do
    test "the values the person saved reach the handler of the next step" do
      ctx = tenant!("t3455-read")
      definition = activate!(ctx, chain([human("work"), call("record", "work")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{})

      assert {:ok, %{instance_status: :completed}} =
               complete(ctx, id, %{"work_done" => "the text"})

      assert [[_record_id, note]] = notes(ctx)
      assert Jason.decode!(note) == %{"work_done" => "the text"}
    end

    test "a key the task's form does not declare is not returned" do
      ctx = tenant!("t3455-cut")
      definition = activate!(ctx, chain([human("work"), call("record", "work")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{})

      assert {:ok, %{instance_status: :completed}} =
               complete(ctx, id, %{"work_done" => "the text", "beside" => "not a form key"})

      assert [[_record_id, note]] = notes(ctx)
      assert Jason.decode!(note) == %{"work_done" => "the text"}
    end

    test "the step names the task it reads: another node answers nothing" do
      ctx = tenant!("t3455-name")
      definition = activate!(ctx, chain([human("work"), call("record", "another_task")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{})

      assert {:error, _reason} = complete(ctx, id, %{"work_done" => "the text"})
      assert notes(ctx) == []
    end
  end

  describe "A2 the read reaches the own instance and the own tenant only" do
    test "another instance's completed task is not reachable" do
      ctx = tenant!("t3455-bound")

      # Another instance of the same tenant, with a COMPLETED task of the same node id.
      other_definition = activate!(ctx, chain([human("work")]), Fx.unique("t3455-other"))
      assert {:ok, %{instance_id: other_id}} = start(ctx, other_definition, %{})

      assert {:ok, %{instance_status: :completed}} =
               complete(ctx, other_id, %{"work_done" => "other"})

      # The instance that names the node has no task of that id: the other instance's task is
      # out of reach, so the handler gets nothing and the step is refused.
      definition = activate!(ctx, chain([call("record", "work")]), Fx.unique("t3455-alone"))

      assert {:error, _reason} = start(ctx, definition, %{})
      assert notes(ctx) == []
    end

    test "another tenant's task is not reachable" do
      ctx = tenant!("t3455-tenant")
      other = tenant!("t3455-tenant-other")

      definition = activate!(ctx, chain([human("work")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{})
      assert {:ok, %{instance_status: :completed}} = complete(ctx, id, %{"work_done" => "mine"})

      # The other tenant's schema holds no row of this instance: the read is bounded by the
      # tenant's own schema.
      assert {:error, :not_found} = CompletedTaskOutput.read(id, "work", other.schema)
      assert {:ok, %{"work_done" => "mine"}} = CompletedTaskOutput.read(id, "work", ctx.schema)
    end
  end

  describe "A3 a task that is not completed answers nothing" do
    test "the pending task of the own instance answers :not_completed" do
      ctx = tenant!("t3455-pending")
      definition = activate!(ctx, chain([human("work"), call("record", "work")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{})

      assert {:error, :not_completed} = CompletedTaskOutput.read(id, "work", ctx.schema)
      assert {:error, :not_found} = CompletedTaskOutput.read(id, "no_such_node", ctx.schema)
    end

    test "the handler-facing read refuses a context the platform did not build" do
      ctx = %HandlerContext{
        prefix: "tenant_none",
        instance_id: Ecto.UUID.generate(),
        origin: {:task, Ecto.UUID.generate()},
        node_id: "record",
        definition_id: Ecto.UUID.generate(),
        definition_version: "1.0",
        line_index: 0,
        actor_id: Ecto.UUID.generate(),
        subject_id: Ecto.UUID.generate(),
        activator_id: Ecto.UUID.generate(),
        handler: %{
          module_id: "fixture_ledger_post",
          name: "record_task_output",
          targets: ["fxlp_note"]
        }
      }

      assert {:error, :invalid_write_command} =
               HandlerWrites.completed_task_output(ctx, "work")
    end
  end

  describe "A4 the rules of 0094 (b) are unchanged" do
    test "a value a person typed is still refused as an argument of the step" do
      ctx = tenant!("t3455-person")

      graph =
        chain([
          human("work"),
          call("record", "work", @plain, %{"note" => %{"var" => "work_done"}})
        ])

      assert codes(activate(ctx, graph)) == [:module_call_input_source_refused]
    end

    test "the taint through a read-only step is still refused" do
      node = fn id, attributes ->
        %Graph.Node{id: id, node_type: :SERVICE_TASK, attributes: attributes}
      end

      read = %{
        "function" => "platform.validate_registration",
        "args" => %{"slug" => %{"var" => "typed"}},
        "writes" => %{"checked" => "string"}
      }

      write = %{"function" => @plain, "args" => %{"note" => %{"var" => "checked"}}}

      nodes = [
        %Graph.Node{
          id: "type",
          node_type: :HUMAN_TASK,
          attributes: %{"completer_inputs" => ["typed"]}
        },
        node.("check", %{"platform_call" => read}),
        node.("prepare", %{"module_call" => write})
      ]

      assert Enum.map(
               ModuleCalls.source_violations(List.last(nodes), nodes),
               & &1.code
             ) == [:module_call_input_source_refused]
    end
  end
end
