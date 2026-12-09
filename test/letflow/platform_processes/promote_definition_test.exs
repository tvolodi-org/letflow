defmodule Letflow.PlatformProcesses.PromoteDefinitionTest do
  @moduledoc """
  The definition `platform.promote_definition`, its seed, its start permission and its start
  function (T-3031, BP-PLATFORM-14 PROMOTE-3; `docs/design-bp-platform-14.md` section 10, with the
  approval as a route stage of module `platform`, BP-PLATFORM-39).

  `async: false`: the platform tenant pin is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Routes
  alias Letflow.Definitions
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.StepMapping
  alias Letflow.Modules.TenantModule
  alias Letflow.PlatformProcesses
  alias Letflow.PlatformProcesses.BootSeed
  alias Letflow.PlatformProcesses.PromoteDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture

  @name "platform.promote_definition"

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    admin = Fx.user!(tenants.p.schema_name, "t3031-activator")
    Fx.platform_admin!(tenants.p.schema_name, admin)
    {:ok, Map.put(tenants, :admin, admin)}
  end

  defp seed!(ctx) do
    {:ok, %{outcome: :created, definition: definition}} =
      Seed.seed(
        prefix: ctx.p.schema_name,
        activator_user_id: ctx.admin.id,
        definition: Definition
      )

    definition
  end

  # A route of module `platform`: one approver of the role `approvers`.
  defp route!(ctx) do
    Repo.insert!(
      %TenantModule{
        module_id: "platform",
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        status: :active
      },
      prefix: ctx.p.schema_name
    )

    a = S.insert_user!(ctx.p.schema_name, "approver")
    S.grant_role!(ctx.p.schema_name, "approvers", [a.id])

    {:ok, _} =
      Routes.put_route(
        ctx.p.schema_name,
        "platform",
        %{
          "stages" => [
            %{"who" => %{"role" => "approvers"}, "how_many" => 1, "one_action" => false}
          ],
          "reason" => "T-3031"
        },
        %{user_id: ctx.admin.id, trace_id: nil}
      )
  end

  defp form(ctx) do
    %{
      source_tenant_id: ctx.a.tenant_id,
      target_tenant_id: ctx.b.tenant_id,
      process_key: "some.process"
    }
  end

  defp start(ctx, form, roles \\ ["PLATFORM_ADMIN"], opts \\ []) do
    PlatformProcesses.start_promote_definition(
      form,
      Keyword.merge(
        [
          actor_id: ctx.admin.id,
          auth_context: %{
            user_id: ctx.admin.id,
            tenant_id: ctx.p.tenant_id,
            roles: roles
          }
        ],
        opts
      )
    )
  end

  describe "the document" do
    test "P3-1 the graph: two platform calls around ONE route stage, no drawn separation" do
      graph = Definition.graph()

      assert Enum.map(graph["nodes"], & &1["id"]) == ~w(start check approve promote end)

      approve = Enum.find(graph["nodes"], &(&1["id"] == "approve"))
      assert approve["node_type"] == "HUMAN_TASK"
      # a string, not `true`: a seeded definition has no owner module (see the moduledoc)
      assert approve["attributes"] == %{
               "approval_route" => "platform",
               "role" => "PLATFORM_ADMIN"
             }

      calls =
        for %{"attributes" => %{"platform_call" => c}} <- graph["nodes"], do: c["function"]

      assert calls == ["definition.promote_check", "definition.promote"]
      assert Definition.start_permission() == "PromotionsManage"

      assert Enum.map(Definition.variable_schemas(), & &1.variable_key) ==
               ~w(source_tenant_id target_tenant_id process_key source_version plan_digest
                  target_active_version promoted_definition_id promoted_version plan_entry_count)
    end

    test "P3-2 no completer writes a variable a platform step reads" do
      {:ok, graph} = Graph.from_map(Definition.graph())
      writable = StepMapping.completer_writable_keys(graph.nodes)

      assert writable == MapSet.new([])
      assert Enum.all?(PlatformCalls.read_keys(graph.nodes), &(not MapSet.member?(writable, &1)))
    end
  end

  describe "the seed and the activation fence" do
    test "P3-3 created ACTIVE for a holder of PromotionsManage; a second seed writes nothing",
         ctx do
      definition = seed!(ctx)

      assert definition.name == @name
      assert definition.status == :active
      assert definition.start_permission == "PromotionsManage"
      assert definition.graph == Definition.graph()

      assert {:ok, %{outcome: :already_present}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )
    end

    test "P3-4 an activator without the atom is refused and nothing is written", ctx do
      plain = Fx.user!(ctx.p.schema_name, "t3031-plain")

      assert {:error, :activator_not_permitted} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: plain.id,
                 definition: Definition
               )

      assert {:error, :not_found} =
               Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
    end

    test "P3-5 the boot seed switches it on once, with the other platform processes", ctx do
      assert {:ok, :created} = BootSeed.run(force: true)
      assert {:ok, _} = Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
      assert {:ok, :already_present} = BootSeed.run(force: true)

      assert [_one] =
               Repo.all(from(d in ProcessDefinition, where: d.name == @name),
                 prefix: ctx.p.schema_name
               )
    end
  end

  describe "the start function" do
    test "P3-6 no route row: refused before anything is written", ctx do
      seed!(ctx)

      assert {:error, :approval_route_missing} = start(ctx, form(ctx))

      assert Repo.all(from(i in Letflow.EventStore.InstanceProjection, select: i.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "P3-7 a route with a stage: a PromotionsManage holder starts it", ctx do
      seed!(ctx)
      route!(ctx)

      assert {:ok, %{instance_id: id, current_nodes: ["check"]}} = start(ctx, form(ctx))
      assert is_binary(id)

      # the same form again is a replay of the first start
      assert {:ok, %{instance_id: ^id}} = start(ctx, form(ctx))
    end

    test "P3-8 a non-holder is refused as for an unknown definition, nothing started", ctx do
      seed!(ctx)
      route!(ctx)

      assert {:error, :definition_not_found} = start(ctx, form(ctx), ["TENANT_ADMIN"])

      assert Repo.all(from(i in Letflow.EventStore.InstanceProjection, select: i.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "P3-9 a malformed form or a missing actor is a typed error, never a raise", ctx do
      seed!(ctx)
      route!(ctx)

      assert {:error, :invalid_request} = start(ctx, %{form(ctx) | process_key: ""})
      assert {:error, :invalid_request} = start(ctx, Map.delete(form(ctx), :source_tenant_id))

      assert {:error, :missing_actor_id} =
               start(ctx, form(ctx), ["PLATFORM_ADMIN"], actor_id: nil)
    end
  end
end
