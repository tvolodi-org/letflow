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
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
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
    definition = active!(schema, key("t5445-ab"), chain([human("a"), human("b"), human("c")]))
    instance = start!(schema, definition, %{"requested" => 10})

    assert {:ok, _} = complete(schema, instance, %{"approved_amount" => 100})

    assert {:error, {:output_refused, %{missing_keys: [], rejected_keys: rejected}}} =
             complete(schema, instance, %{"approved_amount" => 999_999, "requested" => 10})

    # an existing name is refused whatever value is sent: the answer is no oracle
    assert rejected == ["approved_amount", "requested"]
    assert variables(schema, instance) == %{"requested" => 10, "approved_amount" => 100}

    # a new name is still accepted
    assert {:ok, _} = complete(schema, instance, %{"note" => "ok"})
  end

  test "a declared name (completer_inputs, required_outputs, form_schema) may be changed" do
    schema = tenant!()

    graph =
      chain([
        human("a"),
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
end
