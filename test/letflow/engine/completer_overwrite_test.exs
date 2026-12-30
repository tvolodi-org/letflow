defmodule Letflow.Engine.CompleterOverwriteTest do
  @moduledoc """
  T-5445 (audit T-5436, findings 10 and 11): the attacker's requests against
  `Letflow.Engine.complete_task/3` -- a later completer that overwrites a variable an earlier
  step set, and a sub-process completer that names the parent's notification recipient.
  Covers `lib/letflow/engine/write_targets.ex` (`overwritten_keys/5`) and the parent merge of
  `lib/letflow/engine/sub_process.ex`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Graph
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Engine.WriteTargets
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.OutboundDestinations
  alias Letflow.TenantFixture

  defp tenant! do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t5445-overwrite")
    {:ok, _} = OutboundDestinations.add(tenant.schema_name, nil, "email", nil)
    tenant.schema_name
  end

  defp key(prefix), do: prefix <> "-" <> to_string(System.unique_integer([:positive]))

  defp human(id, attributes \\ %{}),
    do: %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" => Map.put(attributes, "role", id)
    }

  # START -> each node of `middle` in order -> END
  defp chain(middle) do
    nodes =
      [%{"id" => "start", "node_type" => "START"}] ++
        middle ++ [%{"id" => "end", "node_type" => "END"}]

    edges =
      nodes
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index()
      |> Enum.map(fn {[a, b], i} ->
        %{"id" => "e#{i}", "source" => a["id"], "target" => b["id"]}
      end)

    %{"nodes" => nodes, "edges" => edges}
  end

  defp active!(schema, name, graph, variables \\ []) do
    {:ok, definition} =
      Definitions.create(
        %{name: name, version: "1.0.0", graph: graph, created_by: Ecto.UUID.generate()},
        prefix: schema
      )

    if variables != [] do
      {:ok, _} =
        Definitions.register_variable_schemas(
          definition.id,
          Enum.map(variables, fn
            {name, type} -> %{variable_key: name, json_schema: %{"type" => type}}
            name -> %{variable_key: name, json_schema: %{"type" => "string"}}
          end),
          prefix: schema
        )
    end

    {:ok, %{definition: activated}} = Definitions.activate(definition.id, prefix: schema)
    activated
  end

  defp start!(schema, definition, variables) do
    {:ok, result} =
      Engine.create(
        %{
          definition_id: definition.id,
          initial_variables: variables,
          actor_id: Ecto.UUID.generate(),
          idempotency_key: key("start")
        },
        prefix: schema
      )

    result.instance_id
  end

  defp pending!(schema, instance_id) do
    EngineTask
    |> where([t], t.instance_id == ^instance_id and t.status == :pending)
    |> Repo.one!(prefix: schema)
  end

  defp complete(schema, instance_id, output) do
    Engine.complete_task(
      pending!(schema, instance_id).id,
      %{output_variables: output, actor_id: Ecto.UUID.generate(), idempotency_key: key("done")},
      prefix: schema
    )
  end

  defp variables(schema, instance_id),
    do: Repo.get!(InstanceProjection, instance_id, prefix: schema).variables

  test "a later completer cannot overwrite what the start or an earlier step set" do
    schema = tenant!()
    graph = chain([human("a"), human("b"), human("c")])

    # `a` decides the gateway behind it, which is why the value it wrote stays its own
    graph = %{
      "nodes" => graph["nodes"] ++ [%{"id" => "gw", "node_type" => "EXCLUSIVE_GATEWAY"}],
      "edges" =>
        Enum.reject(graph["edges"], &(&1["source"] == "a")) ++
          [
            %{"id" => "g1", "source" => "a", "target" => "gw"},
            %{
              "id" => "g2",
              "source" => "gw",
              "target" => "b",
              "condition" => "variables.approved_amount > 1000 and variables.requested > 0"
            },
            %{"id" => "g3", "source" => "gw", "target" => "b", "is_default" => true}
          ]
    }

    definition = active!(schema, key("t5445-ab"), graph)
    instance = start!(schema, definition, %{"requested" => 10})

    assert {:ok, _} = complete(schema, instance, %{"approved_amount" => 100})

    assert {:error, {:output_refused, %{missing_keys: [], rejected_keys: rejected}}} =
             complete(schema, instance, %{"approved_amount" => 999_999, "requested" => 10})

    # an existing name is refused whatever value is sent: the answer is no oracle
    assert rejected == ["approved_amount", "requested"]
    assert variables(schema, instance) == %{"requested" => 10, "approved_amount" => 100}

    # a new name the definition never mentions is still accepted
    assert {:ok, _} = complete(schema, instance, %{"note" => "ok"})
  end

  # START -> a -> b -> gateway(condition) -> c -> END, so only `b` decides the gateway
  defp gated(a_attributes, b_attributes, condition) do
    graph = chain([human("a", a_attributes), human("b", b_attributes), human("c")])

    nodes = graph["nodes"] ++ [%{"id" => "gw", "node_type" => "EXCLUSIVE_GATEWAY"}]

    edges =
      Enum.reject(graph["edges"], &(&1["source"] == "b")) ++
        [
          %{"id" => "g1", "source" => "b", "target" => "gw"},
          %{"id" => "g2", "source" => "gw", "target" => "c", "condition" => condition},
          %{"id" => "g3", "source" => "gw", "target" => "c", "is_default" => true}
        ]

    %{"nodes" => nodes, "edges" => edges}
  end

  test "an earlier completer cannot plant the value a later step's gateway reads" do
    schema = tenant!()
    graph = gated(%{}, %{}, "variables.approved_amount > 100")
    instance = start!(schema, active!(schema, key("t5445-plant"), graph), %{})

    assert {:error, {:output_refused, %{rejected_keys: ["approved_amount"]}}} =
             complete(schema, instance, %{"approved_amount" => 999_999})

    assert {:ok, _} = complete(schema, instance, %{})
    # the step that decides the gateway is not locked out
    assert {:ok, _} = complete(schema, instance, %{"approved_amount" => 5})
    assert variables(schema, instance)["approved_amount"] == 5
  end

  test "a name a later step declares cannot be planted" do
    schema = tenant!()
    graph = chain([human("a"), human("b", %{"completer_inputs" => ["approved_amount"]})])
    instance = start!(schema, active!(schema, key("t5445-owned"), graph), %{})

    assert {:error, {:output_refused, %{rejected_keys: ["approved_amount"]}}} =
             complete(schema, instance, %{"approved_amount" => 999_999})

    assert {:ok, _} = complete(schema, instance, %{})
    assert {:ok, _} = complete(schema, instance, %{"approved_amount" => 5})
  end

  # the two cases below judge `overwritten_keys/5` itself: activating a write step needs
  # entity types and an authority, which `entity_writes_gates_test.exs` exercises end to end
  defp writing_graph(node_id_of_writes) do
    node = fn id ->
      attributes =
        if id == node_id_of_writes,
          do: %{
            "entity_writes" => [
              %{"fields" => %{"label" => %{"var" => "approved_amount"}}}
            ]
          },
          else: %{}

      %Graph.Node{id: id, node_type: :HUMAN_TASK, attributes: attributes}
    end

    %Graph{nodes: [node.("a"), node.("b")], edges: []}
  end

  test "a new value the step's own write reads is its input" do
    graph = writing_graph("b")
    submitted = %{"approved_amount" => 5}

    assert WriteTargets.overwritten_keys(graph, "b", %{}, submitted, []) == []
    # an earlier step still cannot plant it
    assert WriteTargets.overwritten_keys(graph, "a", %{}, submitted, []) == ["approved_amount"]
  end

  test "a write field named like a prose attribute still protects the value it reads" do
    graph = writing_graph("b")

    assert WriteTargets.overwritten_keys(
             graph,
             "b",
             %{"approved_amount" => 1},
             %{"approved_amount" => 999_999},
             []
           ) == ["approved_amount"]
  end

  test "a free value nothing reads does not lock out a later step" do
    schema = tenant!()
    definition = active!(schema, key("t5445-free"), chain([human("a"), human("b"), human("c")]))
    instance = start!(schema, definition, %{})

    assert {:ok, _} = complete(schema, instance, %{"comment" => "first"})
    assert {:ok, _} = complete(schema, instance, %{"comment" => "second"})
    assert variables(schema, instance)["comment"] == "second"
  end

  test "a value an earlier step set and a later gateway reads cannot be overwritten" do
    schema = tenant!()
    graph = gated(%{"completer_inputs" => ["amount"]}, %{}, "variables.amount > 100")
    instance = start!(schema, active!(schema, key("t5445-read"), graph), %{})

    assert {:ok, _} = complete(schema, instance, %{"amount" => 1})

    assert {:error, {:output_refused, %{rejected_keys: ["amount"]}}} =
             complete(schema, instance, %{"amount" => 999_999})

    assert variables(schema, instance)["amount"] == 1
  end

  test "a declared name (completer_inputs, required_outputs, form_schema) may be changed" do
    schema = tenant!()

    graph =
      chain([
        human("a", %{"completer_inputs" => ["x", "y", "z"]}),
        human("b", %{
          "completer_inputs" => ["x"],
          "required_outputs" => ["y"],
          "form_schema" => %{"type" => "object", "properties" => %{"z" => %{"type" => "integer"}}}
        }),
        human("c")
      ])

    instance = start!(schema, active!(schema, key("t5445-decl"), graph, [{"y", "integer"}]), %{})
    assert {:ok, _} = complete(schema, instance, %{"x" => 1, "y" => 1, "z" => 1})
    assert {:ok, _} = complete(schema, instance, %{"x" => 2, "y" => 2, "z" => 2})
    assert %{"x" => 2, "y" => 2, "z" => 2} = variables(schema, instance)
  end

  test "a step repeated by a loop may change the value it wrote itself" do
    schema = tenant!()

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        human("review"),
        %{"id" => "gw", "node_type" => "EXCLUSIVE_GATEWAY"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "review"},
        %{"id" => "e2", "source" => "review", "target" => "gw"},
        %{
          "id" => "e3",
          "source" => "gw",
          "target" => "end",
          "condition" => "variables.ok == true"
        },
        %{"id" => "e4", "source" => "gw", "target" => "review", "is_default" => true}
      ]
    }

    instance = start!(schema, active!(schema, key("t5445-loop"), graph), %{})
    assert {:ok, _} = complete(schema, instance, %{"ok" => false})
    assert {:ok, _} = complete(schema, instance, %{"ok" => true})
    assert variables(schema, instance)["ok"] == true
  end

  test "the child's own reads do not filter its result out of the parent merge" do
    schema = tenant!()
    child_name = key("t5445-own-child")

    notify = %{
      "id" => "tell",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "notify" => %{
          "template_key" => "tenant_registered",
          "recipient" => %{"var" => "x"},
          "values" => %{"tenant_name" => %{"var" => "x"}}
        }
      }
    }

    # the notification sits on a branch this run does not take: the child must still complete
    child_graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        human("work"),
        %{"id" => "gw", "node_type" => "EXCLUSIVE_GATEWAY"},
        notify,
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "c1", "source" => "start", "target" => "work"},
        %{"id" => "c2", "source" => "work", "target" => "gw"},
        %{
          "id" => "c3",
          "source" => "gw",
          "target" => "tell",
          "condition" => "variables.x == \"tell\""
        },
        %{"id" => "c4", "source" => "gw", "target" => "end", "is_default" => true},
        %{"id" => "c5", "source" => "tell", "target" => "end"}
      ]
    }

    active!(schema, child_name, child_graph, ["x"])

    sub = %{
      "id" => "sp",
      "node_type" => "SUB_PROCESS",
      "attributes" => %{"definition_name" => child_name}
    }

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        sub,
        %{"id" => "gw", "node_type" => "EXCLUSIVE_GATEWAY"},
        human("after"),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "sp"},
        %{"id" => "e2", "source" => "sp", "target" => "gw"},
        %{
          "id" => "e3",
          "source" => "gw",
          "target" => "after",
          "condition" => "variables.x == \"y\""
        },
        %{"id" => "e4", "source" => "gw", "target" => "end", "is_default" => true},
        %{"id" => "e5", "source" => "after", "target" => "end"}
      ]
    }

    definition = active!(schema, key("t5445-own-parent"), graph, ["x"])
    instance = start!(schema, definition, %{"x" => "a@example.org"})

    child =
      InstanceProjection
      |> where([p], p.parent_instance_id == ^instance)
      |> Repo.one!(prefix: schema)

    # no completion may set what the child itself reads from a protected source, so the merge is
    # observed on the value the child inherited, as the parent's completion event records it
    assert {:ok, _} = complete(schema, child.instance_id, %{})

    event =
      Event
      |> where([e], e.instance_id == ^instance and e.event_type == "SUB_PROCESS_COMPLETED")
      |> Repo.one!(prefix: schema)

    payload = if is_binary(event.payload), do: Jason.decode!(event.payload), else: event.payload
    assert payload["output_variables"]["x"] == "a@example.org"
  end

  test "names a module's own completion writes (server_outputs) are not judged" do
    schema = tenant!()
    graph = gated(%{}, %{}, "variables.operator == \"x\"")
    definition = active!(schema, key("t5445-server"), graph)
    instance = start!(schema, definition, %{"operator" => "Aigerim"})

    attrs = %{
      output_variables: %{"operator" => "Aigerim"},
      actor_id: Ecto.UUID.generate(),
      idempotency_key: key("done")
    }

    task_id = pending!(schema, instance).id

    assert {:error, {:output_refused, %{rejected_keys: ["operator"]}}} =
             Engine.complete_task(task_id, attrs, prefix: schema)

    assert {:ok, _} =
             Engine.complete_task(
               task_id,
               Map.merge(attrs, %{server_outputs: ["operator"], idempotency_key: key("done")}),
               prefix: schema
             )
  end

  test "a sub-process completer cannot name the recipient of the parent's later notification" do
    schema = tenant!()
    child_name = key("t5445-child")
    active!(schema, child_name, chain([human("work")]))

    notify = %{
      "id" => "notify",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "notify" => %{
          "template_key" => "tenant_registered",
          "recipient" => %{"var" => "admin_email"},
          "values" => %{"tenant_name" => %{"var" => "tenant_name"}}
        }
      }
    }

    sub = %{
      "id" => "sp",
      "node_type" => "SUB_PROCESS",
      "attributes" => %{"definition_name" => child_name}
    }

    parent =
      active!(schema, key("t5445-parent"), chain([sub, human("after"), notify]), [
        "admin_email",
        "tenant_name"
      ])

    instance = start!(schema, parent, %{"tenant_name" => "Acme"})

    child =
      InstanceProjection
      |> where([p], p.parent_instance_id == ^instance)
      |> Repo.one!(prefix: schema)

    # a NEW name in the child: the parent never held it
    assert {:ok, _} =
             complete(schema, child.instance_id, %{
               "admin_email" => "evil@example.org",
               "child_note" => "kept"
             })

    merged = variables(schema, instance)
    refute Map.has_key?(merged, "admin_email")
    assert merged["tenant_name"] == "Acme"
    assert merged["child_note"] == "kept"
  end

  test "a sub-process completer cannot change a variable inherited from the parent" do
    schema = tenant!()
    child_name = key("t5445-inherit-child")
    active!(schema, child_name, chain([human("work")]))

    sub = %{
      "id" => "sp",
      "node_type" => "SUB_PROCESS",
      "attributes" => %{"definition_name" => child_name}
    }

    parent = active!(schema, key("t5445-inherit-parent"), chain([sub, human("after")]))
    instance = start!(schema, parent, %{"approved_amount" => 10})

    child =
      InstanceProjection
      |> where([p], p.parent_instance_id == ^instance)
      |> Repo.one!(prefix: schema)

    assert {:error, {:output_refused, %{rejected_keys: ["approved_amount"]}}} =
             complete(schema, child.instance_id, %{"approved_amount" => 999_999})

    assert variables(schema, instance)["approved_amount"] == 10
  end
end
