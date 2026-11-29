defmodule Letflow.PlatformProcesses.ScriptPolicyDefinitionTest do
  @moduledoc """
  The definition `platform.set_script_policy`, its seed and its start permission (T-3024,
  BP-PLATFORM-04 G2; `docs/design-bp-platform-04.md` section 8). Start requests go through the
  real router with a real API token; the platform step runner is run by hand (the poller is off in
  the test environment).

  `async: false`: the platform tenant pin is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.PlatformProcesses.BootSeed
  alias Letflow.PlatformProcesses.ScriptPolicyDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.Scripts.ScriptPolicy
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.ScriptPolicyFixture, as: SP

  @name "platform.set_script_policy"
  @kill_platform "platform.tenant_script_kill_switch.set"

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    admin = Fx.user!(tenants.p.schema_name, "t3024-activator")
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

  defp start(tenant, roles, variables) do
    token = Fixture.mint_token!(tenant, roles)

    :post
    |> Fixture.api_conn("/api/v1/instances", token, tenant.tenant.slug, %{
      "definition_name" => @name,
      "initial_variables" => variables,
      "idempotency_key" => "t3024-#{Ecto.UUID.generate()}"
    })
    |> Fixture.dispatch_api()
  end

  defp variables(target, overrides \\ %{}) do
    Map.merge(
      %{
        "tenant_id" => target.tenant_id,
        "setting" => "kill_switch",
        "value" => true,
        "reason" => "t3024 reason"
      },
      overrides
    )
  end

  defp started_events(prefix) do
    Repo.all(from(e in Event, where: e.event_type == "INSTANCE_STARTED"), prefix: prefix)
  end

  defp policy(tenant), do: Repo.get!(ScriptPolicy, 1, prefix: tenant.schema_name)

  describe "the document" do
    test "G2-1 one platform step between start and end, typed start variables, TenantsManage" do
      graph = Definition.graph()
      assert Enum.map(graph["nodes"], & &1["id"]) == ["start", "set_policy", "end"]
      # no node a person completes: the target comes from the start event only
      assert Enum.map(graph["nodes"], & &1["node_type"]) == ["START", "SERVICE_TASK", "END"]

      call =
        graph["nodes"] |> Enum.at(1) |> get_in(["attributes", "platform_call"])

      assert call["function"] == "tenant.set_script_policy"

      assert call["args"] == %{
               "tenant_id" => %{"var" => "tenant_id"},
               "setting" => %{"var" => "setting"},
               "value" => %{"var" => "value"},
               "reason" => %{"var" => "reason"}
             }

      assert call["reads"] == %{
               "tenant_id" => "string",
               "setting" => "string",
               "value" => "boolean",
               "reason" => "string"
             }

      assert call["writes"] == %{
               "kill_switch_on" => "string",
               "solo_audited_allowed" => "string"
             }

      assert Definition.start_permission() == "TenantsManage"

      assert Enum.map(Definition.variable_schemas(), & &1.variable_key) ==
               ~w(tenant_id setting value reason kill_switch_on solo_audited_allowed)
    end
  end

  describe "the seed and the activation fence" do
    test "G2-2 created and ACTIVE through the fence, a second seed writes nothing", ctx do
      definition = seed!(ctx)
      assert definition.name == @name
      assert definition.status == :active
      assert definition.graph == Definition.graph()
      assert definition.start_permission == "TenantsManage"

      assert {:ok, %{outcome: :already_present}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )
    end

    test "G2-3 an activator without TenantsManage is refused and nothing is written", ctx do
      plain = Fx.user!(ctx.p.schema_name, "t3024-plain")

      assert {:error, :activator_not_permitted} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: plain.id,
                 definition: Definition
               )

      assert {:error, :not_found} =
               Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
    end

    test "G2-4 a company tenant cannot seed the definition", ctx do
      assert {:error, :not_the_platform_tenant} =
               Seed.seed(prefix: ctx.a.schema_name, definition: Definition)
    end

    test "G2-5 an activation without an activator is refused by the fence", ctx do
      {:ok, draft} =
        Definitions.create_with_variable_schemas(
          Map.put(Definition.attrs(), :created_by, ctx.admin.id),
          Definition.variable_schemas(),
          prefix: ctx.p.schema_name
        )

      assert {:error, _refused} = Definitions.activate(draft.id, prefix: ctx.p.schema_name)

      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.p.schema_name).status == :draft
    end

    test "G2-6 the boot seed switches it on next to the other platform processes", ctx do
      assert {:ok, :created} = BootSeed.run(force: true)

      for name <- ["platform.register_tenant", "platform.tenant_lifecycle", @name] do
        assert {:ok, _active} = Definitions.get_active_by_name(name, prefix: ctx.p.schema_name)
      end

      assert {:ok, :already_present} = BootSeed.run(force: true)

      assert [_one] =
               Repo.all(from(d in ProcessDefinition, where: d.name == @name),
                 prefix: ctx.p.schema_name
               )
    end
  end

  describe "who may start" do
    test "G2-7 a company user cannot start it: 404, no instance, no policy change", ctx do
      seed!(ctx)

      # a company administrator: the definition is unknown in the company's own tenant
      conn = start(ctx.a, ["TENANT_ADMIN"], variables(ctx.b))
      assert conn.status == 404, conn.resp_body

      # a (legacy) PLATFORM_ADMIN token of a company tenant carries no authority there
      conn = start(ctx.a, ["PLATFORM_ADMIN"], variables(ctx.b))
      assert conn.status == 403, conn.resp_body

      assert started_events(ctx.a.schema_name) == []
      assert started_events(ctx.p.schema_name) == []
      refute policy(ctx.b).platform_kill_switch
    end

    test "G2-8 a platform-tenant user without TenantsManage cannot start it", ctx do
      seed!(ctx)
      conn = start(ctx.p, ["TENANT_ADMIN"], variables(ctx.a))
      assert conn.status == 404, conn.resp_body
      assert started_events(ctx.p.schema_name) == []
    end

    test "G2-9 a platform administrator starts it; the step sets the target only", ctx do
      seed!(ctx)
      conn = start(ctx.p, ["PLATFORM_ADMIN"], variables(ctx.a))
      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :completed
      assert policy(ctx.a).platform_kill_switch
      refute policy(ctx.b).platform_kill_switch

      assert [event] = started_events(ctx.p.schema_name)
      assert [audit] = SP.entries(ctx.p.schema_name, @kill_platform)
      assert audit.actor_id == event.actor_id
      assert audit.resource_id == ctx.a.tenant_id
    end

    test "G2-10 an unknown setting fails the step and writes nothing", ctx do
      seed!(ctx)
      conn = start(ctx.p, ["PLATFORM_ADMIN"], variables(ctx.a, %{"setting" => "tenant_latch"}))
      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :error
      refute policy(ctx.a).platform_kill_switch
      assert SP.entries(ctx.p.schema_name, @kill_platform) == []
    end

    # The status of this refusal is the engine's own (`platform_call_unresolved`), so only the
    # facts that matter here are pinned: nothing starts and nothing changes.
    test "G2-12 a non-boolean value starts nothing", ctx do
      seed!(ctx)
      conn = start(ctx.p, ["PLATFORM_ADMIN"], variables(ctx.a, %{"value" => "yes"}))
      refute conn.status in 200..299
      assert started_events(ctx.p.schema_name) == []
      refute policy(ctx.a).platform_kill_switch
    end
  end

  describe "a completer cannot change the target" do
    # A later version that puts a human task before the step and lets it write one of the call's
    # arguments is refused at activation, for each argument.
    for key <- ["tenant_id", "setting", "value", "reason"] do
      test "G2-11 a human task that writes #{key} is refused at activation", ctx do
        key = unquote(key)
        graph = Definition.graph()

        task = %{
          "id" => "ask",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "PLATFORM_ADMIN",
            "form_schema" => %{
              "type" => "object",
              "properties" => %{key => %{"type" => "string"}}
            }
          }
        }

        edges = [
          %{"id" => "e1", "source" => "start", "target" => "ask"},
          %{"id" => "e1b", "source" => "ask", "target" => "set_policy"},
          %{"id" => "e2", "source" => "set_policy", "target" => "end"}
        ]

        graph = %{graph | "nodes" => graph["nodes"] ++ [task], "edges" => edges}
        attrs = %{Definition.attrs() | graph: graph}

        {:ok, draft} =
          Definitions.create_with_variable_schemas(
            Map.put(attrs, :created_by, ctx.admin.id),
            Definition.variable_schemas(),
            prefix: ctx.p.schema_name
          )

        activator =
          Letflow.Definitions.Activator.from_auth_context(
            %{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]},
            true
          )

        assert {:error, reason} =
                 Definitions.activate(draft.id, prefix: ctx.p.schema_name, activator: activator)

        assert inspect(reason) =~ "platform_call_input_source_refused"

        assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.p.schema_name).status == :draft
      end
    end
  end
end
