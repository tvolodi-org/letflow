defmodule Letflow.Engine.SubProcessUninstalledModuleChildTest do
  @moduledoc """
  REQ-627 (decision 0066 D4, slice L02-A): the CHILD path of the module-uninstall gate.

  A SUB_PROCESS child of a definition whose `owner_module` is uninstalled is refused the way a
  direct start is refused: the same gate (`Letflow.Modules.StartGate`), the same answer for an
  unknown definition, and nothing written.

    A1  the child of an INSTALLED module starts (the control)
    A2  the child of an UNINSTALLED module is refused in the create path: no instance, no task,
        no event, and the answer is the not-found one
    A3  the child of an UNINSTALLED module is refused in the completion path: the parent goes to
        :error with the SUB_PROCESS_DEFINITION_NOT_FOUND code, and no child instance is created
    A4  the refusal is the answer for an unknown child too (INV-5): the two are the same shape
    A5  the stamp decides, not the module's state: a child of a TENANT-MADE definition still
        starts after the uninstall (decision 0066 D4, "Which definitions are the module's (rule)")

  The child's own definition is `fxl_task_plain` of the `fixture_ledger` module: the pack ships
  it, so the install stamped it (`owner_module`), and the graph carries no `module_writes`, no
  `module_task` and no `module_call` -- the module-only fence and the module-child fence of
  D-204 P7 stay out of the way, so the ONLY rule that can refuse the child here is the
  uninstall gate.

  `async: false`: the fixture installs a module and the uninstall reads the tenant's own rows.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Definitions
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.SubProcess
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Installs
  alias Letflow.Modules.TenantModule
  alias Letflow.ModuleWritesFixture, as: Mw
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture

  @module "fixture_ledger"
  @stamped_child "fxl_task_plain"
  @why "test: REQ-627 L02-A"

  setup do
    ctx = Mw.case!("l02a", :plain)

    # The fixture's own started instance is open work of the module: close it, so the
    # uninstall of the tests below is not refused with `open_work_exists`.
    cancel!(ctx, ctx.instance_id)

    %{ctx: ctx}
  end

  # ── helpers ──

  defp cancel!(ctx, instance_id) do
    {:ok, _} =
      Engine.cancel_instance(
        instance_id,
        %{actor_id: ctx.user.id, idempotency_key: Fx.unique("l02a-cancel")},
        prefix: ctx.schema
      )
  end

  defp uninstall(ctx) do
    Installs.uninstall(@module, ctx.user.id, prefix: ctx.schema, rationale: @why)
  end

  defp module_status(ctx) do
    Repo.get_by!(TenantModule, [module_id: @module], prefix: ctx.schema).status
  end

  defp start(ctx, definition_id) do
    Engine.create(
      %{
        definition_id: definition_id,
        initial_variables: %{},
        actor_id: ctx.user.id,
        idempotency_key: Fx.unique("l02a-start")
      },
      prefix: ctx.schema
    )
  end

  # A tenant-made parent: START -> [HUMAN_TASK] -> SUB_PROCESS(sp) -> END. The parent carries no
  # `owner_module` stamp (a tenant-made definition never does), so the parent's own start is
  # never refused by the uninstall gate -- only the CHILD is.
  defp parent_definition!(ctx, child_name, opts \\ []) do
    nodes =
      [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "gate", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "gater"}},
        %{
          "id" => "sp",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{"definition_name" => child_name}
        },
        %{"id" => "end", "node_type" => "END"}
      ]

    {nodes, edges} =
      if opts[:gate_task] do
        {nodes,
         [
           %{"id" => "e1", "source" => "start", "target" => "gate"},
           %{"id" => "e2", "source" => "gate", "target" => "sp"},
           %{"id" => "e3", "source" => "sp", "target" => "end"}
         ]}
      else
        {Enum.reject(nodes, &(&1["id"] == "gate")),
         [
           %{"id" => "e1", "source" => "start", "target" => "sp"},
           %{"id" => "e2", "source" => "sp", "target" => "end"}
         ]}
      end

    {:ok, row} =
      Definitions.create(
        %{
          name: Fx.unique("l02a-parent"),
          version: "1.0.0",
          graph: %{"nodes" => nodes, "edges" => edges},
          created_by: ctx.user.id
        },
        prefix: ctx.schema
      )

    {:ok, %{definition: activated}} = Definitions.activate(row.id, prefix: ctx.schema)
    activated
  end

  defp child_projections(ctx, parent_instance_id) do
    Repo.all(
      from(p in InstanceProjection, where: p.parent_instance_id == ^parent_instance_id),
      prefix: ctx.schema
    )
  end

  defp pending_task_for_instance!(ctx, instance_id) do
    Repo.one!(
      from(t in EngineTask, where: t.instance_id == ^instance_id and t.status == :pending),
      prefix: ctx.schema
    )
  end

  defp counts(ctx) do
    for {name, schema} <- [
          instance_projections: InstanceProjection,
          instance_definition_snapshots: InstanceDefinitionSnapshot,
          tasks: EngineTask,
          events: Event,
          audit: Entry
        ],
        into: %{},
        do: {name, Repo.aggregate(schema, :count, prefix: ctx.schema)}
  end

  defp execution_error_events(ctx, instance_id) do
    Repo.all(
      from(e in Event,
        where: e.instance_id == ^instance_id and e.event_type == "EXECUTION_ERROR"
      ),
      prefix: ctx.schema
    )
  end

  defp tag({:definition_not_found, _reason}), do: :definition_not_found

  # Flags a definition the way a lost activator does (REQ-515): the row keeps its `:active`
  # status and carries `needs_reactivation_at`.
  defp flag!(ctx, definition_id) do
    Repo.update_all(
      from(d in ProcessDefinition, where: d.id == ^definition_id),
      [
        set: [
          needs_reactivation_at: DateTime.utc_now(),
          needs_reactivation_reason: "test: REQ-627"
        ]
      ],
      prefix: ctx.schema
    )
  end

  defp statements(fun) do
    {_result, events} = PlatformTenantFixture.capture_repo_queries(fun)
    Enum.map(events, &to_string(&1.query))
  end

  defp index_of(sqls, fun), do: Enum.find_index(sqls, fun)

  defp index_of_last(sqls, fun) do
    sqls
    |> Enum.with_index()
    |> Enum.filter(fn {sql, _index} -> fun.(sql) end)
    |> List.last()
    |> case do
      nil -> nil
      {_sql, index} -> index
    end
  end

  # ── A1: the control ──

  describe "A1 -- the child of an INSTALLED module starts" do
    test "the child instance is created and the parent waits for it", %{ctx: ctx} do
      parent = parent_definition!(ctx, @stamped_child)

      assert {:ok, %{instance_id: parent_instance_id}} = start(ctx, parent.id)

      assert [child] = child_projections(ctx, parent_instance_id)
      assert child.status == :active
      assert module_status(ctx) == :active
    end
  end

  # ── A2: the child of an UNINSTALLED module is refused (create path) ──

  describe "A2 -- the child of an UNINSTALLED module is refused" do
    test "the start of the parent is refused with the not-found answer and writes nothing", %{
      ctx: ctx
    } do
      parent = parent_definition!(ctx, @stamped_child)

      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)
      before = counts(ctx)

      assert {:error, {:activation_failed, {:subprocess_interface_violation, reason}}} =
               start(ctx, parent.id)

      # The answer is the one for an unknown definition -- the same shape an unknown child
      # name gets (INV-5). The cause itself never reaches the caller.
      assert {:definition_not_found, :owner_module_uninstalled} = reason

      # Nothing of the CHILD was written: no instance, no task, no event, no audit entry and no
      # child snapshot. The parent's OWN snapshot is the one exception: the snapshot phase opens
      # its own transaction before the Multi (design §9 OQ-4), so it survives the refusal. The
      # child's snapshot is written inside the child's preparation, which the refusal stops
      # before -- so the count grows by exactly ONE row, the parent's own.
      after_counts = counts(ctx)

      assert Map.delete(after_counts, :instance_definition_snapshots) ==
               Map.delete(before, :instance_definition_snapshots)

      assert after_counts.instance_definition_snapshots ==
               before.instance_definition_snapshots + 1

      assert Repo.aggregate(InstanceProjection, :count, prefix: ctx.schema) == 1
    end

    test "the direct start of the same definition is refused alike", %{ctx: ctx} do
      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)
      before = counts(ctx)

      # The stamped child definition itself: a direct start answers :definition_not_found.
      assert {:error, :definition_not_found} = start(ctx, ctx.definition.id)
      assert counts(ctx) == before
    end
  end

  # ── A3: the completion path ──

  describe "A3 -- the refusal in the completion path" do
    test "the parent goes to :error with the SUB_PROCESS_DEFINITION_NOT_FOUND code", %{ctx: ctx} do
      parent = parent_definition!(ctx, @stamped_child, gate_task: true)

      assert {:ok, %{instance_id: parent_instance_id}} = start(ctx, parent.id)
      gate_task = pending_task_for_instance!(ctx, parent_instance_id)

      # The parent is a tenant-made definition: it is not open work of the module, so the
      # uninstall passes while the parent waits.
      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)

      assert {:error,
              {:instance_execution_error, :subprocess_interface_violation,
               {:field, "definition_name"}}} =
               Engine.complete_task(
                 gate_task.id,
                 %{
                   output_variables: %{},
                   actor_id: ctx.user.id,
                   idempotency_key: Fx.unique("l02a-complete")
                 },
                 prefix: ctx.schema
               )

      projection = Repo.get!(InstanceProjection, parent_instance_id, prefix: ctx.schema)
      assert projection.status == :error
      assert projection.error_detail["error_type"] == "subprocess_interface_violation"
      assert projection.error_detail["details"]["code"] == "SUB_PROCESS_DEFINITION_NOT_FOUND"

      # Zero child instances created.
      assert child_projections(ctx, parent_instance_id) == []
      assert [event] = execution_error_events(ctx, parent_instance_id)
      assert event.payload["error_type"] == "subprocess_interface_violation"
    end
  end

  # ── A4: the refusal is the answer for an unknown child too (INV-5) ──

  describe "A4 -- an unknown child and an uninstalled child answer alike" do
    test "the two refusals carry the same shape", %{ctx: ctx} do
      unknown = parent_definition!(ctx, "no-such-child-#{Fx.unique("x")}")
      stamped = parent_definition!(ctx, @stamped_child)

      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)

      assert {:error, {:activation_failed, {:subprocess_interface_violation, unknown_reason}}} =
               start(ctx, unknown.id)

      assert {:error, {:activation_failed, {:subprocess_interface_violation, stamped_reason}}} =
               start(ctx, stamped.id)

      # Same shape, same code: a caller cannot tell an uninstalled module from a definition
      # that never existed (INV-5). Only the internal reason differs.
      assert tag(unknown_reason) == :definition_not_found
      assert tag(stamped_reason) == :definition_not_found
    end
  end

  # ── A5: the stamp decides, not the module's state ──

  describe "A5 -- a tenant-made child still starts after the uninstall" do
    test "the child of a definition without a stamp is not refused", %{ctx: ctx} do
      # A tenant-made child definition (no `owner_module` stamp at all).
      {:ok, row} =
        Definitions.create(
          %{
            name: "own-child-#{Fx.unique("z")}",
            version: "1.0.0",
            graph: %{
              "nodes" => [
                %{"id" => "start", "node_type" => "START"},
                %{
                  "id" => "ht",
                  "node_type" => "HUMAN_TASK",
                  "attributes" => %{"role" => "worker"}
                },
                %{"id" => "end", "node_type" => "END"}
              ],
              "edges" => [
                %{"id" => "e1", "source" => "start", "target" => "ht"},
                %{"id" => "e2", "source" => "ht", "target" => "end"}
              ]
            },
            created_by: ctx.user.id
          },
          prefix: ctx.schema
        )

      {:ok, %{definition: own_child}} = Definitions.activate(row.id, prefix: ctx.schema)
      parent = parent_definition!(ctx, own_child.name)

      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)

      assert {:ok, %{instance_id: parent_instance_id}} = start(ctx, parent.id)
      assert [_child] = child_projections(ctx, parent_instance_id)
    end
  end

  # ── A6: the ORDER of the two gates (the order the direct start uses) ──

  describe "A6 -- the uninstall gate runs BEFORE the needs-reactivation gate" do
    test "a FLAGGED child of an uninstalled module answers the not-found refusal", %{ctx: ctx} do
      parent = parent_definition!(ctx, @stamped_child)
      flag!(ctx, ctx.definition.id)

      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)

      assert {:error, {:activation_failed, {:subprocess_interface_violation, reason}}} =
               start(ctx, parent.id)

      # The direct start refuses the same definition the same way: the uninstall gate runs
      # BEFORE the status case (`Letflow.Engine.gate_uninstalled_owner/2` before
      # `interpret_definition_lookup/1`), so the answer is the not-found one and NOT the
      # needs-reactivation one (a uniform 404, INV-5).
      assert {:definition_not_found, :owner_module_uninstalled} = reason
    end

    test "a FLAGGED child of an INSTALLED module answers the needs-reactivation refusal", %{
      ctx: ctx
    } do
      parent = parent_definition!(ctx, @stamped_child)
      flag!(ctx, ctx.definition.id)

      assert {:error, {:activation_failed, {:subprocess_interface_violation, reason}}} =
               start(ctx, parent.id)

      assert {:definition_needs_reactivation, _name} = reason
    end
  end

  # ── A7: the authoritative half of the gate -- the FOR SHARE lock ──

  describe "A7 -- the child's own module row is share-locked" do
    test "the create path locks tenant_modules FOR SHARE before the child's projection insert", %{
      ctx: ctx
    } do
      parent = parent_definition!(ctx, @stamped_child)

      sqls = statements(fn -> start(ctx, parent.id) end)

      share = index_of(sqls, &(&1 =~ "tenant_modules" and &1 =~ "FOR SHARE"))

      child_insert =
        index_of_last(sqls, &(&1 =~ "INSERT INTO" and &1 =~ "instance_projections"))

      assert share, "no tenant_modules FOR SHARE statement in the child start"
      assert child_insert
      # Decision 0061: the tenant_modules row comes before the P_x writes.
      assert share < child_insert
    end

    test "the completion path locks tenant_modules FOR SHARE before the audit chain", %{ctx: ctx} do
      parent = parent_definition!(ctx, @stamped_child, gate_task: true)

      assert {:ok, %{instance_id: parent_instance_id}} = start(ctx, parent.id)
      gate_task = pending_task_for_instance!(ctx, parent_instance_id)

      sqls =
        statements(fn ->
          Engine.complete_task(
            gate_task.id,
            %{
              output_variables: %{},
              actor_id: ctx.user.id,
              idempotency_key: Fx.unique("l02a-lock")
            },
            prefix: ctx.schema
          )
        end)

      share = index_of(sqls, &(&1 =~ "tenant_modules" and &1 =~ "FOR SHARE"))
      audit = index_of(sqls, &(&1 =~ "audit_chain_locks"))

      assert share,
             "no tenant_modules FOR SHARE statement in the child creation of the completion"

      assert audit
      # The uninstall takes the tenant_modules row and THEN the audit chain row; the reverse
      # order would deadlock the two against each other (decision 0061).
      assert share < audit
    end
  end

  # ── A8: the refusal of the LOCK is the parent's execution error, never a 500 ──

  describe "A8 -- the lock refusal is the SUB_PROCESS_DEFINITION_NOT_FOUND outcome" do
    test "the lock of an uninstalled module refuses with the not-found reason", %{ctx: ctx} do
      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall(ctx)

      assert {:error, {:definition_not_found, :owner_module_uninstalled}} =
               SubProcess.lock_child_owner_module(Repo, ctx.definition, ctx.schema)
    end

    test "that reason is the SUB_PROCESS_DEFINITION_NOT_FOUND execution error", %{ctx: ctx} do
      error_args =
        SubProcess.to_error_args(
          {:definition_not_found, :owner_module_uninstalled},
          Ecto.UUID.generate(),
          "sp",
          %{},
          ctx.user.id,
          Fx.unique("l02a-error-args")
        )

      # The completion path answers this shape with the parent's execution error, which the
      # task route answers with a 409 (`{:instance_execution_error, ...}`), never with a 500.
      assert error_args.error_type == :subprocess_interface_violation
      assert error_args.details.code == "SUB_PROCESS_DEFINITION_NOT_FOUND"
      assert error_args.affected == {:field, "definition_name"}
    end
  end
end
