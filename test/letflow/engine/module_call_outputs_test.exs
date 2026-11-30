defmodule Letflow.Engine.ModuleCallOutputsTest do
  @moduledoc """
  T-3451 (gap G1-A of `docs/pilot-sub-prerequisite.md`; decision 0094, amendment of 2026-11-30
  on module outputs): the OUTPUTS of a `module_call` step. A write handler's values are merged
  through the existing `SERVICE_TASK_COMPLETED.decoded_body` path, cut to the names the step
  declares it writes, before the token moves on.

  The faked module entry is `fixture_ledger_post.plain` (outputs `note_id`, `note_text`).

  `async: false`: module installs and DDL.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Engine
  alias Letflow.Engine.ModuleStep
  alias Letflow.Engine.Reconstruction
  alias Letflow.Engine.WriteTargets
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo

  @plain "fixture_ledger_post.plain"
  @post "fixture_ledger_post.post_alpha"
  @writes %{"note_id" => "string", "note_text" => "string"}

  defp call_node(id, note_var, writes, function \\ @plain) do
    call = %{"function" => function, "args" => %{"note" => %{"var" => note_var}}}
    call = if writes == :absent, do: call, else: Map.put(call, "writes", writes)
    %{"id" => id, "node_type" => "SERVICE_TASK", "attributes" => %{"module_call" => call}}
  end

  defp human(id, extra \\ %{}),
    do: %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" =>
        Map.merge(%{"role" => "REVIEWER", "required_permission" => "FxlpPost"}, extra)
    }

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
          name: name || Fx.unique("t3451"),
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
        idempotency_key: Fx.unique("t3451-start")
      },
      prefix: ctx.schema,
      module_start: true
    )
  end

  defp complete(ctx, instance_id) do
    task = Fx.pending_task!(ctx.schema, instance_id)
    PFx.complete(%{ctx | task: task})
  end

  defp variables(ctx, instance_id),
    do: Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.schema).variables

  defp completed_body(ctx, instance_id) do
    Event
    |> Repo.all(prefix: ctx.schema)
    |> Enum.find(&(&1.instance_id == instance_id and &1.event_type == "SERVICE_TASK_COMPLETED"))
    |> Map.fetch!(:payload)
    |> decoded()
    |> Map.fetch!("decoded_body")
  end

  defp decoded(payload) when is_binary(payload), do: Jason.decode!(payload)
  defp decoded(payload) when is_map(payload), do: payload

  defp notes(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s(SELECT record_id::text, field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" WHERE entity_type = 'fxlp_note' ORDER BY 2)
      )

    rows
  end

  defp codes({:error, {:platform_calls_invalid, violations}}), do: Enum.map(violations, & &1.code)

  describe "G1A-1 the outputs are merged before the token moves on" do
    test "a start merges the declared outputs; the id is the written record's; replay agrees" do
      ctx = tenant!("t3451-start")
      graph = chain([call_node("prepare", "n", @writes), human("approve")])
      definition = activate!(ctx, graph)

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "from-start"})

      assert [[record_id, "from-start"]] = notes(ctx)
      outputs = %{"note_id" => record_id, "note_text" => "seen from-start"}

      assert variables(ctx, id) == Map.put(outputs, "n", "from-start")
      assert completed_body(ctx, id) == outputs

      assert {:ok, %{instance_state: state}} =
               Reconstruction.reconstruct_instance(id, prefix: ctx.schema)

      assert state.variables == variables(ctx, id)
      # Replay ran no handler again.
      assert length(notes(ctx)) == 1
    end

    test "a completion's step merges, a later step of the chain reads the output" do
      ctx = tenant!("t3451-chain")

      graph =
        chain([
          human("approve"),
          call_node("first", "n", %{"note_text" => "string"}),
          call_node("second", "note_text", :absent)
        ])

      definition = activate!(ctx, graph)
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "bee"})

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id)

      assert Enum.map(notes(ctx), &List.last/1) == ["bee", "seen bee"]
      assert variables(ctx, id) == %{"n" => "bee", "note_text" => "seen bee"}

      assert {:ok, %{instance_state: state}} =
               Reconstruction.reconstruct_instance(id, prefix: ctx.schema)

      assert state.variables == variables(ctx, id)
    end

    test "a handler output reaches the child's start variables" do
      ctx = tenant!("t3451-child")
      child_name = Fx.unique("t3451-child-def")
      activate!(ctx, chain([human("look")]), child_name)

      sub = %{
        "id" => "sub",
        "node_type" => "SUB_PROCESS",
        "attributes" => %{
          "definition_name" => child_name,
          "interface" => %{
            "inputs" => [
              %{"name" => "note_id", "json_schema" => %{"type" => "string"}, "required" => true}
            ],
            "outputs" => []
          }
        }
      }

      parent = activate!(ctx, chain([call_node("prepare", "n", @writes), sub]))

      assert {:ok, %{instance_id: id}} = start(ctx, parent, %{"n" => "for-child"})

      [[record_id, "for-child"]] = notes(ctx)

      child =
        InstanceProjection
        |> Repo.all(prefix: ctx.schema)
        |> Enum.find(&(&1.instance_id != id and Map.has_key?(&1.variables, "note_id")))

      assert child.variables == %{"note_id" => record_id}
    end

    test "a step that declares no writes merges nothing" do
      ctx = tenant!("t3451-none")
      definition = activate!(ctx, chain([call_node("prepare", "n", :absent), human("approve")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "quiet"})

      assert variables(ctx, id) == %{"n" => "quiet"}
      assert completed_body(ctx, id) == %{}
    end
  end

  describe "G1A-2 only the declared names are merged" do
    test "an output the step did not declare, and one the entry does not declare, are dropped" do
      ctx = tenant!("t3451-cut")

      definition =
        activate!(
          ctx,
          chain([call_node("prepare", "n", %{"note_id" => "string"}), human("approve")])
        )

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "emit:undeclared"})

      assert [[record_id, _]] = notes(ctx)
      assert variables(ctx, id) == %{"n" => "emit:undeclared", "note_id" => record_id}
      assert completed_body(ctx, id) == %{"note_id" => record_id}
    end

    test "a handler that refuses while its call is built answers as it always did" do
      ctx = tenant!("t3451-handler")
      definition = activate!(ctx, chain([human("approve"), call_node("prepare", "n", @writes)]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => 5})

      assert {:error, {:entity_write_refused, 0, :validation_failed}} = complete(ctx, id)
      assert notes(ctx) == []
    end

    for {label, note} <- [
          {"a reserved key", "emit:reserved"},
          {"a value of another type", "emit:bad_type"},
          {"a value over the byte bound", "emit:too_big"}
        ] do
      test "#{label} refuses the step and nothing is written" do
        ctx = tenant!("t3451-refuse")

        definition =
          activate!(ctx, chain([human("approve"), call_node("prepare", "n", @writes)]))

        assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => unquote(note)})

        assert {:error, {:entity_write_refused, 0, :validation_failed}} = complete(ctx, id)

        assert notes(ctx) == []
        assert variables(ctx, id) == %{"n" => unquote(note)}
        assert Fx.pending_task!(ctx.schema, id).node_id == "approve"
      end
    end
  end

  describe "G1A-3 what may be declared (activation)" do
    test "a name the entry does not declare, a wrong type or a reserved key is refused" do
      ctx = tenant!("t3451-activate")

      for writes <- [
            %{"other" => "string"},
            %{"note_id" => "integer"},
            %{"note_id" => "uuid"},
            %{"note_id" => "string", "other" => "string"},
            %{"_sys.forged" => "string"},
            ["note_id"],
            "note_id"
          ] do
        graph = chain([call_node("prepare", "n", writes), human("approve")])

        assert codes(activate(ctx, graph)) == [:module_call_writes_unsupported], inspect(writes)
      end
    end

    test "a posting entry declares no writes" do
      ctx = tenant!("t3451-posting")

      graph =
        chain([human("approve"), call_node("post", "n", %{"note_id" => "string"}, @post)])

      assert codes(activate(ctx, graph)) == [:module_call_writes_unsupported]
    end

    test "a variable a person types cannot be named as an output" do
      ctx = tenant!("t3451-person")

      for attributes <- [
            %{"completer_inputs" => ["note_text"]},
            %{"form_schema" => %{"properties" => %{"note_text" => %{"type" => "string"}}}}
          ] do
        graph =
          chain([call_node("prepare", "n", @writes), human("approve", attributes)])

        assert codes(activate(ctx, graph)) == [:module_call_writes_unsupported],
               inspect(attributes)
      end
    end
  end

  describe "G1A-4 an output is engine-owned" do
    test "a task completer may not set a variable a step writes" do
      ctx = tenant!("t3451-forge")
      graph = chain([human("approve"), call_node("prepare", "n", @writes)])
      definition = activate!(ctx, graph)
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "from-start"})
      task = Fx.pending_task!(ctx.schema, id)

      assert {:error, {:output_refused, %{rejected_keys: ["note_id"]}}} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"note_id" => Ecto.UUID.generate()},
                   actor_id: ctx.completer.id,
                   idempotency_key: Fx.unique("t3451-forge")
                 },
                 prefix: ctx.schema,
                 credential: :oidc
               )

      assert notes(ctx) == []
    end

    test "a pinned graph that lists an output as a completer input still refuses it, and the step" do
      {:ok, graph} =
        Engine.build_graph(
          chain([
            human("approve", %{"completer_inputs" => ["note_id"]}),
            call_node("prepare", "n", @writes)
          ])
        )

      assert WriteTargets.refused_keys(graph, "approve", %{"note_id" => "forged"}) ==
               ["note_id"]

      node = Enum.find(graph.nodes, &(&1.id == "prepare"))

      assert [%{code: :module_call_writes_unsupported}] =
               ModuleCalls.output_violations(node, graph.nodes)

      # The run-time twin refuses before it reads anything of the definition row.
      assert {:error, {:entity_write_refused, 0, :write_not_permitted}, :source_refused} =
               ModuleStep.authorize(node, graph, %{}, "tenant_none")
    end

    test "an output of a read-only step stays tainted by a person's value" do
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
