defmodule Letflow.Engine.SubProcessHardeningTest do
  @moduledoc """
  D-204 P7 -- the hardening of the SUB_PROCESS runtime (design record
  `docs/design-module-process-conversion.md` 9.3):

    * the recursion bound: a depth cap and a cycle refusal, both at the child's activation;
    * the parent's behaviour when the child fails or is cancelled: the parent moves to ERROR
      with its own code (9.3(c));
    * the fence of a module child (9.3): the interface requirement and the foreign-source rule
      of 9.2(b), and the permission rule of 9.2(d).

  Uses `Letflow.DataCase` (real Postgres) per `docs/guides/test_developer_guide.md` DIRECTIVE
  T-1 -- no mocked database. The engine is driven through its PUBLIC surface
  (`Letflow.Engine.create/2`, `Letflow.Engine.complete_task/3`,
  `Letflow.Engine.cancel_instance/3`, `Letflow.Engine.set_instance_error/2`); the two pure
  helpers of the module-child fence are called directly, because the fence is a property of
  two graphs and a list of names, not of the database.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.EntityWritesFixture
  alias Letflow.Engine
  alias Letflow.Engine.ExecutionError
  alias Letflow.Engine.SubProcess
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Support.PlatformTenantFixture
  alias Letflow.TenantFixture

  # ---------------------------------------------------------------------------------
  # Fixtures
  # ---------------------------------------------------------------------------------

  defp provisioned_tenant do
    TenantFixture.provisioned_tenant!(
      slug_prefix: "p7hard",
      display_name: "D-204 P7 hardening tenant"
    )
  end

  defp unique_idempotency_key(prefix) do
    prefix <> "-" <> to_string(System.unique_integer([:positive, :monotonic]))
  end

  defp active_definition!(schema_name, name, graph) do
    assert {:ok, definition} =
             Definitions.create(
               %{name: name, version: "1.0.0", graph: graph, created_by: Ecto.UUID.generate()},
               prefix: schema_name
             )

    assert {:ok, %{definition: activated}} =
             Definitions.activate(definition.id, prefix: schema_name)

    activated
  end

  # START -> work (HUMAN_TASK) -> END
  defp graph_leaf do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "work", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "worker"}},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "work"},
        %{"id" => "e2", "source" => "work", "target" => "end"}
      ]
    }
  end

  # START -> work (HUMAN_TASK) -> sp (SUB_PROCESS naming `child_name`) -> END
  defp graph_naming(child_name) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "work", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "worker"}},
        %{
          "id" => "sp",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{"definition_name" => child_name}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "work"},
        %{"id" => "e2", "source" => "work", "target" => "sp"},
        %{"id" => "e3", "source" => "sp", "target" => "end"}
      ]
    }
  end

  # START -> sp (SUB_PROCESS naming `child_name`) -> END: the parent reaches the child at the
  # start, so the child exists as soon as the parent is started.
  defp graph_parent_naming(child_name) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "sp",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{"definition_name" => child_name}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "sp"},
        %{"id" => "e2", "source" => "sp", "target" => "end"}
      ]
    }
  end

  defp start_attrs(definition) do
    %{
      definition_id: definition.id,
      initial_variables: %{},
      actor_id: Ecto.UUID.generate(),
      idempotency_key: unique_idempotency_key("start")
    }
  end

  defp complete_attrs do
    %{
      output_variables: %{},
      actor_id: Ecto.UUID.generate(),
      idempotency_key: unique_idempotency_key("complete")
    }
  end

  defp child_instance_id(schema_name, parent_instance_id) do
    InstanceProjection
    |> where([p], p.parent_instance_id == ^parent_instance_id)
    |> Repo.one!(prefix: schema_name)
    |> Map.fetch!(:instance_id)
  end

  defp pending_task_for_instance!(schema_name, instance_id) do
    EngineTask
    |> where([t], t.instance_id == ^instance_id and t.status == :pending)
    |> Repo.one!(prefix: schema_name)
  end

  defp projection!(schema_name, instance_id) do
    Repo.get!(InstanceProjection, instance_id, prefix: schema_name)
  end

  defp execution_error_events(schema_name, instance_id) do
    Event
    |> where([e], e.instance_id == ^instance_id and e.event_type == "EXECUTION_ERROR")
    |> Repo.all(prefix: schema_name)
  end

  # ---------------------------------------------------------------------------------
  # The module-child fence, second requirement: the parent's ACTIVATOR (9.2(d))
  # ---------------------------------------------------------------------------------

  # The catalogue entry of `fixture_ledger_post.plain` is a module-family entry whose
  # permission is `:FxlpPost`
  # (`test/support/modules/fixture_ledger_post/fixture_ledger_post.ex`). It posts no ledger, so
  # it needs no approval before it (T-3048).
  @p7_function "fixture_ledger_post.plain"

  # A SERVICE_TASK that calls the module family.
  defp p7_call_node(id, note_var) do
    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "module_call" => %{
          "function" => @p7_function,
          "args" => %{"note" => %{"var" => note_var}}
        }
      }
    }
  end

  # The SUB_PROCESS node of the parent, with the interface the fence requires of a module
  # child (9.2(b)).
  defp p7_sub_node(child_name) do
    %{
      "id" => "sub",
      "node_type" => "SUB_PROCESS",
      "attributes" => %{
        "definition_name" => child_name,
        "interface" => %{
          "inputs" => [
            %{"name" => "n", "json_schema" => %{"type" => "string"}, "required" => false}
          ],
          "outputs" => []
        }
      }
    }
  end

  # An `entity_writes` step AFTER the child. It gives the parent a signed `activated_by`
  # document, so the permission rule reads a REAL activator (a parent whose graph declares
  # nothing has no activator at all).
  defp p7_after_node(id) do
    %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" => %{
        "role" => "REVIEWER",
        "entity_writes" => [EntityWritesFixture.line("p7_note", %{"label" => %{"const" => "x"}})]
      }
    }
  end

  defp p7_chain(middle) do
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

  # A tenant with the `fixture_ledger_post` module installed, pinned as the platform tenant
  # (a `module_call` child is a module-only start, and the derived start requirement of a
  # `module_call` is asked of the caller in the platform tenant only --
  # `Letflow.Definitions.StartPermission`).
  defp p7_module_tenant(slug) do
    ctx = PFx.case!(slug, [])

    # An entity type the module does NOT manage, so the parent may write it itself.
    EntityWritesFixture.define_type!(ctx.schema, "p7_note", %{})

    PlatformTenantFixture.pin!(ctx.tenant.tenant_id)
    ctx
  end

  defp p7_activator(user) do
    Activator.from_auth_context(
      %{user_id: user.id, roles: ["TENANT_ADMIN"], credential: :oidc},
      false
    )
  end

  defp p7_activate!(ctx, name, graph) do
    {:ok, draft} =
      Definitions.create(
        %{name: name, version: "1.0", graph: graph, created_by: ctx.user.id},
        prefix: ctx.schema
      )

    {:ok, %{definition: definition}} =
      Definitions.activate(draft.id, prefix: ctx.schema, activator: p7_activator(ctx.completer))

    definition
  end

  # The start of a parent whose child is a module child: a module-only start (`module_start`),
  # by a caller that holds the entry's permission in the platform tenant.
  defp p7_start(ctx, definition, variables) do
    Engine.create(
      %{
        definition_id: definition.id,
        initial_variables: variables,
        actor_id: ctx.completer.id,
        idempotency_key: unique_idempotency_key("start")
      },
      prefix: ctx.schema,
      module_start: true,
      auth_context: %{
        user_id: ctx.completer.id,
        tenant_id: ctx.tenant.tenant_id,
        roles: ["PLATFORM_ADMIN", "TENANT_ADMIN"]
      }
    )
  end

  defp p7_instances_of(ctx, definition) do
    InstanceProjection
    |> where([p], p.definition_id == ^definition.id)
    |> Repo.aggregate(:count, prefix: ctx.schema)
  end

  # ---------------------------------------------------------------------------------
  # 9.3(f) -- the recursion bound
  # ---------------------------------------------------------------------------------

  describe "the recursion bound: a cycle in the child graph is refused" do
    test "a child whose own graph reaches an ancestor is refused, and nothing is written" do
      %{schema_name: schema_name} = provisioned_tenant()

      # p7-cycle-a names p7-cycle-b, p7-cycle-b names p7-cycle-a.
      active_definition!(schema_name, "p7-cycle-b", graph_parent_naming("p7-cycle-a"))
      a = active_definition!(schema_name, "p7-cycle-a", graph_parent_naming("p7-cycle-b"))

      assert {:error,
              {:activation_failed, {:subprocess_interface_violation, {:cycle_detected, _}}}} =
               Engine.create(start_attrs(a), prefix: schema_name)

      # Nothing was written: no instance at all (the child's activation is refused before the
      # child's own Multi step is appended).
      assert 0 ==
               Repo.aggregate(InstanceProjection, :count, :instance_id, prefix: schema_name)
    end
  end

  describe "the recursion bound: the depth cap" do
    test "a child deeper than the cap is refused, and the parent that asked for it lands in ERROR" do
      %{schema_name: schema_name} = provisioned_tenant()

      # p7-depth-1 -> p7-depth-2 -> ... -> p7-depth-12: one level deeper than the cap allows.
      for i <- 12..1//-1 do
        graph =
          if i == 12 do
            graph_leaf()
          else
            graph_naming("p7-depth-#{i + 1}")
          end

        active_definition!(schema_name, "p7-depth-#{i}", graph)
      end

      definition =
        Repo.one!(
          from(d in Definitions.ProcessDefinition,
            prefix: ^schema_name,
            where: d.name == "p7-depth-1"
          )
        )

      assert {:ok, created} = Engine.create(start_attrs(definition), prefix: schema_name)

      # The chain advances one level per completion: the child's own SUB_PROCESS node starts the
      # grandchild when the child's task is completed (OQ-3 of the design record: the grandchild
      # is not activated in the same pass).
      deepest = created.instance_id

      {refusal, deepest} =
        Enum.reduce_while(1..15, {nil, deepest}, fn _i, {_acc, current} ->
          task = pending_task_for_instance!(schema_name, current)

          case Engine.complete_task(task.id, complete_attrs(), prefix: schema_name) do
            {:ok, _result} ->
              {:cont, {nil, child_instance_id(schema_name, current)}}

            {:error, reason} ->
              {:halt, {reason, current}}
          end
        end)

      assert refusal != nil, "the chain never hit the depth cap"

      assert {:instance_execution_error, :subprocess_interface_violation, _} = refusal

      # The parent that asked for the too-deep child is in ERROR, with the cap's own code.
      parent = projection!(schema_name, deepest)
      assert parent.status == :error
      assert parent.error_detail["details"]["code"] == "SUB_PROCESS_DEPTH_EXCEEDED"
    end
  end

  # ---------------------------------------------------------------------------------
  # 9.3(c) -- the parent's behaviour when the child fails or is cancelled
  # ---------------------------------------------------------------------------------

  describe "the step names of the propagation chain" do
    test "every level of the chain has its own eight names, and no two levels share one" do
      # The landings of a whole chain share ONE Multi, and an Ecto.Multi rejects a duplicate step
      # name: a name that two levels share breaks the chain at run time. The names are written
      # out (an atom built from the level would create an atom from a computed value, which the
      # G-12 SAST scan refuses), so this test is the guard on that table.
      names =
        Enum.flat_map(1..10, fn level ->
          step_names = ExecutionError.step_names_for_level(level)

          assert Enum.sort(Map.keys(step_names)) == [
                   :cancel_timers,
                   :dlq_landing,
                   :eligibility,
                   :event,
                   :lock_ancestors,
                   :parent_lookup,
                   :projection_lock,
                   :projection_update
                 ]

          Map.values(step_names)
        end)

      assert length(names) == 80
      assert length(Enum.uniq(names)) == 80

      # The bound of the chain: the propagation stops at the tenth level, and a level beyond it
      # has no names at all.
      assert_raise KeyError, fn -> ExecutionError.step_names_for_level(11) end
    end
  end

  describe "a child that lands in ERROR moves its waiting parent to ERROR" do
    test "the parent is in ERROR with the child's failure as its reason" do
      %{schema_name: schema_name} = provisioned_tenant()

      child_def = active_definition!(schema_name, "p7-child", graph_leaf())

      parent_def =
        active_definition!(schema_name, "p7-parent", graph_parent_naming(child_def.name))

      assert {:ok, created} = Engine.create(start_attrs(parent_def), prefix: schema_name)
      child_id = child_instance_id(schema_name, created.instance_id)

      assert {:ok, _} =
               Engine.set_instance_error(
                 %{
                   instance_id: child_id,
                   actor_id: Ecto.UUID.generate(),
                   error_type: :variable_schema_rejected,
                   affected: {:field, "amount"},
                   reason: "the child's own failure",
                   variables: %{},
                   idempotency_key: unique_idempotency_key("child-error")
                 },
                 prefix: schema_name
               )

      parent = projection!(schema_name, created.instance_id)
      assert parent.status == :error
      assert parent.error_detail["error_type"] == "subprocess_child_failed"
      assert parent.error_detail["details"]["code"] == "SUB_PROCESS_CHILD_FAILED"
      assert parent.error_detail["details"]["child_instance_id"] == child_id

      # The parent carries its own EXECUTION_ERROR event, so the failure is on the parent's own
      # stream too (the operator reads the parent's record, not the child's).
      assert [_one] = execution_error_events(schema_name, created.instance_id)
    end
  end

  describe "a child that is cancelled moves its waiting parent to ERROR" do
    test "the parent is in ERROR with the cancellation as its reason" do
      %{schema_name: schema_name} = provisioned_tenant()

      child_def = active_definition!(schema_name, "p7-child", graph_leaf())

      parent_def =
        active_definition!(schema_name, "p7-parent", graph_parent_naming(child_def.name))

      assert {:ok, created} = Engine.create(start_attrs(parent_def), prefix: schema_name)
      child_id = child_instance_id(schema_name, created.instance_id)

      assert {:ok, _} =
               Engine.cancel_instance(
                 child_id,
                 %{
                   actor_id: Ecto.UUID.generate(),
                   idempotency_key: unique_idempotency_key("cancel")
                 },
                 prefix: schema_name
               )

      assert projection!(schema_name, child_id).status == :cancelled

      parent = projection!(schema_name, created.instance_id)
      assert parent.status == :error
      assert parent.error_detail["error_type"] == "subprocess_child_failed"
      assert parent.error_detail["details"]["code"] == "SUB_PROCESS_CHILD_CANCELLED"
      assert parent.error_detail["details"]["child_instance_id"] == child_id

      assert [_one] = execution_error_events(schema_name, created.instance_id)
    end
  end

  # ---------------------------------------------------------------------------------
  # 9.3 -- the fence of a module child
  # ---------------------------------------------------------------------------------

  describe "the fence of a module child: the interface requirement" do
    test "a SUB_PROCESS node without an interface is refused; one with an interface is not" do
      {:ok, without} =
        Engine.build_graph(%{
          "nodes" => [
            %{"id" => "start", "node_type" => "START"},
            %{
              "id" => "sp",
              "node_type" => "SUB_PROCESS",
              "attributes" => %{"definition_name" => "x"}
            },
            %{"id" => "end", "node_type" => "END"}
          ],
          "edges" => [
            %{"id" => "e1", "source" => "start", "target" => "sp"},
            %{"id" => "e2", "source" => "sp", "target" => "end"}
          ]
        })

      without_sp = Enum.find(without.nodes, &(&1.id == "sp"))
      assert SubProcess.module_child_interface_missing?(without_sp)

      {:ok, with} =
        Engine.build_graph(%{
          "nodes" => [
            %{"id" => "start", "node_type" => "START"},
            %{
              "id" => "sp",
              "node_type" => "SUB_PROCESS",
              "attributes" => %{
                "definition_name" => "x",
                "interface" => %{"inputs" => [], "outputs" => []}
              }
            },
            %{"id" => "end", "node_type" => "END"}
          ],
          "edges" => [
            %{"id" => "e1", "source" => "start", "target" => "sp"},
            %{"id" => "e2", "source" => "sp", "target" => "end"}
          ]
        })

      with_sp = Enum.find(with.nodes, &(&1.id == "sp"))
      refute SubProcess.module_child_interface_missing?(with_sp)
    end
  end

  describe "the fence of a module child: the permission rule" do
    test "the parent's activator must hold the entry permission of the child" do
      # The activator HOLDS it: the fence passes, and the child is refused by the
      # module-call refusal that P7 keeps (decision 0094's amendment: lifting it needs the
      # owner's answer to Q13).
      ctx = p7_module_tenant("p7-authority")
      child = p7_activate!(ctx, "p7-auth-child", p7_chain([p7_call_node("post", "n")]))

      parent =
        p7_activate!(
          ctx,
          "p7-auth-parent",
          p7_chain([p7_sub_node(child.name), p7_after_node("after")])
        )

      assert {:error,
              {:activation_failed,
               {:subprocess_interface_violation,
                {:definition_not_found, :platform_call_child_start}}}} =
               p7_start(ctx, parent, %{"n" => "x"})

      assert p7_instances_of(ctx, child) == 0

      # The activator LOSES it: the fence refuses the child with its own code, before the
      # module-call refusal is reached.
      lost = p7_module_tenant("p7-authority-lost")
      lost_child = p7_activate!(lost, "p7-auth-child", p7_chain([p7_call_node("post", "n")]))

      lost_parent =
        p7_activate!(
          lost,
          "p7-auth-parent",
          p7_chain([p7_sub_node(lost_child.name), p7_after_node("after")])
        )

      PFx.revoke_roles!(lost)

      assert {:error,
              {:activation_failed,
               {:subprocess_interface_violation, {:child_authority_missing, [:FxlpPost]}}}} =
               p7_start(lost, lost_parent, %{"n" => "x"})

      assert p7_instances_of(lost, lost_child) == 0
    end
  end

  describe "the fence of a module child: the foreign-source rule" do
    test "a child output that feeds a write-like input of a LATER parent step is named" do
      # The parent: start -> sp (the child) -> later (a module_writes step reading "amount").
      {:ok, parent_graph} =
        Engine.build_graph(%{
          "nodes" => [
            %{"id" => "start", "node_type" => "START"},
            %{
              "id" => "sp",
              "node_type" => "SUB_PROCESS",
              "attributes" => %{"definition_name" => "x"}
            },
            %{
              "id" => "later",
              "node_type" => "HUMAN_TASK",
              "attributes" => %{
                "role" => "worker",
                "module_writes" => [
                  %{"args" => %{"amount" => %{"var" => "amount"}}}
                ]
              }
            },
            %{"id" => "end", "node_type" => "END"}
          ],
          "edges" => [
            %{"id" => "e1", "source" => "start", "target" => "sp"},
            %{"id" => "e2", "source" => "sp", "target" => "later"},
            %{"id" => "e3", "source" => "later", "target" => "end"}
          ]
        })

      {:ok, child_graph} = Engine.build_graph(graph_leaf())

      assert ["amount"] =
               SubProcess.module_child_foreign_source_keys(
                 parent_graph,
                 "sp",
                 ["amount"],
                 child_graph
               )

      # A key that no later step reads is not a foreign source.
      assert [] ==
               SubProcess.module_child_foreign_source_keys(
                 parent_graph,
                 "sp",
                 ["something_else"],
                 child_graph
               )
    end
  end
end
